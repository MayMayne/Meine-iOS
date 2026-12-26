import AVFoundation
import AVKit
import CoreImage
import MediaPlayer
import Combine
import SwiftUI
import UIKit
import UniformTypeIdentifiers
#if canImport(VLCKitSPM)
import VLCKitSPM
#endif

struct CinemaPlayerView: View {
    var sourceID: SourceID
    var item: CatalogItem
    var isFullScreenCover: Bool = false

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var activeItem: CatalogItem
    private var host: CinemaPlaybackHost { app.cinemaSession.host }
    @State private var engineMode: CinemaEngineMode = .auto
    @State private var sessionEngineOverride: CinemaEngineMode? = nil
    @State private var attemptedVLCForCurrentStream: Bool = false
    @State private var selectedDrawerEdition: String? = nil
    @State private var episodeDrawerGridMode: Bool = false
    @State private var lastKnownDriveIdentity: (itemID: String, fileID: String, resourceKey: String?)? = nil
    @State private var playbackErrorMessage: String? = nil
    @State private var activeMirrorIndex: Int = 0
    @State private var runtimeExtraMirrors: [String] = []
    @State private var triedEditionItemIDs: Set<String> = []
    @State private var chrome = true
    @State private var webPlayerCandidates: [VBookUpstreamEngine.VBookWebPlayerCandidate] = []
    @State private var activeWebCandidateIndex: Int = 0
    @State private var usingWebPlayer: Bool = false
    @State private var webPlayerLoading: Bool = false
    @State private var webPlayerReloadToken: Int = 0
    @State private var webTopBarCollapsed: Bool = false
    @StateObject private var webBridge = CinemaWebVideoBridge()
    @State private var webRawControlsMode: Bool = false
    @State private var suppressedNativePromotionWebKeys: Set<String> = []
    @State private var sourceAuthSheetTarget: (url: URL, title: String)? = nil

    private var hasActivePlaybackSurface: Bool {
        playURL != nil || (usingWebPlayer && !webPlayerCandidates.isEmpty && !webRawControlsMode)
    }

    private var effectiveMirrors: [String] {
        var seen: Set<String> = []
        var out: [String] = []
        for m in activeItem.mirrors + runtimeExtraMirrors where !m.isEmpty {
            if seen.insert(m).inserted {
                out.append(m)
            }
        }
        return out
    }

    private var effectiveEngineMode: CinemaEngineMode {
        sessionEngineOverride ?? engineMode
    }
    @State private var aspectMode: CinemaAspectMode = .fit
    @State private var landscapeLocked = false
    @State private var playbackRate: Float = 1.0
    @State private var isHoldSpeedActive: Bool = false
    @State private var preHoldPlaybackRate: Float? = nil
    @State private var smartSkipEnabled = true

    // Smooth Per-Series Intro/Outro Auto-Skip & Undo
    @State private var introSkipCancelledForEpisode = false
    @State private var didSkipIntroForEpisode = false
    @State private var outroSkipCancelledForEpisode = false
    @State private var introCountdownRemaining: Double?
    @State private var outroCountdownRemaining: Double?
    @State private var skipUndoContext: (label: String, returnTo: Double, expiresAt: Date)?
    @State private var isPerformingSmoothSkip = false
    @State private var autoDetectedSkipMarkers: SeriesSkipMarkers? = nil
    @State private var sourceProvidedSkipSpan: SourceSkipMarkerSpan? = nil
    @State private var skipDetectTask: Task<Void, Never>? = nil
    @State private var skipDetectAttemptedItemID: String? = nil

    // 2-Tier In-Stream Ad Blocker (HLS Proxy stats + Safe Anti-Loop Burn-In OCR)
    @StateObject private var burnInAdDetector = CinemaBurnInAdDetector()
    @State private var hlsAdBlockedStats: (segments: Int, seconds: Double) = (0, 0)
    @State private var customAdKeywordDraft = ""

    // Custom Cinema Color Grading Studio (v3.0)
    @State private var liveDraftColorPreset: CinemaColorPreset?
    @State private var colorEditorExpanded = false
    @State private var colorAttachPerMovie = true
    @State private var colorTintPicker = Color(hex: "#F59E0B")
    @State private var colorTintEnabled = false

    private enum CinemaModal: String, Identifiable {
        case captions, options, colorStudio, openSubtitles, aiSubtitles, subtitleFilePicker, subtitleEditor, channels, reverseImageSearch, googleDriveAuth, googleDrivePreview, sourceAuthWeb, offlineVideoTools
        var id: String { rawValue }
    }

    private enum CaptionDrawerTab: String, CaseIterable, Identifiable {
        case subtitles = "Phụ đề"
        case aiVoice = "AI & Giọng"
        case style = "Kiểu chữ"
        var id: String { rawValue }
        var title: String { rawValue }
    }

    private enum OptionsDrawerTab: String, CaseIterable, Identifiable {
        case playback = "Phát"
        case audioColor = "Âm & Màu"
        case adsMarkers = "Lọc QC & Mốc"
        var id: String { rawValue }
        var title: String { rawValue }
    }

    private struct ExportedSubtitleFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    // Subtitles, Dual Subtitles, Embedded SRT Extraction, Hardsub OCR, AI Translation & Danmaku
    @State private var cues: [SubtitleCue] = []
    @State private var importedCues: [SubtitleCue] = []
    @State private var secondaryCues: [SubtitleCue] = []
    @State private var selectedSecondarySubtitleName: String? = nil
    @State private var secondaryCueTimeOffsetSeconds: Double = 0.0
    @State private var showSecondarySubtitleImporter: Bool = false
    @State private var quickFolderSubtitles: [URL] = []
    @State private var activePrimarySubtitleRawText: String? = nil
    @State private var activePrimarySubtitleIsImported: Bool = false
    @State private var activeSecondarySubtitleRawText: String? = nil
    @State private var extractableEmbeddedTracks: [EmbeddedSubtitleTrackInfo] = []
    @State private var isScanningEmbeddedTracks: Bool = false
    @State private var extractingTrackID: String? = nil
    @State private var extractingProgress: Double = 0.0
    @State private var extractedSRTShareItem: ExportedSubtitleFile? = nil
    @State private var hdrSubtitleEnabled: Bool = false
    @State private var microDVDFPS: MicroDVDFPSOption = .auto
    @State private var didApplySavedEmbeddedSubGen: Int = -1
    @State private var externalSubtitleTracks: [VaxSubtitleTrack] = []
    @State private var selectedExternalSubtitleURL: String? = nil
    @State private var embeddedLegibleTranslatedText: String? = nil
    @State private var lastTranslatedLegibleSource: String = ""
    @StateObject private var subtitleTranslator = MovieSubtitleTranslator()
    @StateObject private var subtitleTTS = SubtitleTTSDriver()
    @State private var subtitleDisplayMode: SubtitleDisplayMode = .bilingual
    @StateObject private var liveSTT = LiveAudioSubtitleEngine()
    @StateObject private var hardsubOCR = CinemaHardsubOCREngine()
    @State private var exportSRTItem: ExportedSubtitleFile?
    @State private var newGlossaryOrig = ""
    @State private var newGlossaryTrans = ""
    @State private var newGlossaryPronoun = ""
    @State private var bulkGlossaryDraft = ""
    @State private var showBulkGlossaryInput = false
    @State private var newNegativeRuleDraft = ""
    @State private var cueFontSize: Double = 18
    @State private var cueFontChoice: String = "system-sans"
    @State private var cueInk = Color.white
    @State private var cueInkOpacity: Double = 1.0
    @State private var cueBox = Color.black
    @State private var cueBoxOpacity: Double = 0.72
    @State private var cueVerticalOffsetPercent: Double = 8.0
    @State private var cueTimeOffsetSeconds: Double = 0.0
    @State private var danmakuOn = false
    @State private var danmakuOpacity: Double = 0.85
    @State private var danmakuSpeed: Double = 1.0
    @State private var danmakuLines = ["Cảnh này đẹp quá", "Âm thanh nổi thật", "Đoạn chuyển cảnh mượt", "Xem lại lần hai vẫn cuốn"]
    @State private var danmakuDraft = ""

    // Telemetry & Non-Cumulative Gestures
    @State private var volume: Double = 1.0
    @State private var brightnessLevel: Double = 0.7
    @State private var dragStartBrightness: Double?
    @State private var dragStartVolume: Double?
    @State private var dragStartSeconds: Double?
    @State private var gestureMeter: (symbol: String, value: Double)?
    private var clock: CinemaPlaybackClock { app.cinemaSession.clock }
    @StateObject private var scrubOverlay = CinemaScrubOverlayState()
    @State private var isResolvingStream = false
    @State private var captionDrawerTab: CaptionDrawerTab = .subtitles
    @State private var optionsDrawerTab: OptionsDrawerTab = .playback
    @State private var videoSize = CGSize(width: 16, height: 9)

    // Unified Modal Router (Zero sibling sheet collisions)
    @State private var activeModal: CinemaModal?
    @State private var pendingModal: CinemaModal?
    @State private var capturedSearchFrame: UIImage? = nil
    @State private var openSubQuery = ""
    @State private var openSubResults: [OpenSubtitleHit] = []
    @State private var openSubSearching = false
    private var pipWanted: Bool { app.cinemaSession.isPiPActive }
    @State private var navInstanceToken = UUID()
    @State private var pendingPiPAfterSheetDismiss = false
    @State private var sleepEndOfEpisode = false
    @State private var hideWork: Task<Void, Never>?
    @State private var bootTask: Task<Void, Never>?
    @State private var seriesHydrationTask: Task<Void, Never>?
    @State private var bootGeneration = 0
    @State private var cachedNextEpisode: CatalogItem? = nil
    @State private var cachedNextEpisodeSourceItemID: String? = nil
    @State private var cachedResolvedPlayURL: URL? = nil
    @State private var cachedResolvedPlayURLItemID: String? = nil
    @State private var cachedResolvedContentType: String? = nil
    @State private var cachedLiveChannelPool: [CatalogItem] = []
    @State private var cachedLiveChannelPoolItemID: String? = nil
    @State private var showPlayTip = false
    @State private var suppressPlayTap = false

    // IPTV Live Channel Zapping, EPG Now/Next, Auto-Reconnect & Persisted Defaults
    @State private var didApplyCinemaDefaults = false
    @State private var epgNowTitle: String? = nil
    @State private var epgNextTitle: String? = nil
    @State private var channelDrawerQuery = ""
    @State private var selectedChannelGroup = "Tất cả"
    @State private var liveFailoverAttempts = 0
    @State private var sourceRefreshAttemptedItemID: String? = nil
    @State private var tickCounters = CinemaTickCounters()
    @State private var quickSeekDebounceTask: Task<Void, Never>? = nil
    @State private var zapDebounceTask: Task<Void, Never>? = nil

    // TorrServer P2P Live Stats
    @State private var torrStatsLabel: String? = nil
    @State private var torrStatsTask: Task<Void, Never>? = nil
    @State private var activeTorrHash: String? = nil

    private let hudObsidian = Color(hex: "#0D1018")
    private var hudCyan: Color { Color(hex: app.theme.darkFilledAccentHex) }

    private var isLiveChannel: Bool {
        if activeItem.badge?.uppercased() == "LIVE" { return true }
        if activeItem.tags.contains(where: { $0.caseInsensitiveCompare("IPTV") == .orderedSame || $0.caseInsensitiveCompare("LIVE") == .orderedSame }) {
            return true
        }
        if activeItem.duration == nil, let raw = activeItem.streamURL?.lowercased(), raw.contains("/live/") {
            return true
        }
        return false
    }

    private func computeLiveChannelPool(for target: CatalogItem, targetIsLive: Bool) -> [CatalogItem] {
        guard let src = app.source(byID: sourceID) else { return [] }
        if targetIsLive {
            let live = src.catalog.filter { item in
                item.kind == .cinema && (
                    item.badge?.uppercased() == "LIVE"
                    || item.tags.contains(where: { $0.caseInsensitiveCompare("IPTV") == .orderedSame || $0.caseInsensitiveCompare("LIVE") == .orderedSame })
                )
            }
            return live.isEmpty ? src.catalog.filter { $0.kind == .cinema } : live
        }
        if let sid = target.seriesID, !sid.isEmpty {
            let eps = app.itemsForSeries(sid, sourceID: sourceID)
            if eps.count > 1 { return eps }
        }
        let byItem = app.hydratedEpisodes(forSeriesID: target.id, sourceID: sourceID)
        if byItem.count > 1 { return byItem }
        return []
    }

    private func episodeIndex(of target: CatalogItem, in rows: [CatalogItem]) -> Int? {
        if let exact = rows.firstIndex(where: { $0.id == target.id }) {
            return exact
        }
        if let epNum = target.episode {
            if let ed = target.edition?.trimmingCharacters(in: .whitespacesAndNewlines), !ed.isEmpty,
               let byEpAndEd = rows.firstIndex(where: {
                   $0.episode == epNum
                       && $0.edition?.trimmingCharacters(in: .whitespacesAndNewlines) == ed
                       && ($0.season == target.season || $0.season == nil || target.season == nil)
               }) {
                return byEpAndEd
            }
            if let byEp = rows.firstIndex(where: {
                $0.episode == epNum && ($0.season == target.season || $0.season == nil || target.season == nil)
            }) {
                return byEp
            }
        }
        if let d = target.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty,
           let byDetail = rows.firstIndex(where: { $0.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines) == d }) {
            return byDetail
        }
        return nil
    }

    private var liveChannelPool: [CatalogItem] {
        if cachedLiveChannelPoolItemID == activeItem.id {
            return cachedLiveChannelPool
        }
        return computeLiveChannelPool(for: activeItem, targetIsLive: isLiveChannel)
    }

    private var previousChannelItem: CatalogItem? {
        let pool = isLiveChannel ? liveChannelPool : AppModel.episodesInSameEdition(as: activeItem, in: liveChannelPool)
        guard pool.count > 1, let idx = episodeIndex(of: activeItem, in: pool) else { return nil }
        let prevIdx = (idx - 1 + pool.count) % pool.count
        return pool[prevIdx]
    }

    private var nextChannelItem: CatalogItem? {
        let pool = isLiveChannel ? liveChannelPool : AppModel.episodesInSameEdition(as: activeItem, in: liveChannelPool)
        guard pool.count > 1, let idx = episodeIndex(of: activeItem, in: pool) else { return nil }
        let nextIdx = (idx + 1) % pool.count
        return pool[nextIdx]
    }

    init(sourceID: SourceID, item: CatalogItem, isFullScreenCover: Bool = false) {
        self.sourceID = sourceID
        self.item = item
        self.isFullScreenCover = isFullScreenCover
        self._activeItem = State(initialValue: item)
    }

    private func presentModal(_ target: CinemaModal) {
        if activeModal == nil {
            activeModal = target
        } else {
            pendingModal = target
            activeModal = nil
        }
    }

    var body: some View {
        applyCinemaDefaultsSync(
            applyCinemaLifecycle(playerStageCanvas)
        )
    }

    @ViewBuilder
    private var playerStageCanvas: some View {
        GeometryReader { geo in
            let rawInsets = geo.safeAreaInsets
            let fullSize = CGSize(
                width: geo.size.width + rawInsets.leading + rawInsets.trailing,
                height: geo.size.height + rawInsets.top + rawInsets.bottom
            )
            let insets = MeineSafeArea.resolved(rawInsets, size: fullSize)
            ZStack {
                Color.black.ignoresSafeArea()
                CinemaVolumeHostView()
                    .frame(width: 1, height: 1)
                    .opacity(0.001)
                    .allowsHitTesting(false)

                if usingWebPlayer, !webPlayerCandidates.isEmpty {
                    let safeIdx = min(max(activeWebCandidateIndex, 0), webPlayerCandidates.count - 1)
                    let activeCandidate = webPlayerCandidates[safeIdx]
                    let promotionAllowed = !suppressedNativePromotionWebKeys.contains(activeCandidate.suppressionKey)
                    let colorPreset = effectiveColorPreset
                    ZStack {
                        CinemaWebPlayerView(
                            candidate: activeCandidate,
                            reloadToken: webPlayerReloadToken,
                            isLoading: $webPlayerLoading,
                            bridge: webBridge,
                            chromeless: !webRawControlsMode,
                            aspectMode: aspectMode,
                            onPromoteToNativeStream: promotionAllowed ? { promotedURL, promotedHeaders in
                                promoteWebPlayerStreamToNative(url: promotedURL, headers: promotedHeaders)
                            } : nil
                        )
                        .frame(width: fullSize.width, height: fullSize.height)

                        if !colorPreset.isNeutral {
                            CinemaColorGradeOverlay(preset: colorPreset)
                                .frame(width: fullSize.width, height: fullSize.height)
                                .allowsHitTesting(false)
                        }

                        if webPlayerLoading || (!webRawControlsMode && !webBridge.isReady) || (webBridge.isReady && webBridge.isBuffering && !webBridge.isPlaying) {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(1.15)
                                .padding(14)
                                .background(Color.black.opacity(0.62), in: Circle())
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(width: fullSize.width, height: fullSize.height)

                    if webRawControlsMode {
                        VStack {
                            HStack {
                                webPlayerTopBar(insets: insets)
                                if webTopBarCollapsed {
                                    Spacer(minLength: 0)
                                }
                            }
                            Spacer()
                        }
                        .frame(width: fullSize.width, height: fullSize.height)
                    } else {
                        if app.cinemaBannerMaskFraction > 0.005 {
                            bannerMaskOverlay(in: fullSize)
                        }

                        if danmakuOn {
                            CinemaDanmakuLayer(
                                lines: danmakuLines,
                                speed: danmakuSpeed,
                                opacity: danmakuOpacity,
                                isPlaying: host.isPlaying,
                                reduceMotion: reduceMotion,
                                topInset: insets.top,
                                trailingInset: insets.trailing
                            )
                        }

                        captionOverlay(insets: insets)

                        gestureCatcher(in: fullSize)

                        CinemaScrubPreviewLeaf(state: scrubOverlay, fallbackPosterURL: activeItem.backdropURL ?? activeItem.coverURL)
                        if let gestureMeter {
                            meterPill(symbol: gestureMeter.symbol, value: gestureMeter.value)
                        }
                        if isHoldSpeedActive {
                            holdSpeedPill(insets: insets)
                                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                        }

                        if chrome {
                            controlsOverlay(in: fullSize, insets: insets)
                                .transition(.opacity)
                        }
                    }
                } else {
                    videoStage(in: fullSize)
                        .frame(width: fullSize.width, height: fullSize.height)

                    if app.cinemaBannerMaskFraction > 0.005 {
                        bannerMaskOverlay(in: fullSize)
                    }

                    if danmakuOn {
                        CinemaDanmakuLayer(
                            lines: danmakuLines,
                            speed: danmakuSpeed,
                            opacity: danmakuOpacity,
                            isPlaying: host.isPlaying,
                            reduceMotion: reduceMotion,
                            topInset: insets.top,
                            trailingInset: insets.trailing
                        )
                    }

                    captionOverlay(insets: insets)

                    gestureCatcher(in: fullSize)

                    CinemaScrubPreviewLeaf(state: scrubOverlay, fallbackPosterURL: activeItem.backdropURL ?? activeItem.coverURL)
                    if let gestureMeter {
                        meterPill(symbol: gestureMeter.symbol, value: gestureMeter.value)
                    }
                    if isHoldSpeedActive {
                        holdSpeedPill(insets: insets)
                            .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    }

                    if chrome {
                        controlsOverlay(in: fullSize, insets: insets)
                            .transition(.opacity)
                    }
                }

                if let errMsg = playbackErrorMessage {
                    VStack(spacing: 13) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title2)
                            .foregroundStyle(.yellow)
                        Text(errMsg)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 360)
                        cinemaErrorRecoveryActions(showVLCFallback: playURL != nil || activeGoogleDriveFileIdentity != nil)
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 20)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color.black.opacity(0.86))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75)
                    )
                    .padding(.horizontal, 24)
                    .transition(.opacity)
                }

                floatingSkipAndAdOverlays(insets: insets)
            }
            .frame(width: fullSize.width, height: fullSize.height)
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .statusBarHidden(!chrome)
        .compatToolbarHidden(true, forNavigationBar: true, forTabBar: false)
        .compatToolbarHidden(true, forNavigationBar: false, forTabBar: true)
        .enableInteractivePopBack()
        .compatPersistentSystemOverlaysHidden(!(chrome ))
    }

    private func applyCinemaLifecycle<Content: View>(_ content: Content) -> some View {
        content
            .onAppear {
                if !isFullScreenCover {
                    app.cinemaSession.activeNavigationPlayerToken = navInstanceToken
                }
                volume = CinemaVolumeBridge.shared.currentSystemVolume
                CinemaVolumeBridge.shared.onSystemVolumeChanged = { nextVol in
                    if dragStartVolume == nil {
                        volume = nextVol
                    }
                }
                boot(for: activeItem)
            }
            .compatOnChange(of: usingWebPlayer) { _, web in
                app.cinemaSession.usingWebPlayer = web
            }
            .compatOnChange(of: cachedResolvedPlayURL) { _, url in
                if let url {
                    app.cinemaSession.activeResolvedURL = url
                }
            }
            .compatOnChange(of: playbackErrorMessage) { _, err in
                if err != nil {
                    hideWork?.cancel()
                    hideWork = nil
                    if !chrome {
                        chrome = true
                    }
                }
            }
            .compatOnChange(of: clock.isSliderScrubbing) { _, scrubbing in
                if scrubbing {
                    hideWork?.cancel()
                    hideWork = nil
                } else if chrome {
                    armHide()
                }
            }
            .compatOnChange(of: scenePhase) { _, phase in
                if phase == .background || phase == .inactive {
                    deactivateHoldToSpeedIfNeeded()
                    persist()
                    subtitleTranslator.saveContextMetadata()
                    host.teardownScrubPreviewPlayer()
                    if app.cinemaSession.isPiPActive {
                        syncPiPCaptionProvider()
                    }
                } else if phase == .active {
                    volume = CinemaVolumeBridge.shared.currentSystemVolume
                }
            }
            .compatOnChange(of: app.cinemaSession.isPiPActive) { _, active in
                if active {
                    deactivateHoldToSpeedIfNeeded()
                    syncPiPCaptionProvider()
                    host.teardownScrubPreviewPlayer()
                }
            }
            .compatOnChange(of: host.isPlaying) { _, isPlaying in
                liveSTT.setPlaybackActive(isPlaying)
            }
            .onDisappear {
                deactivateHoldToSpeedIfNeeded()
                CinemaVolumeBridge.shared.onSystemVolumeChanged = nil
                bootTask?.cancel()
                seriesHydrationTask?.cancel()
                seriesHydrationTask = nil
                skipDetectTask?.cancel()
                skipDetectTask = nil
                torrStatsTask?.cancel()
                torrStatsTask = nil
                hideWork?.cancel()
                persist()
                if !isFullScreenCover && app.cinemaSession.activeNavigationPlayerToken == navInstanceToken {
                    app.cinemaSession.activeNavigationPlayerToken = nil
                }
                let keepAlive = app.cinemaSession.isMiniPlayerActive
                    || app.cinemaSession.isPiPActive
                    || app.cinemaSession.pendingPiPStart
                    || app.cinemaSession.isFullscreenPresented
                if keepAlive {
                    syncPiPCaptionProvider()
                } else {
                    subtitleTranslator.pause()
                    subtitleTTS.stop()
                    liveSTT.stop(dsp: host.audioDSP)
                    hardsubOCR.stopAll()
                    app.cinemaSession.dismissCompletely()
                    PlaybackBandwidthGate.setActive(false)
                }
                if landscapeLocked { unlockOrientation() }
            }
            .task { await playbackTickLoop() }
            .sheet(item: $activeModal, onDismiss: {
                if let next = pendingModal {
                    pendingModal = nil
                    activeModal = next
                } else if pendingPiPAfterSheetDismiss {
                    pendingPiPAfterSheetDismiss = false
                    togglePiP()
                }
            }) { modal in
                modalSheetContent(for: modal)
            }
    }

    private func applyCinemaDefaultsSync<Content: View>(_ content: Content) -> some View {
        let baseSynced = content
            .compatOnChange(of: engineMode) { _, _ in saveCinemaDefaults() }
            .compatOnChange(of: aspectMode) { _, _ in saveCinemaDefaults() }
            .compatOnChange(of: playbackRate) { _, nextRate in
                if !isHoldSpeedActive {
                    app.savePlaybackRate(nextRate, forSeriesKey: activeSeriesKey)
                    saveCinemaDefaults()
                }
            }
            .compatOnChange(of: smartSkipEnabled) { _, _ in saveCinemaDefaults() }
            .compatOnChange(of: subtitleDisplayMode) { _, mode in
                saveCinemaDefaults()
                syncPiPCaptionProvider()
                if mode != .original && activeCues.isEmpty && !host.liveLegibleText.isEmpty {
                    lastTranslatedLegibleSource = ""
                    translateEmbeddedLegibleCueIfNeeded(host.liveLegibleText)
                }
            }
            .compatOnChange(of: cueFontSize) { _, _ in saveCinemaDefaults() }
            .compatOnChange(of: cueFontChoice) { _, _ in saveCinemaDefaults() }
            .compatOnChange(of: cueInk) { _, _ in saveCinemaDefaults() }
            .compatOnChange(of: cueInkOpacity) { _, _ in saveCinemaDefaults() }

        return baseSynced
            .compatOnChange(of: cueBox) { _, _ in saveCinemaDefaults() }
            .compatOnChange(of: cueBoxOpacity) { _, _ in saveCinemaDefaults() }
            .compatOnChange(of: cueVerticalOffsetPercent) { _, _ in saveCinemaDefaults() }
            .compatOnChange(of: cueTimeOffsetSeconds) { _, nextOffset in
                host.setSubtitleDelay(nextOffset)
                app.saveSubtitleDelay(nextOffset, forItemKey: activeItemPersistenceKey)
                saveCinemaDefaults()
                syncPiPCaptionProvider()
            }
            .compatOnChange(of: hdrSubtitleEnabled) { _, _ in
                saveCinemaDefaults()
                syncPiPCaptionProvider()
            }
            .compatOnChange(of: microDVDFPS) { _, nextFPS in
                saveCinemaDefaults()
                reparseActiveSubtitlesForMicroDVDFPS(nextFPS)
            }
            .compatOnChange(of: embeddedLegibleTranslatedText) { _, _ in
                syncPiPCaptionProvider()
            }
    }

    private func modalSheetContent(for modal: CinemaModal) -> AnyView {
        switch modal {
        case .captions:
            return AnyView(
                DrawerChrome { captionDrawer }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .options:
            return AnyView(
                DrawerChrome { optionsDrawer }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .colorStudio:
            return AnyView(
                DrawerChrome { colorStudioDrawer }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
                    .compatPresentationBackgroundInteractionMedium()
            )
        case .openSubtitles:
            return AnyView(openSubtitlesSheet)
        case .aiSubtitles:
            return AnyView(aiSubtitleSheet)
        case .subtitleFilePicker:
            return AnyView(
                DocumentPicker(contentTypes: [.plainText, .data, .item]) { url in
                    loadSubtitleFile(url)
                }
            )
        case .subtitleEditor:
            return AnyView(subtitleEditorSheet)
        case .channels:
            return AnyView(channelDrawerSheet)
        case .reverseImageSearch:
            return AnyView(
                ReverseImageSearchView(
                    initialImage: capturedSearchFrame,
                    initialTitle: "Tìm cảnh phim"
                ) { _ in
                    persist()
                    app.cinemaSession.isFullscreenPresented = false
                    dismiss()
                }
            )
        case .googleDriveAuth:
            return AnyView(
                GoogleDriveSignInSheet {
                    Task { @MainActor in
                        await DrivePublicResolver.invalidateAllCachedDirectURLs()
                        if let raw = activeItem.streamURL, let rawURL = MediaLocator.url(for: raw) {
                            CloudMediaChunkBuffer.shared.invalidate(for: rawURL)
                            LocalMediaHeaderProxy.shared.evictDriveCaches(for: rawURL)
                        }
                        if let cur = playURL {
                            CloudMediaChunkBuffer.shared.invalidate(for: cur)
                            LocalMediaHeaderProxy.shared.evictDriveCaches(for: cur)
                        }
                        let resumeSec = isLiveChannel ? nil : (clock.seconds > 1 ? clock.seconds : nil)
                        boot(for: activeItem, resumeAt: resumeSec, forceReload: true)
                    }
                }
            )
        case .googleDrivePreview:
            if let driveInfo = activeGoogleDriveFileIdentity {
                return AnyView(
                    GoogleDrivePreviewPlayerSheet(
                        fileID: driveInfo.fileID,
                        resourceKey: driveInfo.resourceKey,
                        title: activeItem.title
                    )
                )
            } else {
                return AnyView(
                    CompatContentUnavailableView("Không tìm thấy tệp Google Drive", systemImage: "exclamationmark.triangle")
                )
            }
        case .sourceAuthWeb:
            if let authTarget = sourceAuthSheetTarget ?? resolveSourceAuthWebTarget().map({ ($0.url, activeItem.title) }) {
                return AnyView(
                    SourceWebViewSheet(
                        url: authTarget.0,
                        title: authTarget.1,
                        onPlayDetectedStream: { detectedURL, detectedHeaders in
                            activeModal = nil
                            usingWebPlayer = true
                            promoteWebPlayerStreamToNative(url: detectedURL, headers: detectedHeaders)
                        },
                        onCookiesSynced: {
                            WebViewCookieBridge.invalidateCachesAfterAuthSync(sourceID: sourceID.rawValue)
                            let resumeSec = isLiveChannel ? nil : (clock.seconds > 1 ? clock.seconds : nil)
                            if usingWebPlayer {
                                webPlayerReloadToken += 1
                            } else {
                                boot(for: activeItem, resumeAt: resumeSec, forceReload: true)
                            }
                        }
                    )
                )
            } else {
                return AnyView(
                    CompatContentUnavailableView("Không có trang gốc để xác thực", systemImage: "globe.badge.chevron.backward")
                )
            }
        case .offlineVideoTools:
            return AnyView(
                CompatNavigationStack {
                    OfflineVideoToolsView(videoURL: currentLocalVideoURL, showsDismissButton: true)
                }
                .meineSheetPresentation()
            )
        }
    }

    private var activeGoogleDriveFileIdentity: (fileID: String, resourceKey: String?)? {
        if let fast = app.cinemaSession.driveFastPlaybackByItemID[activeItem.id], !fast.fileID.isEmpty {
            let rk = (lastKnownDriveIdentity?.itemID == activeItem.id) ? lastKnownDriveIdentity?.resourceKey : nil
            return (fast.fileID, rk)
        }
        if let known = lastKnownDriveIdentity, known.itemID == activeItem.id, !known.fileID.isEmpty {
            return (known.fileID, known.resourceKey)
        }
        let linkedCandidates: [URL] = [
            activeItem.streamURL.flatMap(MediaLocator.url),
            app.downloads.linkedPlaybackDeferredURL(sourceID: sourceID, itemID: activeItem.id)
        ].compactMap { $0 }
        for url in linkedCandidates {
            if let parsed = CloudStorageRouter.parseDeferredLinkedURL(url),
               let profile = app.linkedStorageProfiles.first(where: { $0.id == parsed.profileID }),
               profile.kind == .googleDrive {
                let fid = (parsed.extraID?.isEmpty == false)
                    ? parsed.extraID!
                    : parsed.remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !fid.isEmpty {
                    return (fid, nil)
                }
            }
        }
        let candidates: [URL] = [
            activeItem.streamURL.flatMap(MediaLocator.url),
            cachedResolvedPlayURL,
            playURL
        ].compactMap { $0 }
        for url in candidates {
            let raw = LocalMediaHeaderProxy.decodeUpstreamURL(from: url)
                ?? CloudStreamResourceLoader.decodeOriginalURL(from: url)
                ?? url
            if let fid = DrivePublicResolver.extractFileID(from: raw), !fid.isEmpty {
                let rk = URLComponents(url: raw, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name.lowercased() == "resourcekey" })?.value
                return (fid, rk)
            }
        }
        return nil
    }

    @ViewBuilder
    private var subtitleEditorSheet: some View {
        CinemaSubtitleEditorSheet(
            mediaTitle: activeItem.title,
            currentPlaybackSeconds: clock.seconds,
            initialCues: activeCues,
            initialTranslations: subtitleTranslator.translatedByCueID,
            accentColor: app.theme.filledAccentColor,
            onSeekTo: { sec in
                handleManualSeekForSkipFlags(target: sec)
                host.seek(to: sec)
                clock.seconds = sec
                subtitleTTS.handleSeek()
            },
            onRetranslateCue: { targetCue in
                let cfg = await app.ensureFreshActiveAIConfig()
                let lang = subtitleTranslator.targetLanguage
                let sys = "Bạn là biên dịch viên phụ đề phim chuyên nghiệp. Chỉ trả về duy nhất câu dịch sang \(lang.title), ngắn gọn, tự nhiên, đúng văn cảnh."
                if let ans = try? await AIGatewayClient.shared.completePrompt(
                    system: sys,
                    user: targetCue.text,
                    using: cfg,
                    timeoutSeconds: 18
                ) {
                    let clean = ans.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty { return clean }
                }
                if let fallback = try? await NonAITranslator.translateGoogleWeb([targetCue.text]),
                   let first = fallback.first, !first.isEmpty {
                    return first
                }
                return nil
            },
            onSave: { editedCues, editedTranslations in
                importedCues = editedCues
                subtitleTranslator.translatedByCueID = editedTranslations
                let mediaKey = "\(sourceID.rawValue)::\(activeItem.id)"
                SubtitleEditStore.save(
                    mediaKey: mediaKey,
                    cues: editedCues,
                    translatedByCueID: editedTranslations
                )
                syncSubtitleTranslator()
                subtitleTranslator.translatedByCueID = editedTranslations
                if !editedTranslations.isEmpty && subtitleDisplayMode == .original {
                    subtitleDisplayMode = .bilingual
                }
                app.showHUD("Đã lưu \(editedCues.count) câu phụ đề SRT")
            },
            onExportSRT: { editedCues, editedTranslations in
                let exportMode: SubtitleDisplayMode = editedTranslations.isEmpty
                    ? .original
                    : (subtitleDisplayMode == .original ? .bilingual : subtitleDisplayMode)
                if let url = SRTExporter.writeTemporarySRT(
                    title: activeItem.title,
                    cues: editedCues,
                    translatedByCueID: editedTranslations,
                    mode: exportMode
                ) {
                    exportSRTItem = ExportedSubtitleFile(url: url)
                }
            }
        )
        .sheet(item: $exportSRTItem) { exported in
            ShareSheet(items: [exported.url])
        }
    }

    private var effectiveColorPreset: CinemaColorPreset {
        if let draft = liveDraftColorPreset, activeModal == .colorStudio {
            return draft
        }
        return app.effectiveCinemaColorPreset(forSeriesKey: activeSeriesKey)
    }

    // MARK: - Video Stage (True Edge-to-Edge Full-Screen Fill + Real-Time Color Grading + Banner Edge Matte Mask)

    private func sanitizeHTMLWebTargetURL(_ candidate: URL) -> URL {
        let lowerPath = candidate.path.lowercased()
        if lowerPath.contains("/ajax/")
            || lowerPath.hasPrefix("/api/")
            || lowerPath.contains("/wp-admin/admin-ajax.php")
            || lowerPath.hasSuffix(".json")
            || lowerPath.hasSuffix(".m3u8")
            || lowerPath.hasSuffix(".mp4") {
            if let scheme = candidate.scheme, let host = candidate.host {
                let portPart = candidate.port.map { ":\($0)" } ?? ""
                if let root = URL(string: "\(scheme)://\(host)\(portPart)/") {
                    return root
                }
            }
        }
        return candidate
    }

    private func resolveSourceAuthWebTarget() -> (url: URL, authInfo: VaxUpstreamEngine.VaxAuthChallengeInfo?)? {
        let src = app.source(byID: sourceID)
        let safeIdx = min(max(activeWebCandidateIndex, 0), max(0, webPlayerCandidates.count - 1))
        let webCandURL: URL? = webPlayerCandidates.indices.contains(safeIdx)
            ? webPlayerCandidates[safeIdx].url.flatMap(URL.init(string:))
            : nil
        let chapterWebURL = UpstreamRunner.webURL(forChapter: activeItem, in: src)
        let sourceHomeURL = src.flatMap { UpstreamRunner.webURL(forSource: $0) }
        guard let rawURL = webCandURL ?? chapterWebURL ?? sourceHomeURL,
              let scheme = rawURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        let cleanPageURL = sanitizeHTMLWebTargetURL(rawURL)
        let authInfo = VaxUpstreamEngine.lastAuthChallenge(forURL: cleanPageURL)
            ?? (rawURL.host.flatMap { VaxUpstreamEngine.lastAuthChallenge(forHost: $0) })
        let targetURL = authInfo?.loginURL ?? cleanPageURL
        return (targetURL, authInfo)
    }

    @ViewBuilder
    private func cinemaErrorRecoveryActions(showVLCFallback: Bool) -> some View {
        let hasDriveID = activeGoogleDriveFileIdentity != nil
        let isDriveQuotaOrAuth = hasDriveID
            && GoogleDriveAuthSession.isGoogleDriveQuotaOrAuthError(playbackErrorMessage)
        let currentlyVLC = host.usingVLC || effectiveEngineMode == .ffmpegVLC
        let sourceAuth = hasDriveID ? nil : resolveSourceAuthWebTarget()

        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    HapticTap.selection()
                    WebViewCookieBridge.invalidateCachesAfterAuthSync(sourceID: sourceID.rawValue)
                    let resumeSec = isLiveChannel ? nil : (clock.seconds > 1 ? clock.seconds : nil)
                    boot(for: activeItem, resumeAt: resumeSec, forceReload: true)
                } label: {
                    Label("Thử lại", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Color.white, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                if showVLCFallback {
                    Button {
                        HapticTap.selection()
                        let resumeSec = isLiveChannel ? nil : (clock.seconds > 1 ? clock.seconds : nil)
                        let targetEngine: CinemaEngineMode = currentlyVLC ? .videoToolbox : .ffmpegVLC
                        sessionEngineOverride = targetEngine
                        if targetEngine == .videoToolbox {
                            app.cinemaSession.selectedDriveQualityTagByItemID[activeItem.id] = nil
                            app.cinemaSession.selectedDriveQualityTagBySeriesKey[activeSeriesKey] = nil
                        }
                        boot(for: activeItem, resumeAt: resumeSec, forceReload: true, preserveDiskCache: true)
                    } label: {
                        Label(
                            currentlyVLC ? "Dùng Mặc định" : "Dùng Mở rộng (VLC)",
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Color.white.opacity(0.22), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.75))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 10) {
                if !webPlayerCandidates.isEmpty {
                    Button {
                        HapticTap.selection()
                        activateWebPlayerFallback()
                    } label: {
                        Label("Mở trình phát Web", systemImage: "safari.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(hudCyan.opacity(0.90), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if let sourceAuth {
                    let authBtnLabel: String = sourceAuth.authInfo?.requiresAccountLogin == true
                        ? "Đăng nhập nguồn"
                        : (sourceAuth.authInfo != nil ? "Xác thực Cloudflare" : "Mở trang gốc Web")
                    let authBtnIcon: String = sourceAuth.authInfo != nil ? "lock.shield.fill" : "globe"
                    let authBtnFill: Color = (sourceAuth.authInfo != nil && webPlayerCandidates.isEmpty)
                        ? hudCyan.opacity(0.90)
                        : Color.white.opacity(0.20)
                    Button {
                        HapticTap.selection()
                        sourceAuthSheetTarget = (sourceAuth.url, activeItem.title)
                        presentModal(.sourceAuthWeb)
                    } label: {
                        Label(authBtnLabel, systemImage: authBtnIcon)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(authBtnFill, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            let strictSiblings = exactSiblingEditionMatches.filter { $0.item.id != activeItem.id }
            if !isLiveChannel && !strictSiblings.isEmpty {
                Menu {
                    ForEach(strictSiblings, id: \.item.id) { pair in
                        Button {
                            HapticTap.selection()
                            switchToEdition(pair.item, label: pair.edition)
                        } label: {
                            Label("Server \(pair.edition)", systemImage: "server.rack")
                        }
                    }
                } label: {
                    Label("Đổi Server (\(strictSiblings.count))", systemImage: "server.rack")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Color.white.opacity(0.20), in: Capsule())
                        .overlay(Capsule().strokeBorder(hudCyan.opacity(0.45), lineWidth: 0.75))
                        .contentShape(Capsule())
                }
            }

            if hasDriveID {
                HStack(spacing: 10) {
                    Button {
                        HapticTap.selection()
                        host.stopAll()
                        presentModal(.googleDrivePreview)
                    } label: {
                        Label("Mở trình phát Drive", systemImage: "play.rectangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 15)
                            .frame(minHeight: 44)
                            .background(hudCyan.opacity(0.88), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    if isDriveQuotaOrAuth {
                        Button {
                            HapticTap.selection()
                            presentModal(.googleDriveAuth)
                        } label: {
                            Label(
                                GoogleDriveAuthSession.shared.hasSignedInSession ? "Đổi tài khoản" : "Đăng nhập Google",
                                systemImage: "person.crop.circle.badge.checkmark"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 15)
                            .frame(minHeight: 44)
                            .background(Color.white.opacity(0.20), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func activateWebPlayerFallback(candidateIndex: Int = 0, reasonHUD: String? = nil) {
        AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .cinema)
        if app.cinemaSession.isPiPActive {
            _ = app.cinemaSession.togglePiP()
        }
        subtitleTTS.stop()
        if liveSTT.isRunning {
            liveSTT.stop(dsp: host.audioDSP)
        }
        hardsubOCR.stopAll()
        host.stopAll()
        let nextIdx = min(max(candidateIndex, 0), max(0, webPlayerCandidates.count - 1))
        if cachedResolvedPlayURL != nil, webPlayerCandidates.indices.contains(nextIdx) {
            // Prevent infinite WKWebView <-> AVPlayer promotion ping-pong when a promoted native URL just failed!
            suppressedNativePromotionWebKeys.insert(webPlayerCandidates[nextIdx].suppressionKey)
        }

        // Load saved resume position for this episode if not already seeking
        let resumeSec: Double? = {
            if clock.seconds > 2.0 { return clock.seconds }
            let ref = app.mediaRef(sourceID: sourceID, item: activeItem)
            if let snap = app.progress(for: ref),
               case .cinema(let cur, let dur, let completed) = snap.payload,
               !completed {
                let s = Double(cur.components.seconds) + Double(cur.components.attoseconds) / 1e18
                let d = Double(dur.components.seconds) + Double(dur.components.attoseconds) / 1e18
                if s > 3.0 && (d <= 0 || s < d - 15.0) { return s }
            }
            return nil
        }()

        webBridge.resetForNewLoad(resumeAt: resumeSec)
        webBridge.desiredRate = playbackRate
        webBridge.aspectMode = aspectMode
        webBridge.chromelessEnabled = true
        webBridge.onChallengeDetected = {
            webRawControlsMode = true
            app.showHUD("Trang nguồn cần xác minh · Đã bật điều khiển Web gốc")
        }
        webBridge.onPlaybackEnded = {
            guard !isLiveChannel else { return }
            if sleepEndOfEpisode {
                host.pause()
                sleepEndOfEpisode = false
                app.showHUD("Đã dừng theo hẹn giờ hết tập")
            } else if smartSkipEnabled, let next = nextEpisode {
                smoothSwitchToEpisode(next)
            }
        }
        host.webBridge = webBridge
        host.usingWebPlayer = true
        host.isOpeningStream = true

        activeWebCandidateIndex = nextIdx
        webRawControlsMode = false
        isResolvingStream = false
        playbackErrorMessage = nil
        usingWebPlayer = true
        chrome = true
        armHide()
        app.cinemaSession.usingWebPlayer = true
        app.cinemaSession.refreshAutoPiPEligibility()

        // 7-second readiness watchdog: if embed requires manual click/verification, hint the user cleanly
        let capturedItemID = activeItem.id
        let capturedIdx = nextIdx
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 7_500_000_000)
            // Anti-tamper MSE embeds (streamfree / Hydrax) boot an obfuscated VM before media attaches — give them longer.
            if webBridge.isPassiveFrame, !webBridge.isReady {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
            }
            guard usingWebPlayer,
                  activeItem.id == capturedItemID,
                  activeWebCandidateIndex == capturedIdx,
                  !webBridge.isReady,
                  !webRawControlsMode else { return }
            webRawControlsMode = true
            webBridge.requiresInteractiveWebControls = true
            webBridge.setChromeless(false)
            app.showHUD("Chạm video để phát")
        }

        if let reasonHUD, !reasonHUD.isEmpty {
            app.showHUD(reasonHUD)
        }
    }

    @ViewBuilder
    private func webPlayerTopBar(insets: EdgeInsets) -> some View {
        if webTopBarCollapsed {
            webPlayerCollapsedPill(insets: insets)
        } else {
            webPlayerExpandedTopBar(insets: insets)
        }
    }

    private func webPlayerCollapsedPill(insets: EdgeInsets) -> some View {
        HStack(spacing: 4) {
            Button {
                HapticTap.light()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quay lại")

            Button {
                HapticTap.light()
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                    webTopBarCollapsed = false
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mở thanh điều khiển trình phát Web")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial.opacity(0.78), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
        .padding(.top, max(insets.top + 6, 12))
        .padding(.leading, 14)
    }

    private func webPlayerExpandedTopBar(insets: EdgeInsets) -> some View {
        let safeIdx = min(max(activeWebCandidateIndex, 0), max(0, webPlayerCandidates.count - 1))
        let strictSiblings = exactSiblingEditionMatches
        let authTarget = resolveSourceAuthWebTarget()
        let showMenu = webPlayerCandidates.count > 1 || strictSiblings.count > 1 || cachedResolvedPlayURL != nil || authTarget != nil

        return HStack(spacing: 8) {
            Button {
                HapticTap.light()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)

            Text(activeItem.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button {
                HapticTap.selection()
                webRawControlsMode = false
                webBridge.requiresInteractiveWebControls = false
                webBridge.setChromeless(true)
                chrome = true
                armHide()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles.tv")
                        .font(.caption2.weight(.semibold))
                    Text("Meine")
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(hudCyan, in: Capsule())
                .fixedSize()
            }
            .buttonStyle(.plain)
            .layoutPriority(2)
            .accessibilityLabel("Quay lại giao diện Meine Cinema")

            if showMenu {
                webPlayerServerMenu(safeIdx: safeIdx, strictSiblings: strictSiblings, authTarget: authTarget)
            }

            Button {
                HapticTap.light()
                webPlayerReloadToken += 1
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tải lại trình phát Web")

            if !cachedLiveChannelPool.isEmpty || cachedNextEpisode != nil {
                Button {
                    HapticTap.light()
                    presentModal(.channels)
                } label: {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Danh sách tập")
            }

            Button {
                HapticTap.light()
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                    webTopBarCollapsed = true
                }
            } label: {
                Image(systemName: "chevron.up.circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thu gọn thanh trên")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial.opacity(0.85), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
        .padding(.top, max(insets.top + 6, 12))
        .padding(.horizontal, 14)
    }

    private func webPlayerServerMenu(
        safeIdx: Int,
        strictSiblings: [(edition: String, item: CatalogItem)],
        authTarget: (url: URL, authInfo: VaxUpstreamEngine.VaxAuthChallengeInfo?)?
    ) -> some View {
        let currentTitle: String = webPlayerCandidates.indices.contains(safeIdx)
            ? webPlayerCandidates[safeIdx].title
            : "Server"
        return Menu {
            if webPlayerCandidates.count > 1 {
                Section("Trình phát Web") {
                    ForEach(Array(webPlayerCandidates.enumerated()), id: \.offset) { idx, cand in
                        Button {
                            HapticTap.selection()
                            activeWebCandidateIndex = idx
                        } label: {
                            if idx == safeIdx {
                                Label(cand.title, systemImage: "checkmark")
                            } else {
                                Text(cand.title)
                            }
                        }
                    }
                }
            }
            if strictSiblings.count > 1 {
                Section("Server khác") {
                    ForEach(strictSiblings, id: \.item.id) { pair in
                        Button {
                            HapticTap.selection()
                            if pair.item.id != activeItem.id {
                                switchToEdition(pair.item, label: pair.edition)
                            }
                        } label: {
                            if pair.item.id == activeItem.id {
                                Label(pair.edition, systemImage: "checkmark")
                            } else {
                                Text(pair.edition)
                            }
                        }
                    }
                }
            }
            Section("Tiện ích Web") {
                if let authTarget {
                    let authMenuTitle: String = authTarget.authInfo?.requiresAccountLogin == true
                        ? "Đăng nhập nguồn / Bắt luồng"
                        : "Xác thực Web / Bắt luồng gốc"
                    Button {
                        HapticTap.selection()
                        sourceAuthSheetTarget = (authTarget.url, activeItem.title)
                        presentModal(.sourceAuthWeb)
                    } label: {
                        Label(authMenuTitle, systemImage: "person.badge.key.fill")
                    }
                }
                if cachedResolvedPlayURL != nil {
                    Button {
                        HapticTap.selection()
                        suppressedNativePromotionWebKeys.removeAll()
                        usingWebPlayer = false
                        app.cinemaSession.usingWebPlayer = false
                        boot(for: activeItem, forceReload: true, preserveDiskCache: true)
                    } label: {
                        Label("Thử lại trình phát gốc", systemImage: "play.tv")
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "server.rack")
                    .font(.caption.weight(.semibold))
                Text(currentTitle)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.18), in: Capsule())
        }
    }

    @ViewBuilder
    private func videoStage(in fullSize: CGSize) -> some View {
        let colorPreset = effectiveColorPreset
        if playURL == nil && host.player.currentItem == nil && !host.hasVLCMediaLoaded {
            VStack(spacing: 14) {
                if isResolvingStream {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.2)
                    Text(activeItem.title)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    Text("Đang kết nối luồng phát…")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                        .multilineTextAlignment(.center)
                } else if playbackErrorMessage == nil {
                    Image(systemName: "film.stack")
                        .font(.system(size: 52, weight: .ultraLight))
                        .foregroundStyle(.white.opacity(0.6))
                    Text(activeItem.title)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    Text("Chưa có nguồn phát video.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.68))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                }
            }
            .foregroundStyle(.white)
            .padding(32)
        } else {
            ZStack {
                PersistentVideoSurfaceView(
                    session: app.cinemaSession,
                    useVLC: host.usingVLC,
                    aspectMode: aspectMode,
                    videoSize: videoSize
                )
                .frame(width: fullSize.width, height: fullSize.height)
                .compatOnChange(of: aspectMode) { _, mode in
                    app.cinemaSession.aspectMode = mode
                }

                // Universal GPU Color-Grade Compositor Overlay when CoreImage AVVideoComposition is inactive (HLS / VLCKit)
                if !host.hasLiveVideoComposition && !colorPreset.isNeutral {
                    CinemaColorGradeOverlay(preset: colorPreset, skipVLCNativeChannels: host.usingVLC)
                        .frame(width: fullSize.width, height: fullSize.height)
                        .allowsHitTesting(false)
                }

                if playbackErrorMessage == nil && ((host.isOpeningStream && !host.isPlaying) || host.isBuffering) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.15)
                        .padding(14)
                        .background(Color.black.opacity(0.62), in: Circle())
                        .allowsHitTesting(false)
                }
            }
            .frame(width: fullSize.width, height: fullSize.height)
            .clipped()
        }
    }

    private func bannerMaskOverlay(in fullSize: CGSize) -> some View {
        let stripH = fullSize.height * CGFloat(min(max(app.cinemaBannerMaskFraction, 0), 0.18))
        return VStack(spacing: 0) {
            LinearGradient(
                colors: [.black, .black.opacity(0.95), .black.opacity(0.0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: stripH)
            Spacer()
            LinearGradient(
                colors: [.black.opacity(0.0), .black.opacity(0.95), .black],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: stripH)
        }
        .frame(width: fullSize.width, height: fullSize.height)
        .allowsHitTesting(false)
    }

    // MARK: - Subtitles, Scrub Thumbnail, Gesture Meter & Floating Skip/Ad Pills

    private func captionOverlay(insets: EdgeInsets) -> some View {
        CinemaCaptionOverlay(
            clock: clock,
            liveSTT: liveSTT,
            hardsubOCR: hardsubOCR,
            subtitleTranslator: subtitleTranslator,
            subtitleDisplayMode: subtitleDisplayMode,
            cueFontChoice: cueFontChoice,
            cueFontSize: cueFontSize,
            cueInk: cueInk,
            cueInkOpacity: cueInkOpacity,
            cueBox: cueBox,
            cueBoxOpacity: cueBoxOpacity,
            verticalOffsetPercent: cueVerticalOffsetPercent,
            chrome: chrome,
            insets: insets,
            hasCues: !activeCues.isEmpty,
            hasSecondaryCues: !secondaryCues.isEmpty,
            hdrSubtitleEnabled: hdrSubtitleEnabled,
            embeddedLegibleText: host.liveLegibleText,
            embeddedTranslatedText: embeddedLegibleTranslatedText,
            cueAt: { currentCue(at: $0) },
            secondaryCueAt: { currentSecondaryCue(at: $0) }
        )
    }

    private func holdSpeedPill(insets: EdgeInsets) -> some View {
        let boostRate = min(max(app.cinemaDefaults.holdToSpeedRate, 1.25), 4.0)
        return VStack {
            HStack(spacing: 6) {
                Image(systemName: "forward.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(hudCyan)
                Text(String(format: "%.2gx", boostRate))
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.white)
                Text("Đang tua nhanh")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.84))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .meinePlayerGlassCapsule(tone: .pill)
            .padding(.top, max(insets.top, 12) + 14)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    private func meterPill(symbol: String, value: Double) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.24))
                    Capsule().fill(hudCyan).frame(width: g.size.width * min(max(value, 0), 1))
                }
            }
            .frame(width: 112, height: 5)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .meinePlayerGlassCapsule(tone: .pill)
        .allowsHitTesting(false)
    }

    /// Always-visible high-contrast floating overlay for Smooth Intro/Outro Skip, Undo, and Safe Burn-In Ad Confirmation.
    private func floatingSkipAndAdOverlays(insets: EdgeInsets) -> some View {
        CinemaFloatingSkipOverlay(
            clock: clock,
            smartSkipEnabled: smartSkipEnabled,
            introSkipCancelledForEpisode: introSkipCancelledForEpisode,
            didSkipIntroForEpisode: didSkipIntroForEpisode,
            outroSkipCancelledForEpisode: outroSkipCancelledForEpisode,
            sleepEndOfEpisode: sleepEndOfEpisode,
            activeSkipMarkers: activeSkipMarkers,
            skipUndoLabel: skipUndoContext?.label,
            skipUndoReturnTo: skipUndoContext?.returnTo,
            burnInAdSuggestion: burnInAdDetector.suggestion.map { ($0.durationSeconds, $0.targetSeconds) },
            introCountdownRemaining: introCountdownRemaining,
            outroCountdownRemaining: outroCountdownRemaining,
            nextEpisode: nextEpisode,
            hudCyan: hudCyan,
            successColor: app.theme.successColor,
            pillShape: CompatAnyShape(app.theme.uiTemplate.pillShape()),
            reduceMotion: reduceMotion,
            chrome: chrome,
            insets: insets,
            onAcceptAdSkip: { target, dur in
                HapticTap.medium()
                burnInAdDetector.markSkippedNow()
                performSmoothSkip(to: target, label: "Đã vượt QC (~\(dur)s)", undoable: true)
            },
            onDismissAdSuggestion: {
                HapticTap.light()
                burnInAdDetector.dismissSuggestion(ignoreKeyword: true)
                app.showHUD("Đã bỏ qua mẫu chữ này cho tập hiện tại")
            },
            onUndoSkip: { back in
                HapticTap.medium()
                skipUndoContext = nil
                introSkipCancelledForEpisode = true
                performSmoothSkip(to: back, label: "Đã quay lại", undoable: false)
            },
            onTriggerIntroSkip: { target in
                HapticTap.medium()
                introCountdownRemaining = nil
                performSmoothSkip(to: target, label: "Đã bỏ qua Intro", undoable: true, isIntroSkip: true)
            },
            onCancelIntroSkip: {
                HapticTap.light()
                introCountdownRemaining = nil
                introSkipCancelledForEpisode = true
            },
            onSwitchNextEpisode: { next in
                HapticTap.medium()
                outroCountdownRemaining = nil
                smoothSwitchToEpisode(next)
            },
            onTriggerOutroPostCreditsSkip: { postTarget in
                HapticTap.medium()
                outroCountdownRemaining = nil
                performSmoothSkip(to: postTarget, label: "Đã bỏ qua Outro", undoable: true)
            },
            onFinishStandaloneOutro: {
                HapticTap.medium()
                outroCountdownRemaining = nil
                outroSkipCancelledForEpisode = true
                let endTarget = max(0, clock.length - 0.5)
                performSmoothSkip(to: endTarget, label: "Đã bỏ qua Outro", undoable: true)
            },
            onCancelOutroSkip: {
                HapticTap.light()
                outroCountdownRemaining = nil
                outroSkipCancelledForEpisode = true
            }
        )
    }

    // MARK: - Optical Liquid Glass Cinema Chrome (Readable on Bright & Dark Scenes)

    private func controlsOverlay(in fullSize: CGSize, insets: EdgeInsets) -> some View {
        let wideChrome = fullSize.width >= 430
        let barHPad = max(max(insets.leading, insets.trailing), 14)
        let pillShape = app.theme.uiTemplate.pillShape()
        let orbShape = app.theme.uiTemplate.playOrbShape()

        return ZStack {
            // Subtle top & bottom contrast scrims preserving vivid optical glass refraction while guaranteeing WCAG legibility
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(0.42), Color.black.opacity(0.16), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: max(insets.top, 20) + 100)

                Spacer()

                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.18), Color.black.opacity(0.50)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: max(insets.bottom, 20) + 172)
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // TOP OPTICAL GLASS BAR (Decluttered: Back, LIVE/Title, conditional Drive Quality & Edition, Episodes/Channels, Options)
                HStack(spacing: 6) {
                    IconButton(systemName: "chevron.backward", tooltip: "Quay lại", hierarchical: false, activeColor: hudCyan) {
                        persist()
                        if isFullScreenCover {
                            app.cinemaSession.isFullscreenPresented = false
                        }
                        if !app.cinemaSession.isPiPActive && !app.cinemaSession.pendingPiPStart {
                            app.cinemaSession.dismissCompletely()
                        }
                        dismiss()
                    }
                    if isLiveChannel {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 6, height: 6)
                            Text("LIVE")
                                .font(.caption2.weight(.black))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.red.opacity(0.82), in: Capsule())
                    }
                    if liveChannelPool.count > 1 {
                        Button {
                            HapticTap.selection()
                            presentModal(.channels)
                        } label: {
                            HStack(spacing: 4) {
                                Text(activeItem.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Mở danh sách tập hoặc kênh đang xem")
                    } else {
                        Text(activeItem.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if !isLiveChannel,
                       let driveFast = app.cinemaSession.driveFastPlaybackByItemID[activeItem.id],
                       !driveFast.options.isEmpty {
                        let selTag = app.cinemaSession.selectedDriveQualityTagByItemID[activeItem.id]
                            ?? app.cinemaSession.selectedDriveQualityTagBySeriesKey[activeSeriesKey]
                        let isPlayingFast = cachedResolvedPlayURL.map(CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL) ?? false
                        let activeDriveBadge: String = {
                            if let selTag {
                                if selTag == -1 { return "Gốc" }
                                if let opt = driveFast.options.first(where: { $0.itag == selTag }) {
                                    return opt.qualityBadge
                                }
                            }
                            if isPlayingFast {
                                let matched = driveFast.options.first(where: { $0.url == cachedResolvedPlayURL })
                                return matched?.qualityBadge ?? driveFast.bestFastOption?.qualityBadge ?? "Nhanh"
                            }
                            return "Gốc"
                        }()
                        Menu {
                            Button {
                                HapticTap.selection()
                                sessionEngineOverride = nil
                                app.cinemaSession.selectedDriveQualityTagByItemID[activeItem.id] = nil
                                app.cinemaSession.selectedDriveQualityTagBySeriesKey[activeSeriesKey] = nil
                                let resumeSec = clock.seconds > 1 ? clock.seconds : nil
                                boot(for: activeItem, resumeAt: resumeSec, forceReload: true, preserveDiskCache: true)
                            } label: {
                                if selTag == nil {
                                    Label("Tự động (Nhanh nhất)", systemImage: "checkmark")
                                } else {
                                    Text("Tự động (Nhanh nhất)")
                                }
                            }
                            Divider()
                            ForEach(driveFast.options) { opt in
                                Button {
                                    HapticTap.selection()
                                    sessionEngineOverride = nil
                                    app.cinemaSession.selectedDriveQualityTagByItemID[activeItem.id] = opt.itag
                                    app.cinemaSession.selectedDriveQualityTagBySeriesKey[activeSeriesKey] = nil
                                    let resumeSec = clock.seconds > 1 ? clock.seconds : nil
                                    boot(for: activeItem, resumeAt: resumeSec, forceReload: true, preserveDiskCache: true)
                                } label: {
                                    let isSelected = selTag == opt.itag || (selTag == nil && cachedResolvedPlayURL == opt.url)
                                    let title = opt.isHLS ? "Drive HLS (Thích ứng)" : "Drive \(opt.qualityBadge) (Nhanh)"
                                    if isSelected {
                                        Label(title, systemImage: "checkmark")
                                    } else {
                                        Text(title)
                                    }
                                }
                            }
                            Divider()
                            Button {
                                HapticTap.selection()
                                app.cinemaSession.selectedDriveQualityTagByItemID[activeItem.id] = -1
                                app.cinemaSession.selectedDriveQualityTagBySeriesKey[activeSeriesKey] = -1
                                let resumeSec = clock.seconds > 1 ? clock.seconds : nil
                                boot(for: activeItem, resumeAt: resumeSec, forceReload: true, preserveDiskCache: true)
                            } label: {
                                let isRaw = selTag == -1 || (selTag == nil && !isPlayingFast)
                                if isRaw {
                                    Label("Bản gốc (Raw · Giữ phụ đề nhúng)", systemImage: "checkmark")
                                } else {
                                    Text("Bản gốc (Raw · Giữ phụ đề nhúng)")
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: isPlayingFast ? "bolt.fill" : "film")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(isPlayingFast ? hudCyan : .white.opacity(0.85))
                                Text(activeDriveBadge)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.14), in: Capsule())
                            .overlay(Capsule().strokeBorder(hudCyan.opacity(isPlayingFast ? 0.55 : 0.25), lineWidth: 0.75))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Chất lượng luồng Google Drive")
                    }
                    if usingWebPlayer && webBridge.qualityLevels.count > 1 {
                        let activeWebQLabel: String = {
                            if let cur = webBridge.qualityLevels.first(where: { $0.id == webBridge.activeQualityIndex }) {
                                return cur.label
                            }
                            return "Tự động"
                        }()
                        Menu {
                            ForEach(webBridge.qualityLevels) { lvl in
                                Button {
                                    HapticTap.selection()
                                    webBridge.setQuality(index: lvl.id)
                                    app.showHUD("Chất lượng: \(lvl.label)")
                                    armHide()
                                } label: {
                                    if lvl.id == webBridge.activeQualityIndex {
                                        Label(lvl.label, systemImage: "checkmark")
                                    } else {
                                        Text(lvl.label)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "sparkles.tv")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(hudCyan)
                                Text(activeWebQLabel)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.14), in: Capsule())
                            .overlay(Capsule().strokeBorder(hudCyan.opacity(0.45), lineWidth: 0.75))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Chất lượng video Web")
                    }
                    let editions = siblingEditionMatches
                    if !isLiveChannel && editions.count > 1 {
                        Menu {
                            ForEach(editions, id: \.edition) { pair in
                                Button {
                                    HapticTap.selection()
                                    if pair.item.id != activeItem.id {
                                        switchToEdition(pair.item, label: pair.edition)
                                    }
                                } label: {
                                    if pair.item.id == activeItem.id {
                                        Label(pair.edition, systemImage: "checkmark")
                                    } else {
                                        Text(pair.edition)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "captions.bubble.fill")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(hudCyan)
                                Text(activeItem.edition ?? editions.first?.edition ?? "Bản")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.14), in: Capsule())
                            .overlay(Capsule().strokeBorder(hudCyan.opacity(0.45), lineWidth: 0.75))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Chuyển bản Vietsub / Lồng Tiếng")
                    }
                    let mirrors = effectiveMirrors
                    if !isLiveChannel && (!mirrors.isEmpty || !webPlayerCandidates.isEmpty) {
                        Menu {
                            if !mirrors.isEmpty {
                                Section("Luồng dự phòng") {
                                    ForEach(Array(mirrors.enumerated()), id: \.offset) { idx, rawMirror in
                                        Button {
                                            HapticTap.selection()
                                            Task { await switchToManualMirror(rawMirror, index: idx) }
                                        } label: {
                                            Label("Luồng dự phòng #\(idx + 1)", systemImage: "bolt.horizontal.circle")
                                        }
                                    }
                                }
                            }
                            if !webPlayerCandidates.isEmpty {
                                Section("Trình phát Web nhúng") {
                                    ForEach(Array(webPlayerCandidates.enumerated()), id: \.offset) { idx, cand in
                                        Button {
                                            HapticTap.selection()
                                            activateWebPlayerFallback(candidateIndex: idx)
                                        } label: {
                                            if usingWebPlayer && idx == activeWebCandidateIndex {
                                                Label(cand.title, systemImage: "checkmark")
                                            } else {
                                                Label(cand.title, systemImage: "safari.fill")
                                            }
                                        }
                                    }
                                    if usingWebPlayer {
                                        Button {
                                            HapticTap.selection()
                                            webRawControlsMode.toggle()
                                            webBridge.requiresInteractiveWebControls = webRawControlsMode
                                            webBridge.setChromeless(!webRawControlsMode)
                                            app.showHUD(webRawControlsMode ? "Đã bật điều khiển Web gốc" : "Đã bật giao diện Meine Cinema")
                                        } label: {
                                            Label(webRawControlsMode ? "Giao diện Meine" : "Điều khiển Web gốc", systemImage: "hand.tap")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: usingWebPlayer ? "globe" : "server.rack")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(hudCyan)
                                Text(usingWebPlayer && webPlayerCandidates.indices.contains(activeWebCandidateIndex) ? webPlayerCandidates[activeWebCandidateIndex].title : "Server")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.14), in: Capsule())
                            .overlay(Capsule().strokeBorder(hudCyan.opacity(0.40), lineWidth: 0.75))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Đổi server hoặc luồng dự phòng")
                    }
                    if liveChannelPool.count > 1 {
                        IconButton(
                            systemName: isLiveChannel ? "tv.and.mediabox" : "list.bullet.rectangle",
                            tooltip: isLiveChannel ? "Danh sách kênh IPTV" : "Danh sách tập",
                            hierarchical: false,
                            activeColor: hudCyan
                        ) {
                            presentModal(.channels)
                        }
                    }
                    IconButton(systemName: "ellipsis.circle", tooltip: "Tùy chọn", hierarchical: false, activeColor: hudCyan) {
                        presentModal(.options)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .meinePlayerGlass(in: pillShape, cornerRadius: 999, tone: .hud)
                .padding(.horizontal, barHPad)
                .padding(.top, max(insets.top, 10) + 6)
                .opacity(clock.isSliderScrubbing ? 0 : 1)
                .allowsHitTesting(!clock.isSliderScrubbing)
                .animation(.easeOut(duration: 0.16), value: clock.isSliderScrubbing)

                if subtitleTranslator.isTranslating {
                    Button {
                        presentModal(.aiSubtitles)
                    } label: {
                        HStack(spacing: 7) {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(hudCyan)
                            Text("AI đang dịch phụ đề \(subtitleTranslator.translatedCount)/\(subtitleTranslator.totalCueCount) câu…")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .meinePlayerGlass(in: pillShape, cornerRadius: 999, tone: .pill, interactive: true)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(clock.isSliderScrubbing ? 0 : 1)
                }

                Spacer()

                // CENTER PLAY/PAUSE + ±10s SEEK (Hidden while resolving, buffering/opening, error, or scrubbing!)
                if playbackErrorMessage == nil
                    && !isResolvingStream
                    && hasActivePlaybackSurface
                    && !((host.isOpeningStream && !host.isPlaying) || host.isBuffering) {
                    MeineGlassContainer(spacing: 24) {
                        HStack(spacing: 34) {
                            if isLiveChannel {
                                IconButton(systemName: "backward.end.fill", tooltip: "Kênh trước", hierarchical: false, activeColor: hudCyan) {
                                    if let prev = previousChannelItem {
                                        HapticTap.selection()
                                        switchToEpisode(prev)
                                    }
                                    armHide()
                                }
                                .frame(width: 52, height: 52)
                                .opacity(previousChannelItem != nil ? 1.0 : 0.35)
                                .disabled(previousChannelItem == nil)
                                .meinePlayerGlass(in: orbShape, cornerRadius: 999, tone: .orb, interactive: true)
                            } else {
                                IconButton(systemName: "gobackward.10", tooltip: "Tua lùi 10 giây", hierarchical: false, activeColor: hudCyan) {
                                    performQuickSeekDelta(-10)
                                }
                                .frame(width: 52, height: 52)
                                .meinePlayerGlass(in: orbShape, cornerRadius: 999, tone: .orb, interactive: true)
                            }

                            Button {
                                if suppressPlayTap {
                                    suppressPlayTap = false
                                    return
                                }
                                HapticTap.medium()
                                host.togglePlayPause()
                                if !host.isPlaying { subtitleTTS.pause() }
                                armHide()
                            } label: {
                                Image(systemName: host.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.title.weight(.bold))
                                    .foregroundStyle(.white)
                                    .offset(x: host.isPlaying ? 0 : 2)
                                    .compatContentTransitionSymbolReplace()
                                    .frame(width: 68, height: 68)
                                    .meinePlayerGlass(in: orbShape, cornerRadius: 999, tone: .orb, interactive: true)
                            }
                            .accessibilityLabel(host.isPlaying ? "Tạm dừng" : "Phát")
                            .simultaneousGesture(
                                LongPressGesture(minimumDuration: 0.42).onEnded { _ in
                                    suppressPlayTap = true
                                    HapticTap.selection()
                                    showPlayTip = true
                                    Task {
                                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                                        showPlayTip = false
                                    }
                                }
                            )
                            .popover(isPresented: $showPlayTip, arrowEdge: .bottom) {
                                Text(host.isPlaying ? "Tạm dừng phát" : "Phát tiếp")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .compatPresentationCompactAdaptationPopover()
                                    .meineSheetPresentation()
                            }

                            if isLiveChannel {
                                IconButton(systemName: "forward.end.fill", tooltip: "Kênh tiếp theo", hierarchical: false, activeColor: hudCyan) {
                                    if let next = nextChannelItem {
                                        HapticTap.selection()
                                        switchToEpisode(next)
                                    }
                                    armHide()
                                }
                                .frame(width: 52, height: 52)
                                .opacity(nextChannelItem != nil ? 1.0 : 0.35)
                                .disabled(nextChannelItem == nil)
                                .meinePlayerGlass(in: orbShape, cornerRadius: 999, tone: .orb, interactive: true)
                            } else {
                                IconButton(systemName: "goforward.10", tooltip: "Tua tới 10 giây", hierarchical: false, activeColor: hudCyan) {
                                    performQuickSeekDelta(10)
                                }
                                .frame(width: 52, height: 52)
                                .meinePlayerGlass(in: orbShape, cornerRadius: 999, tone: .orb, interactive: true)
                            }
                        }
                    }
                    .foregroundStyle(.white)
                    .opacity(clock.isSliderScrubbing ? 0 : 1)
                    .allowsHitTesting(!clock.isSliderScrubbing)
                    .animation(.easeOut(duration: 0.16), value: clock.isSliderScrubbing)
                }

                Spacer()

                if playbackErrorMessage == nil && !isResolvingStream && hasActivePlaybackSurface {
                    bottomTransport(wideChrome: wideChrome)
                        .padding(.horizontal, barHPad)
                        .padding(.bottom, max(insets.bottom, 12) + 6)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    private func bottomTransport(wideChrome: Bool) -> some View {
        let panelShape = app.theme.uiTemplate.cardShape()
        let speedLabel = playbackRate == 1.0 ? "1x" : String(format: "%.2gx", playbackRate)
        let isScrubbing = clock.isSliderScrubbing

        return VStack(alignment: .leading, spacing: 4) {
            // Row 1: Live IPTV EPG bar OR full-width VOD timeline scrubber with IMG_5186 floating mini-preview
            if isLiveChannel {
                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(host.isPlaying ? Color.red : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(host.usingVLC ? "TRỰC TIẾP · VLC" : "TRỰC TIẾP")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.14), in: Capsule())

                    VStack(alignment: .leading, spacing: 1) {
                        Text(epgNowTitle ?? (activeItem.genres.first ?? activeItem.subtitle))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let nextTitle = epgNextTitle {
                            Text("Tiếp theo: \(nextTitle)")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    Button {
                        HapticTap.light()
                        liveFailoverAttempts = 0
                        tickCounters.reset()
                        boot(for: activeItem, forceReload: true)
                        app.showHUD("Đang tải lại luồng trực tiếp…")
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.white.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tải lại kênh trực tiếp")
                }
                .padding(.vertical, 2)
            } else {
                CinemaTimelineScrubber(
                    clock: clock,
                    hudCyan: hudCyan,
                    skipMarkers: activeSkipMarkers,
                    episodeID: activeItem.id,
                    fallbackPosterURL: activeItem.backdropURL ?? activeItem.coverURL,
                    wideLayout: wideChrome,
                    onCachedPreviewFrame: usingWebPlayer ? nil : { sec in
                        host.cachedThumbnail(near: sec, duration: clock.length)
                    },
                    onRequestPreviewFrame: usingWebPlayer ? nil : { sec in
                        await host.generateThumbnail(at: sec, duration: clock.length)
                    },
                    onScrubPreview: { target in
                        // Avoid firing 15+ HTTP Range requests per drag on remote/Drive/Web streams; live preview local files only
                        guard !host.usingVLC, !host.usingWebPlayer, playURL?.isFileURL == true else { return }
                        host.seek(to: target, tolerance: CMTime(seconds: 0.5, preferredTimescale: 600))
                    },
                    onSeekCommit: { target in
                        quickSeekDebounceTask?.cancel()
                        quickSeekDebounceTask = nil
                        handleManualSeekForSkipFlags(target: target)
                        app.cinemaSession.pendingSeekTarget = target
                        app.cinemaSession.pendingSeekDeadline = Date().addingTimeInterval(3.5)
                        let tol: CMTime = (playURL?.isFileURL == true)
                            ? .zero
                            : CMTime(seconds: 2.5, preferredTimescale: 600)
                        host.seek(to: target, tolerance: tol)
                        clock.seconds = target
                        subtitleTTS.handleSeek()
                        armHide()
                    }
                )
            }

            // Row 2: Decluttered Quick Player Actions (Speed, Subtitles, Aspect | PiP, Rotate Lock)
            HStack(spacing: 4) {
                Menu {
                    ForEach([Float(0.75), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        Button {
                            HapticTap.selection()
                            playbackRate = rate
                            host.setRate(rate)
                            armHide()
                        } label: {
                            if playbackRate == rate {
                                Label(String(format: "%.2gx", rate), systemImage: "checkmark")
                            } else {
                                Text(String(format: "%.2gx", rate))
                            }
                        }
                    }
                } label: {
                    Text(speedLabel)
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(playbackRate != 1.0 ? hudCyan : .white.opacity(0.92))
                        .padding(.horizontal, 10)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Tốc độ phát \(speedLabel)")

                IconButton(
                    systemName: "captions.bubble",
                    tooltip: "Phụ đề & AI dịch",
                    isActive: subtitleTranslator.isTranslating || subtitleTranslator.translatedCount > 0 || !activeCues.isEmpty || hardsubOCR.isLiveRunning,
                    hierarchical: false,
                    activeColor: hudCyan
                ) {
                    presentModal(.captions)
                }

                IconButton(
                    systemName: "ear.and.waveform",
                    tooltip: liveSTT.isRunning ? "Tắt AI nghe thoại" : "AI nghe thoại thành phụ đề",
                    isActive: liveSTT.isRunning,
                    hierarchical: false,
                    activeColor: hudCyan
                ) {
                    HapticTap.medium()
                    if liveSTT.isRunning {
                        if !liveSTT.generatedCues.isEmpty && importedCues.isEmpty && cues.isEmpty {
                            importedCues = liveSTT.generatedCues
                            syncSubtitleTranslator()
                        }
                        liveSTT.stop(dsp: host.audioDSP)
                        app.showHUD("Đã tắt AI nghe thoại")
                    } else {
                        launchZeroMicLiveSTT()
                        app.showHUD("AI đang nghe thoại → phụ đề (\(liveSTT.language.title))…")
                    }
                    armHide()
                }
                .contextMenu {
                    Button {
                        captionDrawerTab = .aiVoice
                        presentModal(.captions)
                    } label: {
                        Label("Tuỳ chỉnh AI nghe thoại & dịch…", systemImage: "slider.horizontal.3")
                    }
                    Menu("Ngôn ngữ thoại (\(liveSTT.language.title))") {
                        ForEach(LiveSTTLanguage.allCases) { lang in
                            Button {
                                liveSTT.language = lang
                                saveCinemaDefaults()
                                if liveSTT.isRunning {
                                    launchZeroMicLiveSTT()
                                }
                            } label: {
                                if liveSTT.language == lang {
                                    Label(lang.title, systemImage: "checkmark")
                                } else {
                                    Text(lang.title)
                                }
                            }
                        }
                    }
                    Toggle(
                        "Tự dịch sang tiếng Việt",
                        isOn: Binding(
                            get: { liveSTT.autoTranslateToVietnamese },
                            set: { next in
                                liveSTT.autoTranslateToVietnamese = next
                                saveCinemaDefaults()
                            }
                        )
                    )
                }

                IconButton(
                    systemName: aspectMode.symbol,
                    tooltip: aspectMode.title,
                    hierarchical: false,
                    activeColor: hudCyan
                ) {
                    cycleAspectMode()
                }

                Spacer(minLength: 4)

                if usingWebPlayer || (!host.usingVLC && (app.cinemaSession.isPiPPossible || AVPictureInPictureController.isPictureInPictureSupported())) {
                    IconButton(
                        systemName: app.cinemaSession.isPiPActive ? "pip.exit" : "pip.enter",
                        tooltip: "Hình trong hình",
                        isActive: app.cinemaSession.isPiPActive,
                        hierarchical: false,
                        activeColor: hudCyan
                    ) {
                        togglePiP()
                    }
                }

                IconButton(
                    systemName: landscapeLocked ? "lock.rotation" : "rotate.right",
                    tooltip: landscapeLocked ? "Mở khóa xoay màn hình" : "Khóa xoay ngang",
                    isActive: landscapeLocked,
                    hierarchical: false,
                    activeColor: hudCyan
                ) {
                    toggleLandscapeLock()
                    armHide()
                }
            }
            .opacity(isScrubbing ? 0 : 1)
            .allowsHitTesting(!isScrubbing)
            .animation(.easeOut(duration: 0.16), value: isScrubbing)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background {
            if !isScrubbing {
                Color.clear
                    .meinePlayerGlass(in: panelShape, cornerRadius: 20, tone: .hud)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: isScrubbing)
    }

    // MARK: - In-Context Drawer 1: Subtitles, Box Styling, OpenSubtitles & Floating Comments

    private var captionDrawer: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Phụ đề")
                .font(.headline)

            Picker("Nhóm phụ đề", selection: $captionDrawerTab) {
                ForEach(CaptionDrawerTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            captionDrawerTabContent
        }
        .onAppear {
            if let localURL = currentLocalVideoURL,
               quickFolderSubtitles.isEmpty,
               extractableEmbeddedTracks.isEmpty,
               !isScanningEmbeddedTracks {
                refreshLocalFolderSubtitlesAndEmbeddedTracks(for: localURL, generation: bootGeneration)
            }
        }
    }

    private var captionDrawerTabContent: AnyView {
        switch captionDrawerTab {
        case .subtitles:
            return captionDrawerSubtitlesTab()
        case .aiVoice:
            return captionDrawerAIVoiceTab()
        case .style:
            return captionDrawerStyleTab()
        }
    }

    private func captionDrawerSubtitlesTab() -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 16) {
            let embeddedSubs = host.availableEmbeddedSubtitleTracks()
            let audioTracksInSubSheet = host.availableAudioTracks()
            let hasEmbeddedSelected = embeddedSubs.contains(where: \.isSelected)
            if !externalSubtitleTracks.isEmpty || !embeddedSubs.isEmpty || !audioTracksInSubSheet.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    if !externalSubtitleTracks.isEmpty || !embeddedSubs.isEmpty {
                        HStack {
                            Label("Kênh phụ đề", systemImage: "captions.bubble.fill")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(externalSubtitleTracks.count + embeddedSubs.count) kênh")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                let isOff = activeCues.isEmpty && !hasEmbeddedSelected
                                MeineChoiceChip(title: "Tắt phụ đề", isSelected: isOff) {
                                    HapticTap.selection()
                                    selectExternalSubtitleTrack(nil)
                                }
                                ForEach(Array(externalSubtitleTracks.enumerated()), id: \.offset) { _, tr in
                                    let trKey = Self.externalSubtitleKey(for: tr)
                                    let isPicked = !activeCues.isEmpty && importedCues.isEmpty && selectedExternalSubtitleURL == trKey
                                    MeineChoiceChip(title: tr.label, isSelected: isPicked) {
                                        HapticTap.selection()
                                        selectExternalSubtitleTrack(tr)
                                    }
                                }
                                ForEach(embeddedSubs) { emb in
                                    let isPicked = activeCues.isEmpty && emb.isSelected
                                    MeineChoiceChip(title: emb.title, isSelected: isPicked) {
                                        HapticTap.selection()
                                        selectedExternalSubtitleURL = nil
                                        activePrimarySubtitleRawText = nil
                                        activePrimarySubtitleIsImported = false
                                        cues = []
                                        importedCues = []
                                        host.selectEmbeddedSubtitleTrack(id: emb.id)
                                        app.saveSubtitlePreference("emb:\(emb.title)", forSeriesKey: activeSeriesKey)
                                        syncSubtitleTranslator()
                                        syncPiPCaptionProvider()
                                        app.showHUD("Đã chọn phụ đề: \(emb.title)")
                                    }
                                }
                            }
                        }
                    }

                    if !audioTracksInSubSheet.isEmpty {
                        if !externalSubtitleTracks.isEmpty || !embeddedSubs.isEmpty {
                            Divider()
                        }
                        Label("Âm thanh", systemImage: "waveform")
                            .font(.subheadline.weight(.semibold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(audioTracksInSubSheet) { tr in
                                    MeineChoiceChip(title: tr.title, isSelected: tr.isSelected) {
                                        HapticTap.selection()
                                        host.selectAudioTrack(id: tr.id)
                                        app.showHUD("Âm thanh: \(tr.title)")
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                        .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
                )
            }

            // Dual Independent Subtitles Card (Phụ đề song song + Quick Load from Folder)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.stack.fill")
                        .foregroundStyle(app.theme.filledAccentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Phụ đề song song (Phụ đề thứ 2)")
                            .font(.subheadline.weight(.semibold))
                        Text(
                            !secondaryCues.isEmpty
                            ? "\(selectedSecondarySubtitleName ?? "Phụ đề 2") · \(secondaryCues.count) câu"
                            : (quickFolderSubtitles.isEmpty
                               ? "Hiển thị độc lập 2 tệp phụ đề cùng lúc"
                               : "Tìm thấy \(quickFolderSubtitles.count) tệp phụ đề cùng thư mục")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                    Spacer()
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        MeineChoiceChip(title: "Tắt phụ đề thứ 2", isSelected: secondaryCues.isEmpty) {
                            HapticTap.selection()
                            secondaryCues = []
                            selectedSecondarySubtitleName = nil
                            activeSecondarySubtitleRawText = nil
                            secondaryCueTimeOffsetSeconds = 0.0
                            syncPiPCaptionProvider()
                            app.showHUD("Đã tắt phụ đề thứ 2")
                        }

                        ForEach(Array(quickFolderSubtitles.enumerated()), id: \.offset) { _, subURL in
                            let fileName = subURL.lastPathComponent
                            let isPicked = !secondaryCues.isEmpty && selectedSecondarySubtitleName == fileName
                            MeineChoiceChip(title: fileName, isSelected: isPicked) {
                                HapticTap.selection()
                                loadSecondarySubtitleFile(subURL)
                            }
                        }

                        ForEach(Array(externalSubtitleTracks.enumerated()), id: \.offset) { _, tr in
                            let isPicked = !secondaryCues.isEmpty && selectedSecondarySubtitleName == tr.label
                            MeineChoiceChip(title: tr.label, isSelected: isPicked) {
                                HapticTap.selection()
                                loadSecondaryExternalTrack(tr)
                            }
                        }
                    }
                }

                Button {
                    HapticTap.light()
                    showSecondarySubtitleImporter = true
                } label: {
                    Label("Chọn từ Tệp...", systemImage: "folder.badge.plus")
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                if !secondaryCues.isEmpty {
                    Divider()
                    HStack {
                        Text("Độ trễ phụ đề 2")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Text(String(format: "%+.1fs", secondaryCueTimeOffsetSeconds))
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    HStack(spacing: 8) {
                        Button("-0.5s") {
                            secondaryCueTimeOffsetSeconds = max(-30, secondaryCueTimeOffsetSeconds - 0.5)
                            syncPiPCaptionProvider()
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                        Button("-0.1s") {
                            secondaryCueTimeOffsetSeconds = max(-30, secondaryCueTimeOffsetSeconds - 0.1)
                            syncPiPCaptionProvider()
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                        Button("0s") {
                            secondaryCueTimeOffsetSeconds = 0
                            syncPiPCaptionProvider()
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                        Button("+0.1s") {
                            secondaryCueTimeOffsetSeconds = min(30, secondaryCueTimeOffsetSeconds + 0.1)
                            syncPiPCaptionProvider()
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                        Button("+0.5s") {
                            secondaryCueTimeOffsetSeconds = min(30, secondaryCueTimeOffsetSeconds + 0.5)
                            syncPiPCaptionProvider()
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                    }
                }
            }
            .padding(14)
            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
            )
            .sheet(isPresented: $showSecondarySubtitleImporter) {
                DocumentPicker(contentTypes: [.plainText, .data, .item]) { url in
                    loadSecondarySubtitleFile(url)
                }
            }

            // Embedded Subtitle Extraction Card (Local/Downloaded MKV / MP4 / MOV / M4V / WebM -> SRT)
            if let localVideo = currentLocalVideoURL,
               Self.extractableVideoContainers.contains(localVideo.pathExtension.lowercased()) || !extractableEmbeddedTracks.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.badge.arrow.up")
                            .foregroundStyle(app.theme.filledAccentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Trích xuất phụ đề nhúng (MKV / MP4 → SRT)")
                                .font(.subheadline.weight(.semibold))
                            Text(localVideo.lastPathComponent)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            HapticTap.light()
                            refreshLocalFolderSubtitlesAndEmbeddedTracks(for: localVideo, generation: bootGeneration)
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .frame(width: 34, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isScanningEmbeddedTracks)
                        .accessibilityLabel("Quét lại phụ đề nhúng")
                    }

                    if isScanningEmbeddedTracks {
                        HStack(spacing: 8) {
                            ProgressView()
                                .scaleEffect(0.85)
                            Text("Đang quét track phụ đề nhúng…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if extractableEmbeddedTracks.isEmpty {
                        Text("Không tìm thấy track phụ đề nhúng trong tệp này.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(extractableEmbeddedTracks) { track in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 6) {
                                        Text(track.displayLabel)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(2)
                                        Spacer()
                                        Text(track.container)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(app.theme.filledAccentColor)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(app.theme.surfaceCardFill, in: Capsule())
                                    }

                                    if extractingTrackID == track.id {
                                        VStack(alignment: .leading, spacing: 4) {
                                            ProgressView(value: extractingProgress)
                                                .tint(app.theme.filledAccentColor)
                                            Text("Đang trích xuất \(Int((extractingProgress * 100).rounded()))%…")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }

                                    if track.isTextSubtitle {
                                        HStack(spacing: 8) {
                                            Button {
                                                HapticTap.selection()
                                                extractEmbeddedTrackAsSubtitle(track, asSecondary: false)
                                            } label: {
                                                Text("Nạp làm phụ đề 1")
                                                    .font(.caption2.weight(.semibold))
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.8)
                                            }
                                            .buttonStyle(MeineButtonStyle(.primary, compact: true))
                                            .disabled(extractingTrackID != nil)

                                            Button {
                                                HapticTap.selection()
                                                extractEmbeddedTrackAsSubtitle(track, asSecondary: true)
                                            } label: {
                                                Text("Nạp làm phụ đề 2")
                                                    .font(.caption2.weight(.semibold))
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.8)
                                            }
                                            .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                                            .disabled(extractingTrackID != nil)

                                            Button {
                                                HapticTap.light()
                                                exportEmbeddedTrackToSRT(track)
                                            } label: {
                                                Label("Xuất file .srt", systemImage: "square.and.arrow.up")
                                                    .font(.caption2.weight(.semibold))
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.8)
                                            }
                                            .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                                            .disabled(extractingTrackID != nil)
                                        }
                                    } else {
                                        Text("Phụ đề dạng ảnh (\(track.codec)) — không hỗ trợ xuất trực tiếp sang SRT.")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(10)
                                .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                            }
                        }
                    }
                }
                .padding(14)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                        .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
                )
                .sheet(item: $extractedSRTShareItem) { exported in
                    ShareSheet(items: [exported.url])
                }
            }

            // AI Movie Subtitle Translation Card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(app.theme.filledAccentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI Dịch phụ đề")
                            .font(.subheadline.weight(.semibold))
                        Text(
                            !activeCues.isEmpty
                            ? (subtitleTranslator.translatedCount > 0
                               ? "Đã dịch \(subtitleTranslator.translatedCount)/\(activeCues.count) câu"
                               : "\(activeCues.count) câu sẵn sàng")
                            : (hasEmbeddedSelected
                               ? "Phụ đề tích hợp đang bật"
                               : "Chưa có phụ đề")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                if !activeCues.isEmpty || hasEmbeddedSelected {
                    Picker("Hiển thị", selection: $subtitleDisplayMode) {
                        ForEach(SubtitleDisplayMode.allCases) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                HStack(spacing: 10) {
                    Button {
                        HapticTap.light()
                        syncSubtitleTranslator()
                        presentModal(.aiSubtitles)
                    } label: {
                        Label(
                            subtitleTranslator.isTranslating
                            ? "Tiến độ (\(subtitleTranslator.translatedCount)/\(activeCues.count))"
                            : (subtitleTranslator.translatedCount > 0 && !subtitleTranslator.isComplete
                               ? "Tiếp tục dịch AI"
                               : "Dịch phụ đề AI"),
                            systemImage: "sparkles"
                        )
                    }
                    .buttonStyle(MeineButtonStyle(.primary))

                    Button {
                        HapticTap.light()
                        presentModal(.subtitleEditor)
                    } label: {
                        Label("Sửa SRT", systemImage: "pencil.line")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false))
                }

                if !activeCues.isEmpty {
                    Button {
                        HapticTap.medium()
                        TranslationHubManager.shared.registerGatewayConfigProvider { app.aiConfig }
                        let units = activeCues.map(\.text)
                        let stamps = activeCues.map { cue in
                            "\(TranslationHubManager.formatSRTTimestamp(cue.start)) --> \(TranslationHubManager.formatSRTTimestamp(cue.end))"
                        }
                        TranslationHubManager.shared.enqueueJob(
                            kind: .movie,
                            title: activeItem.title,
                            subtitle: "Phụ đề · \(activeCues.count) câu",
                            units: units,
                            timestamps: stamps,
                            sourceID: sourceID,
                            itemID: activeItem.id,
                            bilingual: TranslationHubManager.shared.bilingualSubtitles
                        )
                        app.showHUD("Đã gửi phụ đề vào Ổ dịch thuật chạy nền")
                    } label: {
                        Label("Đẩy phụ đề vào Ổ dịch thuật chạy nền", systemImage: "character.bubble.fill")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                }
            }
            .padding(14)
            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
            )

            // Hardsub OCR -> Live Translate & Batch SRT Extraction Card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "text.viewfinder")
                        .foregroundStyle(app.theme.filledAccentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dịch Hardsub bằng OCR → SRT")
                            .font(.subheadline.weight(.semibold))
                        if let status = hardsubOCR.statusMessage, !status.isEmpty {
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer()
                }

                HStack(spacing: 8) {
                    Picker("Vùng", selection: Binding(
                        get: { hardsubOCR.cropZone },
                        set: { hardsubOCR.cropZone = $0 }
                    )) {
                        ForEach(HardsubCropZone.allCases) { zone in
                            Text(zone.title).tag(zone)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(app.theme.filledAccentColor)

                    Spacer()

                    Picker("Ngôn ngữ", selection: Binding(
                        get: { hardsubOCR.sourceLanguage },
                        set: { hardsubOCR.sourceLanguage = $0 }
                    )) {
                        ForEach(HardsubSourceLanguage.allCases) { lang in
                            Text(lang.title).tag(lang)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(app.theme.filledAccentColor)
                }

                Toggle("Dịch AI tự động khi quét Hardsub", isOn: Binding(
                    get: { hardsubOCR.liveAITranslate },
                    set: { hardsubOCR.liveAITranslate = $0 }
                ))
                .font(.subheadline)
                .tint(app.theme.filledAccentColor)

                if hardsubOCR.liveAITranslate {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(LiveSTTTranslationEngine.allCases) { eng in
                                let picked = hardsubOCR.translationEngine == eng
                                Button {
                                    HapticTap.selection()
                                    bindLiveSTTContext()
                                    hardsubOCR.translationEngine = eng
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: eng.symbol)
                                            .font(.caption2)
                                        Text(eng.title)
                                            .font(.caption2.weight(.semibold))
                                    }
                                    .foregroundStyle(picked ? app.theme.filledAccentInkColor : .primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(picked ? app.theme.filledAccentColor : app.theme.surfaceCardFill, in: app.theme.pillShape())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if hardsubOCR.isBatchExtracting {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: hardsubOCR.batchProgress)
                            .tint(app.theme.filledAccentColor)
                        HStack {
                            Text("Đang trích xuất \(Int(hardsubOCR.batchProgress * 100))% · \(hardsubOCR.batchCueCount) câu")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Dừng") {
                                hardsubOCR.cancelBatchExtraction()
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        HapticTap.medium()
                        if hardsubOCR.isLiveRunning {
                            hardsubOCR.stopLive()
                            app.showHUD("Đã dừng quét Hardsub OCR")
                        } else {
                            startLiveHardsubOCR()
                        }
                    } label: {
                        Label(
                            hardsubOCR.isLiveRunning ? "Dừng quét" : "Quét trực tiếp",
                            systemImage: hardsubOCR.isLiveRunning ? "stop.circle.fill" : "eye.fill"
                        )
                    }
                    .buttonStyle(MeineButtonStyle(hardsubOCR.isLiveRunning ? .destructive : .primary))

                    Button {
                        HapticTap.light()
                        startBatchHardsubSRTExtraction()
                    } label: {
                        Label("Tạo SRT", systemImage: "doc.text.magnifyingglass")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false))
                    .disabled(hardsubOCR.isBatchExtracting || isLiveChannel)
                }
            }
            .padding(14)
            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
            )

            HStack(spacing: 10) {
                Button {
                    openSubQuery = activeItem.title
                    presentModal(.openSubtitles)
                } label: {
                    Label("OpenSubtitles", systemImage: "text.magnifyingglass")
                }
                .buttonStyle(MeineButtonStyle(.primary))

                Button {
                    presentModal(.subtitleFilePicker)
                } label: {
                    Label("Nạp tệp", systemImage: "doc")
                }
                .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false))
            }

            Divider()

            Toggle("Bình luận bay", isOn: $danmakuOn)
                .tint(app.theme.filledAccentColor)
            if danmakuOn {
                HStack(spacing: 8) {
                    TextField("Viết bình luận…", text: $danmakuDraft)
                        .textFieldStyle(.roundedBorder)
                    Button("Gửi") {
                        let clean = danmakuDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty {
                            danmakuLines.append(clean)
                            danmakuDraft = ""
                        }
                    }
                    .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                }
                HStack {
                    Text("Tốc độ")
                    Spacer()
                    Text(String(format: "%.1fx", danmakuSpeed)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $danmakuSpeed, in: 0.4...2.4).tint(app.theme.filledAccentColor)
                HStack {
                    Text("Độ mờ")
                    Spacer()
                    Text("\(Int(danmakuOpacity * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $danmakuOpacity, in: 0.15...1.0).tint(app.theme.filledAccentColor)
            }

            }
        )
    }

    private func captionDrawerAIVoiceTab() -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 16) {
            // Live Audio-to-Subtitle Speech-to-Text Card (Zero-Mic Stream Lookahead + Internal Tap + Cloud/Local AI)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "ear.and.waveform")
                        .foregroundStyle(app.theme.filledAccentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nghe âm thanh → Phụ đề (AI)")
                            .font(.subheadline.weight(.semibold))
                        if let st = liveSTT.statusMessage, !st.isEmpty {
                            Text(st)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { liveSTT.isRunning },
                        set: { enabled in
                            if enabled {
                                launchZeroMicLiveSTT()
                            } else {
                                if !liveSTT.generatedCues.isEmpty && importedCues.isEmpty && cues.isEmpty {
                                    importedCues = liveSTT.generatedCues
                                    syncSubtitleTranslator()
                                }
                                liveSTT.stop(dsp: host.audioDSP)
                            }
                        }
                    ))
                    .labelsHidden()
                    .tint(app.theme.filledAccentColor)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(LiveSTTRecognitionEngine.allCases) { recEng in
                            let picked = liveSTT.recognitionEngine == recEng
                            Button {
                                HapticTap.selection()
                                let wasRunning = liveSTT.isRunning
                                liveSTT.recognitionEngine = recEng
                                if wasRunning {
                                    launchZeroMicLiveSTT()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: recEng.symbol)
                                        .font(.caption2)
                                    Text(recEng.title)
                                        .font(.caption2.weight(.semibold))
                                }
                                .foregroundStyle(picked ? app.theme.filledAccentInkColor : .primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(picked ? app.theme.filledAccentColor : app.theme.surfaceCardFill, in: app.theme.pillShape())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(LiveSTTLanguage.allCases) { lang in
                            let picked = liveSTT.language == lang
                            Button {
                                HapticTap.selection()
                                let wasRunning = liveSTT.isRunning
                                liveSTT.language = lang
                                saveCinemaDefaults()
                                if wasRunning {
                                    launchZeroMicLiveSTT()
                                }
                            } label: {
                                Text(lang.title)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(picked ? app.theme.filledAccentInkColor : .primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(picked ? app.theme.filledAccentColor : app.theme.surfaceCardFill, in: app.theme.pillShape())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if liveSTT.language != .vietnamese {
                    Toggle("Dịch sang Tiếng Việt", isOn: Binding(
                        get: { liveSTT.autoTranslateToVietnamese },
                        set: { next in
                            bindLiveSTTContext()
                            liveSTT.autoTranslateToVietnamese = next
                            saveCinemaDefaults()
                        }
                    ))
                    .font(.subheadline)
                    .tint(app.theme.filledAccentColor)

                    if liveSTT.autoTranslateToVietnamese {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(LiveSTTTranslationEngine.allCases) { eng in
                                    let picked = liveSTT.translationEngine == eng
                                    Button {
                                        HapticTap.selection()
                                        bindLiveSTTContext()
                                        liveSTT.translationEngine = eng
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: eng.symbol)
                                                .font(.caption2)
                                            Text(eng.title)
                                                .font(.caption2.weight(.semibold))
                                        }
                                        .foregroundStyle(picked ? app.theme.filledAccentInkColor : .primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(picked ? app.theme.filledAccentColor : app.theme.surfaceCardFill, in: app.theme.pillShape())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if liveSTT.translationEngine != .googleFast {
                            let hasAI = !app.aiConfig.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                && !app.aiConfig.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            Text(hasAI ? "AI đang dùng: \(app.activeAIProviderLabel)" : "Chưa cấu hình AI — tạm dùng Google nhanh")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if !liveSTT.generatedCues.isEmpty {
                    HStack(spacing: 8) {
                        Button {
                            HapticTap.light()
                            let srt = liveSTT.exportGeneratedSRT()
                            ClipboardAutoImportCoordinator.copyToPasteboard(srt)
                            app.showHUD("Đã sao chép \(liveSTT.generatedCues.count) câu .SRT")
                        } label: {
                            Label("Sao chép .SRT (\(liveSTT.generatedCues.count))", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                        Button {
                            HapticTap.light()
                            importedCues = liveSTT.generatedCues
                            syncSubtitleTranslator()
                            app.showHUD("Đã nạp \(liveSTT.generatedCues.count) câu phụ đề vào trình phát")
                        } label: {
                            Label("Nạp phụ đề", systemImage: "captions.bubble")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                    }
                }

                if let fileURL = playURL, fileURL.isFileURL,
                   (!app.aiConfig.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !app.aiProviders.isEmpty) {
                    Button {
                        HapticTap.light()
                        Task {
                            let cfg = app.aiConfig
                            let cuesOut = await liveSTT.transcribeLocalFileWithWhisper(url: fileURL, config: cfg)
                            if !cuesOut.isEmpty {
                                importedCues = cuesOut
                                syncSubtitleTranslator()
                                app.showHUD("Đã tạo \(cuesOut.count) câu phụ đề")
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if liveSTT.isExtractingWhisper {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "waveform.badge.mic")
                            }
                            Text(liveSTT.isExtractingWhisper ? "Đang tạo phụ đề Whisper…" : "Tạo phụ đề Whisper")
                        }
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                    .disabled(liveSTT.isExtractingWhisper)
                }
                // On-device SenseVoice STT & Silero VAD quick badges
                let sttMgr = LocalAIModelManager.shared
                let hasSense = sttMgr.installedPackIDs.contains("sensevoice-stt-int8")
                let hasVAD = sttMgr.installedPackIDs.contains("silero-vad-onnx")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if hasSense {
                            Label("SenseVoice AI đã cài", systemImage: "checkmark.circle.fill")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(app.theme.successColor)
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .background(app.theme.successColor.opacity(0.14), in: Capsule())
                        } else if let pack = LocalAIModelCatalog.allPacks.first(where: { $0.id == "sensevoice-stt-int8" }) {
                            Button {
                                HapticTap.light()
                                sttMgr.downloadPack(pack)
                            } label: {
                                Label(
                                    sttMgr.activeDownloads[pack.id] != nil ? "Đang tải SenseVoice…" : "Tải SenseVoice Offline",
                                    systemImage: "arrow.down.circle"
                                )
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        if hasVAD {
                            Label("Silero VAD đã bật", systemImage: "checkmark.circle.fill")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(app.theme.successColor)
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .background(app.theme.successColor.opacity(0.14), in: Capsule())
                        } else if let pack = LocalAIModelCatalog.allPacks.first(where: { $0.id == "silero-vad-onnx" }) {
                            Button {
                                HapticTap.light()
                                sttMgr.downloadPack(pack)
                            } label: {
                                Label(
                                    sttMgr.activeDownloads[pack.id] != nil ? "Đang tải Silero VAD…" : "Tải Silero VAD (2.2 MB)",
                                    systemImage: "waveform.badge.magnifyingglass"
                                )
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .background(app.theme.surfaceCardFill, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(14)
            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
            )

            // Subtitle TTS Dubbing Card (Offline iOS + AI Gateway TTS with Movie Ducking)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.and.mic")
                        .foregroundStyle(app.theme.filledAccentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Thuyết minh phụ đề")
                            .font(.subheadline.weight(.semibold))
                        let genderMgr = LocalAIModelManager.shared
                        if genderMgr.installedPackIDs.contains("voice-gender-q8") {
                            Text("Voice Gender AI · Tự khớp giọng Nam/Nữ")
                                .font(.caption2)
                                .foregroundStyle(app.theme.successColor)
                        } else if let pack = LocalAIModelCatalog.allPacks.first(where: { $0.id == "voice-gender-q8" }) {
                            Button {
                                HapticTap.light()
                                genderMgr.downloadPack(pack)
                            } label: {
                                Text(genderMgr.activeDownloads[pack.id] != nil ? "Đang tải Voice Gender AI…" : "+ Tải Voice Gender AI (15.8 MB) tự khớp giọng Nam/Nữ")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { subtitleTTS.isEnabled },
                        set: { enabled in
                            subtitleTTS.isEnabled = enabled
                            app.cinemaDefaults.subtitleDubbingEnabled = enabled
                            if !enabled {
                                subtitleTTS.pause()
                            } else if subtitleTTS.useAI {
                                if let activeTTS = app.activeTTSProviderInstance, activeTTS.vendor == .localOnDevice {
                                    LocalAIModelManager.shared.refreshInstalledState()
                                    sanitizeCinemaLocalAIVoiceOverrideIfNeeded(for: activeTTS)
                                }
                                Task {
                                    _ = await app.ensureFreshActiveTTSConfig(
                                        voiceOverride: app.cinemaDefaults.subtitleDubbingAIVoiceOverride
                                    )
                                }
                            }
                            app.persistSoon()
                        }
                    ))
                    .labelsHidden()
                    .tint(app.theme.filledAccentColor)
                }

                if let dubErr = subtitleTTS.lastError, !dubErr.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Text(dubErr)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if subtitleTTS.isEnabled {
                    let localMgr = LocalAIModelManager.shared
                    Picker("Nguồn giọng", selection: Binding(
                        get: { subtitleTTS.useAI },
                        set: { next in
                            subtitleTTS.useAI = next
                            app.cinemaDefaults.subtitleDubbingUseAI = next
                            UserDefaults.standard.set(!next, forKey: "meine.tts.userForcedSystem")
                            if next, let activeTTS = app.activeTTSProviderInstance, activeTTS.vendor == .localOnDevice {
                                localMgr.refreshInstalledState()
                                sanitizeCinemaLocalAIVoiceOverrideIfNeeded(for: activeTTS)
                            }
                            subtitleTTS.handleSeek()
                            if next {
                                Task {
                                    _ = await app.ensureFreshActiveTTSConfig(
                                        voiceOverride: app.cinemaDefaults.subtitleDubbingAIVoiceOverride
                                    )
                                }
                            }
                            app.persistSoon()
                        }
                    )) {
                        Text("Giọng thường (iOS)").tag(false)
                        Text("Giọng AI").tag(true)
                    }
                    .pickerStyle(.segmented)

                    if subtitleTTS.useAI {
                        let ttsProviders = app.ttsCapableAIProviders
                        if ttsProviders.isEmpty {
                            Text("Đang dùng giọng iOS. Thêm AI TTS trong Cài đặt.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(ttsProviders) { prov in
                                        let on = app.activeTTSProviderInstance?.id == prov.id
                                        MeineChoiceChip(
                                            title: prov.label,
                                            systemImage: prov.vendor.symbol,
                                            isSelected: on
                                        ) {
                                            app.selectActiveTTSProvider(prov.id)
                                            if prov.vendor == .localOnDevice {
                                                localMgr.refreshInstalledState()
                                                sanitizeCinemaLocalAIVoiceOverrideIfNeeded(for: prov)
                                            }
                                            subtitleTTS.handleSeek()
                                        }
                                    }
                                }
                            }
                            if let activeTTS = app.activeTTSProviderInstance {
                                if activeTTS.vendor == .localOnDevice {
                                    let installedPresets = installedCinemaLocalAIVoicePresets(for: activeTTS)
                                    if !installedPresets.isEmpty {
                                        let curOverride = app.cinemaDefaults.subtitleDubbingAIVoiceOverride.trimmingCharacters(in: .whitespacesAndNewlines)
                                        let effectiveVoice: String = {
                                            if !curOverride.isEmpty,
                                               installedPresets.contains(where: { $0.id.caseInsensitiveCompare(curOverride) == .orderedSame }) {
                                                return curOverride
                                            }
                                            return installedPresets[0].id
                                        }()
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 8) {
                                                ForEach(installedPresets) { p in
                                                    let sel = effectiveVoice.caseInsensitiveCompare(p.id) == .orderedSame
                                                    MeineChoiceChip(title: p.name, isSelected: sel) {
                                                        app.cinemaDefaults.subtitleDubbingAIVoiceOverride = p.id
                                                        localMgr.preferredLocalTTSVoice = p.id
                                                        let targetProvID = LocalAIRuntimeEngine.providerID(
                                                            forLocalVoiceID: p.id,
                                                            extraPacks: localMgr.userImportedVoicePacks
                                                        )
                                                        if activeTTS.id != targetProvID,
                                                           ttsProviders.contains(where: { $0.id == targetProvID }) {
                                                            app.selectActiveTTSProvider(targetProvID)
                                                        }
                                                        subtitleTTS.handleSeek()
                                                        app.persistSoon()
                                                    }
                                                }
                                            }
                                        }
                                    } else {
                                        let dlProgress = localMgr.activeVoiceDownloads["viet_thao"]
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text("Chưa cài đặt gói giọng đọc AI Cục bộ tiếng Việt trên thiết bị.")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            if let prog = dlProgress {
                                                HStack(spacing: 8) {
                                                    ProgressView(value: min(max(prog, 0.0), 1.0))
                                                        .tint(app.theme.filledAccentColor)
                                                    Text("\(Int((min(max(prog, 0.0), 1.0) * 100).rounded()))%")
                                                        .font(.caption.monospacedDigit().weight(.semibold))
                                                        .foregroundStyle(app.theme.filledAccentColor)
                                                }
                                            } else {
                                                Button {
                                                    HapticTap.medium()
                                                    localMgr.preferredLocalTTSVoice = "viet_thao"
                                                    app.cinemaDefaults.subtitleDubbingAIVoiceOverride = "viet_thao"
                                                    localMgr.downloadTTSVNVoice(id: "viet_thao")
                                                    app.persistSoon()
                                                } label: {
                                                    Label("Tải giọng Việt AI Cục bộ (~64 MB)", systemImage: "arrow.down.circle.fill")
                                                        .font(.caption.weight(.semibold))
                                                }
                                                .buttonStyle(MeineButtonStyle(.primary, compact: true))
                                            }
                                            if let err = localMgr.lastErrorByVoice["viet_thao"], !err.isEmpty {
                                                Text(err)
                                                    .font(.caption2)
                                                    .foregroundStyle(.red)
                                            }
                                        }
                                    }
                                } else {
                                    let presets = AIVoicePreset.presets(forInstance: activeTTS)
                                    let curOverride = app.cinemaDefaults.subtitleDubbingAIVoiceOverride.trimmingCharacters(in: .whitespacesAndNewlines)
                                    let effectiveVoice = curOverride.isEmpty ? activeTTS.ttsVoiceID : curOverride
                                    if !presets.isEmpty {
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 8) {
                                                ForEach(presets) { p in
                                                    let sel = effectiveVoice.caseInsensitiveCompare(p.id) == .orderedSame
                                                    MeineChoiceChip(title: p.name, isSelected: sel) {
                                                        app.cinemaDefaults.subtitleDubbingAIVoiceOverride = p.id
                                                        subtitleTTS.handleSeek()
                                                        app.persistSoon()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    HStack(spacing: 8) {
                                        TextField("Voice ID AI tùy chỉnh…", text: Binding(
                                            get: {
                                                LocalAIModelCatalog.displayVoiceCode(
                                                    for: app.cinemaDefaults.subtitleDubbingAIVoiceOverride,
                                                    extraPacks: LocalAIModelManager.shared.userImportedVoicePacks
                                                )
                                            },
                                            set: { next in
                                                app.cinemaDefaults.subtitleDubbingAIVoiceOverride = LocalAIModelCatalog.normalizeVoiceInputToStorageToken(
                                                    next,
                                                    extraPacks: LocalAIModelManager.shared.userImportedVoicePacks
                                                )
                                                app.persistSoon()
                                            }
                                        ))
                                        .textFieldStyle(.roundedBorder)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        if !app.cinemaDefaults.subtitleDubbingAIVoiceOverride.isEmpty {
                                            Button("Mặc định") {
                                                app.cinemaDefaults.subtitleDubbingAIVoiceOverride = ""
                                                subtitleTTS.handleSeek()
                                                app.persistSoon()
                                            }
                                            .font(.caption.weight(.semibold))
                                        }
                                    }
                                }
                            }
                        }
                    } else {
                        let offlineVoices = AppModel.availableOfflineVoices()
                        HStack {
                            Text("Giọng iOS")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Picker("Giọng iOS", selection: Binding(
                                get: { subtitleTTS.offlineVoiceID },
                                set: { next in
                                    subtitleTTS.offlineVoiceID = next
                                    app.offlineTTSVoiceID = next
                                    app.cinemaDefaults.subtitleDubbingVoiceID = next
                                    subtitleTTS.handleSeek()
                                    app.persistSoon()
                                }
                            )) {
                                Text("Tự động (Tiếng Việt)").tag("")
                                ForEach(offlineVoices, id: \.identifier) { voice in
                                    Text("\(voice.name) (\(voice.language))").tag(voice.identifier)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(app.theme.filledAccentColor)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Tốc độ thuyết minh").font(.caption)
                            Spacer()
                            Text(String(format: "%.2fx", subtitleTTS.baseRate))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { subtitleTTS.baseRate },
                                set: { next in
                                    subtitleTTS.baseRate = next
                                    app.cinemaDefaults.subtitleDubbingRate = Float(next)
                                }
                            ),
                            in: 0.75...1.75,
                            step: 0.05
                        )
                        .tint(app.theme.filledAccentColor)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Âm lượng nền phim khi đọc").font(.caption)
                            Spacer()
                            Text("\(Int(subtitleTTS.duckingGain * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(subtitleTTS.duckingGain) },
                                set: { next in
                                    subtitleTTS.duckingGain = Float(next)
                                    app.cinemaDefaults.subtitleDubbingDuckingVolume = Float(next)
                                }
                            ),
                            in: 0.10...0.80,
                            step: 0.05
                        )
                        .tint(app.theme.filledAccentColor)
                    }
                }
            }
            .onAppear {
                if let activeTTS = app.activeTTSProviderInstance, activeTTS.vendor == .localOnDevice {
                    LocalAIModelManager.shared.refreshInstalledState()
                    sanitizeCinemaLocalAIVoiceOverrideIfNeeded(for: activeTTS)
                }
            }
            .padding(14)
            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
            )

            }
        )
    }

    private func captionDrawerStyleTab() -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Vị trí hiển thị phụ đề")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(Int(cueVerticalOffsetPercent))% từ đáy")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $cueVerticalOffsetPercent, in: 2...85, step: 1)
                    .tint(app.theme.filledAccentColor)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach([("Đáy", 8.0), ("Trên Hardsub", 22.0), ("Giữa", 45.0), ("Đỉnh", 78.0)], id: \.0) { label, pct in
                            MeineChoiceChip(title: label, isSelected: abs(cueVerticalOffsetPercent - pct) < 2.0) {
                                HapticTap.selection()
                                cueVerticalOffsetPercent = pct
                            }
                        }
                    }
                }

                HStack {
                    Text("Độ trễ phụ đề")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(String(format: "%+.1fs", cueTimeOffsetSeconds))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Button("-0.5s") { cueTimeOffsetSeconds = max(-30, cueTimeOffsetSeconds - 0.5) }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                    Button("-0.1s") { cueTimeOffsetSeconds = max(-30, cueTimeOffsetSeconds - 0.1) }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                    Button("0s") { cueTimeOffsetSeconds = 0 }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                    Button("+0.1s") { cueTimeOffsetSeconds = min(30, cueTimeOffsetSeconds + 0.1) }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                    Button("+0.5s") { cueTimeOffsetSeconds = min(30, cueTimeOffsetSeconds + 0.5) }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                }

                Divider()

                Toggle(isOn: $hdrSubtitleEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Phụ đề HDR", systemImage: "sun.max.fill")
                            .font(.subheadline.weight(.semibold))
                        Text("Tăng tương phản viền kép & độ sáng chữ khi xem video HDR / Dolby Vision")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(app.theme.filledAccentColor)

                HStack {
                    Label("Tốc độ khung hình MicroDVD (.sub)", systemImage: "film")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer()
                    Picker("Tốc độ khung hình MicroDVD (.sub)", selection: $microDVDFPS) {
                        ForEach(MicroDVDFPSOption.allCases) { opt in
                            Text(opt.title).tag(opt)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(app.theme.filledAccentColor)
                }

                Divider()

                HStack {
                    Text("Cỡ chữ")
                    Spacer()
                    Text("\(Int(cueFontSize)) pt").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $cueFontSize, in: 12...36, step: 1).tint(app.theme.filledAccentColor)

                HStack {
                    Text("Độ đậm chữ")
                    Spacer()
                    Text("\(Int(cueInkOpacity * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $cueInkOpacity, in: 0.35...1.0).tint(app.theme.filledAccentColor)

                HStack {
                    Text("Nền phụ đề")
                    Spacer()
                    Text("\(Int(cueBoxOpacity * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $cueBoxOpacity, in: 0...1.0).tint(app.theme.filledAccentColor)
            }

            HStack(spacing: 16) {
                ColorPicker("Màu chữ", selection: $cueInk, supportsOpacity: false)
                ColorPicker("Màu nền", selection: $cueBox, supportsOpacity: false)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    subFontChip("system-sans", "SF Pro")
                    subFontChip("system-rounded", "Rounded")
                    subFontChip("system-serif", "Serif")
                    ForEach(app.customFonts) { rec in
                        subFontChip(rec.postScriptName, rec.displayName)
                    }
                }
            }
            }
        )
    }

    private func installedCinemaLocalAIVoicePresets(for activeTTS: AIProviderInstance) -> [AIVoicePreset] {
        let localMgr = LocalAIModelManager.shared
        var meineInstalled: [AIVoicePreset] = []
        for pack in localMgr.allAvailableVoicePacks {
            if localMgr.installedVoicePackIDs.contains(pack.id) || LocalAIModelManager.isVoicePackInstalledOnDisk(pack.id) {
                let token = LocalAIModelCatalog.meineVoiceToken(for: pack.id)
                meineInstalled.append(AIVoicePreset(id: token, name: "\(pack.displayName) (Giọng Meine)", subtitle: "Giọng Meine · Offline"))
            }
        }
        var studio5Installed: [AIVoicePreset] = []
        if localMgr.installedPackIDs.contains("piper-vi-studio-5") {
            for v in LocalAIModelCatalog.studio5Voices {
                let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
                studio5Installed.append(AIVoicePreset(id: "studio:\(v.id)", name: "\(shortName) (Studio 5)", subtitle: "Studio 5 · 257h Offline"))
            }
        }
        var korvaInstalled: [AIVoicePreset] = []
        if localMgr.installedPackIDs.contains("korva-tts-onnx") {
            for v in LocalAIModelCatalog.korvaVoices {
                if localMgr.installedKorvaVoiceIDs.contains(v.id) || LocalAIModelManager.isKorvaVoiceInstalledOnDisk(v.id) {
                    let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
                    korvaInstalled.append(AIVoicePreset(id: "korva:\(v.id)", name: "\(shortName) (KorvaTTS)", subtitle: "KorvaTTS · 44.1kHz"))
                }
            }
        }
        var ttsvnInstalled: [AIVoicePreset] = []
        for v in LocalAIModelCatalog.ttsvnVoices {
            if localMgr.installedTTSVNVoiceIDs.contains(v.id) || LocalAIModelManager.isTTSVNVoiceInstalledOnDisk(v.id) {
                ttsvnInstalled.append(AIVoicePreset(id: v.id, name: v.displayName, subtitle: "TTSVN · Offline"))
            }
        }
        var vieNeuInstalled: [AIVoicePreset] = []
        if localMgr.installedPackIDs.contains("vieneu-tts-v3-nano") {
            for name in LocalAIModelCatalog.vieNeuNanoVoices {
                vieNeuInstalled.append(AIVoicePreset(id: name, name: "\(name) (VieNeu v3)", subtitle: "VieNeu v3 Nano · Offline"))
            }
        }
        let lowerModel = activeTTS.selectedSpeechModel.lowercased()
        if activeTTS.id == AppModel.builtInLocalMeineVoicesProviderID || lowerModel.contains("meine") {
            return meineInstalled + studio5Installed + korvaInstalled + vieNeuInstalled + ttsvnInstalled
        }
        if activeTTS.id == AppModel.builtInLocalStudio5ProviderID || lowerModel.contains("studio5") {
            return studio5Installed + meineInstalled + korvaInstalled + vieNeuInstalled + ttsvnInstalled
        }
        if activeTTS.id == AppModel.builtInLocalKorvaProviderID || lowerModel.contains("korva") {
            return korvaInstalled + meineInstalled + studio5Installed + vieNeuInstalled + ttsvnInstalled
        }
        if activeTTS.id == AppModel.builtInLocalVieNeuProviderID || lowerModel.contains("vieneu") {
            return vieNeuInstalled + meineInstalled + studio5Installed + korvaInstalled + ttsvnInstalled
        }
        return ttsvnInstalled + meineInstalled + studio5Installed + korvaInstalled + vieNeuInstalled
    }

    private func sanitizeCinemaLocalAIVoiceOverrideIfNeeded(for instance: AIProviderInstance) {
        guard instance.vendor == .localOnDevice else { return }
        let installed = installedCinemaLocalAIVoicePresets(for: instance)
        let cur = app.cinemaDefaults.subtitleDubbingAIVoiceOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if installed.isEmpty {
            let userPacks = LocalAIModelManager.shared.userImportedVoicePacks
            let isKnownLocal = LocalAIModelCatalog.canonicalMeineVoicePackID(for: cur, extraPacks: userPacks) != nil
                || LocalAIModelCatalog.canonicalStudio5Voice(for: cur) != nil
                || LocalAIModelCatalog.canonicalKorvaVoiceID(for: cur) != nil
                || LocalAIModelCatalog.canonicalTTSVNVoiceID(for: cur) != nil
                || LocalAIModelCatalog.canonicalVieNeuVoiceName(for: cur) != nil
            if !cur.isEmpty && !isKnownLocal {
                app.cinemaDefaults.subtitleDubbingAIVoiceOverride = ""
                app.persistSoon()
            }
            return
        }
        if cur.isEmpty || !installed.contains(where: { $0.id.caseInsensitiveCompare(cur) == .orderedSame }) {
            let validID = installed[0].id
            app.cinemaDefaults.subtitleDubbingAIVoiceOverride = validID
            LocalAIModelManager.shared.preferredLocalTTSVoice = validID
            app.persistSoon()
        }
    }

    private func subFontChip(_ id: String, _ title: String) -> some View {
        let selected = cueFontChoice == id
        return Button {
            HapticTap.selection()
            cueFontChoice = id
        } label: {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(
                    selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                    in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(selected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: selected ? 1 : 0.65)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - In-Context Drawer 2: Audio, Intro/Outro, Ad Filter, Playback & Sleep Timer

    private var optionsDrawer: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tùy chọn")
                .font(.headline)

            Picker("Nhóm tùy chọn", selection: $optionsDrawerTab) {
                ForEach(OptionsDrawerTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            optionsDrawerTabContent
        }
    }

    private var optionsDrawerTabContent: AnyView {
        switch optionsDrawerTab {
        case .playback:
            return optionsDrawerPlaybackTab()
        case .audioColor:
            return optionsDrawerAudioColorTab()
        case .adsMarkers:
            return optionsDrawerAdsMarkersTab()
        }
    }

    private func optionsDrawerPlaybackTab() -> AnyView {
        let dlStatus = app.downloads.status(sourceID: sourceID, itemID: activeItem.id)
        return AnyView(
            VStack(alignment: .leading, spacing: 16) {
            // 1. Quick display, cast & offline download actions (Unified matching rounded-rect tile row)
            HStack(spacing: 10) {
                Button {
                    toggleLandscapeLock()
                } label: {
                    Label(landscapeLocked ? "Mở xoay" : "Khóa ngang", systemImage: "rotate.right")
                }
                .buttonStyle(MeineButtonStyle(landscapeLocked ? .primary : .secondary, compact: true))

                if !host.usingVLC {
                    Button {
                        if app.cinemaSession.isPiPActive {
                            togglePiP()
                            activeModal = nil
                        } else {
                            pendingPiPAfterSheetDismiss = true
                            activeModal = nil
                        }
                    } label: {
                        Label(pipWanted ? "Tắt PiP" : "PiP", systemImage: pipWanted ? "pip.exit" : "pip.enter")
                    }
                    .buttonStyle(MeineButtonStyle(pipWanted ? .primary : .secondary, compact: true))
                }

                CinemaAirPlayButton(tint: UIColor.label, activeTint: UIColor(app.theme.filledAccentColor))
                    .frame(width: 48, height: 44)
                    .background(
                        app.theme.chipUnselectedFill,
                        in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
                    )
                    .accessibilityLabel("AirPlay")
            }

            HStack(spacing: 10) {
                if !usingWebPlayer {
                    Button {
                        HapticTap.light()
                        activeModal = nil
                        persist()
                        app.cinemaSession.aspectMode = aspectMode
                        app.cinemaSession.videoSize = videoSize
                        app.cinemaSession.minimizeToMiniPlayer()
                        dismiss()
                    } label: {
                        Label("Thu nhỏ góc", systemImage: "arrow.down.right.and.arrow.up.left")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                }

                let isSavedInVault = app.inVault(sourceID: sourceID, item: activeItem)
                Button {
                    HapticTap.selection()
                    app.toggleVault(sourceID: sourceID, item: activeItem)
                } label: {
                    Label(isSavedInVault ? "Đã lưu" : "Thư viện riêng", systemImage: isSavedInVault ? "bookmark.fill" : "bookmark")
                }
                .buttonStyle(MeineButtonStyle(isSavedInVault ? .primary : .secondary, compact: true))
            }

            if let torrStatsLabel {
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.connected.to.line.below")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                    Text("TorrServer: \(torrStatsLabel)")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                HapticTap.light()
                Task {
                    // Capture live video frame BEFORE pausing so AVPlayerItemVideoOutput & VLC drawable stay populated!
                    let captured = await host.captureCurrentFrame(at: clock.seconds)
                    if host.isPlaying {
                        host.pause()
                    }
                    capturedSearchFrame = captured
                    if captured == nil {
                        app.showHUD("Không chụp được khung hình")
                    }
                    presentModal(.reverseImageSearch)
                }
            } label: {
                Label("Tìm cảnh phim bằng ảnh", systemImage: "camera.viewfinder")
            }
            .buttonStyle(MeineButtonStyle(.secondary, compact: true))

            Button {
                HapticTap.light()
                presentModal(.offlineVideoTools)
            } label: {
                Label("Công cụ Video Offline", systemImage: "wand.and.rays")
            }
            .buttonStyle(MeineButtonStyle(.secondary, compact: true))

            if app.downloads.isDownloadable(activeItem) && !usingWebPlayer {
                Button {
                    HapticTap.light()
                    switch dlStatus {
                    case .completed:
                        app.showHUD("Đã lưu offline")
                    case .downloading:
                        app.downloads.cancel(key: OfflineDownloadManager.makeKey(sourceID: sourceID, itemID: activeItem.id))
                        app.showHUD("Đã hủy tải")
                    case .idle, .failed:
                        app.downloads.download(sourceID: sourceID, item: activeItem, source: app.source(byID: sourceID)) { app.showHUD($0) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        switch dlStatus {
                        case .downloading(let p):
                            DownloadProgressRing(progress: p, tint: app.theme.filledAccentColor, size: 18, lineWidth: 2.2)
                            Text("Đang tải (\(Int((p * 100).rounded()))%)")
                        case .completed:
                            Image(systemName: "arrow.down.circle.fill").foregroundStyle(app.theme.successColor)
                            Text("Đã tải offline")
                        case .idle, .failed:
                            Image(systemName: "arrow.down.circle")
                            Text("Tải từ nguồn về")
                        }
                    }
                }
                .buttonStyle(MeineButtonStyle(.secondary, ink: dlStatus == .completed ? app.theme.successColor : nil))
            }

            Divider()

            if !isLiveChannel,
               let driveFast = app.cinemaSession.driveFastPlaybackByItemID[activeItem.id],
               !driveFast.options.isEmpty {
                let selTag = app.cinemaSession.selectedDriveQualityTagByItemID[activeItem.id]
                    ?? app.cinemaSession.selectedDriveQualityTagBySeriesKey[activeSeriesKey]
                let isPlayingFast = cachedResolvedPlayURL.map(CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL) ?? false
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                        Text("Chất lượng luồng Google Drive")
                            .font(.subheadline.weight(.semibold))
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(driveFast.options) { opt in
                                let active = selTag == opt.itag || (selTag == nil && cachedResolvedPlayURL == opt.url)
                                Button {
                                    HapticTap.selection()
                                    sessionEngineOverride = nil
                                    app.cinemaSession.selectedDriveQualityTagByItemID[activeItem.id] = opt.itag
                                    app.cinemaSession.selectedDriveQualityTagBySeriesKey[activeSeriesKey] = nil
                                    let resumeSec = clock.seconds > 1 ? clock.seconds : nil
                                    boot(for: activeItem, resumeAt: resumeSec, forceReload: true, preserveDiskCache: true)
                                } label: {
                                    Text(opt.isHLS ? "HLS Thích ứng" : "\(opt.qualityBadge) Nhanh")
                                        .font(.caption.weight(active ? .bold : .medium))
                                        .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                        .padding(.horizontal, 13)
                                        .frame(minHeight: 44)
                                        .background(active ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            let isRaw = selTag == -1 || (selTag == nil && !isPlayingFast)
                            Button {
                                HapticTap.selection()
                                app.cinemaSession.selectedDriveQualityTagByItemID[activeItem.id] = -1
                                app.cinemaSession.selectedDriveQualityTagBySeriesKey[activeSeriesKey] = -1
                                let resumeSec = clock.seconds > 1 ? clock.seconds : nil
                                boot(for: activeItem, resumeAt: resumeSec, forceReload: true, preserveDiskCache: true)
                            } label: {
                                Text("Bản gốc (Raw)")
                                    .font(.caption.weight(isRaw ? .bold : .medium))
                                    .foregroundStyle(isRaw ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                    .padding(.horizontal, 13)
                                    .frame(minHeight: 44)
                                    .background(isRaw ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Divider()
            }

            if usingWebPlayer {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Trình phát Web nhúng", systemImage: "globe")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(webRawControlsMode ? "Web gốc" : "Giao diện Meine")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    HStack(spacing: 8) {
                        Button {
                            HapticTap.selection()
                            webRawControlsMode.toggle()
                            webBridge.requiresInteractiveWebControls = webRawControlsMode
                            webBridge.setChromeless(!webRawControlsMode)
                            activeModal = nil
                            app.showHUD(webRawControlsMode ? "Đã bật điều khiển Web gốc" : "Đã bật giao diện Meine Cinema")
                        } label: {
                            Label(webRawControlsMode ? "Giao diện Meine" : "Điều khiển Web gốc", systemImage: webRawControlsMode ? "sparkles.tv" : "hand.tap")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                        Button {
                            HapticTap.light()
                            webBridge.pendingResumeSeconds = clock.seconds > 2 ? clock.seconds : nil
                            webPlayerReloadToken += 1
                            activeModal = nil
                            app.showHUD("Đang tải lại trình phát Web…")
                        } label: {
                            Label("Tải lại", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                    }
                    if let authTarget = resolveSourceAuthWebTarget() {
                        Button {
                            HapticTap.light()
                            sourceAuthSheetTarget = (authTarget.url, activeItem.title)
                            presentModal(.sourceAuthWeb)
                        } label: {
                            Label("Xác thực Web nguồn", systemImage: "checkmark.shield")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                    }
                    if cachedResolvedPlayURL != nil {
                        Button {
                            HapticTap.selection()
                            let resumeSec = clock.seconds > 2 ? clock.seconds : nil
                            activeModal = nil
                            boot(for: activeItem, resumeAt: resumeSec, forceReload: true, preserveDiskCache: true)
                        } label: {
                            Label("Thử lại trình phát gốc", systemImage: "play.tv")
                        }
                        .buttonStyle(MeineButtonStyle(.primary, compact: true))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Trình phát")
                        .font(.subheadline.weight(.semibold))
                    Picker(
                        "Trình phát",
                        selection: Binding(
                            get: { effectiveEngineMode },
                            set: { newMode in
                                let wasEffective = effectiveEngineMode
                                sessionEngineOverride = nil
                                engineMode = newMode
                                guard newMode != wasEffective else { return }
                                let resumeSec = isLiveChannel ? nil : (clock.seconds > 1 ? clock.seconds : nil)
                                let itemToBoot = activeItem
                                let driveFID = activeGoogleDriveFileIdentity?.fileID
                                Task { @MainActor in
                                    if let driveFID {
                                        await DrivePlaybackResolver.shared.invalidate(fileID: driveFID)
                                    }
                                    boot(for: itemToBoot, resumeAt: resumeSec, forceReload: true, preserveDiskCache: true)
                                }
                            }
                        )
                    ) {
                        ForEach(CinemaEngineMode.allCases) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Tốc độ phát")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(String(format: "%.2gx", playbackRate))
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(app.theme.filledAccentColor)
                    if abs(playbackRate - 1.0) > 0.01 {
                        Button("1.0x") {
                            HapticTap.selection()
                            playbackRate = 1.0
                            host.setRate(1.0)
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 10) {
                    Image(systemName: "tortoise.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { Double(playbackRate) },
                            set: { next in
                                let snapped = Float((next * 20.0).rounded() / 20.0)
                                let clamped = min(max(snapped, 0.25), 4.0)
                                if abs(playbackRate - clamped) >= 0.005 {
                                    playbackRate = clamped
                                    host.setRate(clamped)
                                }
                            }
                        ),
                        in: 0.25...4.0,
                        step: 0.05
                    )
                    .tint(app.theme.filledAccentColor)
                    Image(systemName: "hare.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach([Float(0.5), 0.75, 1.0, 1.25, 1.5, 2.0, 3.0], id: \.self) { rate in
                            let active = abs(playbackRate - rate) < 0.01
                            Button {
                                HapticTap.selection()
                                playbackRate = rate
                                host.setRate(rate)
                            } label: {
                                Text(String(format: "%.2gx", rate))
                                    .font(.caption.weight(active ? .bold : .medium))
                                    .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 40)
                                    .background(active ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                            .strokeBorder(active ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: active ? 1 : 0.65)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Tốc độ nhấn giữ", systemImage: "hand.tap.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.2gx", app.cinemaDefaults.holdToSpeedRate))
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach([Float(1.25), 1.5, 2.0, 2.5, 3.0, 4.0], id: \.self) { holdRate in
                                let active = abs(app.cinemaDefaults.holdToSpeedRate - holdRate) < 0.01
                                MeineChoiceChip(title: String(format: "%.2gx", holdRate), isSelected: active) {
                                    HapticTap.selection()
                                    app.cinemaDefaults.holdToSpeedRate = holdRate
                                    app.persistSoon()
                                    app.showHUD("Nhấn giữ: \(String(format: "%.2gx", holdRate))")
                                }
                            }
                        }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Tỷ lệ khung hình", systemImage: "aspectratio")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(aspectMode.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }

                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
                    spacing: 8
                ) {
                    ForEach(CinemaAspectMode.allCases) { mode in
                        let selected = aspectMode == mode
                        Button {
                            HapticTap.selection()
                            aspectMode = mode
                            app.cinemaSession.aspectMode = mode
                            app.showHUD(mode.title)
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: mode.symbol)
                                    .font(.caption.weight(.semibold))
                                Text(mode.title)
                                    .font(.caption2.weight(selected ? .bold : .medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .padding(.horizontal, 6)
                            .background(
                                selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    .strokeBorder(selected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: selected ? 1.1 : 0.65)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Toggle("Gợi ý bỏ qua Intro / Outro", isOn: $smartSkipEnabled)
                .tint(app.theme.filledAccentColor)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Hẹn giờ tắt")
                    .font(.subheadline.weight(.semibold))
                HStack(spacing: 8) {
                    ForEach([15, 30, 45, 60], id: \.self) { mins in
                        Button("\(mins)p") {
                            app.sleepTimer = SleepTimerState(
                                deadline: Date().addingTimeInterval(TimeInterval(mins * 60)),
                                endOfTrack: false,
                                fadeStarted: nil
                            )
                            activeModal = nil
                            app.showHUD("Hẹn tắt sau \(mins) phút")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary))
                    }
                }
                Toggle("Dừng khi hết tập", isOn: $sleepEndOfEpisode)
                    .tint(app.theme.filledAccentColor)
            }

            }
        )
    }

    private func optionsDrawerAudioColorTab() -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                let audioTracks = host.availableAudioTracks()
                if !audioTracks.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Âm thanh", systemImage: "waveform")
                            .font(.subheadline.weight(.semibold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(audioTracks) { tr in
                                    MeineChoiceChip(title: tr.title, isSelected: tr.isSelected) {
                                        HapticTap.selection()
                                        host.selectAudioTrack(id: tr.id)
                                        app.showHUD("Âm thanh: \(tr.title)")
                                    }
                                }
                            }
                        }
                    }
                    Divider()
                }

                if !usingWebPlayer {
                    HStack {
                        Label("Âm thanh", systemImage: "dot.radiowaves.left.and.right")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(app.cinemaAudioMode.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(CinemaAudioMode.allCases) { mode in
                                let selected = app.cinemaAudioMode == mode
                                Button {
                                    HapticTap.selection()
                                    app.cinemaAudioMode = mode
                                    app.persistSoon()
                                    host.configureAudioDSP(mode: mode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                                    app.showHUD("Âm thanh: \(mode.title)")
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: mode.symbol)
                                            .font(.caption.weight(.semibold))
                                        Text(mode.title)
                                            .font(.caption.weight(selected ? .bold : .medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                    .padding(.horizontal, 13)
                                    .frame(minHeight: 44)
                                    .background(
                                        selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                        in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                            .strokeBorder(selected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: selected ? 1 : 0.65)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Quick Color Grading Studio Entry
                Button {
                    HapticTap.light()
                    openColorStudio()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "camera.filters")
                            .foregroundStyle(app.theme.filledAccentColor)
                        Text("Bộ lọc màu")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(app.theme.inkColor)
                        Spacer()
                        Text(effectiveColorPreset.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(minHeight: 46)
                    .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
                    )
                }
                .buttonStyle(.plain)

                if !usingWebPlayer {
                    MeineAudioAmplifierCard(
                        preampDB: Binding(
                            get: { app.cinemaPreampDB },
                            set: { app.cinemaPreampDB = min(max($0, -12.0), 12.0) }
                        ),
                        volumeBoost: Binding(
                            get: { app.cinemaVolumeBoost },
                            set: { app.cinemaVolumeBoost = min(max($0, 1.0), 3.0) }
                        ),
                        accent: app.theme.filledAccentColor,
                        onChanged: {
                            host.configureAudioDSP(
                                mode: app.cinemaAudioMode,
                                volumeBoost: app.cinemaVolumeBoost,
                                preampDB: app.cinemaPreampDB
                            )
                        },
                        onCommit: {
                            app.persistSoon()
                            if host.hotSwapToVLCForAmplifierIfNeeded() {
                                app.showHUD("Đã bật khuếch đại âm thanh (VLC DSP)")
                            }
                        }
                    )
                }
            }

            }
        )
    }

    private func optionsDrawerAdsMarkersTab() -> AnyView {
        let markers = activeSkipMarkers
        return AnyView(
            VStack(alignment: .leading, spacing: 16) {
            // 3. Per-Series Custom Intro / Outro Markers (Locked Display + Manual Timestamp Input)
            let manualMarkers = app.skipMarkers(for: seriesSkipKey)
            let effectiveDuration = clock.length > 10 ? clock.length : (activeItem.duration ?? 0)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Intro & Outro", systemImage: "scissors")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if manualMarkers != nil {
                        Text("Đã khóa thủ công")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(app.theme.successColor)
                    } else if sourceSkipMarkers != nil {
                        Text("Nguồn cung cấp")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                    } else if autoDetectedSkipMarkers != nil {
                        Text("Tự nhận diện")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }

                if !smartSkipEnabled {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(app.theme.warningColor)
                        Text("Tự bỏ qua Intro/Outro đang tắt ở mục Phát.")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Bật ngay") {
                            HapticTap.light()
                            smartSkipEnabled = true
                            app.cinemaDefaults.smartSkipEnabled = true
                            app.persistSoon()
                        }
                        .font(.caption2.weight(.bold))
                        .buttonStyle(.plain)
                        .foregroundStyle(app.theme.filledAccentColor)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(app.theme.warningColor.opacity(0.12), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                }

                if let m = markers,
                   (m.introStart != nil || m.introEnd != nil || m.hasOutroMarker) {
                    HStack(spacing: 8) {
                        if let end = m.introEnd {
                            let start = m.introStart ?? 0
                            Label("Intro \(TimeCodes.format(start))–\(TimeCodes.format(end))", systemImage: "forward.fill")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                        } else if let start = m.introStart {
                            Label("Đầu Intro \(TimeCodes.format(start)) → chưa đặt cuối", systemImage: "forward.fill")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(app.theme.warningColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(app.theme.warningColor.opacity(0.12), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                        }
                        if let outroOffset = m.outroOffsetFromEnd, outroOffset >= 5 {
                            let absPreview = effectiveDuration > outroOffset + 5
                                ? " (≈ \(TimeCodes.format(effectiveDuration - outroOffset)))"
                                : ""
                            Label("Outro -\(TimeCodes.format(outroOffset))\(absPreview)", systemImage: "forward.end.fill")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                        } else if let fixedOutro = m.outroStart, fixedOutro > 0 {
                            Label("Outro từ \(TimeCodes.format(fixedOutro))", systemImage: "forward.end.fill")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                        }
                    }
                }

                CinemaIntroTimestampButtons(
                    clock: clock,
                    savedMarkers: manualMarkers,
                    accentColor: app.theme.filledAccentColor,
                    onCaptureIntroStart: { captureIntroStart() },
                    onCaptureIntroEnd: { captureIntroEnd() },
                    onCaptureOutroStart: { captureOutroStart() }
                )

                CinemaSkipMarkersEditor(
                    savedMarkers: manualMarkers,
                    episodeDuration: effectiveDuration,
                    accentColor: app.theme.filledAccentColor,
                    chipFill: app.theme.chipUnselectedFill,
                    borderColor: app.theme.hairlineBorderColor,
                    cornerRadius: app.theme.controlCornerRadius,
                    onSave: { introStart, introEnd, outroOffsetFromEnd, outroStart in
                        saveManualSkipMarkers(
                            introStart: introStart,
                            introEnd: introEnd,
                            outroOffsetFromEnd: outroOffsetFromEnd,
                            outroStart: outroStart
                        )
                    }
                )

                Toggle("Tự bỏ qua Intro", isOn: Binding(
                    get: { manualMarkers?.autoSkipIntro ?? activeSkipMarkers?.autoSkipIntro ?? false },
                    set: { enabled in
                        var m = app.skipMarkers(for: seriesSkipKey) ?? SeriesSkipMarkers(seriesKey: seriesSkipKey)
                        m.autoSkipIntro = enabled
                        if enabled {
                            smartSkipEnabled = true
                            app.cinemaDefaults.smartSkipEnabled = true
                        }
                        didSkipIntroForEpisode = false
                        introSkipCancelledForEpisode = false
                        app.saveSkipMarkers(m)
                    }
                ))
                .tint(app.theme.filledAccentColor)

                Toggle("Tự chuyển tập khi hết phim", isOn: Binding(
                    get: { manualMarkers?.autoNextOnOutro ?? activeSkipMarkers?.autoNextOnOutro ?? false },
                    set: { enabled in
                        var m = app.skipMarkers(for: seriesSkipKey) ?? SeriesSkipMarkers(seriesKey: seriesSkipKey)
                        m.autoNextOnOutro = enabled
                        if enabled {
                            smartSkipEnabled = true
                            app.cinemaDefaults.smartSkipEnabled = true
                        }
                        outroSkipCancelledForEpisode = false
                        app.saveSkipMarkers(m)
                    }
                ))
                .tint(app.theme.filledAccentColor)

                if manualMarkers != nil || autoDetectedSkipMarkers != nil {
                    Button(role: .destructive) {
                        HapticTap.light()
                        app.clearSkipMarkers(for: seriesSkipKey)
                        autoDetectedSkipMarkers = nil
                        didSkipIntroForEpisode = false
                        introSkipCancelledForEpisode = false
                        outroSkipCancelledForEpisode = false
                        introCountdownRemaining = nil
                        outroCountdownRemaining = nil
                        app.showHUD("Đã xóa mốc Intro / Outro")
                    } label: {
                        Label("Xóa mốc", systemImage: "trash")
                    }
                    .buttonStyle(MeineButtonStyle(.destructive, compact: true))
                }
            }

            Divider()

            // 4. In-Stream Ad Blocker & Banner Mask
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Chặn quảng cáo", systemImage: "shield.lefthalf.filled")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if hlsAdBlockedStats.segments > 0 {
                        Text("-\(hlsAdBlockedStats.segments) đoạn")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(app.theme.successColor)
                    }
                }

                Toggle("Lọc quảng cáo luồng phát", isOn: Binding(
                    get: { app.cinemaHLSAdBlockEnabled },
                    set: { val in
                        app.cinemaHLSAdBlockEnabled = val
                        app.persistSoon()
                        if let u = playURL, HLSAdCleaner.isHLSURL(u) {
                            boot(for: activeItem)
                        }
                    }
                ))
                .tint(app.theme.filledAccentColor)

                Toggle("Quét quảng cáo trong video", isOn: Binding(
                    get: { app.cinemaBurnInAdDetectEnabled },
                    set: { val in
                        app.cinemaBurnInAdDetectEnabled = val
                        app.persistSoon()
                    }
                ))
                .tint(app.theme.filledAccentColor)

                if app.cinemaBurnInAdDetectEnabled {
                    Toggle("Tự bỏ qua quảng cáo", isOn: Binding(
                        get: { app.cinemaBurnInAutoSkip },
                        set: { val in
                            app.cinemaBurnInAutoSkip = val
                            app.persistSoon()
                        }
                    ))
                    .tint(app.theme.filledAccentColor)

                    HStack(spacing: 8) {
                        TextField("Thêm từ khóa chặn…", text: $customAdKeywordDraft)
                            .textFieldStyle(.roundedBorder)
                        Button {
                            let clean = customAdKeywordDraft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            if clean.count >= 3 && !app.cinemaCustomAdKeywords.contains(clean) {
                                app.cinemaCustomAdKeywords.append(clean)
                                app.persistSoon()
                                customAdKeywordDraft = ""
                                app.showHUD("Đã thêm: \(clean)")
                            }
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(app.theme.filledAccentColor)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .disabled(customAdKeywordDraft.trimmingCharacters(in: .whitespacesAndNewlines).count < 3)
                    }

                    if !app.cinemaCustomAdKeywords.isEmpty {
                        let uniqueAdKeywords = Self.deduplicatedStrings(app.cinemaCustomAdKeywords)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(uniqueAdKeywords, id: \.self) { kw in
                                    Button {
                                        HapticTap.light()
                                        app.cinemaCustomAdKeywords.removeAll { $0 == kw }
                                        app.persistSoon()
                                    } label: {
                                        HStack(spacing: 5) {
                                            Text(kw).font(.caption2.weight(.semibold))
                                            Image(systemName: "xmark.circle.fill").font(.caption2)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(app.theme.chipUnselectedFill, in: Capsule())
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Xóa từ khóa \(kw)")
                                }
                            }
                        }
                    }
                }

                HStack {
                    Text("Che viền quảng cáo")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text(app.cinemaBannerMaskFraction <= 0.005 ? "Tắt" : "\(Int((app.cinemaBannerMaskFraction * 100).rounded()))%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { app.cinemaBannerMaskFraction },
                        set: { app.cinemaBannerMaskFraction = min(max($0, 0), 0.18) }
                    ),
                    in: 0...0.18,
                    step: 0.01,
                    onEditingChanged: { editing in
                        if !editing { app.persistSoon() }
                    }
                )
                .tint(app.theme.filledAccentColor)
            }
            }
        )
    }

    // MARK: - OpenSubtitles Live Search Sheet

    private var openSubtitlesSheet: some View {
        CompatNavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                SheetFeedbackBanner()
                HStack(spacing: 8) {
                    TextField("Tên phim tiếng Anh / tiếng Việt…", text: $openSubQuery)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await runOpenSubSearch() } }
                    Button("Tìm") {
                        Task { await runOpenSubSearch() }
                    }
                    .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                    .disabled(openSubSearching)
                }

                if openSubSearching {
                    ProgressView("Đang tìm phụ đề tiếng Việt…")
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding()
                } else if !openSubResults.isEmpty {
                    List(openSubResults) { hit in
                        Button {
                            Task { await downloadSubtitle(hit) }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(hit.fileName).font(.subheadline.weight(.medium))
                                Text(hit.language).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .listStyle(.plain)
                } else {
                    Text("Chưa có kết quả.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                Button {
                    pasteSubtitles()
                } label: {
                    Label("Dán phụ đề từ bộ nhớ tạm", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(MeineButtonStyle(.secondary))
            }
            .padding(20)
            .navigationTitle("Tìm phụ đề rời")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { activeModal = nil }
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
    }

    // MARK: - AI Long-Movie Subtitle Translation Sheet (Context-Locked & Checkpoint-Resumable)

    private var aiSubtitleSheet: some View {
        let cuesList = activeCues
        let recentPreviewCues: [SubtitleCue] = Array(
            cuesList.filter { subtitleTranslator.translatedByCueID[$0.id]?.isEmpty == false }.suffix(4)
        )

        return CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SheetFeedbackBanner()

                    if !app.textCapableAIProviders.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("AI dịch phụ đề")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(app.textCapableAIProviders) { prov in
                                        let on = app.activeAIProviderID == prov.id
                                        MeineChoiceChip(
                                            title: prov.label,
                                            systemImage: prov.vendor.symbol,
                                            isSelected: on
                                        ) {
                                            app.selectActiveAIProvider(prov.id)
                                            app.syncActiveAIProviderToGateway()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 1. Progress & Resume Controls Card
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Tiến độ dịch", systemImage: "sparkles")
                                .font(.headline)
                            Spacer()
                            Text("\(subtitleTranslator.translatedCount) / \(cuesList.count)")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }

                        if cuesList.isEmpty {
                            Text("Chưa có phụ đề.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                Button {
                                    presentModal(.subtitleFilePicker)
                                } label: {
                                    Label("Nạp tệp", systemImage: "doc.badge.plus")
                                }
                                .buttonStyle(MeineButtonStyle(.primary))

                                Button {
                                    openSubQuery = activeItem.title
                                    presentModal(.openSubtitles)
                                } label: {
                                    Label("OpenSubtitles", systemImage: "text.magnifyingglass")
                                }
                                .buttonStyle(MeineButtonStyle(.secondary))
                            }
                        } else {
                            ProgressView(value: subtitleTranslator.progressFraction)
                                .tint(app.theme.filledAccentColor)

                            if let status = subtitleTranslator.statusMessage, !status.isEmpty {
                                Text(status)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            if let err = subtitleTranslator.lastError, !err.isEmpty {
                                HStack(alignment: .center, spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(app.theme.warningColor)
                                    Text(err)
                                        .font(.caption)
                                        .foregroundStyle(app.theme.inkColor)
                                    Spacer(minLength: 4)
                                    Button {
                                        subtitleTranslator.lastError = nil
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.subheadline)
                                            .foregroundStyle(app.theme.secondaryInkColor)
                                            .frame(width: 44, height: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Đóng thông báo lỗi")
                                }
                                .padding(.leading, 12)
                                .padding(.trailing, 2)
                                .padding(.vertical, 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(app.theme.warningColor.opacity(0.14), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                            }

                            HStack(spacing: 10) {
                                if subtitleTranslator.isTranslating {
                                    Button {
                                        HapticTap.light()
                                        subtitleTranslator.pause()
                                    } label: {
                                        Label("Tạm dừng", systemImage: "pause.fill")
                                    }
                                    .buttonStyle(MeineButtonStyle(.primary, fill: app.theme.warningColor, ink: app.theme.warningInkColor))
                                } else {
                                    Button {
                                        HapticTap.medium()
                                        app.syncActiveAIProviderToGateway()
                                        syncSubtitleTranslator()
                                        if subtitleDisplayMode == .original {
                                            subtitleDisplayMode = .bilingual
                                        }
                                        subtitleTranslator.startOrResume(cues: cuesList, config: app.aiConfig)
                                    } label: {
                                        Label(
                                            subtitleTranslator.isComplete
                                            ? "Đã dịch đủ \(cuesList.count) câu"
                                            : (subtitleTranslator.translatedCount > 0
                                               ? "Tiếp tục (\(subtitleTranslator.remainingCount) câu)"
                                               : "Bắt đầu dịch"),
                                            systemImage: subtitleTranslator.translatedCount > 0 ? "play.fill" : "sparkles"
                                        )
                                    }
                                    .buttonStyle(MeineButtonStyle(.primary))
                                    .disabled(subtitleTranslator.isComplete)
                                }
                            }

                            Picker("Hiển thị", selection: $subtitleDisplayMode) {
                                ForEach(SubtitleDisplayMode.allCases) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .padding(16)
                    .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))

                    // 2. Target Language & Concise 1-Line Film Genre Chips
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Ngôn ngữ")
                            .font(.subheadline.weight(.semibold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(LyricTranslationLanguage.allCases) { lang in
                                    let active = subtitleTranslator.targetLanguage == lang
                                    Button {
                                        HapticTap.selection()
                                        subtitleTranslator.switchTargetLanguage(lang, cues: cuesList)
                                    } label: {
                                        Text(lang.title)
                                            .font(.caption.weight(active ? .bold : .medium))
                                            .lineLimit(1)
                                            .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                            .padding(.horizontal, 14)
                                            .frame(minHeight: 44)
                                            .background(
                                                active ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                                in: Capsule()
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Text("Thể loại")
                            .font(.subheadline.weight(.semibold))
                            .padding(.top, 4)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(FilmGenreLibrary.all) { genre in
                                    let selected = subtitleTranslator.selectedGenreID == genre.id
                                    Button {
                                        HapticTap.selection()
                                        subtitleTranslator.selectGenre(genre.id)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: genre.symbol)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                                            Text(genre.name)
                                                .font(.caption.weight(selected ? .bold : .medium))
                                                .lineLimit(1)
                                        }
                                        .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                        .padding(.horizontal, 14)
                                        .frame(minHeight: 44)
                                        .background(
                                            selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                            in: Capsule()
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // 2B. Live Translation Error Log
                    if !subtitleTranslator.errorLog.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("Lỗi dịch (\(subtitleTranslator.errorLog.count))", systemImage: "exclamationmark.triangle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(app.theme.warningColor)
                                Spacer()
                                Button("Xóa") {
                                    HapticTap.light()
                                    subtitleTranslator.clearErrorLog()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }

                            ForEach(subtitleTranslator.errorLog.prefix(6)) { err in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("#\(err.batchIndex) · \(err.timeRange)")
                                            .font(.caption.monospacedDigit().weight(.bold))
                                        Spacer()
                                        Text("\(err.cueCount) câu")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(err.reason)
                                        .font(.caption2)
                                        .foregroundStyle(app.theme.warningColor)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(app.theme.warningColor.opacity(0.10), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                            }

                            if !subtitleTranslator.isTranslating && subtitleTranslator.remainingCount > 0 {
                                Button {
                                    HapticTap.medium()
                                    subtitleTranslator.startOrResume(cues: cuesList, config: app.aiConfig)
                                } label: {
                                    Label("Dịch lại (\(subtitleTranslator.remainingCount) câu)", systemImage: "arrow.clockwise.circle.fill")
                                }
                                .buttonStyle(MeineButtonStyle(.primary, compact: true))
                            }
                        }
                        .padding(14)
                        .background(app.theme.warningColor.opacity(0.06), in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
                    }

                    // 3. Character Name & Pronoun Glossary
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Bảng tên nhân vật")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button {
                                HapticTap.light()
                                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                                    showBulkGlossaryInput.toggle()
                                }
                            } label: {
                                Label(showBulkGlossaryInput ? "Ẩn" : "Dán nhanh", systemImage: "text.badge.plus")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        HStack(spacing: 6) {
                            TextField("Tên gốc", text: $newGlossaryOrig)
                                .textFieldStyle(.roundedBorder)
                            TextField("Tên dịch", text: $newGlossaryTrans)
                                .textFieldStyle(.roundedBorder)
                            TextField("Xưng hô", text: $newGlossaryPronoun)
                                .textFieldStyle(.roundedBorder)
                            Button {
                                HapticTap.light()
                                subtitleTranslator.addGlossaryEntry(
                                    original: newGlossaryOrig,
                                    translated: newGlossaryTrans,
                                    pronoun: newGlossaryPronoun
                                )
                                newGlossaryOrig = ""
                                newGlossaryTrans = ""
                                newGlossaryPronoun = ""
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .disabled(newGlossaryOrig.trimmingCharacters(in: .whitespaces).isEmpty || newGlossaryTrans.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityLabel("Thêm nhân vật")
                        }

                        if showBulkGlossaryInput {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Mỗi dòng: Tên gốc = Tên dịch | Xưng hô")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                TextEditor(text: $bulkGlossaryDraft)
                                    .font(.caption)
                                    .frame(minHeight: 76)
                                    .padding(6)
                                    .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                Button {
                                    let count = subtitleTranslator.importGlossaryBulk(bulkGlossaryDraft)
                                    if count > 0 {
                                        HapticTap.success()
                                        bulkGlossaryDraft = ""
                                        showBulkGlossaryInput = false
                                        app.showHUD("Đã thêm \(count) tên")
                                    }
                                } label: {
                                    Label("Nạp bảng tên", systemImage: "checkmark.circle.fill")
                                }
                                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                                .disabled(bulkGlossaryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }

                        if !subtitleTranslator.glossaryEntries.isEmpty {
                            VStack(spacing: 6) {
                                ForEach(subtitleTranslator.glossaryEntries) { entry in
                                    HStack(spacing: 8) {
                                        Text("\(entry.original) → \(entry.translated)")
                                            .font(.caption.weight(.semibold))
                                        if !entry.pronoun.isEmpty {
                                            Text("[\(entry.pronoun)]")
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(app.theme.filledAccentColor)
                                        }
                                        Spacer()
                                        Button {
                                            subtitleTranslator.removeGlossaryEntry(entry)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .frame(width: 44, height: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Xóa \(entry.original)")
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 4)
                                    .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                        }
                    }

                    // 4. Pronoun Rules & Film Synopsis
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Xưng hô & Văn phong")
                            .font(.subheadline.weight(.semibold))
                        CompatMultilineTextField(
                            "Quy tắc xưng hô…",
                            text: Binding(
                                get: { subtitleTranslator.pronounRules },
                                set: { subtitleTranslator.pronounRules = $0 }
                            )
                        )
                        .compatLineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { subtitleTranslator.saveContextMetadata() }

                        Text("Bối cảnh phim")
                            .font(.subheadline.weight(.semibold))
                            .padding(.top, 2)
                        CompatMultilineTextField(
                            "Tóm tắt bối cảnh…",
                            text: Binding(
                                get: { subtitleTranslator.synopsis },
                                set: { subtitleTranslator.synopsis = $0 }
                            )
                        )
                        .compatLineLimit(2...5)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { subtitleTranslator.saveContextMetadata() }
                    }

                    // 5. Negative Rules Table
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Lỗi cần tránh")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("Mặc định") {
                                HapticTap.light()
                                subtitleTranslator.resetNegativeRulesToGenre()
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }

                        HStack(spacing: 6) {
                            TextField("Thêm quy tắc cần tránh…", text: $newNegativeRuleDraft)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit {
                                    subtitleTranslator.addNegativeRule(newNegativeRuleDraft)
                                    newNegativeRuleDraft = ""
                                }
                            Button {
                                HapticTap.light()
                                subtitleTranslator.addNegativeRule(newNegativeRuleDraft)
                                newNegativeRuleDraft = ""
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .disabled(newNegativeRuleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityLabel("Thêm quy tắc")
                        }

                        if !subtitleTranslator.negativeRules.isEmpty {
                            let uniqueNegativeRules = Self.deduplicatedStrings(subtitleTranslator.negativeRules)
                            VStack(spacing: 6) {
                                ForEach(uniqueNegativeRules, id: \.self) { rule in
                                    HStack(spacing: 8) {
                                        Image(systemName: "nosign")
                                            .font(.caption2)
                                            .foregroundStyle(app.theme.destructiveColor)
                                        Text(rule)
                                            .font(.caption.weight(.medium))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Button {
                                            HapticTap.light()
                                            subtitleTranslator.removeNegativeRule(rule)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .frame(width: 44, height: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Xóa \(rule)")
                                    }
                                    .padding(.leading, 12)
                                    .padding(.trailing, 2)
                                    .background(app.theme.destructiveColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                        }
                    }

                    // 6. Live Preview & SRT Export
                    if !recentPreviewCues.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Bản dịch mới nhất")
                                .font(.subheadline.weight(.semibold))
                            ForEach(recentPreviewCues) { cue in
                                let translated = subtitleTranslator.translatedByCueID[cue.id] ?? ""
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(TimeCodes.format(cue.start)) · \(translated)")
                                        .font(.caption.weight(.semibold))
                                    Text(cue.text)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                            }
                        }

                        HStack(spacing: 10) {
                            Button {
                                HapticTap.light()
                                let exportMode: SubtitleDisplayMode = subtitleDisplayMode == .original ? .translated : subtitleDisplayMode
                                if let url = SRTExporter.writeTemporarySRT(
                                    title: activeItem.title,
                                    cues: cuesList,
                                    translatedByCueID: subtitleTranslator.translatedByCueID,
                                    mode: exportMode
                                ) {
                                    exportSRTItem = ExportedSubtitleFile(url: url)
                                }
                            } label: {
                                Label("Xuất .srt", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(MeineButtonStyle(.secondary))

                            Button(role: .destructive) {
                                HapticTap.light()
                                subtitleTranslator.clearSavedTranslations(cues: cuesList)
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                            .buttonStyle(MeineButtonStyle(.destructive, fullWidth: false))
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("AI Dịch phụ đề")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        subtitleTranslator.saveContextMetadata()
                        activeModal = nil
                    }
                }
            }
            .onDisappear {
                subtitleTranslator.saveContextMetadata()
            }
            .sheet(item: $exportSRTItem) { exported in
                ShareSheet(items: [exported.url])
            }
        }
        .compatPresentationDetents([.large])
    }

    // MARK: - Custom Cinema Color Grading Preset Studio (Live Preview + Create / Edit / Attach Per-Movie)

    private func openColorStudio() {
        let current = app.effectiveCinemaColorPreset(forSeriesKey: activeSeriesKey)
        colorAttachPerMovie = app.hasAttachedColorPreset(forSeriesKey: activeSeriesKey)
            || app.cinemaGlobalColorPresetID == CinemaColorPreset.originalID
        liveDraftColorPreset = current
        colorTintEnabled = (current.tintHex != nil && current.tintStrength > 0.005)
        colorTintPicker = Color(hex: current.tintHex ?? "#F59E0B")
        colorEditorExpanded = !current.isBuiltIn
        presentModal(.colorStudio)
    }

    private func syncLiveColorPreset(_ preset: CinemaColorPreset) {
        liveDraftColorPreset = preset
        host.configureColorPreset(preset)
    }

    private var colorStudioDrawer: some View {
        let current = liveDraftColorPreset ?? app.effectiveCinemaColorPreset(forSeriesKey: activeSeriesKey)
        let presets = app.allCinemaColorPresets

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Bộ lọc màu", systemImage: "camera.filters")
                    .font(.headline)
                Spacer()
                if !current.isNeutral {
                    Button("Mặc định") {
                        HapticTap.light()
                        let orig = CinemaColorPreset.builtInPresets[0]
                        syncLiveColorPreset(orig)
                        colorTintEnabled = false
                        app.assignCinemaColorPreset(presetID: orig.id, forSeriesKey: activeSeriesKey, applyGlobally: !colorAttachPerMovie)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }

            // Attachment Scope (Attach to this Movie/Series vs Apply Globally)
            Picker("Phạm vi áp dụng", selection: $colorAttachPerMovie) {
                Text("Phim này").tag(true)
                Text("Mọi phim").tag(false)
            }
            .pickerStyle(.segmented)
            .compatOnChange(of: colorAttachPerMovie) { _, perMovie in
                if app.cinemaColorPreset(id: current.id) != nil {
                    app.assignCinemaColorPreset(presetID: current.id, forSeriesKey: activeSeriesKey, applyGlobally: !perMovie)
                }
            }

            // Built-in + User Custom Presets Gallery
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(presets) { preset in
                        let selected = current.id == preset.id
                        Button {
                            HapticTap.selection()
                            syncLiveColorPreset(preset)
                            colorTintEnabled = (preset.tintHex != nil && preset.tintStrength > 0.005)
                            colorTintPicker = Color(hex: preset.tintHex ?? "#F59E0B")
                            app.assignCinemaColorPreset(presetID: preset.id, forSeriesKey: activeSeriesKey, applyGlobally: !colorAttachPerMovie)
                        } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: preset.previewHexes.map { Color(hex: $0) },
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 66, height: 42)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                                .strokeBorder(selected ? app.theme.filledAccentColor : Color.white.opacity(0.22), lineWidth: selected ? 2.5 : 0.8)
                                        )
                                    Image(systemName: preset.symbol)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .shadow(color: .black.opacity(0.5), radius: 3)
                                }
                                Text(preset.name)
                                    .font(.caption2.weight(selected ? .bold : .medium))
                                    .foregroundStyle(selected ? app.theme.filledAccentColor : app.theme.inkColor)
                                    .lineLimit(1)
                                    .frame(width: 74)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    // + Create Brand New Custom Preset Button
                    Button {
                        HapticTap.medium()
                        var created = current
                        created.id = "custom.\(UUID().uuidString)"
                        created.isBuiltIn = false
                        created.name = "Màu của tôi #\(app.cinemaCustomColorPresets.count + 1)"
                        created.symbol = "wand.and.stars"
                        syncLiveColorPreset(created)
                        colorEditorExpanded = true
                    } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.4, dash: [4]))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .frame(width: 66, height: 42)
                                .overlay(
                                    Image(systemName: "plus")
                                        .font(.body.weight(.bold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                )
                            Text("Tạo mới")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .frame(width: 74)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }

            // Expand / Collapse Fine-Tune Studio
            HStack(spacing: 10) {
                Button {
                    HapticTap.light()
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                        colorEditorExpanded.toggle()
                    }
                } label: {
                    Label(colorEditorExpanded ? "Thu gọn" : "Tùy chỉnh màu", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                if !current.isBuiltIn && app.cinemaColorPreset(id: current.id) != nil {
                    Button(role: .destructive) {
                        HapticTap.warning()
                        app.deleteCinemaColorPreset(id: current.id)
                        let fallback = app.effectiveCinemaColorPreset(forSeriesKey: activeSeriesKey)
                        syncLiveColorPreset(fallback)
                        app.showHUD("Đã xóa bộ lọc màu")
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(MeineButtonStyle(.destructive, fullWidth: false, compact: true))
                    .accessibilityLabel("Xóa bộ lọc màu")
                }
            }

            if colorEditorExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    TextField(
                        "Tên bộ lọc màu",
                        text: Binding(
                            get: { current.name },
                            set: { newName in
                                var copy = current
                                if copy.isBuiltIn {
                                    copy.id = "custom.\(UUID().uuidString)"
                                    copy.isBuiltIn = false
                                    copy.symbol = "wand.and.stars"
                                }
                                copy.name = newName
                                syncLiveColorPreset(copy)
                            }
                        )
                    )
                    .textFieldStyle(.roundedBorder)

                    colorSliderRow(
                        title: "Độ sáng",
                        valueText: String(format: "%+.0f%%", current.brightness * 100),
                        value: Binding(
                            get: { current.brightness },
                            set: { v in mutateDraftPreset { $0.brightness = v } }
                        ),
                        range: -0.35...0.35,
                        step: 0.01
                    )

                    colorSliderRow(
                        title: "Tương phản",
                        valueText: "\(Int((current.contrast * 100).rounded()))%",
                        value: Binding(
                            get: { current.contrast },
                            set: { v in mutateDraftPreset { $0.contrast = v } }
                        ),
                        range: 0.55...1.65,
                        step: 0.02
                    )

                    colorSliderRow(
                        title: "Bão hòa",
                        valueText: "\(Int((current.saturation * 100).rounded()))%",
                        value: Binding(
                            get: { current.saturation },
                            set: { v in mutateDraftPreset { $0.saturation = v } }
                        ),
                        range: 0.0...2.0,
                        step: 0.02
                    )

                    colorSliderRow(
                        title: "Gamma",
                        valueText: String(format: "%.2f", current.gamma),
                        value: Binding(
                            get: { current.gamma },
                            set: { v in mutateDraftPreset { $0.gamma = v } }
                        ),
                        range: 0.40...2.20,
                        step: 0.02
                    )

                    colorSliderRow(
                        title: "Phơi sáng (Exposure)",
                        valueText: String(format: "%+.2f EV", current.exposure),
                        value: Binding(
                            get: { current.exposure },
                            set: { v in mutateDraftPreset { $0.exposure = v } }
                        ),
                        range: -1.0...1.0,
                        step: 0.04
                    )

                    colorSliderRow(
                        title: "Nhiệt độ màu",
                        valueText: String(format: "%+.0f", current.warmth * 100),
                        value: Binding(
                            get: { current.warmth },
                            set: { v in mutateDraftPreset { $0.warmth = v } }
                        ),
                        range: -1.0...1.0,
                        step: 0.04
                    )

                    colorSliderRow(
                        title: "Sắc độ",
                        valueText: String(format: "%+.0f°", current.hueShift),
                        value: Binding(
                            get: { current.hueShift },
                            set: { v in mutateDraftPreset { $0.hueShift = v } }
                        ),
                        range: -45.0...45.0,
                        step: 1.0
                    )

                    colorSliderRow(
                        title: "Độ nét (Sharpen)",
                        valueText: "\(Int((current.sharpen * 100).rounded()))%",
                        value: Binding(
                            get: { current.sharpen },
                            set: { v in mutateDraftPreset { $0.sharpen = v } }
                        ),
                        range: 0.0...1.0,
                        step: 0.02
                    )

                    colorSliderRow(
                        title: "Viền tối",
                        valueText: "\(Int((current.vignette * 100).rounded()))%",
                        value: Binding(
                            get: { current.vignette },
                            set: { v in mutateDraftPreset { $0.vignette = v } }
                        ),
                        range: 0.0...0.65,
                        step: 0.02
                    )

                    HStack {
                        Toggle("Ánh màu", isOn: $colorTintEnabled)
                            .font(.caption.weight(.medium))
                            .tint(app.theme.filledAccentColor)
                            .compatOnChange(of: colorTintEnabled) { _, on in
                                mutateDraftPreset {
                                    $0.tintHex = on ? colorTintPicker.toHexString() : nil
                                    $0.tintStrength = on ? max($0.tintStrength, 0.12) : 0.0
                                }
                            }
                        if colorTintEnabled {
                            ColorPicker("", selection: $colorTintPicker, supportsOpacity: false)
                                .labelsHidden()
                                .compatOnChange(of: colorTintPicker) { _, newColor in
                                    mutateDraftPreset {
                                        $0.tintHex = newColor.toHexString()
                                        $0.tintStrength = max($0.tintStrength, 0.10)
                                    }
                                }
                        }
                    }

                    if colorTintEnabled {
                        colorSliderRow(
                            title: "Cường độ ánh màu",
                            valueText: "\(Int((current.tintStrength * 100).rounded()))%",
                            value: Binding(
                                get: { current.tintStrength },
                                set: { v in mutateDraftPreset { $0.tintStrength = v } }
                            ),
                            range: 0.0...0.35,
                            step: 0.01
                        )
                    }

                    Button {
                        HapticTap.success()
                        var toSave = liveDraftColorPreset ?? current
                        if toSave.isBuiltIn {
                            toSave.id = "custom.\(UUID().uuidString)"
                            toSave.isBuiltIn = false
                            toSave.symbol = "wand.and.stars"
                            if toSave.name == "Gốc" { toSave.name = "Màu #\(app.cinemaCustomColorPresets.count + 1)" }
                        }
                        app.upsertCinemaColorPreset(toSave)
                        app.assignCinemaColorPreset(presetID: toSave.id, forSeriesKey: activeSeriesKey, applyGlobally: !colorAttachPerMovie)
                        syncLiveColorPreset(toSave)
                        app.showHUD("Đã lưu: \(toSave.name)")
                    } label: {
                        Label("Lưu bộ lọc", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(MeineButtonStyle(.primary))
                }
                .padding(14)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))
            }
        }
        .onDisappear {
            liveDraftColorPreset = nil
            host.configureColorPreset(app.effectiveCinemaColorPreset(forSeriesKey: activeSeriesKey))
        }
    }

    private func mutateDraftPreset(_ transform: (inout CinemaColorPreset) -> Void) {
        var copy = liveDraftColorPreset ?? app.effectiveCinemaColorPreset(forSeriesKey: activeSeriesKey)
        if copy.isBuiltIn {
            let baseName = copy.name
            copy.id = "custom.\(UUID().uuidString)"
            copy.isBuiltIn = false
            copy.symbol = "wand.and.stars"
            copy.name = "\(baseName) (Tùy chỉnh)"
        }
        transform(&copy)
        syncLiveColorPreset(copy)
    }

    private func colorSliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                Spacer()
                Text(valueText)
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(app.theme.filledAccentColor)
            }
            Slider(value: value, in: range, step: step)
                .tint(app.theme.filledAccentColor)
        }
    }

    // MARK: - Gestures (True 24pt Edge Passthrough + >60° Vertical Lock + Non-Cumulative Drag)

    private func gestureCatcher(in size: CGSize) -> some View {
        CinemaTouchGestureSurface(
            edgeDeadzone: EdgeDeadzone.margin,
            bottomDeadzone: 96,
            onSingleTap: {
                if isHoldSpeedActive {
                    deactivateHoldToSpeedIfNeeded()
                    return
                }
                if scrubOverlay.label != nil || gestureMeter != nil {
                    clearScrub()
                    gestureMeter = nil
                }
                HapticTap.light()
                let nextVisible = !chrome
                hideWork?.cancel()
                hideWork = nil
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                    chrome = nextVisible
                }
                if nextVisible {
                    armHide()
                }
            },
            onHoldSpeedChanged: { holding in
                if holding {
                    activateHoldToSpeed()
                } else {
                    deactivateHoldToSpeedIfNeeded()
                }
            },
            onPanChanged: { startLocation, translation in
                guard hasActivePlaybackSurface, !isHoldSpeedActive else { return }
                let globalX = startLocation.x
                guard globalX >= EdgeDeadzone.margin,
                      globalX <= size.width - EdgeDeadzone.margin,
                      startLocation.y <= size.height - 96 else { return }
                let dx = translation.x
                let dy = translation.y
                if EdgeDeadzone.isVerticalLock(dx: dx, dy: dy) {
                    if EdgeDeadzone.brightnessZone(width: size.width).contains(globalX) {
                        if dragStartBrightness == nil {
                            let current = UIApplication.shared.connectedScenes
                                .compactMap { $0 as? UIWindowScene }
                                .first
                                .map { Double($0.screen.brightness) } ?? brightnessLevel
                            dragStartBrightness = current
                        }
                        adjustBrightness(from: dragStartBrightness ?? brightnessLevel, dy: dy, height: size.height)
                    } else if EdgeDeadzone.volumeZone(width: size.width).contains(globalX) {
                        if dragStartVolume == nil {
                            dragStartVolume = volume
                        }
                        adjustVolume(from: dragStartVolume ?? volume, dy: dy, height: size.height)
                    }
                } else if !isLiveChannel && abs(dx) >= abs(dy) {
                    if dragStartSeconds == nil {
                        dragStartSeconds = clock.seconds
                        hideWork?.cancel()
                        hideWork = nil
                    }
                    let base = dragStartSeconds ?? clock.seconds
                    let span = max(clock.length, 30)
                    let preview = min(max(base + Double(dx / max(size.width, 1)) * span * 0.4, 0), max(clock.length, 0))
                    scrubOverlay.target = preview
                    scrubOverlay.label = TimeCodes.format(preview)
                    requestThumbnail(at: preview)
                }
            },
            onPanEnded: { startLocation in
                gestureMeter = nil
                dragStartBrightness = nil
                dragStartVolume = nil
                dragStartSeconds = nil
                if isHoldSpeedActive {
                    clearScrub()
                    return
                }
                let globalX = startLocation.x
                guard hasActivePlaybackSurface,
                      globalX >= EdgeDeadzone.margin,
                      globalX <= size.width - EdgeDeadzone.margin,
                      startLocation.y <= size.height - 96 else {
                    clearScrub()
                    return
                }
                if !isLiveChannel, let target = scrubOverlay.target {
                    quickSeekDebounceTask?.cancel()
                    quickSeekDebounceTask = nil
                    handleManualSeekForSkipFlags(target: target)
                    app.cinemaSession.pendingSeekTarget = target
                    app.cinemaSession.pendingSeekDeadline = Date().addingTimeInterval(3.5)
                    host.seek(to: target)
                    clock.seconds = target
                    subtitleTTS.handleSeek()
                }
                clearScrub()
            }
        )
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(playbackErrorMessage == nil)
    }

    private func activateHoldToSpeed() {
        guard !isLiveChannel,
              !isHoldSpeedActive,
              hasActivePlaybackSurface,
              playbackErrorMessage == nil,
              dragStartBrightness == nil,
              dragStartVolume == nil,
              dragStartSeconds == nil,
              scrubOverlay.label == nil else {
            return
        }
        let target = min(max(app.cinemaDefaults.holdToSpeedRate, 1.25), 4.0)
        preHoldPlaybackRate = playbackRate
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
            isHoldSpeedActive = true
        }
        if !host.isPlaying {
            host.play()
        }
        host.setRate(target)
        HapticTap.light()
    }

    private func deactivateHoldToSpeedIfNeeded() {
        guard isHoldSpeedActive || preHoldPlaybackRate != nil else { return }
        let restore = preHoldPlaybackRate ?? playbackRate
        preHoldPlaybackRate = nil
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
            isHoldSpeedActive = false
        }
        host.setRate(isLiveChannel ? 1.0 : restore)
    }

    private func clearScrub() {
        scrubOverlay.clear()
        if chrome { armHide() }
    }

    private func requestThumbnail(at targetSeconds: Double) {
        guard !host.usingVLC && !host.usingWebPlayer else { return }
        if let warm = host.cachedThumbnail(near: targetSeconds, duration: clock.length) {
            scrubOverlay.thumbnail = warm
        }
        guard abs(targetSeconds - scrubOverlay.lastThumbRequestSecond) >= 1.5 || scrubOverlay.thumbnail == nil else { return }
        scrubOverlay.pendingSeconds = targetSeconds
        guard scrubOverlay.pumpTask == nil else { return }
        scrubOverlay.pumpTask = Task { @MainActor in
            defer { scrubOverlay.pumpTask = nil }
            while !Task.isCancelled, let sec = scrubOverlay.pendingSeconds, scrubOverlay.label != nil {
                scrubOverlay.pendingSeconds = nil
                scrubOverlay.lastThumbRequestSecond = sec
                if let img = await host.generateThumbnail(at: sec, duration: clock.length),
                   !Task.isCancelled,
                   scrubOverlay.label != nil {
                    scrubOverlay.thumbnail = img
                }
                if scrubOverlay.pendingSeconds != nil {
                    try? await Task.sleep(nanoseconds: 16_000_000)
                }
            }
        }
    }

    // MARK: - Playback Lifecycle & Failover

    private var playURL: URL? {
        if cachedResolvedPlayURLItemID == activeItem.id, let cachedResolvedPlayURL {
            return cachedResolvedPlayURL
        }
        if app.cinemaSession.activeItem?.id == activeItem.id, let sessURL = app.cinemaSession.activeResolvedURL {
            return sessURL
        }
        if let offline = app.downloads.localMediaURL(sourceID: sourceID, itemID: activeItem.id) {
            return offline
        }
        return MediaLocator.url(for: activeItem.streamURL ?? "")
    }

    private var activeCues: [SubtitleCue] {
        importedCues.isEmpty ? cues : importedCues
    }

    /// O(log N) binary search over chronologically sorted subtitle cues — zero O(N) scanning at 4Hz.
    private func currentCue(at time: Double) -> SubtitleCue? {
        Self.lookupCue(in: activeCues, at: time - cueTimeOffsetSeconds)
    }

    /// O(log N) binary search over independent secondary subtitle cues with independent delay offset.
    private func currentSecondaryCue(at time: Double) -> SubtitleCue? {
        Self.lookupCue(in: secondaryCues, at: time - secondaryCueTimeOffsetSeconds)
    }

    private func startLiveHardsubOCR() {
        bindLiveSTTContext()
        hardsubOCR.targetLanguage = subtitleTranslator.targetLanguage
        if cueVerticalOffsetPercent < 16 {
            // Automatically lift translated overlay slightly above burned-in hardsubs when at bottom default
            cueVerticalOffsetPercent = 22
        }
        let mediaKey = "\(sourceID.rawValue)::\(activeItem.id)"
        hardsubOCR.startLive(
            playerProvider: { host.player },
            usingVLC: { host.usingVLC },
            vlcDrawable: { app.cinemaSession.vlcDrawableView },
            currentTime: { clock.seconds },
            isPlaying: { host.isPlaying },
            playbackRate: { Double(playbackRate) },
            isScrubbing: { clock.isSliderScrubbing },
            lookaheadStreamProvider: {
                let activeAssetURL = (host.player.currentItem?.asset as? AVURLAsset)?.url ?? playURL
                let hdrs = (cachedResolvedPlayURL ?? playURL).map { CloudHTTPAuthRegistry.shared.headers(for: $0) } ?? [:]
                return (url: activeAssetURL, headers: hdrs, allowLookahead: !isLiveChannel)
            },
            aiConfigProvider: { await app.ensureFreshActiveAIConfig() },
            onCueDiscovered: { discoveredCue, translatedText in
                let targetID: Int
                if let idx = importedCues.firstIndex(where: { $0.id == discoveredCue.id }) {
                    importedCues[idx] = discoveredCue
                    targetID = discoveredCue.id
                } else if let dupIdx = importedCues.firstIndex(where: {
                    abs($0.start - discoveredCue.start) < 1.1
                        && HardsubOCRHelper.textSimilarity($0.text, discoveredCue.text) >= 0.80
                }) {
                    let existing = importedCues[dupIdx]
                    importedCues[dupIdx] = SubtitleCue(
                        id: existing.id,
                        start: min(existing.start, discoveredCue.start),
                        end: max(existing.end, discoveredCue.end),
                        text: discoveredCue.text.count > existing.text.count ? discoveredCue.text : existing.text
                    )
                    targetID = existing.id
                } else {
                    importedCues.append(discoveredCue)
                    importedCues.sort { $0.start < $1.start }
                    targetID = discoveredCue.id
                }
                if let translatedText, !translatedText.isEmpty {
                    subtitleTranslator.translatedByCueID[targetID] = translatedText
                }
                SubtitleEditStore.scheduleDebouncedSave(
                    mediaKey: mediaKey,
                    cues: importedCues,
                    translatedByCueID: subtitleTranslator.translatedByCueID
                )
            }
        )
        app.showHUD("Đang quét Hardsub 4.5Hz + AI…")
    }

    private func startBatchHardsubSRTExtraction() {
        guard let asset = host.player.currentItem?.asset else {
            if host.usingVLC, let rawURL = playURL {
                let direct = CloudStreamResourceLoader.decodeOriginalURL(from: rawURL) ?? rawURL
                let asset = AVURLAsset(url: direct)
                let dur = clock.length > 2 ? clock.length : (activeItem.duration ?? 0)
                runBatchHardsubExtraction(asset: asset, duration: dur)
                return
            }
            app.showHUD("Chờ video tải xong rồi thử lại.")
            return
        }
        let dur = clock.length > 2 ? clock.length : (activeItem.duration ?? 0)
        runBatchHardsubExtraction(asset: asset, duration: dur)
    }

    private func runBatchHardsubExtraction(asset: AVAsset, duration: Double) {
        let mediaKey = "\(sourceID.rawValue)::\(activeItem.id)"
        hardsubOCR.startBatchExtraction(asset: asset, duration: duration, stepSeconds: 1.2) { extracted in
            let cleaned = SubtitleEditStore.renumberAndSort(cues: extracted, translatedByCueID: [:])
            importedCues = cleaned.cues
            subtitleTranslator.translatedByCueID = cleaned.translatedByCueID
            SubtitleEditStore.save(mediaKey: mediaKey, cues: cleaned.cues, translatedByCueID: [:])
            syncSubtitleTranslator()
            app.showHUD("Đã tạo \(cleaned.cues.count) câu SRT")
        }
    }

    private func seriesKey(for target: CatalogItem) -> String {
        if let sid = target.seriesID, !sid.isEmpty {
            return "\(sourceID.rawValue)::\(sid)"
        }
        return "\(sourceID.rawValue)::\(target.id)"
    }

    private var seriesSkipKey: String {
        seriesKey(for: activeItem)
    }

    private var activeSeriesKey: String { seriesSkipKey }
    private var activeItemPersistenceKey: String { "\(sourceID.rawValue)::\(activeItem.id)" }

    /// Non-clobbering merge of higher-priority skip markers (`manual`) with lower-priority markers (`auto`).
    /// Higher-priority markers ALWAYS win without overwriting user preferences, and `outroEnd` is preserved for post-credits scenes.
    static func mergeSkipMarkers(manual: SeriesSkipMarkers?, auto: SeriesSkipMarkers?) -> SeriesSkipMarkers? {
        if let manual {
            var combined = manual
            if combined.introStart == nil && combined.introEnd == nil, let a = auto, a.hasIntroRange {
                combined.introStart = a.introStart
                combined.introEnd = a.introEnd
            }
            if !combined.hasOutroMarker, let a = auto, a.hasOutroMarker {
                combined.outroOffsetFromEnd = a.outroOffsetFromEnd
                combined.outroStart = a.outroStart
                combined.outroEnd = a.outroEnd
            } else if combined.outroEnd == nil, let aEnd = auto?.outroEnd {
                combined.outroEnd = aEnd
            }
            return combined
        }
        return auto
    }

    private func applySourceSkipMarkerSpan(_ span: SourceSkipMarkerSpan) {
        guard !span.isEmpty else { return }
        if var existing = sourceProvidedSkipSpan {
            if existing.introEnd == nil, let ie = span.introEnd {
                existing.introStart = span.introStart ?? 0
                existing.introEnd = ie
            }
            if existing.outroStart == nil, let os = span.outroStart {
                existing.outroStart = os
                if existing.outroEnd == nil {
                    existing.outroEnd = span.outroEnd
                }
            } else if existing.outroEnd == nil, let oe = span.outroEnd {
                existing.outroEnd = oe
            }
            sourceProvidedSkipSpan = existing
        } else {
            sourceProvidedSkipSpan = span
        }
    }

    private var sourceSkipMarkers: SeriesSkipMarkers? {
        let span: SourceSkipMarkerSpan? = {
            if let s = sourceProvidedSkipSpan, !s.isEmpty { return s }
            if activeItem.introEnd != nil || activeItem.outroStart != nil {
                return SourceSkipMarkerSpan(
                    introStart: activeItem.introStart,
                    introEnd: activeItem.introEnd,
                    outroStart: activeItem.outroStart,
                    outroEnd: activeItem.outroEnd
                )
            }
            return nil
        }()
        guard let span, !span.isEmpty else { return nil }
        let dur = clock.length
        let introS: Double? = (span.introEnd != nil) ? max(0, span.introStart ?? 0) : nil
        let introE: Double? = span.introEnd
        var outroOffset: Double? = nil
        if let os = span.outroStart, os > 0, dur > os + 5 {
            outroOffset = dur - os
        }
        return SeriesSkipMarkers(
            seriesKey: seriesSkipKey,
            introStart: introS,
            introEnd: introE,
            outroOffsetFromEnd: outroOffset,
            outroStart: span.outroStart,
            outroEnd: span.outroEnd,
            autoSkipIntro: false,
            autoNextOnOutro: false
        )
    }

    private var activeSkipMarkers: SeriesSkipMarkers? {
        // Strict priority order: User manual `SkipProfileStore` > Source / HLS DATERANGE / Chapters > AniSkip v2
        let sourceAndAuto = Self.mergeSkipMarkers(manual: sourceSkipMarkers, auto: autoDetectedSkipMarkers)
        return Self.mergeSkipMarkers(manual: app.skipMarkers(for: seriesSkipKey), auto: sourceAndAuto)
    }

    private func alternateSkipQueryTitle(for target: CatalogItem) -> String? {
        let primary = (target.seriesTitle ?? target.title).trimmingCharacters(in: .whitespacesAndNewlines)
        var candidates: [String] = []
        let sub = target.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sub.isEmpty {
            candidates.append(sub)
        }
        if let sid = target.seriesID, !sid.isEmpty {
            for sibling in app.itemsForSeries(sid, sourceID: sourceID).prefix(4) {
                let s = sibling.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.isEmpty {
                    candidates.append(s)
                }
            }
        }
        for raw in candidates {
            let parts = raw.components(separatedBy: CharacterSet(charactersIn: "·|•/"))
            for part in parts {
                let cleaned = RealSkipDetector.cleanAnimeQuery(from: part)
                if cleaned.count >= 2 && cleaned.caseInsensitiveCompare(primary) != .orderedSame {
                    let lower = cleaned.lowercased()
                    if lower != "vietsub" && lower != "thuyết minh" && lower != "lồng tiếng" && lower != "full" && lower != "hd" {
                        return cleaned
                    }
                }
            }
        }
        return nil
    }

    private func triggerRealSkipDetectionIfNeeded(for target: CatalogItem, duration: Double) {
        guard duration > 30 else { return }
        skipDetectAttemptedItemID = target.id
        skipDetectTask?.cancel()
        let key = seriesSkipKey
        let manual = app.skipMarkers(for: key)
        let srcMarkers = sourceSkipMarkers
        let alreadyHasIntro = (manual?.hasIntroRange == true) || (srcMarkers?.hasIntroRange == true)
        let alreadyHasOutro = (manual?.hasOutroMarker == true) || (srcMarkers?.hasOutroMarker == true)
        if alreadyHasIntro && alreadyHasOutro {
            return
        }
        let targetID = target.id
        let epNum = RealSkipDetector.extractEpisodeNumber(from: target)
        let searchTitle = target.seriesTitle ?? target.title
        let altTitle = alternateSkipQueryTitle(for: target)
        skipDetectTask = Task { @MainActor in
            let chapters = await host.loadChapterSpans()
            guard !Task.isCancelled, activeItem.id == targetID else { return }
            var found = RealSkipDetector.markersFromChapters(chapters, duration: duration, seriesKey: key)

            let needIntro = !alreadyHasIntro && (found?.hasIntroRange != true)
            let needOutro = !alreadyHasOutro && (found?.hasOutroMarker != true)
            if (needIntro || needOutro), let ep = epNum {
                if let ani = await RealSkipDetector.fetchAniSkip(
                    title: searchTitle,
                    alternateQueryTitle: altTitle,
                    episode: ep,
                    duration: duration,
                    seriesKey: key
                ) {
                    guard !Task.isCancelled, activeItem.id == targetID else { return }
                    if var existing = found {
                        if !existing.hasIntroRange && ani.hasIntroRange {
                            existing.introStart = ani.introStart
                            existing.introEnd = ani.introEnd
                        }
                        if !existing.hasOutroMarker && ani.hasOutroMarker {
                            existing.outroOffsetFromEnd = ani.outroOffsetFromEnd
                            existing.outroStart = ani.outroStart
                            existing.outroEnd = ani.outroEnd
                        } else if existing.outroEnd == nil {
                            existing.outroEnd = ani.outroEnd
                        }
                        found = existing
                    } else {
                        found = ani
                    }
                }
            }
            if let found, !Task.isCancelled, activeItem.id == targetID {
                autoDetectedSkipMarkers = found
            }
        }
    }

    private static func normalizedEpisodeMatchTitle(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
        s = s.replacingOccurrences(
            of: #"\[(?:vietsub|engsub|thuyet minh|long tieng|fhd|hd|1080p|720p)[^\]]*\]"#,
            with: " ",
            options: .regularExpression
        )
        s = s.replacingOccurrences(
            of: #"\((?:vietsub|engsub|thuyet minh|long tieng|fhd|hd|1080p|720p)[^\)]*\)"#,
            with: " ",
            options: .regularExpression
        )
        s = s.replacingOccurrences(
            of: #"#[a-z0-9_\- ]+$"#,
            with: " ",
            options: .regularExpression
        )
        let tokens = s.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return tokens.joined(separator: " ")
    }

    private static func isStandaloneFullTitle(_ normalized: String) -> Bool {
        switch normalized {
        case "full", "hd", "fhd", "full hd", "phim le", "movie", "ban full", "tap full",
             "1080p", "720p", "4k", "2160p", "480p", "cam", "hdcam", "vietsub", "thuyet minh", "long tieng":
            return true
        default:
            return false
        }
    }

    private static func isTrailerOrPreviewTitle(_ normalized: String) -> Bool {
        normalized.contains("trailer")
            || normalized.contains("preview")
            || normalized.contains("teaser")
            || normalized.contains("behind")
    }

    /// Matches the exact same episode across sibling language/server editions (`#Vietsub` <-> `#Thuyết minh`),
    /// requiring an exact episode number match (when either side has an episode number) or normalized episode title match —
    /// NEVER falling back by array index (`Tập 1` -> `Tập 5`)!
    private var exactSiblingEditionMatches: [(edition: String, item: CatalogItem)] {
        guard let series = activeItem.seriesID, !series.isEmpty else { return [] }
        let rows = app.itemsForSeries(series, sourceID: sourceID)
        let editions = AppModel.distinctEditions(in: rows)
        guard editions.count > 1 else { return [] }

        let activeExplicitEp = activeItem.episode
        let activeResolvedEp = activeExplicitEp ?? RealSkipDetector.extractEpisodeNumber(from: activeItem)
        let activeSeason = activeItem.season
        let activeNormTitle = Self.normalizedEpisodeMatchTitle(activeItem.title)
        let activeIsTrailer = Self.isTrailerOrPreviewTitle(activeNormTitle)
        let activeIsStandaloneFull = (activeResolvedEp == nil) && !activeIsTrailer && Self.isStandaloneFullTitle(activeNormTitle)
        let activeEditionRows = rows.filter {
            ($0.edition ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == (activeItem.edition ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let activeIsSingleMovieRow = (activeResolvedEp == nil) && !activeIsTrailer && activeEditionRows.count == 1

        var matches: [(edition: String, item: CatalogItem)] = []
        for ed in editions {
            let edItems = rows.filter {
                ($0.edition ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == ed
            }
            guard !edItems.isEmpty else { continue }
            if let same = edItems.first(where: { $0.id == activeItem.id }) {
                matches.append((edition: ed, item: same))
                continue
            }

            var matchedCandidate: CatalogItem? = nil
            if let targetEp = activeResolvedEp {
                matchedCandidate = edItems.first { cand in
                    if let s1 = activeSeason, let s2 = cand.season, s1 != s2 {
                        return false
                    }
                    if let e1 = activeExplicitEp, let e2 = cand.episode {
                        return e1 == e2
                    }
                    let candEp = cand.episode ?? RealSkipDetector.extractEpisodeNumber(from: cand)
                    return candEp == targetEp
                }
            } else {
                let candidateIsSingleMovieRow = edItems.count == 1
                matchedCandidate = edItems.first { cand in
                    if let s1 = activeSeason, let s2 = cand.season, s1 != s2 {
                        return false
                    }
                    let candEp = cand.episode ?? RealSkipDetector.extractEpisodeNumber(from: cand)
                    guard candEp == nil else { return false }
                    let candNorm = Self.normalizedEpisodeMatchTitle(cand.title)
                    let candIsTrailer = Self.isTrailerOrPreviewTitle(candNorm)
                    if !activeNormTitle.isEmpty && candNorm == activeNormTitle {
                        return true
                    }
                    if !candIsTrailer && activeIsStandaloneFull && Self.isStandaloneFullTitle(candNorm) {
                        return true
                    }
                    if !candIsTrailer && activeIsSingleMovieRow && candidateIsSingleMovieRow {
                        return true
                    }
                    return false
                }
            }

            if let matchedCandidate {
                matches.append((edition: ed, item: matchedCandidate))
            }
        }
        return matches
    }

    private var siblingEditionMatches: [(edition: String, item: CatalogItem)] {
        exactSiblingEditionMatches
    }

    private func switchToEdition(_ target: CatalogItem, label: String) {
        let resumeMark = clock.seconds > 1 ? clock.seconds : nil
        persist()
        triedEditionItemIDs.removeAll()
        activeItem = target
        cachedNextEpisode = computeNextEpisode(for: target)
        cachedNextEpisodeSourceItemID = target.id
        app.showHUD("Đã chuyển sang bản \(label)")
        boot(for: target, resumeAt: resumeMark)
    }

    private func switchToManualMirror(_ rawMirror: String, index: Int) async {
        let resumeSec = clock.seconds
        let gen = bootGeneration
        var mirrorURL: URL?
        var mirrorMimeType: String? = nil
        if VaxUpstreamEngine.isVideoScheme(rawMirror) {
            if let resolvedMirror = await VaxUpstreamEngine.resolveVideoStreamWithSubtitles(
                videoSchemeURL: rawMirror,
                mirrors: [],
                allowWebViewSniff: true
            ) {
                guard bootGeneration == gen else { return }
                if let sm = resolvedMirror.skipMarkers, !sm.isEmpty {
                    applySourceSkipMarkerSpan(sm)
                }
                let mirrorRef = resolvedMirror.headers["Referer"] ?? resolvedMirror.headers["referer"]
                if !resolvedMirror.subtitles.isEmpty {
                    applyResolvedExternalSubtitles(
                        resolvedMirror.subtitles,
                        targetID: activeItem.id,
                        generation: gen,
                        fallbackReferer: mirrorRef
                    )
                }
                if !resolvedMirror.webCandidates.isEmpty {
                    webPlayerCandidates = resolvedMirror.webCandidates
                    activeWebCandidateIndex = 0
                }
                if (resolvedMirror.prefersWebView || resolvedMirror.streamURL.isEmpty), !resolvedMirror.webCandidates.isEmpty {
                    activateWebPlayerFallback(reasonHUD: "Đã chuyển luồng dự phòng #\(index + 1) (Web)")
                    return
                }
                if let parsedURL = MediaLocator.url(for: resolvedMirror.streamURL) {
                    if !resolvedMirror.headers.isEmpty {
                        if let h = parsedURL.host {
                            CloudHTTPAuthRegistry.shared.register(
                                host: h,
                                headers: resolvedMirror.headers,
                                allowHTTP: parsedURL.scheme?.lowercased() == "http",
                                sourceID: sourceID.rawValue
                            )
                        }
                        CloudHTTPAuthRegistry.shared.register(
                            urlPrefix: resolvedMirror.streamURL,
                            headers: resolvedMirror.headers,
                            sourceID: sourceID.rawValue
                        )
                    }
                    mirrorURL = parsedURL
                    mirrorMimeType = resolvedMirror.mimeType
                }
            }
        } else if rawMirror.hasPrefix("vbook://chap|") || VBookUpstreamEngine.isTrackScheme(rawMirror) {
            if let resolvedVBook = await VBookUpstreamEngine.resolvePlayableTrackDetailed(detailSchemeURL: rawMirror) {
                guard bootGeneration == gen else { return }
                if let sm = resolvedVBook.skipMarkers, !sm.isEmpty {
                    applySourceSkipMarkerSpan(sm)
                }
                let vbookRef = resolvedVBook.headers["Referer"] ?? resolvedVBook.headers["referer"]
                if !resolvedVBook.subtitles.isEmpty {
                    applyResolvedExternalSubtitles(
                        Self.vaxTracks(fromVBookSubtitles: resolvedVBook.subtitles),
                        targetID: activeItem.id,
                        generation: gen,
                        fallbackReferer: vbookRef
                    )
                }
                if !resolvedVBook.webCandidates.isEmpty && (resolvedVBook.prefersWebView || resolvedVBook.streamURL == nil) {
                    webPlayerCandidates = resolvedVBook.webCandidates
                    activeWebCandidateIndex = 0
                    activateWebPlayerFallback(reasonHUD: "Đã chuyển luồng dự phòng #\(index + 1) (Web)")
                    return
                }
                if let rawStream = resolvedVBook.streamURL, let parsedURL = MediaLocator.url(for: rawStream) {
                    if !resolvedVBook.headers.isEmpty {
                        if let h = parsedURL.host {
                            CloudHTTPAuthRegistry.shared.register(
                                host: h,
                                headers: resolvedVBook.headers,
                                allowHTTP: parsedURL.scheme?.lowercased() == "http",
                                sourceID: sourceID.rawValue
                            )
                        }
                        CloudHTTPAuthRegistry.shared.register(
                            urlPrefix: rawStream,
                            headers: resolvedVBook.headers,
                            sourceID: sourceID.rawValue
                        )
                    }
                    mirrorURL = parsedURL
                }
            }
        } else {
            mirrorURL = MediaLocator.url(for: rawMirror)
        }
        guard bootGeneration == gen, let validMirror = mirrorURL else {
            app.showHUD("Không mở được luồng dự phòng #\(index + 1)")
            return
        }
        usingWebPlayer = false
        playbackErrorMessage = nil
        activeMirrorIndex = index + 1
        let mirrorIsAbyss = AbyssHydraxStreamEngine.isAbyssScheme(validMirror)
        let mirrorIsHLS = !mirrorIsAbyss && (
            HLSAdCleaner.isHLSURL(validMirror)
            || MeineHLSResourceLoader.isCustomHLSScheme(validMirror)
            || (mirrorMimeType?.lowercased().contains("mpegurl") ?? false)
        )
        let mirrorNeedsVLC = !mirrorIsAbyss && (
            effectiveEngineMode == .ffmpegVLC
            || (effectiveEngineMode == .auto && CinemaFormatSupport.requiresExtendedDecoder(validMirror, badge: activeItem.badge, contentType: mirrorMimeType))
        )
        let loadURL: URL
        if mirrorNeedsVLC {
            let prep = await prepareVLCURL(from: validMirror, filenameHint: activeItem.title, badgeHint: activeItem.badge)
            guard bootGeneration == gen else { return }
            loadURL = prep.url
        } else if !mirrorIsAbyss
            && !mirrorIsHLS
            && !MeineHLSResourceLoader.isCustomHLSScheme(validMirror)
            && CloudStreamResourceLoader.shouldUseResourceLoader(for: validMirror, isLive: false, isHLS: false) {
            loadURL = await prepareCinemaAVURL(from: validMirror, filenameHint: activeItem.title, badgeHint: activeItem.badge)
            guard bootGeneration == gen else { return }
        } else {
            loadURL = validMirror
        }
        cachedResolvedPlayURLItemID = activeItem.id
        cachedResolvedPlayURL = validMirror
        cachedResolvedContentType = mirrorMimeType
        host.load(
            url: loadURL,
            preferVLC: mirrorNeedsVLC,
            isLive: false,
            badge: activeItem.badge,
            contentType: mirrorMimeType,
            isDriveStream: false,
            startTime: mirrorNeedsVLC && resumeSec > 1 ? resumeSec : nil,
            cleanHLSAds: app.cinemaHLSAdBlockEnabled
        )
        host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
        if !mirrorNeedsVLC && resumeSec > 1 { host.seek(to: resumeSec) }
        host.play()
        app.showHUD("Đã chuyển luồng dự phòng #\(index + 1)")
    }

    private var nextEpisode: CatalogItem? {
        if cachedNextEpisodeSourceItemID == activeItem.id {
            return cachedNextEpisode
        }
        return computeNextEpisode(for: activeItem)
    }

    private func computeNextEpisode(for target: CatalogItem) -> CatalogItem? {
        let allEpisodes: [CatalogItem] = {
            if let series = target.seriesID, !series.isEmpty {
                let bySeries = app.itemsForSeries(series, sourceID: sourceID)
                if bySeries.count > 1 { return bySeries }
            }
            return app.hydratedEpisodes(forSeriesID: target.id, sourceID: sourceID)
        }()
        guard allEpisodes.count > 1 else { return nil }
        let rows = AppModel.episodesInSameEdition(as: target, in: allEpisodes)
        guard let idx = episodeIndex(of: target, in: rows) else { return nil }
        let next = idx + 1
        return rows.indices.contains(next) ? rows[next] : nil
    }

    private func captureIntroStart() {
        let startSec = max(0, clock.seconds)
        var m = app.skipMarkers(for: seriesSkipKey) ?? SeriesSkipMarkers(seriesKey: seriesSkipKey)
        m.introStart = startSec
        if let end = m.introEnd, end <= startSec + 1.5 {
            m.introEnd = nil
        }
        smartSkipEnabled = true
        app.cinemaDefaults.smartSkipEnabled = true
        didSkipIntroForEpisode = false
        introSkipCancelledForEpisode = false
        app.saveSkipMarkers(m)
        app.showHUD("Đã khóa đầu Intro tại \(TimeCodes.format(startSec))")
    }

    private func captureIntroEnd() {
        let endSec = max(2, clock.seconds)
        var m = app.skipMarkers(for: seriesSkipKey) ?? SeriesSkipMarkers(seriesKey: seriesSkipKey)
        if let existingStart = m.introStart, existingStart >= endSec - 1 {
            app.showHUD("Hết Intro (\(TimeCodes.format(endSec))) phải lớn hơn đầu Intro (\(TimeCodes.format(existingStart))) ít nhất 2 giây")
            return
        }
        if m.introStart == nil {
            m.introStart = 0
        }
        m.introEnd = endSec
        smartSkipEnabled = true
        app.cinemaDefaults.smartSkipEnabled = true
        didSkipIntroForEpisode = false
        introSkipCancelledForEpisode = false
        app.saveSkipMarkers(m)
        app.showHUD("Đã lưu mốc Intro (\(TimeCodes.format(m.introStart ?? 0)) → \(TimeCodes.format(endSec))) cho cả bộ phim")
    }

    private func captureOutroStart() {
        let sec = max(1, clock.seconds)
        let dur = clock.length > 10 ? clock.length : (activeItem.duration ?? 0)
        var m = app.skipMarkers(for: seriesSkipKey) ?? SeriesSkipMarkers(seriesKey: seriesSkipKey)
        if dur > sec + 5 {
            let remaining = dur - sec
            m.outroOffsetFromEnd = remaining
            m.outroStart = nil
            app.showHUD("Đã lưu mốc Outro (-\(TimeCodes.format(remaining)) cuối tập · từ \(TimeCodes.format(sec)))")
        } else if dur > 10 && dur <= sec + 5 {
            app.showHUD("Mốc Outro cần cách cuối tập ít nhất 5 giây")
            return
        } else {
            // Duration hasn't resolved yet: lock exact timestamp instead of saving a bogus -10s offset!
            m.outroStart = sec
            m.outroOffsetFromEnd = nil
            app.showHUD("Đã khóa mốc Outro từ \(TimeCodes.format(sec))")
        }
        smartSkipEnabled = true
        app.cinemaDefaults.smartSkipEnabled = true
        outroSkipCancelledForEpisode = false
        app.saveSkipMarkers(m)
    }

    private func saveManualSkipMarkers(
        introStart: Double?,
        introEnd: Double?,
        outroOffsetFromEnd: Double?,
        outroStart: Double?
    ) {
        var m = app.skipMarkers(for: seriesSkipKey) ?? SeriesSkipMarkers(seriesKey: seriesSkipKey)
        m.introStart = introStart
        m.introEnd = introEnd
        if let offset = outroOffsetFromEnd, offset >= 5 {
            m.outroOffsetFromEnd = offset
            m.outroStart = nil
        } else if let fixed = outroStart, fixed > 0 {
            m.outroStart = fixed
            m.outroOffsetFromEnd = nil
        } else {
            m.outroOffsetFromEnd = nil
            m.outroStart = nil
        }
        smartSkipEnabled = true
        app.cinemaDefaults.smartSkipEnabled = true
        didSkipIntroForEpisode = false
        introSkipCancelledForEpisode = false
        outroSkipCancelledForEpisode = false
        introCountdownRemaining = nil
        outroCountdownRemaining = nil
        app.saveSkipMarkers(m)
        app.showHUD("Đã lưu mốc Intro / Outro thủ công cho cả bộ phim")
    }

    /// Updates episode skip guards cleanly whenever the user manually seeks/scrubs so re-testing markers always works
    /// while scrubbing deliberately into an Intro doesn't immediately eject the user!
    private func handleManualSeekForSkipFlags(target: Double) {
        introCountdownRemaining = nil
        outroCountdownRemaining = nil
        guard let markers = activeSkipMarkers else { return }
        if markers.hasIntroRange, let end = markers.introEnd {
            let start = max(0, markers.introStart ?? 0)
            if target < max(0, start - 0.5) {
                didSkipIntroForEpisode = false
                introSkipCancelledForEpisode = false
            } else if target >= start && target < end - 0.8 {
                // User deliberately scrubbed inside Intro — suppress auto-eject, keep manual button available if desired
                introSkipCancelledForEpisode = true
            }
        }
        if let outroStart = IntroOutroHint.resolvedOutroStart(duration: clock.length, markers: markers),
           target < max(0, outroStart - 5.0) {
            outroSkipCancelledForEpisode = false
        }
    }

    private func performQuickSeekDelta(_ delta: Double) {
        let base = app.cinemaSession.pendingSeekTarget ?? clock.seconds
        let upper = clock.length > 1 ? clock.length : max(base + max(0, delta), 1)
        let target = min(upper, max(0, base + delta))
        handleManualSeekForSkipFlags(target: target)
        clock.seconds = target
        app.cinemaSession.pendingSeekTarget = target
        app.cinemaSession.pendingSeekDeadline = Date().addingTimeInterval(3.5)
        subtitleTTS.handleSeek()
        armHide()

        quickSeekDebounceTask?.cancel()
        let isLocalFile = playURL?.isFileURL == true
        if isLocalFile {
            host.seek(to: target, tolerance: .zero)
            return
        }
        // Coalesce rapid ±10s taps over 160ms so 4 rapid taps fire ONE clean Range jump instead of 4 conflicting seeks!
        quickSeekDebounceTask = Task { @MainActor in
            try? await Task.compatSleep(milliseconds: 160)
            guard !Task.isCancelled else { return }
            host.seek(to: target, tolerance: CMTime(seconds: 2.5, preferredTimescale: 600))
            quickSeekDebounceTask = nil
        }
    }

    private func performSmoothSkip(to target: Double, label: String, undoable: Bool, isIntroSkip: Bool = false) {
        guard !isPerformingSmoothSkip else { return }
        quickSeekDebounceTask?.cancel()
        quickSeekDebounceTask = nil
        let clampedTarget = max(0, clock.length > 1 ? min(target, clock.length - 0.5) : target)
        let origin = clock.seconds
        isPerformingSmoothSkip = true
        if isIntroSkip {
            didSkipIntroForEpisode = true
        }
        introCountdownRemaining = nil
        clock.seconds = clampedTarget
        app.cinemaSession.pendingSeekTarget = clampedTarget
        app.cinemaSession.pendingSeekDeadline = Date().addingTimeInterval(4.0)
        subtitleTTS.handleSeek()

        Task {
            defer {
                host.setTransitionGain(1.0)
                isPerformingSmoothSkip = false
            }
            // Start exact-landing skip seek IMMEDIATELY while gently ducking audio to avoid pop
            host.setTransitionGain(0.15)
            await host.seekAsync(to: clampedTarget, exact: isIntroSkip)
            guard !Task.isCancelled else { return }
            clock.seconds = clampedTarget

            if undoable {
                skipUndoContext = (label: label, returnTo: origin, expiresAt: Date().addingTimeInterval(4.5))
            } else {
                app.showHUD(label)
            }

            if !reduceMotion {
                for g in [Float(0.45), 0.78, 1.0] {
                    guard !Task.isCancelled else { return }
                    host.setTransitionGain(g)
                    try? await Task.sleep(nanoseconds: 35_000_000)
                }
            } else {
                host.setTransitionGain(1.0)
            }
        }
    }

    private func smoothSwitchToEpisode(_ next: CatalogItem) {
        guard !isPerformingSmoothSkip else { return }
        isPerformingSmoothSkip = true
        Task {
            defer {
                host.setTransitionGain(1.0)
                isPerformingSmoothSkip = false
            }
            if !reduceMotion {
                for g in [Float(0.65), 0.30, 0.04] {
                    guard !Task.isCancelled else { return }
                    host.setTransitionGain(g)
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }
            }
            guard !Task.isCancelled else { return }
            host.setTransitionGain(1.0)
            switchToEpisode(next)
        }
    }

    private func syncSubtitleTranslator() {
        let key = "\(sourceID.rawValue)::\(activeItem.id)"
        subtitleTranslator.bind(
            mediaKey: key,
            seriesKey: activeSeriesKey,
            movieTitle: activeItem.title,
            cues: activeCues
        )
    }

    private func bindLiveSTTContext() {
        let title = activeItem.title
        let seriesKey = activeSeriesKey
        let provider: @MainActor () -> LiveSTTTranslationContext = { [app] in
            LiveSTTTranslationContext(
                movieTitle: title,
                aiConfig: app.aiConfig,
                storyContext: app.contexts[seriesKey]
            )
        }
        liveSTT.setTranslationContextProvider(provider)
        hardsubOCR.setTranslationContextProvider(provider)
    }

    private func launchZeroMicLiveSTT() {
        let dsp = host.audioDSP
        let usingVLC = host.usingVLC
        let currentStream = (host.player.currentItem?.asset as? AVURLAsset)?.url ?? cachedResolvedPlayURL ?? playURL
        bindLiveSTTContext()
        Task {
            if !usingVLC {
                await host.attachAudioMixIfPossible(forceForLiveSTT: true)
            }
            await liveSTT.startLiveSubtitles(
                streamURL: currentStream,
                isUsingVLC: usingVLC,
                dsp: dsp,
                isPlaying: { host.isPlaying },
                isBuffering: { host.isBuffering },
                playbackRate: { Double(playbackRate) },
                bufferedEnd: { clock.bufferedSeconds },
                getCurrentTime: { host.currentSeconds() }
            )
        }
    }

    private func applyCinemaDefaultsIfNeeded() {
        guard !didApplyCinemaDefaults else { return }
        didApplyCinemaDefaults = true
        let d = app.cinemaDefaults
        engineMode = d.engineMode
        aspectMode = d.aspectMode
        playbackRate = d.playbackRate
        smartSkipEnabled = d.smartSkipEnabled
        subtitleDisplayMode = SubtitleDisplayMode(rawValue: d.subtitleDisplayModeRaw) ?? .bilingual
        cueFontSize = d.subtitleFontSize
        cueFontChoice = (d.subtitleFontChoiceRaw.isEmpty || d.subtitleFontChoiceRaw == "system")
            ? "system-sans"
            : d.subtitleFontChoiceRaw
        cueInk = Color(hex: d.subtitleInkHex)
        cueInkOpacity = d.subtitleInkOpacity
        cueBox = Color(hex: d.subtitleBoxHex)
        cueBoxOpacity = d.subtitleBoxOpacity
        cueVerticalOffsetPercent = d.subtitleVerticalOffsetPercent
        cueTimeOffsetSeconds = d.subtitleTimeOffsetSeconds
        hdrSubtitleEnabled = d.hdrSubtitleEnabled
        microDVDFPS = MicroDVDFPSOption(rawValue: d.microDVDFPSRaw) ?? .auto
        liveSTT.language = LiveSTTLanguage(rawValue: d.liveSTTLanguageRaw) ?? .auto
        liveSTT.autoTranslateToVietnamese = d.liveSTTAutoTranslate
        subtitleTTS.isEnabled = d.subtitleDubbingEnabled
        let userForcedSystem = UserDefaults.standard.bool(forKey: "meine.tts.userForcedSystem")
        if !d.subtitleDubbingUseAI && !userForcedSystem && LocalAIModelManager.shared.hasAnyNeuralTTSBackbone {
            subtitleTTS.useAI = true
        } else {
            subtitleTTS.useAI = d.subtitleDubbingUseAI
        }
        subtitleTTS.baseRate = Double(d.subtitleDubbingRate)
        subtitleTTS.duckingGain = Float(d.subtitleDubbingDuckingVolume)
        subtitleTTS.offlineVoiceID = d.subtitleDubbingVoiceID.isEmpty ? app.offlineTTSVoiceID : d.subtitleDubbingVoiceID
        let playerHost = host
        subtitleTTS.onDuckingChanged = { @MainActor gain in
            playerHost.setDubbingGain(gain)
        }
    }

    private func saveCinemaDefaults() {
        guard didApplyCinemaDefaults else { return }
        var d = app.cinemaDefaults
        d.engineMode = engineMode
        d.aspectMode = aspectMode
        if !isHoldSpeedActive {
            d.playbackRate = playbackRate
        }
        d.smartSkipEnabled = smartSkipEnabled
        d.subtitleDisplayModeRaw = subtitleDisplayMode.rawValue
        d.subtitleFontSize = cueFontSize
        d.subtitleFontChoiceRaw = cueFontChoice
        d.subtitleInkHex = cueInk.toHexString()
        d.subtitleInkOpacity = min(max(cueInkOpacity, 0.35), 1.0)
        d.subtitleBoxHex = cueBox.toHexString()
        d.subtitleBoxOpacity = cueBoxOpacity
        d.subtitleVerticalOffsetPercent = cueVerticalOffsetPercent
        d.subtitleTimeOffsetSeconds = cueTimeOffsetSeconds
        d.hdrSubtitleEnabled = hdrSubtitleEnabled
        d.microDVDFPSRaw = microDVDFPS.rawValue
        d.liveSTTLanguageRaw = liveSTT.language.rawValue
        d.liveSTTAutoTranslate = liveSTT.autoTranslateToVietnamese
        d.subtitleDubbingEnabled = subtitleTTS.isEnabled
        d.subtitleDubbingUseAI = subtitleTTS.useAI
        d.subtitleDubbingRate = Float(subtitleTTS.baseRate)
        d.subtitleDubbingDuckingVolume = subtitleTTS.duckingGain
        d.subtitleDubbingVoiceID = subtitleTTS.offlineVoiceID
        if app.cinemaDefaults != d {
            app.cinemaDefaults = d
            app.persistSoon()
        }
    }

    private func refreshEPGForActiveChannel(target: CatalogItem, generation gen: Int) {
        epgNowTitle = nil
        epgNextTitle = nil
        guard isLiveChannel else { return }
        let epgID = IPTVExtendedParser.extractEPGChannelID(from: target)
        let channelTitle = target.title
        let epgURL = app.source(byID: sourceID)?.upstreams
            .compactMap { $0.config["epgURL"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })
        Task(priority: .utility) {
            if let epgURL, !epgURL.isEmpty {
                await IPTVEPGStore.shared.loadIfNeeded(epgURLString: epgURL)
            }
            let info = await IPTVEPGStore.shared.nowAndNext(tvgID: epgID, channelName: channelTitle)
            await MainActor.run {
                guard bootGeneration == gen, activeItem.id == target.id else { return }
                epgNowTitle = info.current?.title
                epgNextTitle = info.next?.title
            }
        }
    }

    private var channelDrawerSheet: some View {
        let pool = liveChannelPool
        let editions = isLiveChannel ? [] : AppModel.distinctEditions(in: pool)
        let activeDrawerEdition: String? = {
            guard editions.count > 1 else { return nil }
            if let chosen = selectedDrawerEdition, editions.contains(chosen) { return chosen }
            if let curEd = activeItem.edition?.trimmingCharacters(in: .whitespacesAndNewlines),
               editions.contains(curEd) {
                return curEd
            }
            return editions.first
        }()
        let editionPool: [CatalogItem] = {
            guard let activeDrawerEdition else { return pool }
            let subset = pool.filter {
                $0.edition?.trimmingCharacters(in: .whitespacesAndNewlines) == activeDrawerEdition
            }
            return subset.isEmpty ? pool : subset
        }()
        let allGroups: [String] = {
            guard isLiveChannel else { return [] }
            var set: [String] = ["Tất cả"]
            var seen = Set<String>(["Tất cả"])
            for item in editionPool {
                let g = (item.genres.first ?? item.subtitle).trimmingCharacters(in: .whitespacesAndNewlines)
                if !g.isEmpty, seen.insert(g).inserted {
                    set.append(g)
                }
            }
            return set
        }()
        let trimmedQuery = channelDrawerQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = editionPool.filter { ch in
            let g = (ch.genres.first ?? ch.subtitle).trimmingCharacters(in: .whitespacesAndNewlines)
            let groupOK = !isLiveChannel || (selectedChannelGroup == "Tất cả") || (g == selectedChannelGroup)
            let queryOK = trimmedQuery.isEmpty
                || ch.title.lowercased().contains(trimmedQuery)
                || (ch.episode.map { "\($0)" }?.contains(trimmedQuery) == true)
                || g.lowercased().contains(trimmedQuery)
            return groupOK && queryOK
        }
        let activeRowID: String? = {
            if filtered.contains(where: { $0.id == activeItem.id }) {
                return activeItem.id
            }
            if let curEp = activeItem.episode,
               let sibling = filtered.first(where: { $0.episode == curEp }) {
                return sibling.id
            }
            return nil
        }()
        let useGrid = !isLiveChannel && episodeDrawerGridMode && filtered.count >= 4

        return CompatNavigationStack {
            VStack(spacing: 0) {
                if editions.count > 1 {
                    let uniqueEditions = Self.deduplicatedStrings(editions)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(uniqueEditions, id: \.self) { ed in
                                let picked = activeDrawerEdition == ed
                                Button {
                                    HapticTap.selection()
                                    selectedDrawerEdition = ed
                                } label: {
                                    Text(ed)
                                        .font(.caption.weight(picked ? .bold : .medium))
                                        .foregroundStyle(picked ? app.theme.filledAccentInkColor : .primary)
                                        .padding(.horizontal, 14)
                                        .frame(minHeight: 36)
                                        .background(
                                            picked ? app.theme.filledAccentColor : Color.primary.opacity(0.08),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                } else if allGroups.count > 2 {
                    let uniqueGroups = Self.deduplicatedStrings(allGroups)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(uniqueGroups, id: \.self) { grp in
                                let picked = selectedChannelGroup == grp
                                Button {
                                    HapticTap.selection()
                                    selectedChannelGroup = grp
                                } label: {
                                    Text(grp)
                                        .font(.caption.weight(picked ? .bold : .medium))
                                        .foregroundStyle(picked ? app.theme.filledAccentInkColor : .primary)
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 36)
                                        .background(
                                            picked ? app.theme.filledAccentColor : Color.primary.opacity(0.08),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }

                ScrollViewReader { proxy in
                    if useGrid {
                        ScrollView {
                            LazyVGrid(
                                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5),
                                spacing: 8
                            ) {
                                ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, ch in
                                    let isCurrent = ch.id == activeRowID
                                    let epLabel = ch.episode.map { "\($0)" } ?? "\(idx + 1)"
                                    Button {
                                        HapticTap.selection()
                                        activeModal = nil
                                        if ch.id != activeItem.id {
                                            switchToEpisode(ch)
                                        }
                                    } label: {
                                        Text(epLabel)
                                            .font(.subheadline.monospacedDigit().weight(isCurrent ? .bold : .semibold))
                                            .foregroundStyle(isCurrent ? app.theme.filledAccentInkColor : .primary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.72)
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .background(
                                                isCurrent ? app.theme.filledAccentColor : Color.primary.opacity(0.08),
                                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .id(ch.id)
                                }
                            }
                            .padding(16)
                        }
                        .meineCenterActiveItem(
                            proxy: proxy,
                            id: activeRowID,
                            totalCount: filtered.count,
                            trigger: "grid-\(activeDrawerEdition ?? "")-\(activeRowID ?? "")",
                            reduceMotion: reduceMotion
                        )
                    } else {
                        List(filtered) { ch in
                            let isCurrent = ch.id == activeRowID
                            Button {
                                HapticTap.selection()
                                activeModal = nil
                                if ch.id != activeItem.id {
                                    switchToEpisode(ch)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    if let logo = ch.coverURL, !logo.isEmpty {
                                        CachedCoverImage(
                                            urlString: logo,
                                            fallbackSymbol: isLiveChannel ? "tv" : "film",
                                            maxPixelSize: 160
                                        )
                                        .frame(width: 44, height: 32)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    } else if let epNum = ch.episode, !isLiveChannel {
                                        Text("\(epNum)")
                                            .font(.caption.monospacedDigit().weight(.bold))
                                            .foregroundStyle(isCurrent ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                                            .frame(width: 38, height: 32)
                                            .background(
                                                isCurrent ? app.theme.filledAccentColor : app.theme.filledAccentColor.opacity(0.14),
                                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            )
                                    } else {
                                        Image(systemName: isLiveChannel ? "tv.fill" : "play.rectangle.fill")
                                            .font(.subheadline)
                                            .foregroundStyle(isCurrent ? app.theme.filledAccentColor : .secondary)
                                            .frame(width: 36, height: 32)
                                    }

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(ch.title)
                                            .font(.subheadline.weight(isCurrent ? .bold : .medium))
                                            .foregroundStyle(isCurrent ? app.theme.filledAccentColor : .primary)
                                            .lineLimit(1)
                                        Text(ch.edition ?? ch.genres.first ?? ch.subtitle)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }

                                    Spacer()

                                    if isCurrent {
                                        Text(isLiveChannel ? "ĐANG XEM" : "ĐANG PHÁT")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(app.theme.filledAccentColor)
                                    }
                                }
                                .frame(minHeight: 44)
                            }
                            .id(ch.id)
                        }
                        .listStyle(.plain)
                        .meineCenterActiveItem(
                            proxy: proxy,
                            id: activeRowID,
                            totalCount: filtered.count,
                            trigger: "list-\(activeDrawerEdition ?? "")-\(selectedChannelGroup)-\(activeRowID ?? "")",
                            reduceMotion: reduceMotion
                        )
                    }
                }
            }
            .searchable(text: $channelDrawerQuery, prompt: isLiveChannel ? "Tìm kênh IPTV…" : "Tìm tập…")
            .navigationTitle(isLiveChannel ? "Kênh IPTV (\(filtered.count))" : "Danh sách tập (\(filtered.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { activeModal = nil }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !isLiveChannel && editionPool.count >= 4 {
                        Button {
                            HapticTap.selection()
                            episodeDrawerGridMode.toggle()
                        } label: {
                            Image(systemName: episodeDrawerGridMode ? "list.bullet" : "square.grid.3x2")
                        }
                        .accessibilityLabel(episodeDrawerGridMode ? "Chuyển sang danh sách" : "Chuyển sang lưới tập")
                    }
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
        .compatPresentationDragIndicator(.visible)
        .compatPresentationCornerRadius(28)
        .meineSheetPresentation()
    }

    private func promoteWebPlayerStreamToNative(url: URL, headers: [String: String]) {
        guard usingWebPlayer else { return }
        if !headers.isEmpty {
            if let h = url.host {
                CloudHTTPAuthRegistry.shared.register(
                    host: h,
                    headers: headers,
                    allowHTTP: url.scheme?.lowercased() == "http",
                    sourceID: sourceID.rawValue
                )
            }
            CloudHTTPAuthRegistry.shared.register(
                urlPrefix: url.absoluteString,
                headers: headers,
                sourceID: sourceID.rawValue
            )
        }
        usingWebPlayer = false
        webPlayerLoading = false
        attemptedVLCForCurrentStream = false
        sessionEngineOverride = nil
        playbackErrorMessage = nil
        cachedResolvedPlayURLItemID = activeItem.id
        cachedResolvedPlayURL = url
        cachedResolvedContentType = nil
        let gen = bootGeneration
        let targetID = activeItem.id
        Task { @MainActor in
            let isHLS = HLSAdCleaner.isHLSURL(url) || MeineHLSResourceLoader.isCustomHLSScheme(url)
            let needsVLC = effectiveEngineMode == .ffmpegVLC
                || (effectiveEngineMode == .auto && CinemaFormatSupport.requiresExtendedDecoder(url, badge: activeItem.badge))
            let loadURL: URL
            if needsVLC {
                let prep = await prepareVLCURL(from: url, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                loadURL = prep.url
            } else if !isHLS && CloudStreamResourceLoader.shouldUseResourceLoader(for: url, isLive: false, isHLS: false) {
                loadURL = await prepareCinemaAVURL(from: url, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
            } else {
                loadURL = url
            }
            let promoteResume = clock.seconds > 2.0 ? clock.seconds : nil
            host.usingWebPlayer = false
            host.webBridge = nil
            webRawControlsMode = false
            host.load(
                url: loadURL,
                preferVLC: needsVLC,
                isLive: false,
                badge: activeItem.badge,
                contentType: nil,
                isDriveStream: false,
                startTime: promoteResume,
                cleanHLSAds: app.cinemaHLSAdBlockEnabled
            )
            host.setRate(playbackRate)
            host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
            host.play()
            if !needsVLC {
                app.cinemaSession.configurePiPIfNeeded()
            }
            app.showHUD("Đã chuyển luồng gốc")
        }
    }

    private func boot(for target: CatalogItem, resumeAt: Double? = nil, forceReload: Bool = false, preserveDiskCache: Bool = false) {
        LocalMediaHeaderProxy.shared.startListenerInBackground()
        applyCinemaDefaultsIfNeeded()
        deactivateHoldToSpeedIfNeeded()
        let targetSeriesKey = seriesKey(for: target)
        let targetItemKey = "\(sourceID.rawValue)::\(target.id)"
        if let savedSeriesRate = app.savedPlaybackRate(forSeriesKey: targetSeriesKey) {
            playbackRate = savedSeriesRate
        } else {
            playbackRate = app.cinemaDefaults.playbackRate
        }
        if let savedItemDelay = app.savedSubtitleDelay(forItemKey: targetItemKey) {
            cueTimeOffsetSeconds = savedItemDelay
        } else {
            cueTimeOffsetSeconds = app.cinemaDefaults.subtitleTimeOffsetSeconds
        }
        host.setSubtitleDelay(cueTimeOffsetSeconds)
        bootTask?.cancel()
        skipDetectTask?.cancel()
        skipDetectTask = nil
        skipDetectAttemptedItemID = nil
        autoDetectedSkipMarkers = nil
        if target.introEnd != nil || target.outroStart != nil {
            sourceProvidedSkipSpan = SourceSkipMarkerSpan(
                introStart: target.introStart,
                introEnd: target.introEnd,
                outroStart: target.outroStart,
                outroEnd: target.outroEnd
            )
        } else {
            sourceProvidedSkipSpan = nil
        }
        let wasRecoveringFromError = playbackErrorMessage != nil
        playbackErrorMessage = nil
        attemptedVLCForCurrentStream = false
        selectedDrawerEdition = nil
        activeMirrorIndex = 0
        runtimeExtraMirrors = []
        usingWebPlayer = false
        host.usingWebPlayer = false
        webRawControlsMode = false
        webPlayerCandidates = []
        activeWebCandidateIndex = 0
        webPlayerLoading = false
        webTopBarCollapsed = false
        webBridge.resetForNewLoad(resumeAt: resumeAt)
        externalSubtitleTracks = []
        selectedExternalSubtitleURL = nil
        embeddedLegibleTranslatedText = nil
        lastTranslatedLegibleSource = ""
        if sourceRefreshAttemptedItemID != target.id {
            sourceRefreshAttemptedItemID = nil
        }
        let prevResolvedURL = (cachedResolvedPlayURLItemID == target.id) ? cachedResolvedPlayURL : nil
        if cachedResolvedPlayURLItemID != nil && cachedResolvedPlayURLItemID != target.id {
            sessionEngineOverride = nil
            suppressedNativePromotionWebKeys.removeAll()
        } else if forceReload {
            sessionEngineOverride = nil
            suppressedNativePromotionWebKeys.removeAll()
        }
        if lastKnownDriveIdentity?.itemID != target.id {
            lastKnownDriveIdentity = nil
        }
        let resumedExisting = !forceReload && app.cinemaSession.beginOrResumeSession(sourceID: sourceID, item: target)
        if forceReload {
            _ = app.cinemaSession.beginOrResumeSession(sourceID: sourceID, item: target)
        }
        app.cinemaSession.aspectMode = aspectMode

        let targetIsLive = (target.badge?.uppercased() == "LIVE")
            || target.tags.contains(where: { $0.caseInsensitiveCompare("IPTV") == .orderedSame || $0.caseInsensitiveCompare("LIVE") == .orderedSame })
            || (target.duration == nil && (target.streamURL?.lowercased().contains("/live/") == true))

        cachedNextEpisodeSourceItemID = target.id
        cachedNextEpisode = computeNextEpisode(for: target)
        cachedLiveChannelPoolItemID = target.id
        cachedLiveChannelPool = computeLiveChannelPool(for: target, targetIsLive: targetIsLive)
        seriesHydrationTask?.cancel()
        seriesHydrationTask = nil
        if !targetIsLive && cachedLiveChannelPool.count <= 1 {
            let hydrateTarget = target
            seriesHydrationTask = Task { @MainActor in
                let hydratedEps = await app.ensureSeriesEpisodesHydrated(for: hydrateTarget, sourceID: sourceID)
                guard !Task.isCancelled, hydratedEps.count > 1, activeItem.id == hydrateTarget.id else { return }
                cachedLiveChannelPoolItemID = activeItem.id
                cachedLiveChannelPool = hydratedEps
                if let matchedIdx = episodeIndex(of: activeItem, in: hydratedEps) {
                    let matched = hydratedEps[matchedIdx]
                    if activeItem.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true {
                        activeItem.seriesID = matched.seriesID
                    }
                    if activeItem.workDetailURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true {
                        activeItem.workDetailURL = matched.workDetailURL
                    }
                    if activeItem.edition == nil, let ed = matched.edition {
                        activeItem.edition = ed
                    }
                }
                cachedNextEpisodeSourceItemID = activeItem.id
                cachedNextEpisode = computeNextEpisode(for: activeItem)
            }
        }
        cachedResolvedPlayURLItemID = target.id
        if forceReload {
            cachedResolvedPlayURL = nil
            cachedResolvedContentType = nil
        } else {
            cachedResolvedPlayURL = app.downloads.localMediaURL(sourceID: sourceID, itemID: target.id)
                ?? MediaLocator.url(for: target.streamURL ?? "")
                ?? (app.cinemaSession.activeItem?.id == target.id ? app.cinemaSession.activeResolvedURL : nil)
        }

        if resumedExisting && resumeAt == nil {
            if cachedResolvedPlayURL == nil, let sessURL = app.cinemaSession.activeResolvedURL {
                cachedResolvedPlayURL = sessURL
            }
            bindLiveSTTContext()
            if cues.isEmpty, let inlineSub = target.subtitles, !inlineSub.isEmpty {
                activePrimarySubtitleRawText = inlineSub
                activePrimarySubtitleIsImported = false
                cues = SubtitleParser.parse(inlineSub, microDVDFPS: microDVDFPS)
                syncSubtitleTranslator()
            }
            syncPiPCaptionProvider()
            if quickFolderSubtitles.isEmpty && extractableEmbeddedTracks.isEmpty {
                refreshLocalFolderSubtitlesAndEmbeddedTracks(for: currentLocalVideoURL, generation: bootGeneration)
            }
            let d = host.durationSeconds()
            if d.isFinite && d > 0 { clock.length = d }
            else if let dur = target.duration, dur > 0 { clock.length = dur }
            isResolvingStream = false
            videoSize = app.cinemaSession.videoSize
            armHide()
            if !host.usingVLC {
                Task { await readNaturalSize() }
            }
            return
        }

        // Stop any prior failed/active player (preserving prewarmed stream relay if any) and cancel background Drive prewarms
        app.cancelBackgroundDrivePrewarm()
        let preservedPrewarmURL = forceReload ? nil : (target.streamURL.flatMap(MediaLocator.url) ?? prevResolvedURL)
        host.stopAll(preservingURL: preservedPrewarmURL)
        liveSTT.resetForNewMedia(dsp: host.audioDSP)
        hardsubOCR.stopAll()
        bindLiveSTTContext()
        subtitleTTS.handleSeek()
        torrStatsTask?.cancel()
        torrStatsTask = nil
        torrStatsLabel = nil
        activeTorrHash = nil
        bootGeneration &+= 1
        let gen = bootGeneration
        didApplySavedEmbeddedSubGen = -1
        secondaryCues = []
        selectedSecondarySubtitleName = nil
        secondaryCueTimeOffsetSeconds = 0.0
        activePrimarySubtitleRawText = nil
        activePrimarySubtitleIsImported = false
        activeSecondarySubtitleRawText = nil
        quickFolderSubtitles = []
        extractableEmbeddedTracks = []
        isScanningEmbeddedTracks = false
        extractingTrackID = nil
        extractingProgress = 0.0
        liveFailoverAttempts = 0
        tickCounters.reset()
        quickSeekDebounceTask?.cancel()
        quickSeekDebounceTask = nil
        if forceReload, let rawDetail = target.detailURL, !rawDetail.isEmpty {
            Task { await EpisodeStreamPrewarmCache.shared.invalidate(detailURL: rawDetail) }
        }
        if let persistedHeaders = target.httpHeaders, !persistedHeaders.isEmpty, let rawStream = target.streamURL {
            IPTVExtendedParser.registerStreamHeaders(persistedHeaders, forStreamURL: rawStream)
            for m in target.mirrors where !m.isEmpty {
                IPTVExtendedParser.registerStreamHeaders(persistedHeaders, forStreamURL: m)
            }
        }

        let initialRawSubs = target.subtitles ?? ""
        cues = SubtitleParser.parse(initialRawSubs, microDVDFPS: microDVDFPS)
        if !cues.isEmpty {
            activePrimarySubtitleRawText = initialRawSubs
            activePrimarySubtitleIsImported = false
        }
        let mediaKey = "\(sourceID.rawValue)::\(target.id)"
        if let saved = SubtitleEditStore.load(mediaKey: mediaKey) {
            importedCues = saved.cues
            syncSubtitleTranslator()
            if !saved.translatedByCueID.isEmpty {
                subtitleTranslator.translatedByCueID = saved.translatedByCueID
            }
        } else {
            importedCues = []
            syncSubtitleTranslator()
        }
        let savedSeriesSubPref = app.savedSubtitlePreference(forSeriesKey: targetSeriesKey)
        host.preferEmbeddedLegibleAutoSelect = (savedSeriesSubPref != "off") && cues.isEmpty && importedCues.isEmpty
        syncPiPCaptionProvider()
        clock.length = target.duration ?? 0
        app.cinemaSession.pendingSeekTarget = nil
        app.cinemaSession.pendingSeekDeadline = nil
        introSkipCancelledForEpisode = false
        didSkipIntroForEpisode = false
        outroSkipCancelledForEpisode = false
        introCountdownRemaining = nil
        outroCountdownRemaining = nil
        skipUndoContext = nil
        hlsAdBlockedStats = (0, 0)
        burnInAdDetector.resetForNewEpisode()
        LocalHLSProxyServer.shared.resetStats()
        refreshEPGForActiveChannel(target: target, generation: gen)

        var targetID = target.id
        let offlineSubURL = app.downloads.localSubtitleURL(sourceID: sourceID, itemID: target.id)
        let resolvedSubURL = offlineSubURL ?? target.subtitleURL.flatMap(MediaLocator.url)
        if let subURL = resolvedSubURL {
            applyResolvedExternalSubtitles(
                [VaxSubtitleTrack(url: subURL.absoluteString, lang: "", label: "Phụ đề nguồn", inlineContent: nil)],
                targetID: targetID,
                generation: gen
            )
        }
        isResolvingStream = true
        bootTask = Task {
            defer {
                if bootGeneration == gen {
                    isResolvingStream = false
                }
            }
            AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .cinema)
            guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }

            let linkedDeferredCandidate = app.downloads.linkedPlaybackDeferredURL(sourceID: sourceID, itemID: target.id)
            if forceReload {
                let candidateReloadURLs: [URL] = [
                    target.streamURL.flatMap(MediaLocator.url),
                    linkedDeferredCandidate,
                    prevResolvedURL
                ].compactMap { $0 }.filter { !$0.isFileURL }

                var invalidatedDriveIDs: Set<String> = []
                if let known = lastKnownDriveIdentity, known.itemID == target.id {
                    invalidatedDriveIDs.insert(known.fileID)
                }

                for candidate in candidateReloadURLs {
                    let unwrapped = CinemaPlaybackHost.resolveHeaderLookupURL(from: candidate)
                    if !preserveDiskCache && CloudDriveResolver.isDeferredCloudURL(unwrapped) {
                        await CloudDriveResolver.invalidateDeferredURL(unwrapped)
                    }
                    if let parsedLinked = CloudStorageRouter.parseDeferredLinkedURL(unwrapped),
                       let profile = app.linkedStorageProfiles.first(where: { $0.id == parsedLinked.profileID }),
                       profile.kind == .googleDrive {
                        let linkedFid = (parsedLinked.extraID?.isEmpty == false)
                            ? parsedLinked.extraID!
                            : parsedLinked.remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                        if !linkedFid.isEmpty {
                            invalidatedDriveIDs.insert(linkedFid)
                        }
                    }
                    if let fid = DrivePublicResolver.extractFileID(from: unwrapped), !fid.isEmpty {
                        invalidatedDriveIDs.insert(fid)
                    }
                    if DrivePublicResolver.isGoogleDriveDownloadURL(unwrapped) || CloudMediaTypeSniffer.isGoogleHTTPSHost(unwrapped) {
                        if preserveDiskCache {
                            CloudMediaChunkBuffer.shared.resetSessionPreservingDisk(for: unwrapped)
                        } else {
                            CloudMediaChunkBuffer.shared.resetPublicDriveCookies()
                            await DrivePublicResolver.invalidateCachedDirectURL(for: unwrapped.absoluteString)
                            LocalMediaHeaderProxy.shared.evictDriveCaches(for: unwrapped)
                            CloudMediaChunkBuffer.shared.invalidate(for: unwrapped)
                        }
                    }
                }
                for fid in invalidatedDriveIDs {
                    if !preserveDiskCache {
                        await DrivePublicResolver.invalidateCachedDirectURL(for: "gdrive:\(fid)")
                    }
                    if !preserveDiskCache || wasRecoveringFromError {
                        await DrivePlaybackResolver.shared.invalidate(fileID: fid)
                    }
                }
                guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
            }

            var playable: URL
            var isTorrStream = false
            var isOfflineDownloadedMedia = false
            var resolvedMimeTypeHint: String? = nil
            if let offlineHLS = app.downloads.localHLSPlaylistURL(sourceID: sourceID, itemID: target.id),
               let loopback = await LocalMediaHeaderProxy.shared.offlineHLSURL(forLocalPlaylist: offlineHLS) {
                playable = loopback
                isOfflineDownloadedMedia = true
                resolvedMimeTypeHint = "application/vnd.apple.mpegurl"
            } else if let offline = app.downloads.localMediaURL(sourceID: sourceID, itemID: target.id) {
                playable = offline
                isOfflineDownloadedMedia = true
            } else if let linkedDeferred = linkedDeferredCandidate {
                playable = linkedDeferred
            } else if let raw = target.streamURL, raw.hasPrefix(TorrServerEngine.syntheticSchemePrefix) {
                let torrCfg = app.torrServerConfig
                guard torrCfg.isConfigured else {
                    playbackErrorMessage = "Chưa cấu hình TorrServer trong Cài đặt › Phim."
                    app.showHUD("Chưa cấu hình TorrServer trong Cài đặt › Phim")
                    return
                }
                do {
                    let resolved = try await TorrServerEngine.resolvePlayableURL(syntheticURL: raw, config: torrCfg)
                    guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                    if !resolved.headers.isEmpty {
                        if let hostName = resolved.url.host {
                            CloudHTTPAuthRegistry.shared.register(
                                host: hostName,
                                headers: resolved.headers,
                                allowHTTP: resolved.url.scheme?.lowercased() == "http",
                                sourceID: sourceID.rawValue
                            )
                        }
                        CloudHTTPAuthRegistry.shared.register(
                            urlPrefix: resolved.url.absoluteString,
                            headers: resolved.headers,
                            sourceID: sourceID.rawValue
                        )
                    }
                    playable = resolved.url
                    isTorrStream = true
                    cachedResolvedPlayURLItemID = targetID
                    cachedResolvedPlayURL = resolved.url
                    activeTorrHash = resolved.hash
                    let pollHash = resolved.hash
                    torrStatsTask?.cancel()
                    torrStatsTask = Task {
                        while !Task.isCancelled {
                            if !host.isPlaying && !host.isOpeningStream && !host.isBuffering {
                                try? await Task.compatSleep(seconds: 3)
                                continue
                            }
                            if let stat = await TorrServerEngine.cacheStats(hash: pollHash, config: torrCfg) {
                                guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { break }
                                torrStatsLabel = stat.summaryLabel
                            }
                            try? await Task.compatSleep(seconds: 3)
                        }
                    }
                } catch {
                    playbackErrorMessage = error.localizedDescription
                    app.showHUD(error.localizedDescription)
                    return
                }
            } else if LazyZIPArchiveEngine.isLazyZIPURL(target.streamURL),
                      let rawZip = target.streamURL,
                      let extractedURL = try? await LazyZIPArchiveEngine.resolveEntryIfNeeded(urlString: rawZip) {
                playable = extractedURL
                cachedResolvedPlayURLItemID = targetID
                cachedResolvedPlayURL = extractedURL
            } else if let raw = target.streamURL, !raw.isEmpty,
                      !(target.detailURL?.hasPrefix("hentaipark://video|") == true && !raw.lowercased().contains(".m3u8") && !raw.lowercased().contains(".mp4") && !raw.lowercased().contains(".mkv") && !raw.lowercased().hasPrefix("file://")),
                      let preferred = MediaLocator.url(for: raw) {
                let mirrors = target.mirrors.compactMap(MediaLocator.url)
                if targetIsLive || CloudDriveResolver.isDeferredCloudURL(preferred) || DrivePublicResolver.isGoogleDriveDownloadURL(preferred) {
                    playable = preferred
                } else {
                    playable = await StreamResolver.resolvePlayable(preferred: preferred, mirrors: mirrors)
                }
            } else if let detail = target.detailURL, detail.hasPrefix("stremio://stream|"),
                      let src = app.source(byID: sourceID),
                      let detailed = await StremioAddonEngine.fetchWorkDetail(
                          work: CatalogWorkGrouper.buildWork(from: [target], sourceID: sourceID),
                          detailSchemeURL: detail,
                          source: src
                      ),
                      let resolvedEp = detailed.episodes.first(where: { !($0.streamURL ?? "").isEmpty }),
                      let epStream = resolvedEp.streamURL {
                guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                if target.subtitleURL == nil,
                   let subStr = resolvedEp.subtitleURL,
                   let epSubURL = MediaLocator.url(for: subStr) {
                    applyResolvedExternalSubtitles(
                        [VaxSubtitleTrack(url: epSubURL.absoluteString, lang: "", label: "Phụ đề Stremio", inlineContent: nil)],
                        targetID: targetID,
                        generation: gen
                    )
                }
                if epStream.hasPrefix(TorrServerEngine.syntheticSchemePrefix) {
                    let torrCfg = app.torrServerConfig
                    guard torrCfg.isConfigured else {
                        playbackErrorMessage = "Chưa cấu hình TorrServer trong Cài đặt › Phim."
                        app.showHUD("Chưa cấu hình TorrServer trong Cài đặt › Phim")
                        return
                    }
                    do {
                        let resolved = try await TorrServerEngine.resolvePlayableURL(syntheticURL: epStream, config: torrCfg)
                        guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                        if !resolved.headers.isEmpty {
                            if let hostName = resolved.url.host {
                                CloudHTTPAuthRegistry.shared.register(
                                    host: hostName,
                                    headers: resolved.headers,
                                    allowHTTP: resolved.url.scheme?.lowercased() == "http",
                                    sourceID: sourceID.rawValue
                                )
                            }
                            CloudHTTPAuthRegistry.shared.register(
                                urlPrefix: resolved.url.absoluteString,
                                headers: resolved.headers,
                                sourceID: sourceID.rawValue
                            )
                        }
                        playable = resolved.url
                        isTorrStream = true
                        cachedResolvedPlayURLItemID = targetID
                        cachedResolvedPlayURL = resolved.url
                        activeTorrHash = resolved.hash
                        let pollHash = resolved.hash
                        torrStatsTask?.cancel()
                        torrStatsTask = Task {
                            while !Task.isCancelled {
                                if !host.isPlaying && !host.isOpeningStream && !host.isBuffering {
                                    try? await Task.compatSleep(seconds: 3)
                                    continue
                                }
                                if let stat = await TorrServerEngine.cacheStats(hash: pollHash, config: torrCfg) {
                                    guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { break }
                                    torrStatsLabel = stat.summaryLabel
                                }
                                try? await Task.compatSleep(seconds: 3)
                            }
                        }
                    } catch {
                        playbackErrorMessage = error.localizedDescription
                        app.showHUD(error.localizedDescription)
                        return
                    }
                } else if let url = MediaLocator.url(for: epStream) {
                    playable = url
                    cachedResolvedPlayURLItemID = targetID
                    cachedResolvedPlayURL = url
                } else {
                    playbackErrorMessage = "Nguồn Stremio không trả về liên kết phát video hợp lệ."
                    return
                }
            } else if let detail = target.detailURL, detail.hasPrefix("wpmanga://anime-ep|"),
                      let resolvedAnime = await LiveMangaSourceEngine.resolveAnimeEpisodeStream(detailSchemeURL: detail),
                      let url = MediaLocator.url(for: resolvedAnime.streamURL) {
                if !resolvedAnime.headers.isEmpty {
                    if let hostName = url.host {
                        CloudHTTPAuthRegistry.shared.register(
                            host: hostName,
                            headers: resolvedAnime.headers,
                            allowHTTP: url.scheme?.lowercased() == "http",
                            sourceID: sourceID.rawValue
                        )
                    }
                    CloudHTTPAuthRegistry.shared.register(
                        urlPrefix: resolvedAnime.streamURL,
                        headers: resolvedAnime.headers,
                        sourceID: sourceID.rawValue
                    )
                }
                playable = url
                cachedResolvedPlayURLItemID = targetID
                cachedResolvedPlayURL = url
            } else if let detail = target.detailURL, detail.hasPrefix("vbook://chap|") {
                var resolvedVBookOpt: VBookUpstreamEngine.VBookResolvedTrack? = nil
                if !forceReload {
                    resolvedVBookOpt = await EpisodeStreamPrewarmCache.shared.joinOrCachedVBook(detailURL: detail)
                }
                if resolvedVBookOpt == nil {
                    VaxUpstreamEngine.clearResolveDiagnostic()
                    resolvedVBookOpt = await VBookUpstreamEngine.resolvePlayableTrackDetailed(detailSchemeURL: detail)
                }
                guard let resolvedVBook = resolvedVBookOpt else {
                    guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                    if tryTerminalWebOrSiblingFailover(resumeSec: resumeAt ?? clock.seconds) {
                        return
                    }
                    if let diag = VaxUpstreamEngine.takeLastResolveDiagnostic(), !diag.isEmpty {
                        playbackErrorMessage = "Không thể trích xuất luồng video từ plugin vBook (\(diag)). Đổi server hoặc thử lại."
                    } else {
                        playbackErrorMessage = "Không thể trích xuất luồng video từ plugin vBook. Đổi server hoặc thử lại."
                    }
                    return
                }
                guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                if let sm = resolvedVBook.skipMarkers, !sm.isEmpty {
                    applySourceSkipMarkerSpan(sm)
                }
                let vbookRef = resolvedVBook.headers["Referer"] ?? resolvedVBook.headers["referer"]
                if !resolvedVBook.subtitles.isEmpty {
                    applyResolvedExternalSubtitles(
                        Self.vaxTracks(fromVBookSubtitles: resolvedVBook.subtitles),
                        targetID: targetID,
                        generation: gen,
                        fallbackReferer: vbookRef
                    )
                }
                webPlayerCandidates = resolvedVBook.webCandidates
                activeWebCandidateIndex = 0
                runtimeExtraMirrors = resolvedVBook.mirrors.filter { $0 != resolvedVBook.streamURL && !target.mirrors.contains($0) }
                for (mURLStr, mHdrs) in resolvedVBook.mirrorHeaders where !mHdrs.isEmpty {
                    if let mURL = MediaLocator.url(for: mURLStr), let mHost = mURL.host {
                        CloudHTTPAuthRegistry.shared.register(
                            host: mHost,
                            headers: mHdrs,
                            allowHTTP: mURL.scheme?.lowercased() == "http",
                            sourceID: sourceID.rawValue
                        )
                    }
                    CloudHTTPAuthRegistry.shared.register(
                        urlPrefix: mURLStr,
                        headers: mHdrs,
                        sourceID: sourceID.rawValue
                    )
                }
                if (resolvedVBook.prefersWebView || resolvedVBook.streamURL == nil), !resolvedVBook.webCandidates.isEmpty {
                    activateWebPlayerFallback()
                    return
                }
                guard let rawStream = resolvedVBook.streamURL, let url = MediaLocator.url(for: rawStream) else {
                    guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                    if tryTerminalWebOrSiblingFailover(resumeSec: resumeAt ?? clock.seconds) {
                        return
                    }
                    playbackErrorMessage = "Nguồn vBook không trả về luồng phát hợp lệ. Hãy thử đổi server khác."
                    return
                }
                if !resolvedVBook.headers.isEmpty {
                    if let hostName = url.host {
                        CloudHTTPAuthRegistry.shared.register(
                            host: hostName,
                            headers: resolvedVBook.headers,
                            allowHTTP: url.scheme?.lowercased() == "http",
                            sourceID: sourceID.rawValue
                        )
                    }
                    CloudHTTPAuthRegistry.shared.register(
                        urlPrefix: rawStream,
                        headers: resolvedVBook.headers,
                        sourceID: sourceID.rawValue
                    )
                }
                playable = url
                cachedResolvedPlayURLItemID = targetID
                cachedResolvedPlayURL = url
            } else if let detail = target.detailURL, detail.hasPrefix("hentaipark://video|") {
                var resolvedHPOpt: HentaiParkUpstreamEngine.ResolvedHentaiParkVideo? = nil
                if !forceReload, let prewarmed = await EpisodeStreamPrewarmCache.shared.joinOrCachedHentaiPark(detailURL: detail) {
                    resolvedHPOpt = HentaiParkUpstreamEngine.ResolvedHentaiParkVideo(
                        streamURL: prewarmed.streamURL,
                        mirrors: prewarmed.mirrors,
                        headers: prewarmed.headers,
                        webCandidates: [],
                        prefersWebView: false
                    )
                }
                if resolvedHPOpt == nil {
                    resolvedHPOpt = await HentaiParkUpstreamEngine.resolveVideoStreamDetailed(videoSchemeURL: detail)
                }
                guard let resolvedHP = resolvedHPOpt else {
                    playbackErrorMessage = "Không thể trích xuất luồng video từ nguồn này."
                    return
                }
                if !resolvedHP.webCandidates.isEmpty {
                    webPlayerCandidates = resolvedHP.webCandidates.enumerated().map { idx, rawWebURL in
                        VBookUpstreamEngine.VBookWebPlayerCandidate(
                            title: idx == 0 ? "Web Player" : "Web Player \(idx + 1)",
                            url: rawWebURL,
                            html: nil,
                            baseURL: nil,
                            headers: resolvedHP.headers,
                            isExplicitWebView: resolvedHP.prefersWebView
                        )
                    }
                    activeWebCandidateIndex = 0
                }
                runtimeExtraMirrors = resolvedHP.mirrors.filter {
                    !$0.isEmpty && $0 != resolvedHP.streamURL && !target.mirrors.contains($0)
                }
                if (resolvedHP.prefersWebView || resolvedHP.streamURL == nil), !webPlayerCandidates.isEmpty {
                    activateWebPlayerFallback()
                    return
                }
                guard let rawStream = resolvedHP.streamURL,
                      let url = MediaLocator.url(for: rawStream) else {
                    playbackErrorMessage = "Không thể trích xuất luồng video từ nguồn này."
                    return
                }
                if !resolvedHP.headers.isEmpty {
                    if let hostName = url.host {
                        CloudHTTPAuthRegistry.shared.register(
                            host: hostName,
                            headers: resolvedHP.headers,
                            allowHTTP: url.scheme?.lowercased() == "http",
                            sourceID: sourceID.rawValue
                        )
                    }
                    CloudHTTPAuthRegistry.shared.register(
                        urlPrefix: rawStream,
                        headers: resolvedHP.headers,
                        sourceID: sourceID.rawValue
                    )
                }
                playable = url
                cachedResolvedPlayURLItemID = targetID
                cachedResolvedPlayURL = url
            } else if let rawDetail = target.detailURL, VaxUpstreamEngine.isVideoScheme(rawDetail) {
                let detail = rawDetail.trimmingCharacters(in: .whitespacesAndNewlines)
                var resolvedVaxOpt: VaxResolvedVideoStream? = nil
                if !forceReload {
                    resolvedVaxOpt = await EpisodeStreamPrewarmCache.shared.joinOrCachedVax(detailURL: detail)
                }
                if resolvedVaxOpt == nil {
                    resolvedVaxOpt = await VaxUpstreamEngine.resolveVideoStreamWithSubtitles(
                        videoSchemeURL: detail,
                        mirrors: target.mirrors,
                        allowWebViewSniff: true
                    )
                }
                guard let resolvedVax = resolvedVaxOpt else {
                    guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                    if tryTerminalWebOrSiblingFailover(resumeSec: resumeAt ?? clock.seconds) {
                        return
                    }
                    if let diag = VaxUpstreamEngine.takeLastResolveDiagnostic(), !diag.isEmpty {
                        playbackErrorMessage = "Không thể trích xuất luồng video (\(diag)). Đổi server hoặc tập khác."
                    } else {
                        playbackErrorMessage = "Không thể trích xuất luồng video từ plugin nguồn. Đổi server hoặc tập khác."
                    }
                    return
                }
                guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                if let sm = resolvedVax.skipMarkers, !sm.isEmpty {
                    applySourceSkipMarkerSpan(sm)
                }
                let vaxRef = resolvedVax.headers["Referer"] ?? resolvedVax.headers["referer"]
                if !resolvedVax.subtitles.isEmpty {
                    applyResolvedExternalSubtitles(
                        resolvedVax.subtitles,
                        targetID: targetID,
                        generation: gen,
                        fallbackReferer: vaxRef
                    )
                }
                webPlayerCandidates = resolvedVax.webCandidates
                activeWebCandidateIndex = 0
                if (resolvedVax.prefersWebView || resolvedVax.streamURL.isEmpty), !resolvedVax.webCandidates.isEmpty {
                    let hasActiveChallenge = VaxUpstreamEngine.lastAuthChallenge(forURL: URL(string: resolvedVax.streamURL)) != nil
                    activateWebPlayerFallback(
                        reasonHUD: hasActiveChallenge ? "Trang nguồn cần xác minh" : nil
                    )
                    if hasActiveChallenge {
                        webRawControlsMode = true
                        webBridge.requiresInteractiveWebControls = true
                        webBridge.setChromeless(false)
                    }
                    return
                }
                guard let url = MediaLocator.url(for: resolvedVax.streamURL) else {
                    guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                    if tryTerminalWebOrSiblingFailover(resumeSec: resumeAt ?? clock.seconds) {
                        return
                    }
                    playbackErrorMessage = "URL luồng không hợp lệ (\(resolvedVax.streamURL.prefix(48))). Đổi server hoặc tập khác."
                    return
                }
                AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .cinema)
                if !resolvedVax.headers.isEmpty {
                    if let hostName = url.host {
                        CloudHTTPAuthRegistry.shared.register(
                            host: hostName,
                            headers: resolvedVax.headers,
                            allowHTTP: url.scheme?.lowercased() == "http",
                            sourceID: sourceID.rawValue
                        )
                    }
                    CloudHTTPAuthRegistry.shared.register(
                        urlPrefix: resolvedVax.streamURL,
                        headers: resolvedVax.headers,
                        sourceID: sourceID.rawValue
                    )
                }
                playable = url
                resolvedMimeTypeHint = resolvedVax.mimeType
                cachedResolvedPlayURLItemID = targetID
                cachedResolvedPlayURL = url
            } else if let detail = target.detailURL, VaxUpstreamEngine.isDetailScheme(detail) {
                // Defensive hydration if an unhydrated Meine/Vax work card reached CinemaPlayerView directly.
                let tempWork = CatalogWorkGrouper.buildWork(from: [target], sourceID: sourceID)
                if let src = app.source(byID: sourceID),
                   let hydrated = await VaxUpstreamEngine.fetchWorkDetail(work: tempWork, detailSchemeURL: detail, source: src),
                   let firstEp = hydrated.episodes.first {
                    guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                    app.registerHydratedEpisodes(hydrated.episodes, sourceID: sourceID, workID: hydrated.id, workDetailURL: hydrated.detailURL, aliasWorkID: targetID)
                    activeItem = firstEp
                    targetID = firstEp.id
                    cachedNextEpisodeSourceItemID = firstEp.id
                    cachedNextEpisode = computeNextEpisode(for: firstEp)
                    cachedLiveChannelPoolItemID = firstEp.id
                    cachedLiveChannelPool = computeLiveChannelPool(for: firstEp, targetIsLive: false)
                    _ = app.cinemaSession.beginOrResumeSession(sourceID: sourceID, item: firstEp)
                    if firstEp.introEnd != nil || firstEp.outroStart != nil {
                        applySourceSkipMarkerSpan(SourceSkipMarkerSpan(
                            introStart: firstEp.introStart,
                            introEnd: firstEp.introEnd,
                            outroStart: firstEp.outroStart,
                            outroEnd: firstEp.outroEnd
                        ))
                    }
                    if let directRaw = firstEp.streamURL, let directURL = MediaLocator.url(for: directRaw) {
                        playable = directURL
                        cachedResolvedPlayURLItemID = targetID
                        cachedResolvedPlayURL = directURL
                    } else if let rawEpDetail = firstEp.detailURL, VaxUpstreamEngine.isVideoScheme(rawEpDetail) {
                        let epDetail = rawEpDetail.trimmingCharacters(in: .whitespacesAndNewlines)
                        var resolvedVaxOpt: VaxResolvedVideoStream? = nil
                        if !forceReload {
                            resolvedVaxOpt = await EpisodeStreamPrewarmCache.shared.joinOrCachedVax(detailURL: epDetail)
                        }
                        if resolvedVaxOpt == nil {
                            resolvedVaxOpt = await VaxUpstreamEngine.resolveVideoStreamWithSubtitles(
                                videoSchemeURL: epDetail,
                                mirrors: firstEp.mirrors,
                                allowWebViewSniff: true
                            )
                        }
                        guard let resolvedVax = resolvedVaxOpt else {
                            guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                            if tryTerminalWebOrSiblingFailover(resumeSec: resumeAt ?? clock.seconds) {
                                return
                            }
                            playbackErrorMessage = "Tập phim từ plugin nguồn chưa có luồng phát khả dụng."
                            return
                        }
                        guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                        if let sm = resolvedVax.skipMarkers, !sm.isEmpty {
                            applySourceSkipMarkerSpan(sm)
                        }
                        let vaxRef = resolvedVax.headers["Referer"] ?? resolvedVax.headers["referer"]
                        if !resolvedVax.subtitles.isEmpty {
                            applyResolvedExternalSubtitles(
                                resolvedVax.subtitles,
                                targetID: targetID,
                                generation: gen,
                                fallbackReferer: vaxRef
                            )
                        }
                        webPlayerCandidates = resolvedVax.webCandidates
                        activeWebCandidateIndex = 0
                        if (resolvedVax.prefersWebView || resolvedVax.streamURL.isEmpty), !resolvedVax.webCandidates.isEmpty {
                            let hasActiveChallenge = VaxUpstreamEngine.lastAuthChallenge(forURL: URL(string: resolvedVax.streamURL)) != nil
                            activateWebPlayerFallback(
                                reasonHUD: hasActiveChallenge ? "Trang nguồn cần xác minh" : nil
                            )
                            if hasActiveChallenge {
                                webRawControlsMode = true
                                webBridge.requiresInteractiveWebControls = true
                                webBridge.setChromeless(false)
                            }
                            return
                        }
                        guard let url = MediaLocator.url(for: resolvedVax.streamURL) else {
                            guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                            if tryTerminalWebOrSiblingFailover(resumeSec: resumeAt ?? clock.seconds) {
                                return
                            }
                            playbackErrorMessage = "Tập phim từ plugin nguồn chưa có luồng phát khả dụng."
                            return
                        }
                        AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .cinema)
                        if !resolvedVax.headers.isEmpty {
                            if let hostName = url.host {
                                CloudHTTPAuthRegistry.shared.register(
                                    host: hostName,
                                    headers: resolvedVax.headers,
                                    allowHTTP: url.scheme?.lowercased() == "http",
                                    sourceID: sourceID.rawValue
                                )
                            }
                            CloudHTTPAuthRegistry.shared.register(
                                urlPrefix: resolvedVax.streamURL,
                                headers: resolvedVax.headers,
                                sourceID: sourceID.rawValue
                            )
                        }
                        playable = url
                        resolvedMimeTypeHint = resolvedVax.mimeType
                        cachedResolvedPlayURLItemID = targetID
                        cachedResolvedPlayURL = url
                    } else {
                        playbackErrorMessage = "Tập phim từ plugin nguồn chưa có luồng phát khả dụng."
                        return
                    }
                } else {
                    playbackErrorMessage = "Không tải được danh sách tập từ plugin nguồn."
                    return
                }
            } else if let detail = target.detailURL, detail.hasPrefix("vbook://detail|") {
                let tempWork = CatalogWorkGrouper.buildWork(from: [target], sourceID: sourceID)
                guard let src = app.source(byID: sourceID),
                      let hydrated = await VBookUpstreamEngine.fetchWorkDetail(work: tempWork, detailSchemeURL: detail, source: src),
                      let firstEp = hydrated.episodes.first else {
                    playbackErrorMessage = "Không tải được danh sách tập từ plugin vBook."
                    return
                }
                guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                app.registerHydratedEpisodes(hydrated.episodes, sourceID: sourceID, workID: hydrated.id, workDetailURL: hydrated.detailURL, aliasWorkID: targetID)
                activeItem = firstEp
                targetID = firstEp.id
                cachedNextEpisodeSourceItemID = firstEp.id
                cachedNextEpisode = computeNextEpisode(for: firstEp)
                cachedLiveChannelPoolItemID = firstEp.id
                cachedLiveChannelPool = computeLiveChannelPool(for: firstEp, targetIsLive: false)
                _ = app.cinemaSession.beginOrResumeSession(sourceID: sourceID, item: firstEp)
                if firstEp.introEnd != nil || firstEp.outroStart != nil {
                    applySourceSkipMarkerSpan(SourceSkipMarkerSpan(
                        introStart: firstEp.introStart,
                        introEnd: firstEp.introEnd,
                        outroStart: firstEp.outroStart,
                        outroEnd: firstEp.outroEnd
                    ))
                }
                if let directRaw = firstEp.streamURL, let directURL = MediaLocator.url(for: directRaw) {
                    playable = directURL
                    cachedResolvedPlayURLItemID = targetID
                    cachedResolvedPlayURL = directURL
                } else if let epDetail = firstEp.detailURL, epDetail.hasPrefix("vbook://chap|") {
                    var resolvedVBookOpt: VBookUpstreamEngine.VBookResolvedTrack? = nil
                    if !forceReload {
                        resolvedVBookOpt = await EpisodeStreamPrewarmCache.shared.joinOrCachedVBook(detailURL: epDetail)
                    }
                    if resolvedVBookOpt == nil {
                        resolvedVBookOpt = await VBookUpstreamEngine.resolvePlayableTrackDetailed(detailSchemeURL: epDetail)
                    }
                    guard let resolvedVBook = resolvedVBookOpt else {
                        playbackErrorMessage = "Tập phim từ plugin vBook chưa có luồng phát khả dụng."
                        return
                    }
                    guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                    if let sm = resolvedVBook.skipMarkers, !sm.isEmpty {
                        applySourceSkipMarkerSpan(sm)
                    }
                    let vbookRef = resolvedVBook.headers["Referer"] ?? resolvedVBook.headers["referer"]
                    if !resolvedVBook.subtitles.isEmpty {
                        applyResolvedExternalSubtitles(
                            Self.vaxTracks(fromVBookSubtitles: resolvedVBook.subtitles),
                            targetID: targetID,
                            generation: gen,
                            fallbackReferer: vbookRef
                        )
                    }
                    webPlayerCandidates = resolvedVBook.webCandidates
                    activeWebCandidateIndex = 0
                    runtimeExtraMirrors = resolvedVBook.mirrors.filter { $0 != resolvedVBook.streamURL && !firstEp.mirrors.contains($0) }
                    for (mURLStr, mHdrs) in resolvedVBook.mirrorHeaders where !mHdrs.isEmpty {
                        if let mURL = MediaLocator.url(for: mURLStr), let mHost = mURL.host {
                            CloudHTTPAuthRegistry.shared.register(
                                host: mHost,
                                headers: mHdrs,
                                allowHTTP: mURL.scheme?.lowercased() == "http",
                                sourceID: sourceID.rawValue
                            )
                        }
                        CloudHTTPAuthRegistry.shared.register(
                            urlPrefix: mURLStr,
                            headers: mHdrs,
                            sourceID: sourceID.rawValue
                        )
                    }
                    if (resolvedVBook.prefersWebView || resolvedVBook.streamURL == nil), !resolvedVBook.webCandidates.isEmpty {
                        activateWebPlayerFallback()
                        return
                    }
                    guard let rawStream = resolvedVBook.streamURL, let url = MediaLocator.url(for: rawStream) else {
                        playbackErrorMessage = "Tập phim từ plugin vBook chưa có luồng phát khả dụng."
                        return
                    }
                    if !resolvedVBook.headers.isEmpty {
                        if let hostName = url.host {
                            CloudHTTPAuthRegistry.shared.register(
                                host: hostName,
                                headers: resolvedVBook.headers,
                                allowHTTP: url.scheme?.lowercased() == "http",
                                sourceID: sourceID.rawValue
                            )
                        }
                        CloudHTTPAuthRegistry.shared.register(
                            urlPrefix: rawStream,
                            headers: resolvedVBook.headers,
                            sourceID: sourceID.rawValue
                        )
                    }
                    playable = url
                    cachedResolvedPlayURLItemID = targetID
                    cachedResolvedPlayURL = url
                } else {
                    playbackErrorMessage = "Tập phim từ plugin vBook chưa có luồng phát khả dụng."
                    return
                }
            } else if let detail = target.detailURL,
                      (detail.hasPrefix("http://") || detail.hasPrefix("https://")) {
                let directVideoExts: Set<String> = ["m3u8", "mp4", "mkv", "mov", "m4v", "ts", "webm", "flv", "avi"]
                if let directURL = MediaLocator.url(for: detail),
                   directVideoExts.contains(directURL.pathExtension.lowercased()) {
                    playable = directURL
                    cachedResolvedPlayURLItemID = targetID
                    cachedResolvedPlayURL = directURL
                } else if let resolvedAnime = await LiveMangaSourceEngine.resolveAnimeEpisodeStream(detailSchemeURL: detail),
                          let url = MediaLocator.url(for: resolvedAnime.streamURL) {
                    if !resolvedAnime.headers.isEmpty {
                        if let hostName = url.host {
                            CloudHTTPAuthRegistry.shared.register(
                                host: hostName,
                                headers: resolvedAnime.headers,
                                allowHTTP: url.scheme?.lowercased() == "http",
                                sourceID: sourceID.rawValue
                            )
                        }
                        CloudHTTPAuthRegistry.shared.register(
                            urlPrefix: resolvedAnime.streamURL,
                            headers: resolvedAnime.headers,
                            sourceID: sourceID.rawValue
                        )
                    }
                    playable = url
                    cachedResolvedPlayURLItemID = targetID
                    cachedResolvedPlayURL = url
                } else {
                    playbackErrorMessage = "Không thể phân tích luồng phát từ liên kết tập phim."
                    return
                }
            } else {
                playbackErrorMessage = "Nguồn không cung cấp liên kết phát video hợp lệ."
                return
            }
            guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }

            let deferredBeforeResolve = playable
            if CloudDriveResolver.isDeferredCloudURL(playable) {
                let deferredRes = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(
                    playable,
                    sourceIDKey: sourceID.rawValue,
                    forceRefresh: forceReload && !preserveDiskCache
                )
                guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                if let err = deferredRes.errorMessage {
                    playbackErrorMessage = err
                    app.showHUD(err)
                    return
                }
                playable = deferredRes.url
                cachedResolvedPlayURLItemID = targetID
                cachedResolvedPlayURL = playable
            }

            let isDriveSource = !isOfflineDownloadedMedia && !playable.isFileURL && (
                DrivePublicResolver.isGoogleDriveDownloadURL(playable)
                    || CloudMediaTypeSniffer.isCloudHost(playable)
                    || CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(playable)
                    || (target.streamURL.flatMap(MediaLocator.url).map(DrivePublicResolver.isGoogleDriveDownloadURL) ?? false)
            )
            // Tier-0 Google Drive Fast-Start Edge CDN (`*.c.drive.google.com/videoplayback` + HLS, `moov` at byte 24,
            // zero 24h `/download` quota walls) — Option A: Default to Fast Stream + hardware AVPlayer for ALL Drive
            // videos (MP4 & MKV), with 1-tap series-remembered "Bản gốc (Raw · VLC)" for embedded MKV ASS/multi-audio!
            var driveContentType: String? = resolvedMimeTypeHint
            var usingDriveFastStream = !isOfflineDownloadedMedia && CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(playable)
            let origDriveURL = target.streamURL.flatMap(MediaLocator.url)
            let linkedGoogleDriveFileID: String? = {
                for candidate in [deferredBeforeResolve, linkedDeferredCandidate, origDriveURL].compactMap({ $0 }) {
                    if let parsed = CloudStorageRouter.parseDeferredLinkedURL(candidate),
                       let profile = app.linkedStorageProfiles.first(where: { $0.id == parsed.profileID }),
                       profile.kind == .googleDrive {
                        let fid = (parsed.extraID?.isEmpty == false)
                            ? parsed.extraID!
                            : parsed.remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                        if !fid.isEmpty { return fid }
                    }
                }
                return nil
            }()
            let extractedDriveFileID: String? = DrivePublicResolver.extractFileID(from: playable)
                ?? origDriveURL.flatMap(DrivePublicResolver.extractFileID(from:))
                ?? linkedGoogleDriveFileID
                ?? (lastKnownDriveIdentity?.itemID == target.id ? lastKnownDriveIdentity?.fileID : nil)

            let driveResourceKey: String? = {
                for candidate in [playable, origDriveURL].compactMap({ $0 }) {
                    if let comps = URLComponents(url: candidate, resolvingAgainstBaseURL: false),
                       let rk = comps.queryItems?.first(where: { $0.name.caseInsensitiveCompare("resourcekey") == .orderedSame })?.value,
                       !rk.isEmpty {
                        return rk
                    }
                }
                return (lastKnownDriveIdentity?.itemID == target.id) ? lastKnownDriveIdentity?.resourceKey : nil
            }()

            if let driveFileID = extractedDriveFileID, !driveFileID.isEmpty {
                lastKnownDriveIdentity = (itemID: target.id, fileID: driveFileID, resourceKey: driveResourceKey)
            }

            let isGoogleDriveCandidate = !isOfflineDownloadedMedia && !playable.isFileURL && !targetIsLive && (
                DrivePublicResolver.isGoogleDriveDownloadURL(playable)
                    || usingDriveFastStream
                    || extractedDriveFileID != nil
            )

            let itemTag = app.cinemaSession.selectedDriveQualityTagByItemID[target.id]
            let seriesTag = app.cinemaSession.selectedDriveQualityTagBySeriesKey[activeSeriesKey]
            let effectiveTag = itemTag ?? seriesTag
            let currentEngine = effectiveEngineMode

            if isGoogleDriveCandidate {
                PlaybackBandwidthGate.setActive(true)
                let oauthBearer: String? = {
                    let hdrs = CloudHTTPAuthRegistry.shared.headers(for: playable)
                    for (k, v) in hdrs where k.caseInsensitiveCompare("Authorization") == .orderedSame {
                        if v.lowercased().hasPrefix("bearer ") {
                            let tok = String(v.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
                            if !tok.isEmpty { return tok }
                        }
                    }
                    return nil
                }()

                var fastResult: DrivePlaybackResult? = nil
                if let driveFileID = extractedDriveFileID, !driveFileID.isEmpty {
                    fastResult = await DrivePlaybackResolver.shared.resolveFastVideoStreams(
                        fileID: driveFileID,
                        resourceKey: driveResourceKey,
                        oauthBearerToken: oauthBearer,
                        forceRefresh: forceReload && (!preserveDiskCache || wasRecoveringFromError)
                    )
                    guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                    if let fastResult, !fastResult.options.isEmpty {
                        app.cinemaSession.driveFastPlaybackByItemID[target.id] = fastResult
                    }
                }

                let hasExternalSubs = !cues.isEmpty || !importedCues.isEmpty || resolvedSubURL != nil
                let forceFastForDefaultEngine = (currentEngine == .videoToolbox) && (itemTag != -1)
                let chosenFastOption: DrivePlaybackOption? = {
                    guard let fastResult, !fastResult.options.isEmpty else { return nil }
                    if currentEngine == .ffmpegVLC {
                        if let itemTag, itemTag > 0 {
                            return fastResult.options.first(where: { $0.itag == itemTag })
                        }
                        return nil
                    }
                    if forceFastForDefaultEngine {
                        if let itemTag, itemTag > 0, let matched = fastResult.options.first(where: { $0.itag == itemTag }) {
                            return matched
                        }
                        return fastResult.bestFastOption
                    }
                    if let effectiveTag {
                        if effectiveTag == -1 { return nil }
                        return fastResult.options.first(where: { $0.itag == effectiveTag }) ?? fastResult.bestFastOption
                    }
                    return fastResult.preferredAutoOption(
                        filenameHint: target.title,
                        badgeHint: target.badge,
                        hasExternalSubtitles: hasExternalSubs,
                        preferRawForEmbeddedSubContainers: false
                    )
                }()

                if let fastOpt = chosenFastOption {
                    playable = fastOpt.url
                    driveContentType = fastOpt.mimeType
                    usingDriveFastStream = true
                    syncDriveFastCookie(for: fastOpt)
                    let isEmbeddedSubContainer = CinemaFormatSupport.requiresExtendedDecoder(
                        origDriveURL ?? playable,
                        badge: target.badge,
                        contentType: nil
                    )
                    if effectiveTag == nil && isEmbeddedSubContainer
                        && !app.cinemaSession.shownDriveMKVHintSeriesKeys.contains(activeSeriesKey) {
                        app.cinemaSession.shownDriveMKVHintSeriesKeys.insert(activeSeriesKey)
                        app.showHUD("Đang phát Drive \(fastOpt.qualityBadge)")
                    }
                } else if DrivePublicResolver.isGoogleDriveDownloadURL(playable) {
                    let driveRes = await DrivePublicResolver.resolveDirectPlayableURL(
                        for: playable,
                        filenameHint: target.title,
                        badgeHint: target.badge,
                        playIntent: true,
                        profile: .video
                    )
                    guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
                    if let err = driveRes.errorMessage {
                        if let fallbackFast = fastResult?.bestFastOption {
                            playable = fallbackFast.url
                            driveContentType = fallbackFast.mimeType
                            usingDriveFastStream = true
                            syncDriveFastCookie(for: fallbackFast)
                            app.showHUD("File gốc đạt giới hạn tải — tự chuyển luồng nhanh Drive \(fallbackFast.qualityBadge)")
                        } else {
                            PlaybackBandwidthGate.setActive(false)
                            playbackErrorMessage = err
                            app.showHUD(err)
                            return
                        }
                    } else {
                        playable = driveRes.url
                        driveContentType = driveRes.contentType
                    }
                }
            }
            cachedResolvedPlayURLItemID = targetID
            cachedResolvedPlayURL = playable
            cachedResolvedContentType = driveContentType

            // Materialize iCloud Drive stub if this is an evicted local file
            if playable.isFileURL {
                _ = await LocalFileAccessHelper.ensureLocalReady(playable, timeoutSeconds: 15)
                guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }
            }

            let isAbyssStream = AbyssHydraxStreamEngine.isAbyssScheme(playable)
            let isHLS = !isAbyssStream && (
                HLSAdCleaner.isHLSURL(playable)
                || MeineHLSResourceLoader.isCustomHLSScheme(playable)
                || (driveContentType?.lowercased().contains("mpegurl") ?? false)
            )
            let isExtensionlessLive = targetIsLive && playable.pathExtension.isEmpty && !isHLS
            let needsExtendedContainer = !isAbyssStream && CinemaFormatSupport.requiresExtendedDecoder(playable, badge: activeItem.badge, contentType: driveContentType)
            let preferVLC: Bool
            if isAbyssStream {
                // Native in-process Abyss/Hydrax MP4 uses AVAssetResourceLoaderDelegate (hardware AVPlayer + PiP!)
                preferVLC = false
            } else {
                switch currentEngine {
                case .ffmpegVLC:
                    preferVLC = true
                case .videoToolbox:
                    if !usingDriveFastStream && needsExtendedContainer {
                        if itemTag == -1 {
                            preferVLC = true
                            app.showHUD("Bản gốc MKV/WebM sử dụng bộ giải mã Mở rộng (VLC)")
                        } else if isGoogleDriveCandidate {
                            PlaybackBandwidthGate.setActive(false)
                            playbackErrorMessage = "Tệp MKV này chưa có bản luồng nhanh trên Google Drive cho trình Mặc định. Hãy chọn 'Mở trình phát Drive' hoặc 'Dùng Mở rộng (VLC)'."
                            return
                        } else {
                            preferVLC = false
                        }
                    } else {
                        preferVLC = false
                    }
                case .auto:
                    if usingDriveFastStream {
                        // Direct fast-start H.264/AAC MP4 or HLS on Google edge CDN -> hardware AVPlayer!
                        preferVLC = false
                    } else if (targetIsLive && (app.cinemaDefaults.iptvPreferVLCForLive || isExtensionlessLive))
                        || (isTorrStream && app.torrServerConfig.preferVLC) {
                        preferVLC = true
                    } else {
                        preferVLC = needsExtendedContainer
                    }
                }
            }

            PlaybackBandwidthGate.setActive(!isOfflineDownloadedMedia && !playable.isFileURL)

            // Tier 1: AVPlayer VOD HLS uses zero-socket in-process `MeineHLSResourceLoader` (background-PiP-proof!).
            // VLCKit uses `LocalHLSProxyServer` (bridging `meine-hls-inline://` and `meine-hlss://`/`meine-hls://` if needed) + `LocalMediaHeaderProxy` with Referer support.
            // Direct Google Drive fast-start `videoplayback`/HLS bypasses both proxies for native GGC HTTP/2 range scrubbing.
            var effectiveURL = playable
            if preferVLC {
                let vlcPrep = await prepareVLCURL(from: playable, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                if let err = vlcPrep.errorMessage {
                    isResolvingStream = false
                    playbackErrorMessage = err
                    return
                }
                effectiveURL = vlcPrep.url
            } else if (targetIsLive || (!isHLS && MeineNetworkRoutingManager.shared.requiresInProcessMediaProxy(for: playable)))
                && !isAbyssStream
                && !usingDriveFastStream
                && !MeineHLSResourceLoader.isCustomHLSScheme(playable)
                && LocalMediaHeaderProxy.needsRelay(
                    for: playable,
                    headers: CloudHTTPAuthRegistry.shared.headers(for: playable),
                    includeReferer: true
                ) {
                effectiveURL = await LocalMediaHeaderProxy.shared.relayedURL(
                    for: playable,
                    filenameHint: activeItem.title,
                    badgeHint: activeItem.badge,
                    isAudio: false,
                    useChunkBuffer: false
                )
            } else if !isOfflineDownloadedMedia
                && !isAbyssStream
                && !usingDriveFastStream
                && !MeineHLSResourceLoader.isCustomHLSScheme(playable)
                && !isHLS
                && CloudStreamResourceLoader.shouldUseResourceLoader(for: playable, isLive: targetIsLive, isHLS: isHLS) {
                effectiveURL = await prepareCinemaAVURL(
                    from: playable,
                    filenameHint: activeItem.title,
                    badgeHint: activeItem.badge
                )
            }
            guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }

            let savedResume: (seconds: Double, toast: String?)? = targetIsLive ? nil : resolvedResumeMark(for: activeItem, explicitResumeAt: resumeAt)

            isResolvingStream = false
            host.preferEmbeddedLegibleAutoSelect = cues.isEmpty && importedCues.isEmpty
            host.load(
                url: effectiveURL,
                preferVLC: preferVLC,
                isLive: targetIsLive,
                badge: activeItem.badge,
                contentType: driveContentType,
                isDriveStream: isDriveSource,
                startTime: nil,
                cleanHLSAds: isOfflineDownloadedMedia ? false : app.cinemaHLSAdBlockEnabled
            )
            host.setRate(targetIsLive ? 1.0 : playbackRate)
            host.setSubtitleDelay(cueTimeOffsetSeconds)
            host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
            host.configureColorPreset(app.effectiveCinemaColorPreset(forSeriesKey: activeSeriesKey), attachNow: false)
            syncPiPCaptionProvider()
            refreshLocalFolderSubtitlesAndEmbeddedTracks(
                for: playable.isFileURL ? playable : currentLocalVideoURL,
                generation: gen
            )
            if !targetIsLive, let mark = savedResume {
                app.cinemaSession.pendingSeekTarget = mark.seconds
                app.cinemaSession.pendingSeekDeadline = Date().addingTimeInterval(4.0)
                host.seek(to: mark.seconds)
                clock.seconds = mark.seconds
                if let toast = mark.toast { app.showHUD(toast) }
            }
            host.play()
            if !host.usingVLC {
                app.cinemaSession.configurePiPIfNeeded()
            }
            armHide()
            if !host.usingVLC && !targetIsLive {
                await host.attachAudioMixIfPossible()
                guard !Task.isCancelled, bootGeneration == gen else { return }
                await host.attachVideoColorCompositionIfNeeded()
                guard !Task.isCancelled, bootGeneration == gen else { return }
                if !isDriveSource {
                    await readNaturalSize()
                }
            } else if !host.usingVLC && targetIsLive {
                await readNaturalSize()
            }
            if !targetIsLive, !ProcessInfo.processInfo.isLowPowerModeEnabled, let nextEp = cachedNextEpisode {
                try? await Task.compatSleep(seconds: 3.5)
                guard !Task.isCancelled, bootGeneration == gen else { return }
                await EpisodeStreamPrewarmCache.shared.prewarm(item: nextEp, prewarmHLS: false)
            }
        }
    }

    /// Routes progressive Drive/Cloud VOD streams for Cinema `AVPlayer` via pull-paced `LocalMediaHeaderProxy` (`127.0.0.1` + `&cb=1`),
    /// strictly gating `&cb=1` chunk buffering to Cloud/Drive hosts (never generic plugin MP4s!).
    private func prepareCinemaAVURL(from upstream: URL, filenameHint: String? = nil, badgeHint: String? = nil) async -> URL {
        let isCloudOrDrive = DrivePublicResolver.isGoogleDriveDownloadURL(upstream)
            || CloudMediaTypeSniffer.isCloudHost(upstream)
        let relayed = await LocalMediaHeaderProxy.shared.relayedURL(
            for: upstream,
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            useChunkBuffer: isCloudOrDrive
        )
        if relayed.host == "127.0.0.1" {
            return relayed
        }
        if isCloudOrDrive {
            return CloudStreamResourceLoader.resourceLoaderURL(
                for: upstream,
                filenameHint: filenameHint,
                badgeHint: badgeHint
            )
        }
        return upstream
    }

    private func prepareVLCURL(from url: URL, filenameHint: String? = nil, badgeHint: String? = nil) async -> (url: URL, errorMessage: String?) {
        let rawScheme = (url.scheme ?? "").lowercased()
        if rawScheme == "meine-hls-inline" {
            let bridged = await MeineHLSResourceLoader.shared.bridgeInlineURLForVLC(url)
            return (bridged, nil)
        }
        let wasCustomHLSScheme = MeineHLSResourceLoader.isCustomHLSScheme(url)
        var out = CinemaPlaybackHost.resolveHeaderLookupURL(from: url)
        if CloudDriveResolver.isDeferredCloudURL(out) {
            let deferred = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(out, sourceIDKey: sourceID.rawValue)
            if let err = deferred.errorMessage { return (out, err) }
            out = deferred.url
        }
        if !out.isFileURL && DrivePublicResolver.isGoogleDriveDownloadURL(out) {
            let driveRes = await DrivePublicResolver.resolveDirectPlayableURL(
                for: out,
                filenameHint: filenameHint,
                badgeHint: badgeHint,
                playIntent: true,
                profile: .video
            )
            if let err = driveRes.errorMessage { return (out, err) }
            out = driveRes.url
        }
        if !out.isFileURL {
            let hdrs = CloudHTTPAuthRegistry.shared.headers(for: out)
            let isHLS = wasCustomHLSScheme
                || HLSAdCleaner.isHLSURL(out)
                || (cachedResolvedContentType?.lowercased().contains("mpegurl") ?? false)
            if wasCustomHLSScheme || (!isLiveChannel && isHLS && (app.cinemaHLSAdBlockEnabled || LocalMediaHeaderProxy.needsRelay(for: out, headers: hdrs, includeReferer: true))) {
                return (await LocalHLSProxyServer.shared.proxiedURL(for: out, assumeHLS: true), nil)
            }
            let useChunkBuf = !isLiveChannel && !isHLS
                && (DrivePublicResolver.isGoogleDriveDownloadURL(out) || CloudMediaTypeSniffer.isCloudHost(out))
            if LocalMediaHeaderProxy.needsRelay(for: out, headers: hdrs, includeReferer: true) || useChunkBuf {
                return (
                    await LocalMediaHeaderProxy.shared.relayedURL(
                        for: out,
                        filenameHint: filenameHint,
                        badgeHint: badgeHint,
                        useChunkBuffer: useChunkBuf
                    ),
                    nil
                )
            }
        }
        return (out, nil)
    }

    private static func unwrapAVPlayerErrorInfo(item: AVPlayerItem?) -> (httpStatus: Int?, message: String?, isLoopbackConnRefused: Bool, isCodecOrFormatError: Bool) {
        var current: NSError? = item?.error as NSError?
        var bestStatus: Int?
        var bestMessage: String?
        var isLoopbackConnRefused = false
        var sawNetworkOrCloudError = false
        var sawCodecError = false
        let itemURL = (item?.asset as? AVURLAsset)?.url
        let isLocalRelay = (itemURL?.host == "127.0.0.1" || itemURL?.host == "localhost") && (itemURL?.path.hasPrefix("/relay") == true)

        var depth = 0
        while let err = current, depth < 8 {
            depth += 1
            if err.domain == NSURLErrorDomain {
                sawNetworkOrCloudError = true
                if isLocalRelay && (err.code == NSURLErrorCannotConnectToHost || err.code == NSURLErrorNetworkConnectionLost) {
                    isLoopbackConnRefused = true
                }
            }
            if err.domain == "app.meine.cloudstream" {
                sawNetworkOrCloudError = true
                bestStatus = (err.userInfo["httpStatus"] as? Int) ?? err.code
                bestMessage = err.localizedDescription
                break
            }
            if (err.domain == AVFoundationErrorDomain && [-11800, -11819, -11821, -11828, -11829, -11833, -11834, -11850].contains(err.code))
                || (err.domain == "CoreMediaErrorDomain" && [-12642, -12645, -12660, -12847, -12848, -12884, -12889, -12939].contains(err.code)) {
                sawCodecError = true
            }
            if let st = err.userInfo["httpStatus"] as? Int, bestStatus == nil {
                bestStatus = st
            }
            if bestMessage == nil && !err.localizedDescription.isEmpty {
                bestMessage = err.localizedDescription
            }
            current = err.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        if bestStatus == nil, let events = item?.errorLog()?.events {
            for ev in events.reversed() {
                let code = abs(ev.errorStatusCode)
                if [401, 403, 404, 429].contains(code) {
                    bestStatus = code
                    if bestMessage == nil, let comment = ev.errorComment, !comment.isEmpty {
                        bestMessage = comment
                    }
                    break
                }
            }
        }
        // Recover structured Vietnamese Drive/Cloud error messages even when AVPlayer streamed via `127.0.0.1` loopback!
        if let itemURL,
           let upstream = LocalMediaHeaderProxy.decodeUpstreamURL(from: itemURL)
               ?? CloudStreamResourceLoader.decodeOriginalURL(from: itemURL),
           let recorded = CloudMediaChunkBuffer.shared.lastTerminalError(for: upstream) {
            bestStatus = recorded.httpStatus
            bestMessage = recorded.message
            isLoopbackConnRefused = false
            sawNetworkOrCloudError = true
        }
        let isCodec = sawCodecError && !sawNetworkOrCloudError && bestStatus == nil
        return (bestStatus, bestMessage, isLoopbackConnRefused, isCodec)
    }

    private static func fetchSubtitleText(
        from url: URL,
        sourceIDKey: String? = nil,
        fallbackReferer: String? = nil
    ) async -> String? {
        if url.isFileURL {
            _ = await LocalFileAccessHelper.ensureLocalReady(url, timeoutSeconds: 8)
            guard let rawData = try? Data(contentsOf: url) else { return nil }
            let decompressed = CinemaSubtitleDecompressor.decompressIfNeeded(rawData)
            return TextEncodingDecoder.decode(decompressed)
        }
        let cacheKey = "sub:\(url.absoluteString)"
        if let cached = await LRUDiskCache.shared.get(key: cacheKey) {
            let decompressed = CinemaSubtitleDecompressor.decompressIfNeeded(cached)
            if let decoded = TextEncodingDecoder.decode(decompressed),
               !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return decoded
            }
        }

        let isDeferred = CloudDriveResolver.isDeferredCloudURL(url)
        var effectiveURL = url
        if isDeferred {
            let resolved = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(url, sourceIDKey: sourceIDKey)
            guard resolved.errorMessage == nil else { return nil }
            effectiveURL = resolved.url
        }

        func decodeSubtitleResponse(data: Data, http: HTTPURLResponse) -> (decoded: String, raw: Data)? {
            guard (200..<300).contains(http.statusCode),
                  !(http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/html") ?? false) else {
                return nil
            }
            let decompressed = CinemaSubtitleDecompressor.decompressIfNeeded(data)
            guard let decoded = TextEncodingDecoder.decode(decompressed) else { return nil }
            let lower = decoded.prefix(200).lowercased()
            guard !lower.contains("<!doctype html"), !lower.contains("<html") else { return nil }
            return (decoded, decompressed)
        }

        func fetchOnce(candidate: URL) async -> (decoded: String, raw: Data, status: Int)? {
            let isDrive = DrivePublicResolver.isGoogleDriveDownloadURL(candidate)
                || CloudMediaTypeSniffer.isGoogleHTTPSHost(candidate)
            let signedInFlag = isDrive ? await DrivePublicResolver.shouldUseSignedInSession(for: candidate) : false
            let useSignedIn = isDrive && (signedInFlag || GoogleDriveAuthSession.shared.hasSignedInSession)
            let sessions: [URLSession] = useSignedIn
                ? [GoogleDriveAuthSession.shared.dataSession, MeineNetwork.apiSession]
                : [MeineNetwork.apiSession]
            var lastStatus = 0
            for session in sessions {
                var req = URLRequest(url: candidate)
                req.timeoutInterval = 18
                req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                if !isDrive && req.value(forHTTPHeaderField: "Referer") == nil {
                    if let ref = fallbackReferer?.trimmingCharacters(in: .whitespacesAndNewlines), !ref.isEmpty {
                        req.setValue(ref, forHTTPHeaderField: "Referer")
                    } else if let scheme = candidate.scheme, let host = candidate.host {
                        req.setValue("\(scheme)://\(host)/", forHTTPHeaderField: "Referer")
                    }
                }
                if let (data, resp) = try? await session.data(for: req),
                   let http = resp as? HTTPURLResponse {
                    lastStatus = http.statusCode
                    if let ok = decodeSubtitleResponse(data: data, http: http) {
                        return (ok.decoded, ok.raw, http.statusCode)
                    }
                    // Retry ONCE without Referer/Origin on HTTP 403 (some subtitle CDNs reject cross-origin Referers)
                    if http.statusCode == 403, req.value(forHTTPHeaderField: "Referer") != nil {
                        var retryReq = req
                        retryReq.setValue(nil, forHTTPHeaderField: "Referer")
                        retryReq.setValue(nil, forHTTPHeaderField: "Origin")
                        if let (retryData, retryResp) = try? await session.data(for: retryReq),
                           let retryHTTP = retryResp as? HTTPURLResponse {
                            lastStatus = retryHTTP.statusCode
                            if let okRetry = decodeSubtitleResponse(data: retryData, http: retryHTTP) {
                                return (okRetry.decoded, okRetry.raw, retryHTTP.statusCode)
                            }
                        }
                    }
                }
            }
            return lastStatus > 0 ? ("", Data(), lastStatus) : nil
        }

        var candidates: [URL] = [effectiveURL]
        if effectiveURL.absoluteString.contains("drive.usercontent.google.com"),
           let id = URLComponents(url: effectiveURL, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
           let fallback = DrivePublicResolver.legacyFallbackDownload(fileID: id) {
            candidates.append(fallback)
        }
        var sawAuthExpiry = false
        for candidate in candidates {
            if let res = await fetchOnce(candidate: candidate) {
                if !res.raw.isEmpty {
                    try? await LRUDiskCache.shared.put(key: cacheKey, data: res.raw)
                    return res.decoded
                }
                if res.status == 401 || res.status == 403 || res.status == 410 {
                    sawAuthExpiry = true
                }
            }
        }

        if isDeferred && sawAuthExpiry {
            await CloudDriveResolver.invalidateDeferredURL(url)
            let refreshed = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(
                url,
                sourceIDKey: sourceIDKey,
                forceRefresh: true
            )
            if refreshed.errorMessage == nil,
               let res = await fetchOnce(candidate: refreshed.url),
               !res.raw.isEmpty {
                try? await LRUDiskCache.shared.put(key: cacheKey, data: res.raw)
                return res.decoded
            }
        }
        return nil
    }

    private func switchToEpisode(_ next: CatalogItem) {
        if !isLiveChannel {
            persist()
        }
        triedEditionItemIDs.removeAll()
        activeItem = next
        clock.seconds = 0
        app.showHUD("Đang chuyển: \(next.title)")
        zapDebounceTask?.cancel()
        if isLiveChannel {
            // Coalesce rapid Prev/Next channel zapping by 150ms so 5 rapid taps open ONLY the final channel!
            zapDebounceTask = Task { @MainActor in
                try? await Task.compatSleep(milliseconds: 150)
                guard !Task.isCancelled, activeItem.id == next.id else { return }
                zapDebounceTask = nil
                boot(for: next)
            }
        } else {
            zapDebounceTask = nil
            boot(for: next)
        }
    }

    private func resolvedResumeMark(for target: CatalogItem, explicitResumeAt: Double?) -> (seconds: Double, toast: String?)? {
        if let explicitResumeAt, explicitResumeAt > 1 {
            return (explicitResumeAt, nil)
        }
        let ref = app.mediaRef(sourceID: sourceID, item: target)
        guard let snapshot = app.progress(for: ref) else { return nil }
        let playing = clock.length > 0 ? CompatDuration.seconds(clock.length) : nil
        let decision = ResumePolicy.decide(snapshot: snapshot, nowPlayingDuration: playing)
        switch decision.action {
        case .resume(let from, let toast):
            let mark = Double(from.components.seconds) + Double(from.components.attoseconds) / 1e18
            return mark > 1 ? (mark, toast) : nil
        default:
            return nil
        }
    }

    private func readNaturalSize() async {
        guard let asset = host.player.currentItem?.asset else { return }
        let tracks = try? await asset.loadTracks(withMediaType: .video)
        guard let track = tracks?.first else { return }
        if let size = try? await track.load(.naturalSize), size.width > 0, size.height > 0 {
            let transform = (try? await track.load(.preferredTransform)) ?? .identity
            let box = CGRect(origin: .zero, size: size).applying(transform)
            let measured = CGSize(width: abs(box.width), height: abs(box.height))
            videoSize = measured
            app.cinemaSession.videoSize = measured
        }
    }

    private func syncDriveFastCookie(for opt: DrivePlaybackOption) {
        if let cookie = opt.requiredCookieHeader, !cookie.isEmpty {
            CloudHTTPAuthRegistry.shared.register(
                urlPrefix: opt.url.absoluteString,
                headers: ["Cookie": cookie],
                sourceID: sourceID.rawValue
            )
        } else if let host = opt.url.host {
            CloudHTTPAuthRegistry.shared.clearCookieHeader(forHost: host)
        }
    }

    private func rescueDriveFastStreamToRaw(failGen: Int) async -> Bool {
        let origDriveURL = app.downloads.linkedPlaybackDeferredURL(sourceID: sourceID, itemID: activeItem.id)
            ?? activeItem.streamURL.flatMap(MediaLocator.url)
        guard let origDriveURL else { return false }
        let resumeSec = clock.seconds
        var rawCandidate = origDriveURL
        if CloudDriveResolver.isDeferredCloudURL(rawCandidate) {
            let d = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(rawCandidate, sourceIDKey: sourceID.rawValue)
            guard !Task.isCancelled && bootGeneration == failGen else { return true }
            if let err = d.errorMessage {
                PlaybackBandwidthGate.setActive(false)
                playbackErrorMessage = err
                host.stopAll()
                return true
            }
            rawCandidate = d.url
        }
        var rawCType: String? = nil
        if DrivePublicResolver.isGoogleDriveDownloadURL(rawCandidate) {
            let dRes = await DrivePublicResolver.resolveDirectPlayableURL(
                for: rawCandidate,
                filenameHint: activeItem.title,
                badgeHint: activeItem.badge,
                playIntent: true,
                profile: .video
            )
            guard !Task.isCancelled && bootGeneration == failGen else { return true }
            if let err = dRes.errorMessage {
                PlaybackBandwidthGate.setActive(false)
                playbackErrorMessage = err
                host.stopAll()
                return true
            }
            rawCandidate = dRes.url
            rawCType = dRes.contentType
        }
        let rawNeedsVLC = CinemaFormatSupport.requiresExtendedDecoder(rawCandidate, badge: activeItem.badge, contentType: rawCType)
        let readyRaw: URL
        if rawNeedsVLC {
            let prep = await prepareVLCURL(from: rawCandidate, filenameHint: activeItem.title, badgeHint: activeItem.badge)
            guard !Task.isCancelled && bootGeneration == failGen else { return true }
            if let err = prep.errorMessage {
                PlaybackBandwidthGate.setActive(false)
                playbackErrorMessage = err
                host.stopAll()
                return true
            }
            readyRaw = prep.url
        } else if !HLSAdCleaner.isHLSURL(rawCandidate) && CloudStreamResourceLoader.shouldUseResourceLoader(for: rawCandidate, isLive: false, isHLS: false) {
            readyRaw = await prepareCinemaAVURL(from: rawCandidate, filenameHint: activeItem.title, badgeHint: activeItem.badge)
            guard !Task.isCancelled && bootGeneration == failGen else { return true }
        } else {
            readyRaw = rawCandidate
        }
        cachedResolvedPlayURLItemID = activeItem.id
        cachedResolvedPlayURL = rawCandidate
        cachedResolvedContentType = rawCType
        host.load(
            url: readyRaw,
            preferVLC: rawNeedsVLC,
            isLive: false,
            badge: activeItem.badge,
            contentType: rawCType,
            isDriveStream: true,
            startTime: rawNeedsVLC && resumeSec > 1 ? resumeSec : nil
        )
        host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
        if !rawNeedsVLC && resumeSec > 1 { host.seek(to: resumeSec) }
        host.play()
        app.showHUD("Đang chuyển sang bản gốc Google Drive…")
        return true
    }

    private func playbackTickLoop() async {
        var lastSave = Date.distantPast
        var lastTickAt: Date? = nil

        while !Task.isCancelled {
            let now = Date()
            let tickSeconds: Double = lastTickAt.map { min(max(now.timeIntervalSince($0), 0.1), 1.0) } ?? 0.25
            lastTickAt = now
            if host.usingWebPlayer {
                host.syncWebBridgeState()
                let webDur = host.durationSeconds()
                if webDur > 1 && abs(clock.length - webDur) >= 0.5 {
                    clock.length = webDur
                }
            } else if host.usingVLC {
                host.pollVLCState()
            } else {
                host.syncAVPlayerState()
            }
            if scrubOverlay.label == nil && !clock.isSliderScrubbing && !isPerformingSmoothSkip {
                let t = host.currentSeconds()
                if let pending = app.cinemaSession.pendingSeekTarget,
                   let deadline = app.cinemaSession.pendingSeekDeadline {
                    if abs(t - pending) < 0.75 || now >= deadline {
                        app.cinemaSession.pendingSeekTarget = nil
                        app.cinemaSession.pendingSeekDeadline = nil
                        if t.isFinite && t >= 0 && abs(clock.seconds - t) >= 0.18 { clock.seconds = t }
                    } else if abs(clock.seconds - pending) >= 0.18 {
                        clock.seconds = pending
                    }
                } else if t.isFinite && t >= 0 && abs(clock.seconds - t) >= 0.18 {
                    clock.seconds = t
                }
            }
            let bufSec = host.bufferedEndSeconds()
            if bufSec.isFinite && bufSec >= 0 && abs(clock.bufferedSeconds - bufSec) >= 0.8 {
                clock.bufferedSeconds = bufSec
            }
            if activeCues.isEmpty {
                if didApplySavedEmbeddedSubGen != bootGeneration,
                   let savedSubPref = app.savedSubtitlePreference(forSeriesKey: activeSeriesKey) {
                    let embeddedTracks = host.availableEmbeddedSubtitleTracks()
                    if !embeddedTracks.isEmpty {
                        didApplySavedEmbeddedSubGen = bootGeneration
                        if savedSubPref == "off" {
                            host.selectEmbeddedSubtitleTrack(id: nil)
                        } else if savedSubPref.hasPrefix("emb:") {
                            let wanted = String(savedSubPref.dropFirst("emb:".count))
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                                .lowercased()
                            if !wanted.isEmpty,
                               let match = embeddedTracks.first(where: { $0.title.lowercased() == wanted || $0.title.lowercased().contains(wanted) }),
                               !match.isSelected {
                                host.selectEmbeddedSubtitleTrack(id: match.id)
                            }
                        }
                    }
                }
                let embText = host.liveLegibleText.trimmingCharacters(in: .whitespacesAndNewlines)
                if embText.isEmpty {
                    if embeddedLegibleTranslatedText != nil { embeddedLegibleTranslatedText = nil }
                    if !lastTranslatedLegibleSource.isEmpty { lastTranslatedLegibleSource = "" }
                } else if subtitleDisplayMode != .original && embText != lastTranslatedLegibleSource {
                    translateEmbeddedLegibleCueIfNeeded(embText)
                }
            }
            if app.cinemaSession.isPiPActive {
                let pipCap = resolvedActiveCaptionForPiP(at: clock.seconds)
                app.cinemaSession.updatePiPCaption(
                    primary: pipCap.primary,
                    secondary: pipCap.secondary,
                    hdr: pipCap.hdr
                )
            }
            if subtitleTTS.isEnabled {
                let voiceOverride = app.cinemaDefaults.subtitleDubbingAIVoiceOverride
                let ttsCfg: AIGatewayConfig? = app.ttsCapableAIProviders.isEmpty
                    ? nil
                    : app.activeTTSGatewayConfig(voiceOverride: voiceOverride)
                let adjustedNow = clock.seconds - cueTimeOffsetSeconds
                let hasPrepopulatedCueNow = !activeCues.isEmpty && currentCue(at: adjustedNow) != nil
                if !activeCues.isEmpty && (!hardsubOCR.isLiveRunning || hasPrepopulatedCueNow) {
                    subtitleTTS.update(
                        currentTime: adjustedNow,
                        cues: activeCues,
                        translatedMap: subtitleTranslator.translatedByCueID,
                        displayMode: subtitleDisplayMode,
                        isPlaying: host.isPlaying,
                        aiConfig: ttsCfg
                    )
                } else if !host.liveLegibleText.isEmpty && !hardsubOCR.isLiveRunning {
                    let rawLegible = host.liveLegibleText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !rawLegible.isEmpty {
                        let spokenText: String
                        if subtitleDisplayMode != .original,
                           let trans = embeddedLegibleTranslatedText?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !trans.isEmpty {
                            spokenText = trans
                        } else {
                            spokenText = rawLegible
                        }
                        let keySuffix = (subtitleDisplayMode != .original && embeddedLegibleTranslatedText != nil) ? "tr" : "orig"
                        subtitleTTS.speakLiveCaption(
                            key: "legible-\(host.liveLegibleSequence)-\(keySuffix)",
                            text: spokenText,
                            estimatedDuration: 3.0,
                            isPlaying: host.isPlaying,
                            aiConfig: ttsCfg
                        )
                    }
                } else if hardsubOCR.isLiveRunning, let cap = hardsubOCR.displayCaption, !hardsubOCR.liveCaptionKey.isEmpty {
                    subtitleTTS.speakLiveCaption(
                        key: hardsubOCR.liveCaptionKey,
                        text: cap.primary,
                        estimatedDuration: 3.0,
                        isPlaying: host.isPlaying,
                        aiConfig: ttsCfg
                    )
                } else if liveSTT.isRunning, let speakable = liveSTT.currentSpeakableCaption {
                    subtitleTTS.speakLiveCaption(
                        key: "stt-\(speakable.id)",
                        text: speakable.text,
                        estimatedDuration: 2.8,
                        isPlaying: host.isPlaying,
                        aiConfig: ttsCfg
                    )
                }
            }
            let total = host.durationSeconds()
            if total.isFinite && total > 0 && abs(clock.length - total) >= 0.5 { clock.length = total }
            if !isLiveChannel,
               sourceProvidedSkipSpan == nil,
               let streamCandidate = cachedResolvedPlayURL ?? playURL,
               let hlsSpan = MeineHLSResourceLoader.shared.hlsSkipMarkers(forStreamURL: streamCandidate),
               !hlsSpan.isEmpty {
                applySourceSkipMarkerSpan(hlsSpan)
            }
            if !isLiveChannel && clock.length > 30 && skipDetectAttemptedItemID != activeItem.id {
                let driveBufferReady = !host.isLoadedURLDriveStream
                    || (clock.seconds > 6.0 && clock.bufferedSeconds > clock.seconds + 5.0)
                let playerChaptersReady = !host.usingVLC || host.isVLCActivelyPlaying
                if driveBufferReady && playerChaptersReady {
                    triggerRealSkipDetectionIfNeeded(for: activeItem, duration: clock.length)
                }
            }

            // Sync Tier 1 HLS ad-block stats ONLY for active HLS streams (zero lock traffic on Drive/MP4/MKV!)
            if host.isLoadedURLHLS && !isLiveChannel {
                let stats = LocalHLSProxyServer.shared.currentStats()
                if stats.segments != hlsAdBlockedStats.segments {
                    hlsAdBlockedStats = stats
                }
            }

            // Expire smooth skip Undo pill cleanly
            if let undo = skipUndoContext, now >= undo.expiresAt {
                skipUndoContext = nil
            }

            // Safe 0%-false-positive AVPlayer -> VLCKit undecodable-audio failover (non-HLS, non-Live, NEVER meine-abyss://)
            if !isLiveChannel
                && !isResolvingStream
                && playbackErrorMessage == nil
                && !host.usingVLC
                && !attemptedVLCForCurrentStream
                && host.consumeAVUndecodableAudioFlag(),
               let url = playURL {
                let failGen = bootGeneration
                let rawOrigURL = CinemaPlaybackHost.resolveHeaderLookupURL(from: url)
                if !AbyssHydraxStreamEngine.isAbyssScheme(rawOrigURL) && !AbyssHydraxStreamEngine.isAbyssScheme(url) {
                    attemptedVLCForCurrentStream = true
                    sessionEngineOverride = .ffmpegVLC
                    let resumeSec = clock.seconds
                    let isCloud = !rawOrigURL.isFileURL && (
                        DrivePublicResolver.isGoogleDriveDownloadURL(rawOrigURL)
                        || CloudMediaTypeSniffer.isGoogleHTTPSHost(rawOrigURL)
                        || CloudMediaTypeSniffer.isCloudHost(rawOrigURL)
                    )
                    let prep = await prepareVLCURL(from: rawOrigURL, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                    guard !Task.isCancelled && bootGeneration == failGen else { continue }
                    if prep.errorMessage == nil {
                        host.load(
                            url: prep.url,
                            preferVLC: true,
                            isLive: false,
                            badge: activeItem.badge,
                            contentType: cachedResolvedContentType,
                            isDriveStream: isCloud,
                            startTime: resumeSec > 1 ? resumeSec : nil
                        )
                        host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                        host.play()
                        app.showHUD("Âm thanh định dạng mở rộng — tự chuyển bộ giải mã VLC")
                        continue
                    }
                }
            }

            // Bidirectional AVPlayer <-> VLCKit Failover + Mirror Rotation + Explicit Error Surfacing (VOD & Live!)
            // On VOD/Drive, NEVER treat transient `AVPlayerItemFailedToPlayToEndTime` as fatal when `item.status != .failed`!
            let avItemFailedEnd = !host.usingVLC && host.consumeAVFailedEndFlag()
            let avFailed = !host.usingVLC && (host.player.currentItem?.status == .failed || (isLiveChannel && avItemFailedEnd))
            if avItemFailedEnd && !avFailed && !isLiveChannel && host.player.currentItem != nil {
                host.play()
            }
            let vlcFailed = host.usingVLC && host.isVLCFailedOrStopped(isLive: isLiveChannel)

            // Reset live failover counter after 15 seconds of continuous healthy live playback so long sessions stay self-healing
            if isLiveChannel && host.isPlaying && !host.isBuffering && !avFailed && !vlcFailed {
                tickCounters.liveHealthyTicks += 1
                if tickCounters.liveHealthyTicks >= 60 {
                    tickCounters.liveHealthyTicks = 0
                    liveFailoverAttempts = 0
                }
            } else if isLiveChannel {
                tickCounters.liveHealthyTicks = 0
            }

            if !isResolvingStream, (avFailed || vlcFailed), playbackErrorMessage == nil, let url = playURL {
                let failGen = bootGeneration
                let rawOrigURL = CinemaPlaybackHost.resolveHeaderLookupURL(from: url)
                var unwrapped: (httpStatus: Int?, message: String?, isLoopbackConnRefused: Bool, isCodecOrFormatError: Bool) = avFailed
                    ? Self.unwrapAVPlayerErrorInfo(item: host.player.currentItem)
                    : (httpStatus: nil, message: nil, isLoopbackConnRefused: false, isCodecOrFormatError: false)
                if unwrapped.httpStatus == nil,
                   let recorded = CloudMediaChunkBuffer.shared.lastTerminalError(for: rawOrigURL) {
                    unwrapped = (recorded.httpStatus, recorded.message, false, false)
                }
                let avHTTPStatus = unwrapped.httpStatus
                let avMsg = unwrapped.message
                let avMsgLower = (avMsg ?? "").lowercased()
                let isTerminalHTTP = avHTTPStatus.map { [401, 403, 404, 410, 429].contains($0) } ?? false
                let isCloudExpiryHTTP = avHTTPStatus.map { [401, 403, 410].contains($0) } ?? false
                let isQuotaMsg = avMsgLower.contains("giới hạn") || avMsgLower.contains("quota")
                let isDriveFastVideoPlayback = !rawOrigURL.isFileURL && CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(rawOrigURL)
                let isGoogleDriveURL = !rawOrigURL.isFileURL && (
                    isDriveFastVideoPlayback
                        || DrivePublicResolver.isGoogleDriveDownloadURL(rawOrigURL)
                        || CloudMediaTypeSniffer.isGoogleHTTPSHost(rawOrigURL)
                )
                let rawItemDeferredURL: URL? = (
                    app.downloads.linkedPlaybackDeferredURL(sourceID: sourceID, itemID: activeItem.id)
                        ?? activeItem.streamURL.flatMap(MediaLocator.url)
                ).flatMap { CloudDriveResolver.isDeferredCloudURL($0) ? $0 : nil }
                let isCloudDriveURL = !rawOrigURL.isFileURL && (
                    isGoogleDriveURL || CloudMediaTypeSniffer.isCloudHost(rawOrigURL) || rawItemDeferredURL != nil
                )
                // 1-shot silent refresh for Google Drive fast-start `videoplayback` (heals Wi-Fi <-> 5G IP change & ~3h TTL expiry!)
                if !isLiveChannel && isDriveFastVideoPlayback && liveFailoverAttempts == 0 {
                    liveFailoverAttempts += 1
                    let resumeSec = clock.seconds
                    let driveIdentity = activeGoogleDriveFileIdentity
                    let fid = app.cinemaSession.driveFastPlaybackByItemID[activeItem.id]?.fileID ?? driveIdentity?.fileID
                    let rk = driveIdentity?.resourceKey
                    let oauthLookupURL = fid.flatMap { URL(string: "https://www.googleapis.com/drive/v3/files/\($0)?alt=media") } ?? rawOrigURL
                    let oauthBearer = CloudHTTPAuthRegistry.shared.headers(for: oauthLookupURL)
                        .first(where: { $0.key.caseInsensitiveCompare("Authorization") == .orderedSame })?.value
                        .replacingOccurrences(of: "Bearer ", with: "", options: [.caseInsensitive, .anchored])
                    if let fid, !fid.isEmpty,
                       let refreshed = await DrivePlaybackResolver.shared.resolveFastVideoStreams(
                           fileID: fid,
                           resourceKey: rk,
                           oauthBearerToken: oauthBearer,
                           forceRefresh: true
                       ),
                       !refreshed.options.isEmpty {
                        guard !Task.isCancelled && bootGeneration == failGen else { continue }
                        app.cinemaSession.driveFastPlaybackByItemID[activeItem.id] = refreshed
                        let selTag = app.cinemaSession.selectedDriveQualityTagByItemID[activeItem.id]
                        let picked = selTag.flatMap { tag in refreshed.options.first(where: { $0.itag == tag }) }
                            ?? refreshed.bestFastOption
                        if let picked {
                            syncDriveFastCookie(for: picked)
                            let useVLC = (effectiveEngineMode == .ffmpegVLC)
                            var readyPickedURL = picked.url
                            if useVLC,
                               LocalMediaHeaderProxy.needsRelay(
                                   for: picked.url,
                                   headers: CloudHTTPAuthRegistry.shared.headers(for: picked.url)
                               ) {
                                readyPickedURL = await LocalMediaHeaderProxy.shared.relayedURL(
                                    for: picked.url,
                                    filenameHint: activeItem.title,
                                    badgeHint: activeItem.badge,
                                    useChunkBuffer: false
                                )
                                guard !Task.isCancelled && bootGeneration == failGen else { continue }
                            }
                            cachedResolvedPlayURLItemID = activeItem.id
                            cachedResolvedPlayURL = picked.url
                            cachedResolvedContentType = picked.mimeType
                            host.load(
                                url: readyPickedURL,
                                preferVLC: useVLC,
                                isLive: false,
                                badge: activeItem.badge,
                                contentType: picked.mimeType,
                                isDriveStream: true,
                                startTime: useVLC && resumeSec > 1 ? resumeSec : nil
                            )
                            host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                            if !useVLC && resumeSec > 1 { host.seek(to: resumeSec) }
                            host.play()
                            app.showHUD("Đã làm mới luồng nhanh Drive…")
                            continue
                        }
                    }
                }

                // Direct AVPlayer -> VLCKit jump on explicit codec/container/playlist error (NEVER on network/auth errors),
                // preserving already-downloaded NVMe segments and seamlessly bypassing blocking error modals even under `.videoToolbox`!
                if !isLiveChannel
                    && avFailed
                    && unwrapped.isCodecOrFormatError
                    && !attemptedVLCForCurrentStream
                    && !isTerminalHTTP
                    && !isQuotaMsg
                    && !AbyssHydraxStreamEngine.isAbyssScheme(rawOrigURL) {
                    attemptedVLCForCurrentStream = true
                    sessionEngineOverride = .ffmpegVLC
                    liveFailoverAttempts = max(liveFailoverAttempts, 1)
                    let resumeSec = clock.seconds
                    if isCloudDriveURL {
                        CloudMediaChunkBuffer.shared.resetSessionPreservingDisk(for: rawOrigURL)
                    }
                    let prep = await prepareVLCURL(from: rawOrigURL, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                    guard !Task.isCancelled && bootGeneration == failGen else { continue }
                    if let err = prep.errorMessage {
                        PlaybackBandwidthGate.setActive(false)
                        playbackErrorMessage = err
                        host.stopAll()
                        continue
                    }
                    host.load(
                        url: prep.url,
                        preferVLC: true,
                        isLive: false,
                        badge: activeItem.badge,
                        contentType: cachedResolvedContentType,
                        isDriveStream: isCloudDriveURL,
                        startTime: nil
                    )
                    host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                    if resumeSec > 1 { host.seek(to: resumeSec) }
                    host.play()
                    app.showHUD("Đã tự động chuyển trình phát mở rộng (VLC)")
                    continue
                }

                // Fast local loopback port-rebind recovery when iOS suspended NWListener during background pause
                // (rebinds to fresh 127.0.0.1 port in <30ms from NVMe cache WITHOUT evicting Drive cache or flipping to VLC!).
                if avFailed && unwrapped.isLoopbackConnRefused && !isLiveChannel && liveFailoverAttempts < 2 {
                    liveFailoverAttempts += 1
                    let resumeSec = clock.seconds
                    let reboundURL = await prepareCinemaAVURL(
                        from: rawOrigURL,
                        filenameHint: activeItem.title,
                        badgeHint: activeItem.badge
                    )
                    guard !Task.isCancelled && bootGeneration == failGen else { continue }
                    host.load(
                        url: reboundURL,
                        preferVLC: false,
                        isLive: false,
                        badge: activeItem.badge,
                        contentType: cachedResolvedContentType,
                        isDriveStream: isCloudDriveURL
                    )
                    host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                    if resumeSec > 1 {
                        app.cinemaSession.pendingSeekTarget = resumeSec
                        app.cinemaSession.pendingSeekDeadline = Date().addingTimeInterval(3.5)
                        host.seek(to: resumeSec, tolerance: CMTime(seconds: 1.0, preferredTimescale: 600))
                    }
                    host.play()
                    continue
                }

                // Engine-mode-independent Cloud Auth/Expiry Recovery (runs for BOTH AVPlayer & VLCKit BEFORE terminal stop!)
                if !isLiveChannel && isCloudExpiryHTTP {
                    let resumeSec = clock.seconds
                    if let deferredURL = rawItemDeferredURL, liveFailoverAttempts == 0 {
                        liveFailoverAttempts += 1
                        CloudMediaChunkBuffer.shared.invalidate(for: rawOrigURL)
                        LocalMediaHeaderProxy.shared.evictDriveCaches(for: rawOrigURL)
                        await CloudDriveResolver.invalidateDeferredURL(deferredURL)
                        let refreshed = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(
                            deferredURL,
                            sourceIDKey: sourceID.rawValue,
                            forceRefresh: true
                        )
                        guard !Task.isCancelled && bootGeneration == failGen else { continue }
                        if refreshed.errorMessage == nil {
                            let freshURL = refreshed.url
                            let useVLC: Bool = {
                                switch effectiveEngineMode {
                                case .ffmpegVLC: return true
                                case .videoToolbox: return false
                                case .auto:
                                    return host.usingVLC || CinemaFormatSupport.requiresExtendedDecoder(
                                        freshURL,
                                        badge: activeItem.badge,
                                        contentType: cachedResolvedContentType
                                    )
                                }
                            }()
                            let readyURL: URL
                            if useVLC {
                                let prep = await prepareVLCURL(from: freshURL, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                                guard !Task.isCancelled && bootGeneration == failGen else { continue }
                                if let err = prep.errorMessage {
                                    PlaybackBandwidthGate.setActive(false)
                                    playbackErrorMessage = err
                                    host.stopAll()
                                    continue
                                }
                                readyURL = prep.url
                            } else if !HLSAdCleaner.isHLSURL(freshURL) && CloudStreamResourceLoader.shouldUseResourceLoader(for: freshURL, isLive: false, isHLS: false) {
                                readyURL = await prepareCinemaAVURL(from: freshURL, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                                guard !Task.isCancelled && bootGeneration == failGen else { continue }
                            } else {
                                readyURL = freshURL
                            }
                            cachedResolvedPlayURLItemID = activeItem.id
                            cachedResolvedPlayURL = freshURL
                            host.load(
                                url: readyURL,
                                preferVLC: useVLC,
                                isLive: false,
                                badge: activeItem.badge,
                                contentType: cachedResolvedContentType,
                                isDriveStream: true,
                                startTime: nil
                            )
                            host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                            if resumeSec > 1 { host.seek(to: resumeSec) }
                            host.play()
                            app.showHUD("Đang làm mới liên kết đám mây…")
                            continue
                        }
                    }

                    // 1-shot transparent source re-hydration for legacy pre-v5.23 expired OneDrive/SharePoint/Gofile/Yandex/Alist links
                    if !isGoogleDriveURL && sourceRefreshAttemptedItemID != activeItem.id {
                        sourceRefreshAttemptedItemID = activeItem.id
                        CloudMediaChunkBuffer.shared.invalidate(for: rawOrigURL)
                        LocalMediaHeaderProxy.shared.evictDriveCaches(for: rawOrigURL)
                        app.showHUD("Liên kết đám mây đã hết hạn — đang tự làm mới nguồn…")
                        if let freshItem = await app.refreshExpiredCloudItem(
                            sourceIDKey: sourceID.rawValue,
                            itemID: activeItem.id,
                            titleHint: activeItem.title
                        ) {
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                            cachedResolvedPlayURL = nil
                            cachedResolvedPlayURLItemID = nil
                            cachedResolvedContentType = nil
                            activeItem = freshItem
                            boot(for: freshItem, resumeAt: resumeSec > 1 ? resumeSec : nil, forceReload: true)
                            continue
                        }
                    }
                }

                // Terminal HTTP 401/403/404/410/429 or Google Drive quota wall (BOTH AVPlayer & VLCKit, ALL engine modes!)
                if !isLiveChannel && (isTerminalHTTP || isQuotaMsg) {
                    // Auto-rescue Raw Google Drive 24h quota / 403 / 429 dead-end by switching to Drive's edge CDN fast stream on hardware AVPlayer!
                    if isGoogleDriveURL && !isDriveFastVideoPlayback && (isQuotaMsg || avHTTPStatus == 403 || avHTTPStatus == 429) {
                        let resumeSec = clock.seconds
                        var fastOpt = app.cinemaSession.driveFastPlaybackByItemID[activeItem.id]?.bestFastOption
                        if fastOpt == nil,
                           let iden = activeGoogleDriveFileIdentity,
                           let resolvedFast = await DrivePlaybackResolver.shared.resolveFastVideoStreams(
                               fileID: iden.fileID,
                               resourceKey: iden.resourceKey
                           ),
                           !resolvedFast.options.isEmpty {
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                            app.cinemaSession.driveFastPlaybackByItemID[activeItem.id] = resolvedFast
                            fastOpt = resolvedFast.bestFastOption
                        }
                        if let fastOpt {
                            syncDriveFastCookie(for: fastOpt)
                            liveFailoverAttempts = 1
                            cachedResolvedPlayURLItemID = activeItem.id
                            cachedResolvedPlayURL = fastOpt.url
                            cachedResolvedContentType = fastOpt.mimeType
                            host.load(
                                url: fastOpt.url,
                                preferVLC: false,
                                isLive: false,
                                badge: activeItem.badge,
                                contentType: fastOpt.mimeType,
                                isDriveStream: true,
                                startTime: nil
                            )
                            host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                            if resumeSec > 1 { host.seek(to: resumeSec) }
                            host.play()
                            app.showHUD("File gốc đạt giới hạn 24h — tự chuyển luồng nhanh Drive \(fastOpt.qualityBadge)")
                            continue
                        }
                    }
                    // Bidirectional Fast -> Raw rescue on terminal HTTP 401/403/404/410/429 AFTER 1-shot fast refresh already ran!
                    if isDriveFastVideoPlayback && liveFailoverAttempts < 2 {
                        liveFailoverAttempts = 2
                        if await rescueDriveFastStreamToRaw(failGen: failGen) {
                            continue
                        }
                    }
                    if avHTTPStatus == 401,
                       let rawMirror = activeItem.mirrors.dropFirst(activeMirrorIndex).first,
                       let mirrorURL = MediaLocator.url(for: rawMirror) {
                        activeMirrorIndex += 1
                        let resumeSec = clock.seconds
                        var resolvedMirror = mirrorURL
                        var mirrorCType = cachedResolvedContentType
                        if CloudDriveResolver.isDeferredCloudURL(mirrorURL) {
                            let d = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(mirrorURL, sourceIDKey: sourceID.rawValue)
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                            if d.errorMessage == nil {
                                resolvedMirror = d.url
                            }
                        }
                        if DrivePublicResolver.isGoogleDriveDownloadURL(resolvedMirror) {
                            let dRes = await DrivePublicResolver.resolveDirectPlayableURL(
                                for: resolvedMirror,
                                filenameHint: activeItem.title,
                                badgeHint: activeItem.badge,
                                playIntent: true,
                                profile: .video
                            )
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                            if dRes.errorMessage == nil {
                                resolvedMirror = dRes.url
                                mirrorCType = dRes.contentType ?? mirrorCType
                            }
                        }
                        let useVLC: Bool = {
                            switch effectiveEngineMode {
                            case .ffmpegVLC: return true
                            case .videoToolbox: return false
                            case .auto: return CinemaFormatSupport.requiresExtendedDecoder(resolvedMirror, badge: activeItem.badge, contentType: mirrorCType)
                            }
                        }()
                        let readyMirror: URL
                        if useVLC {
                            let prep = await prepareVLCURL(from: resolvedMirror, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                            readyMirror = prep.url
                        } else if !HLSAdCleaner.isHLSURL(resolvedMirror) && CloudStreamResourceLoader.shouldUseResourceLoader(for: resolvedMirror, isLive: false, isHLS: false) {
                            readyMirror = await prepareCinemaAVURL(from: resolvedMirror, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                        } else {
                            readyMirror = resolvedMirror
                        }
                        cachedResolvedPlayURLItemID = activeItem.id
                        cachedResolvedPlayURL = resolvedMirror
                        host.load(url: readyMirror, preferVLC: useVLC, isLive: false, badge: activeItem.badge, contentType: mirrorCType, isDriveStream: isCloudDriveURL)
                        host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                        if resumeSec > 1 { host.seek(to: resumeSec) }
                        host.play()
                        app.showHUD("Token hết hạn — đang chuyển sang đường truyền công khai…")
                        continue
                    }
                    PlaybackBandwidthGate.setActive(false)
                    playbackErrorMessage = avMsg ?? "Không thể truy cập video đám mây (HTTP \(avHTTPStatus ?? 403))."
                    host.stopAll()
                    continue
                }

                // Universal VLC -> Google Drive Fast Stream (`AVPlayer`) auto-rescue BEFORE terminal error on ANY Drive VLC failure!
                if !isLiveChannel && vlcFailed && isGoogleDriveURL && !isDriveFastVideoPlayback && liveFailoverAttempts < 2 {
                    let resumeSec = clock.seconds
                    var fastOpt = app.cinemaSession.driveFastPlaybackByItemID[activeItem.id]?.bestFastOption
                    if fastOpt == nil,
                       let iden = activeGoogleDriveFileIdentity,
                       let resolvedFast = await DrivePlaybackResolver.shared.resolveFastVideoStreams(
                           fileID: iden.fileID,
                           resourceKey: iden.resourceKey
                       ),
                       !resolvedFast.options.isEmpty {
                        guard !Task.isCancelled && bootGeneration == failGen else { continue }
                        app.cinemaSession.driveFastPlaybackByItemID[activeItem.id] = resolvedFast
                        fastOpt = resolvedFast.bestFastOption
                    }
                    if let fastOpt {
                        liveFailoverAttempts = 2
                        syncDriveFastCookie(for: fastOpt)
                        cachedResolvedPlayURLItemID = activeItem.id
                        cachedResolvedPlayURL = fastOpt.url
                        cachedResolvedContentType = fastOpt.mimeType
                        host.load(
                            url: fastOpt.url,
                            preferVLC: false,
                            isLive: false,
                            badge: activeItem.badge,
                            contentType: fastOpt.mimeType,
                            isDriveStream: true,
                            startTime: nil
                        )
                        host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                        if resumeSec > 1 { host.seek(to: resumeSec) }
                        host.play()
                        app.showHUD("Đã chuyển luồng nhanh Drive \(fastOpt.qualityBadge) (Mặc định)")
                        continue
                    }
                }

                let vodMirrors = effectiveMirrors
                let hasRemainingVODMirrors = !isLiveChannel && activeMirrorIndex < vodMirrors.count
                let canLiveReconnect = isLiveChannel && app.cinemaDefaults.iptvAutoReconnect && liveFailoverAttempts < 4
                let canTryVLCFallback = avFailed
                    && !attemptedVLCForCurrentStream
                    && !isTerminalHTTP
                    && !isQuotaMsg
                    && !AbyssHydraxStreamEngine.isAbyssScheme(rawOrigURL)
                let canVODAutoRecover = !isLiveChannel && (
                    hasRemainingVODMirrors
                    || canTryVLCFallback
                    || (isCloudDriveURL && liveFailoverAttempts < 1)
                )
                if canLiveReconnect || canVODAutoRecover {
                    liveFailoverAttempts += 1
                    tickCounters.liveStallTicks = 0
                    tickCounters.liveHealthyTicks = 0

                    // Dedicated Live IPTV Auto-Reconnect + Multi-Link Mirror Failover (works across ALL engine modes!)
                    if isLiveChannel && app.cinemaDefaults.iptvAutoReconnect {
                        let liveMirrors = activeItem.mirrors.compactMap(MediaLocator.url)
                        if activeMirrorIndex < liveMirrors.count {
                            let mirrorURL = liveMirrors[activeMirrorIndex]
                            activeMirrorIndex += 1
                            if let hdrs = activeItem.httpHeaders, !hdrs.isEmpty {
                                IPTVExtendedParser.registerStreamHeaders(hdrs, forStreamURL: mirrorURL.absoluteString)
                            }
                            let mirrorIsHLS = HLSAdCleaner.isHLSURL(mirrorURL)
                            let mirrorUseVLC: Bool = {
                                switch effectiveEngineMode {
                                case .ffmpegVLC: return true
                                case .videoToolbox: return false
                                case .auto:
                                    return app.cinemaDefaults.iptvPreferVLCForLive
                                        || (mirrorURL.pathExtension.isEmpty && !mirrorIsHLS)
                                        || CinemaFormatSupport.requiresExtendedDecoder(mirrorURL, badge: activeItem.badge)
                                }
                            }()
                            let nextURL: URL
                            if mirrorUseVLC {
                                let prep = await prepareVLCURL(from: mirrorURL, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                                guard !Task.isCancelled && bootGeneration == failGen else { continue }
                                nextURL = prep.url
                            } else {
                                nextURL = mirrorURL
                            }
                            cachedResolvedPlayURLItemID = activeItem.id
                            cachedResolvedPlayURL = mirrorURL
                            host.load(
                                url: nextURL,
                                preferVLC: mirrorUseVLC,
                                isLive: true,
                                badge: activeItem.badge,
                                liveReconnectAttempt: liveFailoverAttempts
                            )
                            host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                            host.play()
                            app.showHUD("Chuyển link dự phòng trực tiếp (\(activeMirrorIndex)/\(liveMirrors.count))…")
                            continue
                        }

                        let backoffNs = UInt64(min(liveFailoverAttempts, 3)) * 1_200_000_000
                        app.showHUD("Đang kết nối lại luồng trực tiếp (\(liveFailoverAttempts)/4)…")
                        try? await Task.sleep(nanoseconds: backoffNs)
                        guard !Task.isCancelled && bootGeneration == failGen else { continue }
                        let targetUseVLC: Bool = {
                            switch effectiveEngineMode {
                            case .ffmpegVLC: return true
                            case .videoToolbox: return false
                            case .auto:
                                if avFailed { return true }
                                let canTryAV = (liveFailoverAttempts == 1) && HLSAdCleaner.isHLSURL(url)
                                return !canTryAV
                            }
                        }()
                        let nextURL: URL
                        if targetUseVLC {
                            let prep = await prepareVLCURL(from: url, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                            nextURL = prep.url
                        } else {
                            nextURL = url
                        }
                        host.load(
                            url: nextURL,
                            preferVLC: targetUseVLC,
                            isLive: true,
                            badge: activeItem.badge,
                            liveReconnectAttempt: liveFailoverAttempts
                        )
                        host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                        host.play()
                        continue
                    }

                    // VOD Plugin / Multi-Server Mirror Failover (handles `vax://video|`, `meine://video|`, `vbook://chap|`, and direct mirror URLs)
                    if !isLiveChannel && activeMirrorIndex < vodMirrors.count {
                        let resumeSec = clock.seconds
                        var switchedMirror = false
                        while activeMirrorIndex < vodMirrors.count {
                            let rawMirror = vodMirrors[activeMirrorIndex]
                            activeMirrorIndex += 1
                            var mirrorURL: URL?
                            var mirrorMimeType: String? = nil
                            if VaxUpstreamEngine.isVideoScheme(rawMirror) {
                                if let resolvedMirror = await VaxUpstreamEngine.resolveVideoStreamWithSubtitles(
                                    videoSchemeURL: rawMirror,
                                    mirrors: [],
                                    allowWebViewSniff: true
                                ) {
                                    guard !Task.isCancelled && bootGeneration == failGen else { break }
                                    if let sm = resolvedMirror.skipMarkers, !sm.isEmpty {
                                        applySourceSkipMarkerSpan(sm)
                                    }
                                    let mirrorRef = resolvedMirror.headers["Referer"] ?? resolvedMirror.headers["referer"]
                                    if !resolvedMirror.subtitles.isEmpty {
                                        applyResolvedExternalSubtitles(
                                            resolvedMirror.subtitles,
                                            targetID: activeItem.id,
                                            generation: failGen,
                                            fallbackReferer: mirrorRef
                                        )
                                    }
                                    if !resolvedMirror.webCandidates.isEmpty {
                                        webPlayerCandidates = resolvedMirror.webCandidates
                                        activeWebCandidateIndex = 0
                                    }
                                    if (resolvedMirror.prefersWebView || resolvedMirror.streamURL.isEmpty), !resolvedMirror.webCandidates.isEmpty {
                                        activateWebPlayerFallback(reasonHUD: "Đã chuyển server dự phòng (\(activeMirrorIndex)/\(vodMirrors.count))")
                                        switchedMirror = true
                                        break
                                    }
                                    if let parsedURL = MediaLocator.url(for: resolvedMirror.streamURL) {
                                        if !resolvedMirror.headers.isEmpty {
                                            if let h = parsedURL.host {
                                                CloudHTTPAuthRegistry.shared.register(
                                                    host: h,
                                                    headers: resolvedMirror.headers,
                                                    allowHTTP: parsedURL.scheme?.lowercased() == "http",
                                                    sourceID: sourceID.rawValue
                                                )
                                            }
                                            CloudHTTPAuthRegistry.shared.register(
                                                urlPrefix: resolvedMirror.streamURL,
                                                headers: resolvedMirror.headers,
                                                sourceID: sourceID.rawValue
                                            )
                                        }
                                        mirrorURL = parsedURL
                                        mirrorMimeType = resolvedMirror.mimeType
                                    }
                                }
                            } else if rawMirror.hasPrefix("vbook://chap|") || VBookUpstreamEngine.isTrackScheme(rawMirror) {
                                if let resolvedVBook = await VBookUpstreamEngine.resolvePlayableTrackDetailed(detailSchemeURL: rawMirror) {
                                    guard !Task.isCancelled && bootGeneration == failGen else { break }
                                    if let sm = resolvedVBook.skipMarkers, !sm.isEmpty {
                                        applySourceSkipMarkerSpan(sm)
                                    }
                                    let vbookRef = resolvedVBook.headers["Referer"] ?? resolvedVBook.headers["referer"]
                                    if !resolvedVBook.subtitles.isEmpty {
                                        applyResolvedExternalSubtitles(
                                            Self.vaxTracks(fromVBookSubtitles: resolvedVBook.subtitles),
                                            targetID: activeItem.id,
                                            generation: failGen,
                                            fallbackReferer: vbookRef
                                        )
                                    }
                                    if !resolvedVBook.webCandidates.isEmpty && (resolvedVBook.prefersWebView || resolvedVBook.streamURL == nil) {
                                        webPlayerCandidates = resolvedVBook.webCandidates
                                        activeWebCandidateIndex = 0
                                        activateWebPlayerFallback(reasonHUD: "Đã chuyển server dự phòng (\(activeMirrorIndex)/\(vodMirrors.count))")
                                        switchedMirror = true
                                        break
                                    }
                                    if let rawStream = resolvedVBook.streamURL, let parsedURL = MediaLocator.url(for: rawStream) {
                                        if !resolvedVBook.headers.isEmpty {
                                            if let h = parsedURL.host {
                                                CloudHTTPAuthRegistry.shared.register(
                                                    host: h,
                                                    headers: resolvedVBook.headers,
                                                    allowHTTP: parsedURL.scheme?.lowercased() == "http",
                                                    sourceID: sourceID.rawValue
                                                )
                                            }
                                            CloudHTTPAuthRegistry.shared.register(
                                                urlPrefix: rawStream,
                                                headers: resolvedVBook.headers,
                                                sourceID: sourceID.rawValue
                                            )
                                        }
                                        mirrorURL = parsedURL
                                    }
                                }
                            } else {
                                mirrorURL = MediaLocator.url(for: rawMirror)
                            }
                            guard !Task.isCancelled && bootGeneration == failGen else { break }
                            guard let validMirror = mirrorURL else { continue }
                            let mirrorIsAbyss = AbyssHydraxStreamEngine.isAbyssScheme(validMirror)
                            let mirrorIsHLS = !mirrorIsAbyss && (
                                HLSAdCleaner.isHLSURL(validMirror)
                                || MeineHLSResourceLoader.isCustomHLSScheme(validMirror)
                                || (mirrorMimeType?.lowercased().contains("mpegurl") ?? false)
                            )
                            let mirrorNeedsVLC = !mirrorIsAbyss && (
                                effectiveEngineMode == .ffmpegVLC
                                || (effectiveEngineMode == .auto && CinemaFormatSupport.requiresExtendedDecoder(validMirror, badge: activeItem.badge, contentType: mirrorMimeType))
                            )
                            let loadURL: URL
                            if mirrorNeedsVLC {
                                let prep = await prepareVLCURL(from: validMirror, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                                guard !Task.isCancelled && bootGeneration == failGen else { break }
                                loadURL = prep.url
                            } else if !mirrorIsAbyss
                                && !mirrorIsHLS
                                && !MeineHLSResourceLoader.isCustomHLSScheme(validMirror)
                                && CloudStreamResourceLoader.shouldUseResourceLoader(for: validMirror, isLive: false, isHLS: false) {
                                loadURL = await prepareCinemaAVURL(from: validMirror, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                                guard !Task.isCancelled && bootGeneration == failGen else { break }
                            } else {
                                loadURL = validMirror
                            }
                            cachedResolvedPlayURLItemID = activeItem.id
                            cachedResolvedPlayURL = validMirror
                            cachedResolvedContentType = mirrorMimeType
                            host.load(
                                url: loadURL,
                                preferVLC: mirrorNeedsVLC,
                                isLive: false,
                                badge: activeItem.badge,
                                contentType: mirrorMimeType,
                                isDriveStream: false,
                                startTime: mirrorNeedsVLC && resumeSec > 1 ? resumeSec : nil,
                                cleanHLSAds: app.cinemaHLSAdBlockEnabled
                            )
                            host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                            if !mirrorNeedsVLC && resumeSec > 1 { host.seek(to: resumeSec) }
                            host.play()
                            if !mirrorNeedsVLC {
                                app.cinemaSession.configurePiPIfNeeded()
                            }
                            attemptedVLCForCurrentStream = mirrorNeedsVLC
                            if !mirrorNeedsVLC {
                                sessionEngineOverride = nil
                            }
                            liveFailoverAttempts = 0
                            app.showHUD("Đã chuyển server dự phòng (\(activeMirrorIndex)/\(vodMirrors.count))")
                            switchedMirror = true
                            break
                        }
                        if switchedMirror { continue }
                    }

                    // VOD / Google Drive Recovery (STRICT 2-STEP, BIDIRECTIONAL FAST <-> RAW):
                    // If Fast Stream `videoplayback` failed AFTER 1-shot refresh -> rescue via fixed Raw Drive (VLC for MKV / AVPlayer for MP4)!
                    if isDriveFastVideoPlayback {
                        liveFailoverAttempts = 2
                        if await rescueDriveFastStreamToRaw(failGen: failGen) {
                            continue
                        }
                    }

                    // Step 1: Evict stale Drive/hotCDN caches and retry ONCE on the SAME optimal engine (no player flipping!)
                    // Step 2: Single clean fallback ONLY if the alternate engine can genuinely decode this container!
                    if liveFailoverAttempts == 1 && isCloudDriveURL {
                        let resumeSec = clock.seconds
                        let stayOnVLC = host.usingVLC
                        if isGoogleDriveURL {
                            CloudMediaChunkBuffer.shared.resetPublicDriveCookies()
                            await DrivePublicResolver.invalidateCachedDirectURL(for: rawOrigURL.absoluteString)
                            if let fid = DrivePublicResolver.extractFileID(from: rawOrigURL) ?? activeGoogleDriveFileIdentity?.fileID {
                                await DrivePublicResolver.invalidateCachedDirectURL(for: "gdrive:\(fid)")
                            }
                            LocalMediaHeaderProxy.shared.evictDriveCaches(for: rawOrigURL)
                            // Preserve NVMe disk segments across Step-1 Drive URL token refresh so resume is instant!
                            CloudMediaChunkBuffer.shared.resetSessionPreservingDisk(for: rawOrigURL)
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                        }
                        var freshURL = rawOrigURL
                        var freshCType = cachedResolvedContentType
                        if let deferredURL = rawItemDeferredURL {
                            await CloudDriveResolver.invalidateDeferredURL(deferredURL)
                            let d = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(
                                deferredURL,
                                sourceIDKey: sourceID.rawValue,
                                forceRefresh: true
                            )
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                            if let err = d.errorMessage {
                                PlaybackBandwidthGate.setActive(false)
                                playbackErrorMessage = err
                                host.stopAll()
                                continue
                            }
                            freshURL = d.url
                        }
                        if DrivePublicResolver.isGoogleDriveDownloadURL(freshURL) {
                            let dRes = await DrivePublicResolver.resolveDirectPlayableURL(
                                for: freshURL,
                                filenameHint: activeItem.title,
                                badgeHint: activeItem.badge,
                                playIntent: true,
                                profile: .video,
                                alternateFromURL: rawOrigURL
                            )
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                            if let err = dRes.errorMessage {
                                PlaybackBandwidthGate.setActive(false)
                                playbackErrorMessage = err
                                host.stopAll()
                                continue
                            }
                            freshURL = dRes.url
                            freshCType = dRes.contentType ?? freshCType
                            cachedResolvedContentType = freshCType
                        }
                        let needVLC = stayOnVLC || CinemaFormatSupport.requiresExtendedDecoder(freshURL, badge: activeItem.badge, contentType: freshCType)
                        let readyURL: URL
                        if needVLC {
                            let prep = await prepareVLCURL(from: freshURL, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                            if let err = prep.errorMessage {
                                PlaybackBandwidthGate.setActive(false)
                                playbackErrorMessage = err
                                host.stopAll()
                                continue
                            }
                            readyURL = prep.url
                        } else if !HLSAdCleaner.isHLSURL(freshURL) && CloudStreamResourceLoader.shouldUseResourceLoader(for: freshURL, isLive: false, isHLS: false) {
                            readyURL = await prepareCinemaAVURL(from: freshURL, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                            guard !Task.isCancelled && bootGeneration == failGen else { continue }
                        } else {
                            readyURL = freshURL
                        }
                        cachedResolvedPlayURLItemID = activeItem.id
                        cachedResolvedPlayURL = freshURL
                        if needVLC { attemptedVLCForCurrentStream = true }
                        host.load(
                            url: readyURL,
                            preferVLC: needVLC,
                            isLive: false,
                            badge: activeItem.badge,
                            contentType: freshCType,
                            isDriveStream: true,
                            startTime: needVLC && resumeSec > 1 ? resumeSec : nil
                        )
                        host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                        if !needVLC && resumeSec > 1 { host.seek(to: resumeSec) }
                        host.play()
                        app.showHUD("Đang làm mới luồng Drive…")
                        continue
                    }

                    // Step 2 (or non-Drive Step 1): Strict one-way AVPlayer -> VLCKit failover (NEVER ping-ponging VLC back to AVPlayer!)
                    if avFailed && !attemptedVLCForCurrentStream && !AbyssHydraxStreamEngine.isAbyssScheme(rawOrigURL) {
                        attemptedVLCForCurrentStream = true
                        sessionEngineOverride = .ffmpegVLC
                        let resumeSec = clock.seconds
                        let prep = await prepareVLCURL(from: rawOrigURL, filenameHint: activeItem.title, badgeHint: activeItem.badge)
                        guard !Task.isCancelled && bootGeneration == failGen else { continue }
                        if let err = prep.errorMessage {
                            PlaybackBandwidthGate.setActive(false)
                            playbackErrorMessage = err
                            host.stopAll()
                            continue
                        }
                        host.load(
                            url: prep.url,
                            preferVLC: true,
                            isLive: false,
                            badge: activeItem.badge,
                            contentType: cachedResolvedContentType,
                            isDriveStream: isCloudDriveURL,
                            startTime: resumeSec > 1 ? resumeSec : nil
                        )
                        host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost, preampDB: app.cinemaPreampDB)
                        host.play()
                        app.showHUD("Đã tự động chuyển trình phát mở rộng (VLC)")
                    } else {
                        if !isLiveChannel && !isGoogleDriveURL && tryTerminalWebOrSiblingFailover(resumeSec: clock.seconds) {
                            continue
                        }
                        PlaybackBandwidthGate.setActive(false)
                        if isCloudDriveURL {
                            playbackErrorMessage = "Không thể phát video này. Chuyển sang Luồng nhanh hoặc mở Drive."
                        } else {
                            playbackErrorMessage = "Không thể phát video này. Đổi server hoặc thử lại."
                        }
                        host.stopAll()
                    }
                } else {
                    if !isLiveChannel && !isGoogleDriveURL && tryTerminalWebOrSiblingFailover(resumeSec: clock.seconds) {
                        continue
                    }
                    PlaybackBandwidthGate.setActive(false)
                    if let detail = avMsg, !detail.isEmpty {
                        playbackErrorMessage = detail
                    } else if vlcFailed {
                        playbackErrorMessage = "Không thể phát video này."
                    } else {
                        playbackErrorMessage = "Không thể phát video này. Đổi server hoặc thử lại."
                    }
                    host.stopAll()
                }
            }

            // Live stall detector: ignore healthy PTS-less MPEG-TS/RTMP streams reporting 0s while VLC is `.playing`;
            // reconnect with escalated buffer or backup mirror if a live stream genuinely stalls > 14s!
            if isLiveChannel && app.cinemaDefaults.iptvAutoReconnect && host.isPlaying && liveFailoverAttempts < 4 {
                let isHealthyPTSLessVLC = host.usingVLC && host.isVLCActivelyPlaying && clock.seconds < 0.25 && tickCounters.lastTickSeconds < 0.25
                let isAVStalled = !host.usingVLC && (host.consumeAVStalledFlag() || (host.isBuffering && abs(clock.seconds - tickCounters.lastTickSeconds) < 0.01))
                let isClockFrozen = !isHealthyPTSLessVLC && abs(clock.seconds - tickCounters.lastTickSeconds) < 0.01
                if isClockFrozen || isAVStalled {
                    tickCounters.liveStallTicks += 1
                    if tickCounters.liveStallTicks >= 56, let url = playURL {
                        let stallGen = bootGeneration
                        tickCounters.liveStallTicks = 0
                        tickCounters.liveHealthyTicks = 0
                        liveFailoverAttempts += 1
                        app.showHUD("Luồng bị đứng — đang tự kết nối lại…")
                        let liveMirrors = activeItem.mirrors.compactMap(MediaLocator.url)
                        let targetURL: URL
                        if activeMirrorIndex < liveMirrors.count {
                            targetURL = liveMirrors[activeMirrorIndex]
                            activeMirrorIndex += 1
                            if let hdrs = activeItem.httpHeaders, !hdrs.isEmpty {
                                IPTVExtendedParser.registerStreamHeaders(hdrs, forStreamURL: targetURL.absoluteString)
                            }
                        } else {
                            targetURL = url
                        }
                        let reconnectURL: URL
                        if host.usingVLC {
                            reconnectURL = (await prepareVLCURL(from: targetURL, filenameHint: activeItem.title, badgeHint: activeItem.badge)).url
                            guard !Task.isCancelled && bootGeneration == stallGen else { continue }
                        } else {
                            reconnectURL = targetURL
                        }
                        host.load(
                            url: reconnectURL,
                            preferVLC: host.usingVLC,
                            isLive: true,
                            badge: activeItem.badge,
                            liveReconnectAttempt: liveFailoverAttempts
                        )
                        host.play()
                    }
                } else {
                    tickCounters.liveStallTicks = 0
                    tickCounters.lastTickSeconds = clock.seconds
                }
            } else {
                tickCounters.liveStallTicks = 0
            }

            // Smart Sleep Timer fade-out (immediately restore 1.0 sleepGain whenever sleepTimer is cleared/nil!)
            if let deadline = app.sleepTimer.deadline {
                let rem = deadline.timeIntervalSince(now)
                if rem <= 0 {
                    host.pause()
                    host.setSleepGain(1.0)
                    app.sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
                } else if rem <= 60 {
                    if app.sleepTimer.fadeStarted == nil {
                        app.sleepTimer.fadeStarted = now
                    }
                    let gain = SleepFade.gain(now: now, fadeStarted: app.sleepTimer.fadeStarted)
                    host.setSleepGain(gain)
                } else {
                    host.setSleepGain(1.0)
                }
            } else {
                host.setSleepGain(1.0)
            }

            // Smooth Per-Series Intro Auto-Skip Countdown (only auto-counts when actively playing, not buffering, and options drawer closed!)
            if !isLiveChannel,
               smartSkipEnabled,
               activeModal != .options,
               !introSkipCancelledForEpisode,
               !didSkipIntroForEpisode,
               !isPerformingSmoothSkip,
               skipUndoContext == nil,
               host.isPlaying,
               !host.isBuffering,
               !host.isOpeningStream,
               clock.length > 10,
               let markers = activeSkipMarkers,
               markers.hasIntroRange,
               markers.autoSkipIntro,
               let target = IntroOutroHint.introSkipTarget(current: clock.seconds, duration: clock.length, markers: markers) {
                if let rem = introCountdownRemaining {
                    let nextRem = rem - tickSeconds
                    if nextRem <= 0 {
                        introCountdownRemaining = nil
                        performSmoothSkip(to: target, label: "Đã bỏ qua Intro", undoable: true, isIntroSkip: true)
                    } else {
                        introCountdownRemaining = nextRem
                    }
                } else {
                    let availableSpan = max(0, target - clock.seconds)
                    introCountdownRemaining = min(3.0, max(0.8, availableSpan * 0.45))
                }
            } else if introCountdownRemaining != nil {
                introCountdownRemaining = nil
            }

            // Smooth Outro Auto-Skip / Post-Credits / Next Episode Countdown
            if !isLiveChannel,
               smartSkipEnabled,
               activeModal != .options,
               !outroSkipCancelledForEpisode,
               !sleepEndOfEpisode,
               !isPerformingSmoothSkip,
               host.isPlaying,
               !host.isBuffering,
               !host.isOpeningStream,
               clock.length > 10,
               let markers = activeSkipMarkers,
               markers.hasOutroMarker,
               markers.autoNextOnOutro,
               IntroOutroHint.isInOutro(current: clock.seconds, duration: clock.length, markers: markers),
               (IntroOutroHint.postCreditsSeekTarget(current: clock.seconds, duration: clock.length, markers: markers) != nil || nextEpisode != nil) {
                let postCreditsTarget = IntroOutroHint.postCreditsSeekTarget(current: clock.seconds, duration: clock.length, markers: markers)
                if let rem = outroCountdownRemaining {
                    let nextRem = rem - tickSeconds
                    if nextRem <= 0 {
                        outroCountdownRemaining = nil
                        if let postCreditsTarget {
                            performSmoothSkip(to: postCreditsTarget, label: "Đã bỏ qua Outro", undoable: true)
                        } else if let next = nextEpisode {
                            smoothSwitchToEpisode(next)
                        }
                    } else {
                        outroCountdownRemaining = nextRem
                    }
                } else {
                    outroCountdownRemaining = 5.0
                }
            } else if outroCountdownRemaining != nil {
                outroCountdownRemaining = nil
            }

            // Tier 2: Safe Anti-Loop Burn-In Interstitial Ad Probe (NEVER runs on Live TV or Google Drive!)
            if !isLiveChannel,
               app.cinemaBurnInAdDetectEnabled,
               !host.usingVLC,
               !host.isLoadedURLDriveStream,
               host.isPlaying,
               !isPerformingSmoothSkip,
               scrubOverlay.label == nil {
                let subtitleActive = currentCue(at: clock.seconds) != nil || !host.liveLegibleText.isEmpty
                let frameBox = host.ocrBox
                burnInAdDetector.maybeProbe(
                    currentSeconds: clock.seconds,
                    duration: clock.length,
                    hasActiveSubtitle: subtitleActive,
                    customKeywords: app.cinemaCustomAdKeywords
                ) { probeTime in
                    await frameBox.generateFrame(at: probeTime)
                }

                if app.cinemaBurnInAutoSkip, let ad = burnInAdDetector.suggestion {
                    burnInAdDetector.markSkippedNow()
                    performSmoothSkip(
                        to: ad.targetSeconds,
                        label: "Đã vượt QC (~\(Int(ad.durationSeconds))s)",
                        undoable: true
                    )
                }
            }

            // End-of-episode handling + 80% / Outro-15s Next-Episode Prewarm (strictly VOD only!)
            if !isLiveChannel {
                let resolvedOutro = IntroOutroHint.resolvedOutroStart(duration: clock.length, markers: activeSkipMarkers)
                let bufferedAhead = host.usingVLC ? 15.0 : max(0, host.bufferedEndSeconds() - clock.seconds)
                app.cinemaSession.prewarmNextEpisodeIfNeeded(
                    currentSeconds: clock.seconds,
                    duration: clock.length,
                    nextItem: nextEpisode,
                    sourceID: sourceID,
                    outroStart: resolvedOutro,
                    currentBufferedAhead: bufferedAhead
                )
                if clock.length > 2 && clock.seconds >= clock.length - 0.5 && host.isPlaying && !isPerformingSmoothSkip {
                    if sleepEndOfEpisode {
                        host.pause()
                        sleepEndOfEpisode = false
                        app.showHUD("Đã dừng theo hẹn giờ hết tập")
                    } else if smartSkipEnabled, let next = nextEpisode {
                        smoothSwitchToEpisode(next)
                    }
                }
            }

            if !isLiveChannel && now.timeIntervalSince(lastSave) >= max(ResumePolicy.autosaveInterval, 15.0) {
                persist()
                lastSave = now
            }
            let thermalState = ProcessInfo.processInfo.thermalState
            let isThermallyThrottled = (thermalState == .serious || thermalState == .critical)
            let sleepMs: UInt64
            if !host.isPlaying && !host.isOpeningStream && !host.isBuffering && scrubOverlay.label == nil {
                sleepMs = 850
            } else if isThermallyThrottled {
                sleepMs = 400
            } else {
                sleepMs = 250
            }
            try? await Task.sleep(nanoseconds: sleepMs * 1_000_000)
        }
    }

    private func persist() {
        guard !isLiveChannel,
              playbackErrorMessage == nil,
              (!usingWebPlayer || webBridge.isReady),
              !isResolvingStream,
              clock.length >= 1.0 else {
            return
        }
        if clock.seconds < 1.0 && app.cinemaSession.pendingSeekTarget != nil {
            return
        }
        let currentRef = app.mediaRef(sourceID: sourceID, item: activeItem)
        if app.progress(for: currentRef) == nil && clock.seconds < 3.0 {
            return
        }
        let total = max(clock.length, 1.0)
        let completed = ResumePolicy.markCompleted(current: clock.seconds, duration: total)
        app.saveProgress(
            ProgressSnapshot(
                ref: currentRef,
                updatedAt: Date(),
                payload: .cinema(current: .seconds(clock.seconds), duration: .seconds(total), completed: completed)
            )
        )
    }

    // MARK: - Actions

    private func cycleAspectMode() {
        let all = CinemaAspectMode.allCases
        let nextIdx = ((all.firstIndex(of: aspectMode) ?? 0) + 1) % all.count
        aspectMode = all[nextIdx]
        app.showHUD(aspectMode.title)
    }

    private func toggleLandscapeLock() {
        if landscapeLocked {
            unlockOrientation()
            app.showHUD("Đã mở khóa xoay màn hình")
        } else {
            lockLandscape()
            app.showHUD("Đã khóa chế độ xoay ngang")
        }
    }

    private func lockLandscape() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        landscapeLocked = true
        scene.compatRequestOrientation(.landscapeRight)
    }

    private func unlockOrientation() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        landscapeLocked = false
        scene.compatRequestOrientation(.all)
    }

    private func togglePiP() {
        if usingWebPlayer {
            Task { @MainActor in
                let entered = await webBridge.requestPictureInPicture()
                if !entered {
                    app.showHUD("Vuốt về màn hình chính để bật PiP cho trình phát Web")
                }
            }
            return
        }
        guard !host.usingVLC else {
            app.showHUD("Chuyển sang Mặc định để dùng PiP.")
            return
        }
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            app.showHUD("Thiết bị không hỗ trợ PiP")
            return
        }
        syncPiPCaptionProvider()
        app.cinemaSession.configurePiPIfNeeded()
        let started = app.cinemaSession.togglePiP()
        if !started && app.cinemaSession.pendingPiPStart {
            app.showHUD("Đang bật cửa sổ PiP…")
        }
    }

    private func adjustBrightness(from start: Double, dy: CGFloat, height: CGFloat) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let delta = -Double(dy / max(height * 0.65, 1))
        let next = min(1, max(0.02, start + delta))
        scene.screen.brightness = CGFloat(next)
        brightnessLevel = next
        gestureMeter = ("sun.max.fill", next)
    }

    private func adjustVolume(from start: Double, dy: CGFloat, height: CGFloat) {
        let delta = -Double(dy / max(height * 0.65, 1))
        let next = min(1, max(0, start + delta))
        volume = next
        CinemaVolumeBridge.shared.apply(next)
        gestureMeter = (next < 0.05 ? "speaker.slash.fill" : "speaker.wave.2.fill", next)
    }

    private func activeSourceRefererHint() -> String? {
        if let candidate = cachedResolvedPlayURL ?? playURL {
            let lookup = CinemaPlaybackHost.resolveHeaderLookupURL(from: candidate)
            let hdrs = CloudHTTPAuthRegistry.shared.headers(for: lookup)
            if let ref = hdrs.first(where: { $0.key.caseInsensitiveCompare("Referer") == .orderedSame })?.value,
               !ref.isEmpty {
                return ref
            }
            if let scheme = lookup.scheme, let host = lookup.host, !lookup.isFileURL {
                return "\(scheme)://\(host)/"
            }
        }
        if let src = app.source(byID: sourceID) {
            for up in src.upstreams {
                if let base = up.config["baseURL"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                   base.hasPrefix("http") {
                    return base
                }
            }
        }
        return nil
    }

    private func translateEmbeddedLegibleCueIfNeeded(_ rawText: String) {
        let clean = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            embeddedLegibleTranslatedText = nil
            lastTranslatedLegibleSource = ""
            return
        }
        let targetLang = subtitleTranslator.targetLanguage
        if targetLang == .vi {
            let alreadyVietnamese = clean.unicodeScalars.contains { s in
                (s.value >= 0x1EA0 && s.value <= 0x1EF9) || s.value == 0x0110 || s.value == 0x0111
            }
            if alreadyVietnamese {
                lastTranslatedLegibleSource = clean
                embeddedLegibleTranslatedText = nil
                return
            }
        }
        lastTranslatedLegibleSource = clean
        let movieTitle = activeItem.title
        let storyCtx = app.contexts[activeSeriesKey]
        let aiCfg = app.aiConfig
        let useAI = subtitleTranslator.isTranslating
            || aiCfg.provider == .localOnDevice
            || !aiCfg.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let gen = bootGeneration
        let itemID = activeItem.id

        Task { @MainActor in
            var translated: String? = nil
            if useAI, targetLang == .vi {
                translated = try? await AIGatewayClient.shared.translateLiveSubtitle(
                    phrase: clean,
                    sourceLanguage: "auto",
                    movieTitle: movieTitle,
                    context: storyCtx,
                    recentHistory: [],
                    using: aiCfg
                )
            }
            if translated?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                if let webRes = try? await NonAITranslator.translateGoogleWeb([clean], targetLang: targetLang.rawValue),
                   let first = webRes.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !first.isEmpty {
                    translated = first
                }
            }
            guard !Task.isCancelled,
                  bootGeneration == gen,
                  activeItem.id == itemID,
                  host.liveLegibleText.trimmingCharacters(in: .whitespacesAndNewlines) == clean else {
                return
            }
            if let finalTrans = translated?.trimmingCharacters(in: .whitespacesAndNewlines),
               !finalTrans.isEmpty,
               finalTrans != clean {
                embeddedLegibleTranslatedText = finalTrans
            }
        }
    }

    private static func vaxTracks(fromVBookSubtitles subs: [(label: String, url: String)]) -> [VaxSubtitleTrack] {
        var out: [VaxSubtitleTrack] = []
        out.reserveCapacity(subs.count)
        for pair in subs {
            let trimmedURL = pair.url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedURL.isEmpty else { continue }
            let lbl = pair.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = lbl.lowercased()
            let lang: String
            if lower.contains("vi") || lower.contains("viet") || lower.contains("việt") {
                lang = "vi"
            } else if lower.contains("en") || lower.contains("eng") || lower.contains("anh") {
                lang = "en"
            } else {
                lang = ""
            }
            out.append(VaxSubtitleTrack(
                url: trimmedURL,
                lang: lang,
                label: lbl.isEmpty ? "Phụ đề \(out.count + 1)" : lbl,
                inlineContent: nil
            ))
        }
        return out
    }

    private static func externalSubtitleKey(for track: VaxSubtitleTrack) -> String {
        let u = track.url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !u.isEmpty { return u }
        return "inline::\(track.label)::\(track.lang)"
    }

    private static func preferredInitialSubtitleIndex(in tracks: [VaxSubtitleTrack]) -> Int {
        guard !tracks.isEmpty else { return 0 }
        if let viIdx = tracks.firstIndex(where: { tr in
            let hay = "\(tr.lang) \(tr.label)".lowercased()
            return hay.contains("vi") || hay.contains("vie") || hay.contains("viet") || hay.contains("việt")
        }) {
            return viIdx
        }
        if let enIdx = tracks.firstIndex(where: { tr in
            let hay = "\(tr.lang) \(tr.label)".lowercased()
            return tr.lang.lowercased().hasPrefix("en") || hay.contains("eng") || hay.contains("english") || hay.contains("tiếng anh")
        }) {
            return enIdx
        }
        return 0
    }

    private func applyResolvedExternalSubtitles(
        _ incoming: [VaxSubtitleTrack],
        targetID: String,
        generation gen: Int,
        fallbackReferer: String? = nil
    ) {
        var merged = externalSubtitleTracks
        var seenKeys = Set(merged.map(Self.externalSubtitleKey))
        for tr in incoming {
            let u = tr.url.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasInline = !(tr.inlineContent?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            guard !u.isEmpty || hasInline else { continue }
            let key = Self.externalSubtitleKey(for: tr)
            if seenKeys.insert(key).inserted {
                merged.append(tr)
            }
        }
        externalSubtitleTracks = merged
        guard !merged.isEmpty, cues.isEmpty, importedCues.isEmpty else { return }

        let savedPref = app.savedSubtitlePreference(forSeriesKey: activeSeriesKey)
        if savedPref == "off" {
            host.preferEmbeddedLegibleAutoSelect = false
            host.selectEmbeddedSubtitleTrack(id: nil)
            return
        }

        host.preferEmbeddedLegibleAutoSelect = false
        let preferredSavedIdx: Int? = {
            guard let savedPref, savedPref.hasPrefix("ext:") else { return nil }
            let token = String(savedPref.dropFirst("ext:".count)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !token.isEmpty else { return nil }
            return merged.firstIndex { tr in
                let lang = tr.lang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let label = tr.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return lang == token || label == token || (!lang.isEmpty && token.contains(lang)) || label.contains(token)
            }
        }()
        let startIdx = preferredSavedIdx ?? Self.preferredInitialSubtitleIndex(in: merged)
        var orderedIndices: [Int] = [startIdx]
        for idx in merged.indices where idx != startIdx {
            orderedIndices.append(idx)
        }
        let orderedCandidates = orderedIndices.map { merged[$0] }
        let srcKey = sourceID.rawValue
        let refHint = fallbackReferer ?? activeSourceRefererHint()
        let activeFPS = microDVDFPS

        // Synchronous inline check first if the preferred track already carries inline SRT/VTT
        let primary = orderedCandidates[0]
        if let inline = primary.inlineContent, !inline.isEmpty {
            let parsed = SubtitleParser.parse(inline, microDVDFPS: activeFPS)
            if !parsed.isEmpty && activeItem.id == targetID && bootGeneration == gen {
                selectedExternalSubtitleURL = Self.externalSubtitleKey(for: primary)
                activePrimarySubtitleRawText = inline
                activePrimarySubtitleIsImported = false
                cues = parsed
                host.selectEmbeddedSubtitleTrack(id: nil)
                syncSubtitleTranslator()
                syncPiPCaptionProvider()
                return
            }
        }

        Task { @MainActor in
            for candidate in orderedCandidates {
                guard !Task.isCancelled, activeItem.id == targetID, bootGeneration == gen else { return }
                if !cues.isEmpty || !importedCues.isEmpty { return }
                var parsed: [SubtitleCue] = []
                var rawPayload: String? = nil
                if let inline = candidate.inlineContent, !inline.isEmpty {
                    rawPayload = inline
                    parsed = SubtitleParser.parse(inline, microDVDFPS: microDVDFPS)
                } else if let subURL = MediaLocator.url(for: candidate.url),
                          let decoded = await Self.fetchSubtitleText(from: subURL, sourceIDKey: srcKey, fallbackReferer: refHint) {
                    rawPayload = decoded
                    parsed = SubtitleParser.parse(decoded, microDVDFPS: microDVDFPS)
                }
                if !parsed.isEmpty && activeItem.id == targetID && bootGeneration == gen && cues.isEmpty && importedCues.isEmpty {
                    selectedExternalSubtitleURL = Self.externalSubtitleKey(for: candidate)
                    activePrimarySubtitleRawText = rawPayload
                    activePrimarySubtitleIsImported = false
                    cues = parsed
                    host.selectEmbeddedSubtitleTrack(id: nil)
                    syncSubtitleTranslator()
                    syncPiPCaptionProvider()
                    return
                }
            }
            if activeItem.id == targetID && bootGeneration == gen && cues.isEmpty && importedCues.isEmpty {
                host.preferEmbeddedLegibleAutoSelect = true
            }
        }
    }

    private func selectExternalSubtitleTrack(_ track: VaxSubtitleTrack?) {
        guard let track else {
            selectedExternalSubtitleURL = nil
            activePrimarySubtitleRawText = nil
            activePrimarySubtitleIsImported = false
            cues = []
            importedCues = []
            host.selectEmbeddedSubtitleTrack(id: nil)
            app.saveSubtitlePreference("off", forSeriesKey: activeSeriesKey)
            syncSubtitleTranslator()
            syncPiPCaptionProvider()
            app.showHUD("Đã tắt phụ đề")
            return
        }
        let key = Self.externalSubtitleKey(for: track)
        selectedExternalSubtitleURL = key
        host.preferEmbeddedLegibleAutoSelect = false
        host.selectEmbeddedSubtitleTrack(id: nil)
        importedCues = []

        let prefToken = track.lang.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? track.label.trimmingCharacters(in: .whitespacesAndNewlines)
            : track.lang.trimmingCharacters(in: .whitespacesAndNewlines)
        if !prefToken.isEmpty {
            app.saveSubtitlePreference("ext:\(prefToken)", forSeriesKey: activeSeriesKey)
        }

        if let inline = track.inlineContent, !inline.isEmpty {
            let parsed = SubtitleParser.parse(inline, microDVDFPS: microDVDFPS)
            if !parsed.isEmpty {
                activePrimarySubtitleRawText = inline
                activePrimarySubtitleIsImported = false
                cues = parsed
                syncSubtitleTranslator()
                syncPiPCaptionProvider()
                app.showHUD("Đã chọn phụ đề: \(track.label)")
            } else {
                app.showHUD("Phụ đề rỗng hoặc không hợp lệ")
            }
            return
        }

        guard let subURL = MediaLocator.url(for: track.url) else {
            app.showHUD("Liên kết phụ đề không hợp lệ")
            return
        }
        let gen = bootGeneration
        let targetID = activeItem.id
        let srcKey = sourceID.rawValue
        let refHint = activeSourceRefererHint()
        Task { @MainActor in
            guard let decoded = await Self.fetchSubtitleText(from: subURL, sourceIDKey: srcKey, fallbackReferer: refHint) else {
                app.showHUD("Không tải được phụ đề: \(track.label)")
                return
            }
            let parsed = SubtitleParser.parse(decoded, microDVDFPS: microDVDFPS)
            guard !parsed.isEmpty else {
                app.showHUD("Định dạng phụ đề chưa hợp lệ")
                return
            }
            guard bootGeneration == gen, activeItem.id == targetID else { return }
            selectedExternalSubtitleURL = key
            activePrimarySubtitleRawText = decoded
            activePrimarySubtitleIsImported = false
            cues = parsed
            syncSubtitleTranslator()
            syncPiPCaptionProvider()
            app.showHUD("Đã chọn phụ đề: \(track.label) (\(parsed.count) câu)")
        }
    }

    private func runOpenSubSearch() async {
        openSubSearching = true
        defer { openSubSearching = false }
        openSubResults = await OpenSubtitlesService.search(query: openSubQuery)
    }

    private func downloadSubtitle(_ hit: OpenSubtitleHit) async {
        guard let raw = await OpenSubtitlesService.downloadSubtitle(hit, fallbackReferer: activeSourceRefererHint()) else {
            app.showHUD("Không tải được phụ đề trực tiếp; thử dán hoặc nạp tệp .srt")
            return
        }
        let parsed = SubtitleParser.parse(raw, microDVDFPS: microDVDFPS)
        if !parsed.isEmpty {
            selectedExternalSubtitleURL = nil
            host.selectEmbeddedSubtitleTrack(id: nil)
            activePrimarySubtitleRawText = raw
            activePrimarySubtitleIsImported = true
            importedCues = parsed
            syncSubtitleTranslator()
            syncPiPCaptionProvider()
            activeModal = nil
            app.showHUD("Đã nạp \(parsed.count) dòng phụ đề")
        } else {
            app.showHUD("Định dạng phụ đề chưa hợp lệ")
        }
    }

    private func loadSubtitleFile(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let rawData = try? Data(contentsOf: url) else {
            app.showHUD("Không đọc được tệp phụ đề")
            return
        }
        let data = CinemaSubtitleDecompressor.decompressIfNeeded(rawData)
        guard let text = TextEncodingDecoder.decode(data) else {
            app.showHUD("Không đọc được tệp phụ đề")
            return
        }
        let parsed = SubtitleParser.parse(text, microDVDFPS: microDVDFPS)
        guard !parsed.isEmpty else {
            app.showHUD("Định dạng phụ đề chưa hợp lệ")
            return
        }
        selectedExternalSubtitleURL = nil
        host.selectEmbeddedSubtitleTrack(id: nil)
        activePrimarySubtitleRawText = text
        activePrimarySubtitleIsImported = true
        importedCues = parsed
        syncSubtitleTranslator()
        syncPiPCaptionProvider()
        app.showHUD("Đã nạp \(parsed.count) dòng phụ đề")
    }

    private func pasteSubtitles() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            app.showHUD("Clipboard đang trống")
            return
        }
        let parsed = SubtitleParser.parse(text, microDVDFPS: microDVDFPS)
        guard !parsed.isEmpty else {
            app.showHUD("Không nhận diện được SRT / ASS / VTT")
            return
        }
        selectedExternalSubtitleURL = nil
        host.selectEmbeddedSubtitleTrack(id: nil)
        activePrimarySubtitleRawText = text
        activePrimarySubtitleIsImported = true
        importedCues = parsed
        syncSubtitleTranslator()
        syncPiPCaptionProvider()
        activeModal = nil
        app.showHUD("Đã nạp \(parsed.count) dòng phụ đề")
    }

    private func reparseActiveSubtitlesForMicroDVDFPS(_ fps: MicroDVDFPSOption) {
        var didReparse = false
        if let rawPrimary = activePrimarySubtitleRawText, !rawPrimary.isEmpty {
            let reparsed = SubtitleParser.parse(rawPrimary, microDVDFPS: fps)
            if !reparsed.isEmpty {
                if activePrimarySubtitleIsImported {
                    importedCues = reparsed
                } else {
                    cues = reparsed
                }
                syncSubtitleTranslator()
                didReparse = true
            }
        }
        if let rawSecondary = activeSecondarySubtitleRawText, !rawSecondary.isEmpty {
            let reparsedSec = SubtitleParser.parse(rawSecondary, microDVDFPS: fps)
            if !reparsedSec.isEmpty {
                secondaryCues = reparsedSec
                didReparse = true
            }
        }
        if didReparse {
            syncPiPCaptionProvider()
            app.showHUD("Đã áp dụng tốc độ khung hình \(fps.title)")
        }
    }

    private func loadSecondarySubtitleFile(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let rawData = try? Data(contentsOf: url) else {
            app.showHUD("Không đọc được tệp phụ đề thứ 2")
            return
        }
        let data = CinemaSubtitleDecompressor.decompressIfNeeded(rawData)
        guard let text = TextEncodingDecoder.decode(data) else {
            app.showHUD("Không giải mã được tệp phụ đề thứ 2")
            return
        }
        let parsed = SubtitleParser.parse(text, microDVDFPS: microDVDFPS)
        guard !parsed.isEmpty else {
            app.showHUD("Định dạng phụ đề thứ 2 chưa hợp lệ")
            return
        }
        activeSecondarySubtitleRawText = text
        secondaryCues = parsed
        selectedSecondarySubtitleName = url.lastPathComponent
        syncPiPCaptionProvider()
        app.showHUD("Đã bật phụ đề 2: \(url.lastPathComponent) (\(parsed.count) câu)")
    }

    private func loadSecondaryExternalTrack(_ track: VaxSubtitleTrack) {
        if let inline = track.inlineContent, !inline.isEmpty {
            let parsed = SubtitleParser.parse(inline, microDVDFPS: microDVDFPS)
            guard !parsed.isEmpty else {
                app.showHUD("Phụ đề thứ 2 rỗng hoặc không hợp lệ")
                return
            }
            activeSecondarySubtitleRawText = inline
            secondaryCues = parsed
            selectedSecondarySubtitleName = track.label
            syncPiPCaptionProvider()
            app.showHUD("Đã bật phụ đề 2: \(track.label) (\(parsed.count) câu)")
            return
        }
        guard let subURL = MediaLocator.url(for: track.url) else {
            app.showHUD("Liên kết phụ đề thứ 2 không hợp lệ")
            return
        }
        let gen = bootGeneration
        let targetID = activeItem.id
        let srcKey = sourceID.rawValue
        let refHint = activeSourceRefererHint()
        Task { @MainActor in
            guard let decoded = await Self.fetchSubtitleText(from: subURL, sourceIDKey: srcKey, fallbackReferer: refHint) else {
                app.showHUD("Không tải được phụ đề 2: \(track.label)")
                return
            }
            let parsed = SubtitleParser.parse(decoded, microDVDFPS: microDVDFPS)
            guard !parsed.isEmpty else {
                app.showHUD("Định dạng phụ đề 2 chưa hợp lệ")
                return
            }
            guard bootGeneration == gen, activeItem.id == targetID else { return }
            activeSecondarySubtitleRawText = decoded
            secondaryCues = parsed
            selectedSecondarySubtitleName = track.label
            syncPiPCaptionProvider()
            app.showHUD("Đã bật phụ đề 2: \(track.label) (\(parsed.count) câu)")
        }
    }

    private var currentLocalVideoURL: URL? {
        if let offline = app.downloads.localMediaURL(sourceID: sourceID, itemID: activeItem.id) {
            return offline
        }
        if let candidate = cachedResolvedPlayURL ?? playURL {
            if candidate.isFileURL {
                return candidate
            }
            let unwrapped = CinemaPlaybackHost.resolveHeaderLookupURL(from: candidate)
            if unwrapped.isFileURL {
                return unwrapped
            }
        }
        if let raw = activeItem.streamURL, let url = MediaLocator.url(for: raw), url.isFileURL {
            return url
        }
        return nil
    }

    private static let extractableVideoContainers: Set<String> = [
        "mkv", "mp4", "mov", "m4v", "webm", "mks", "mk3d"
    ]

    private func refreshLocalFolderSubtitlesAndEmbeddedTracks(for videoURL: URL?, generation gen: Int) {
        guard let videoURL, videoURL.isFileURL else {
            quickFolderSubtitles = []
            extractableEmbeddedTracks = []
            isScanningEmbeddedTracks = false
            return
        }
        let ext = videoURL.pathExtension.lowercased()
        let shouldScanEmbedded = Self.extractableVideoContainers.contains(ext)
        if shouldScanEmbedded {
            isScanningEmbeddedTracks = true
        }
        let targetID = activeItem.id
        Task(priority: .utility) {
            let folderSubs: [URL] = await Task.detached(priority: .utility) {
                let accessed = videoURL.startAccessingSecurityScopedResource()
                defer { if accessed { videoURL.stopAccessingSecurityScopedResource() } }
                let fm = FileManager.default
                let parent = videoURL.deletingLastPathComponent()
                let stem = videoURL.deletingPathExtension().lastPathComponent.lowercased()
                var dirsToScan: [URL] = [parent]
                for subName in ["Subs", "subs", "Subtitles", "subtitles", "Sub", "sub"] {
                    let subDir = parent.appendingPathComponent(subName, isDirectory: true)
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: subDir.path, isDirectory: &isDir), isDir.boolValue {
                        dirsToScan.append(subDir)
                    }
                }
                var seenPaths: Set<String> = []
                var found: [URL] = []
                let allowedExts = LocalFolderScanner.subtitleExts
                for dir in dirsToScan {
                    let entries = (try? fm.contentsOfDirectory(
                        at: dir,
                        includingPropertiesForKeys: [.isRegularFileKey],
                        options: [.skipsHiddenFiles]
                    )) ?? []
                    for u in entries {
                        let name = u.lastPathComponent
                        if name.hasPrefix("._") { continue }
                        if allowedExts.contains(u.pathExtension.lowercased()) {
                            let key = u.standardizedFileURL.path
                            if seenPaths.insert(key).inserted {
                                found.append(u)
                            }
                        }
                    }
                }
                // Also surface previously extracted SRTs in Documents/MeineSubtitles/ matching this video stem
                let exportDir = EmbeddedSubtitleExtractor.defaultSubtitlesDirectory()
                if let exported = try? fm.contentsOfDirectory(
                    at: exportDir,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                ) {
                    let cleanStem = stem.prefix(16)
                    for u in exported where allowedExts.contains(u.pathExtension.lowercased()) {
                        let lowerName = u.lastPathComponent.lowercased()
                        if !cleanStem.isEmpty && lowerName.contains(cleanStem) {
                            let key = u.standardizedFileURL.path
                            if seenPaths.insert(key).inserted {
                                found.append(u)
                            }
                        }
                    }
                }
                return found.sorted { lhs, rhs in
                    let lMatch = lhs.deletingPathExtension().lastPathComponent.lowercased().hasPrefix(stem)
                    let rMatch = rhs.deletingPathExtension().lastPathComponent.lowercased().hasPrefix(stem)
                    if lMatch != rMatch { return lMatch }
                    return lhs.lastPathComponent.localizedStandardCompare(rhs.lastPathComponent) == .orderedAscending
                }
            }.value

            let embeddedList: [EmbeddedSubtitleTrackInfo] = shouldScanEmbedded
                ? await EmbeddedSubtitleExtractor.listTracks(in: videoURL)
                : []

            await MainActor.run {
                guard bootGeneration == gen, activeItem.id == targetID else { return }
                quickFolderSubtitles = folderSubs
                extractableEmbeddedTracks = embeddedList
                isScanningEmbeddedTracks = false
            }
        }
    }

    private func extractEmbeddedTrackAsSubtitle(_ track: EmbeddedSubtitleTrackInfo, asSecondary: Bool) {
        guard let localURL = currentLocalVideoURL else {
            app.showHUD("Chỉ hỗ trợ tệp video cục bộ / đã tải offline")
            return
        }
        guard track.isTextSubtitle else {
            app.showHUD("Track dạng ảnh (\(track.codec)) không thể chuyển thành văn bản SRT")
            return
        }
        guard extractingTrackID == nil else { return }
        extractingTrackID = track.id
        extractingProgress = 0.02
        let gen = bootGeneration
        let targetID = activeItem.id

        Task { @MainActor in
            defer {
                if extractingTrackID == track.id {
                    extractingTrackID = nil
                    extractingProgress = 0
                }
            }
            do {
                let extracted = try await EmbeddedSubtitleExtractor.extractCues(
                    from: localURL,
                    track: track,
                    onProgress: { p in
                        Task { @MainActor in
                            if extractingTrackID == track.id {
                                extractingProgress = p
                            }
                        }
                    }
                )
                guard bootGeneration == gen, activeItem.id == targetID else { return }
                let serialized = SubtitleSerializer.toSRT(extracted)
                if asSecondary {
                    activeSecondarySubtitleRawText = serialized
                    secondaryCues = extracted
                    selectedSecondarySubtitleName = track.displayLabel
                    syncPiPCaptionProvider()
                    app.showHUD("Đã nạp phụ đề 2: \(track.displayLabel) (\(extracted.count) câu)")
                } else {
                    selectedExternalSubtitleURL = nil
                    host.selectEmbeddedSubtitleTrack(id: nil)
                    activePrimarySubtitleRawText = serialized
                    activePrimarySubtitleIsImported = true
                    importedCues = extracted
                    syncSubtitleTranslator()
                    syncPiPCaptionProvider()
                    app.showHUD("Đã nạp phụ đề 1: \(track.displayLabel) (\(extracted.count) câu)")
                }
            } catch {
                app.showHUD(error.localizedDescription)
            }
        }
    }

    private func exportEmbeddedTrackToSRT(_ track: EmbeddedSubtitleTrackInfo) {
        guard let localURL = currentLocalVideoURL else {
            app.showHUD("Chỉ hỗ trợ tệp video cục bộ / đã tải offline")
            return
        }
        guard track.isTextSubtitle else {
            app.showHUD("Track dạng ảnh (\(track.codec)) không thể xuất thành file .srt")
            return
        }
        guard extractingTrackID == nil else { return }
        extractingTrackID = track.id
        extractingProgress = 0.02
        let gen = bootGeneration
        let targetID = activeItem.id

        Task { @MainActor in
            defer {
                if extractingTrackID == track.id {
                    extractingTrackID = nil
                    extractingProgress = 0
                }
            }
            do {
                let savedURL = try await EmbeddedSubtitleExtractor.exportSRT(
                    from: localURL,
                    track: track,
                    onProgress: { p in
                        Task { @MainActor in
                            if extractingTrackID == track.id {
                                extractingProgress = p
                            }
                        }
                    }
                )
                guard bootGeneration == gen, activeItem.id == targetID else { return }
                let folderName = savedURL.deletingLastPathComponent().lastPathComponent
                app.showHUD("Đã xuất \(savedURL.lastPathComponent) → \(folderName)/")
                extractedSRTShareItem = ExportedSubtitleFile(url: savedURL)
                refreshLocalFolderSubtitlesAndEmbeddedTracks(for: localURL, generation: gen)
            } catch {
                app.showHUD(error.localizedDescription)
            }
        }
    }

    private static func lookupCue(in list: [SubtitleCue], at adjustedTime: Double) -> SubtitleCue? {
        guard !list.isEmpty else { return nil }
        var lo = 0
        var hi = list.count - 1
        var candidate = -1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            if list[mid].start <= adjustedTime {
                candidate = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        guard candidate >= 0 else { return nil }
        let floorIdx = max(0, candidate - 4)
        for idx in stride(from: candidate, through: floorIdx, by: -1) {
            let c = list[idx]
            if adjustedTime >= c.start && adjustedTime <= c.end {
                return c
            }
        }
        return nil
    }

    private func resolvedActiveCaptionForPiP(at time: Double) -> (primary: String, secondary: String?, hdr: Bool) {
        let primaryCue = currentCue(at: time)
        let secondaryCue = currentSecondaryCue(at: time)
        let indepSec = secondaryCue?.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasIndepSec = (indepSec?.isEmpty == false)

        var primaryText = ""
        var secondaryText: String? = nil

        if let cue = primaryCue,
           (!hardsubOCR.isLiveRunning || subtitleTranslator.translatedByCueID[cue.id] != nil || hardsubOCR.liveTranslatedText.isEmpty) {
            let lines = subtitleTranslator.displayLines(for: cue, mode: subtitleDisplayMode)
            primaryText = lines.primary
            secondaryText = lines.secondary
        } else if !host.liveLegibleText.isEmpty,
                  (subtitleDisplayMode != .original && embeddedLegibleTranslatedText != nil) || hasIndepSec {
            let orig = host.liveLegibleText.trimmingCharacters(in: .whitespacesAndNewlines)
            if subtitleDisplayMode == .translated, let t = embeddedLegibleTranslatedText, !t.isEmpty {
                primaryText = t
            } else if subtitleDisplayMode == .bilingual, let t = embeddedLegibleTranslatedText, !t.isEmpty, t != orig {
                primaryText = t
                secondaryText = orig
            } else {
                primaryText = orig
            }
        } else if let hs = hardsubOCR.displayCaption, hardsubOCR.isLiveRunning {
            primaryText = hs.primary
            secondaryText = hs.secondary
        } else if let live = liveSTT.displayCaption, (liveSTT.isRunning || primaryCue == nil) {
            primaryText = live.primary
            secondaryText = live.secondary
        } else if let cue = primaryCue {
            let lines = subtitleTranslator.displayLines(for: cue, mode: subtitleDisplayMode)
            primaryText = lines.primary
            secondaryText = lines.secondary
        }

        if hasIndepSec, let sec = indepSec {
            if primaryText.isEmpty {
                return (sec, nil, hdrSubtitleEnabled)
            }
            return (primaryText, sec == primaryText ? secondaryText : sec, hdrSubtitleEnabled)
        }
        return (primaryText, secondaryText, hdrSubtitleEnabled)
    }

    private func syncPiPCaptionProvider() {
        let primarySnapshot = activeCues
        let secondarySnapshot = secondaryCues
        let primaryOffset = cueTimeOffsetSeconds
        let secondaryOffset = secondaryCueTimeOffsetSeconds
        let mode = subtitleDisplayMode
        let hdr = hdrSubtitleEnabled
        let translator = subtitleTranslator
        let stt = liveSTT
        let ocr = hardsubOCR
        let playerHost = host
        let embTranslated = embeddedLegibleTranslatedText

        app.cinemaSession.pipCaptionProvider = { time in
            let primaryCue = Self.lookupCue(in: primarySnapshot, at: time - primaryOffset)
            let secondaryCue = Self.lookupCue(in: secondarySnapshot, at: time - secondaryOffset)
            let indepSec = secondaryCue?.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasIndepSec = (indepSec?.isEmpty == false)

            var primaryText = ""
            var secondaryText: String? = nil

            if let cue = primaryCue,
               (!ocr.isLiveRunning || translator.translatedByCueID[cue.id] != nil || ocr.liveTranslatedText.isEmpty) {
                let lines = translator.displayLines(for: cue, mode: mode)
                primaryText = lines.primary
                secondaryText = lines.secondary
            } else if !playerHost.liveLegibleText.isEmpty,
                      (mode != .original && embTranslated != nil) || hasIndepSec {
                let orig = playerHost.liveLegibleText.trimmingCharacters(in: .whitespacesAndNewlines)
                if mode == .translated, let t = embTranslated, !t.isEmpty {
                    primaryText = t
                } else if mode == .bilingual, let t = embTranslated, !t.isEmpty, t != orig {
                    primaryText = t
                    secondaryText = orig
                } else {
                    primaryText = orig
                }
            } else if let hs = ocr.displayCaption, ocr.isLiveRunning {
                primaryText = hs.primary
                secondaryText = hs.secondary
            } else if let live = stt.displayCaption, (stt.isRunning || primaryCue == nil) {
                primaryText = live.primary
                secondaryText = live.secondary
            } else if let cue = primaryCue {
                let lines = translator.displayLines(for: cue, mode: mode)
                primaryText = lines.primary
                secondaryText = lines.secondary
            }

            if hasIndepSec, let sec = indepSec {
                if primaryText.isEmpty {
                    return (sec, nil, hdr)
                }
                return (primaryText, sec == primaryText ? secondaryText : sec, hdr)
            }
            return (primaryText, secondaryText, hdr)
        }
    }

    private static func deduplicatedStrings(_ input: [String]) -> [String] {
        var seen: Set<String> = []
        var out: [String] = []
        out.reserveCapacity(input.count)
        for item in input where seen.insert(item).inserted {
            out.append(item)
        }
        return out
    }

    /// Final-stage VOD auto-recovery when native streams & mirrors fail:
    /// 1) Switches to embedded WebView player if `webPlayerCandidates` are available.
    /// 2) Otherwise switches to at most 2 untried exact same-episode sibling servers (never jumping Tập 1 -> Tập 5,
    ///    and short-circuiting immediately if the source host itself is gated by an active login / Cloudflare challenge).
    private func tryTerminalWebOrSiblingFailover(resumeSec: Double) -> Bool {
        if !webPlayerCandidates.isEmpty && !usingWebPlayer {
            PlaybackBandwidthGate.setActive(false)
            activateWebPlayerFallback(reasonHUD: "Luồng gốc lỗi — tự chuyển trình phát Web nhúng")
            return true
        }
        // Cap automatic sibling failover at 2 backup servers (initial + 2 backups = 3 item IDs) and skip if same host is CF/login-challenged
        guard triedEditionItemIDs.count < 3 else { return false }
        if resolveSourceAuthWebTarget()?.authInfo != nil {
            return false
        }
        let siblings = exactSiblingEditionMatches
        if let nextSibling = siblings.first(where: { pair in
            pair.item.id != activeItem.id && !triedEditionItemIDs.contains(pair.item.id)
        }) {
            triedEditionItemIDs.insert(activeItem.id)
            triedEditionItemIDs.insert(nextSibling.item.id)
            activeItem = nextSibling.item
            cachedNextEpisode = computeNextEpisode(for: nextSibling.item)
            cachedNextEpisodeSourceItemID = nextSibling.item.id
            app.showHUD("Tự chuyển server: \(nextSibling.edition)")
            boot(for: nextSibling.item, resumeAt: resumeSec > 2 ? resumeSec : nil)
            return true
        }
        return false
    }

    private func armHide() {
        hideWork?.cancel()
        guard playbackErrorMessage == nil, !clock.isSliderScrubbing, scrubOverlay.label == nil else { return }
        hideWork = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard playbackErrorMessage == nil, !clock.isSliderScrubbing, scrubOverlay.label == nil else { return }
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) { chrome = false }
            }
        }
    }
}

/// Native UIKit touch surface for CinemaPlayerView.
/// Replaces stacked SwiftUI DragGesture + LongPress.sequenced(Drag(0)) + onTapGesture,
/// which could swallow single taps after hiding HUD chrome on iOS 26/27.
private struct CinemaTouchGestureSurface: UIViewRepresentable {
    var edgeDeadzone: CGFloat
    var bottomDeadzone: CGFloat
    var onSingleTap: () -> Void
    var onHoldSpeedChanged: (Bool) -> Void
    var onPanChanged: (_ startLocation: CGPoint, _ translation: CGPoint) -> Void
    var onPanEnded: (_ startLocation: CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true
        view.isMultipleTouchEnabled = false

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.numberOfTouchesRequired = 1
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = context.coordinator

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.35
        longPress.allowableMovement = 18
        longPress.cancelsTouchesInView = false
        longPress.delegate = context.coordinator

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator

        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(longPress)
        view.addGestureRecognizer(pan)

        context.coordinator.tapRecognizer = tap
        context.coordinator.longPressRecognizer = longPress
        context.coordinator.panRecognizer = pan
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: CinemaTouchGestureSurface
        weak var tapRecognizer: UITapGestureRecognizer?
        weak var longPressRecognizer: UILongPressGestureRecognizer?
        weak var panRecognizer: UIPanGestureRecognizer?

        private var isHoldingSpeed = false
        private var lastHoldEndMediaTime: CFTimeInterval = 0
        private var panStartLocation: CGPoint = .zero

        init(parent: CinemaTouchGestureSurface) {
            self.parent = parent
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            guard !isHoldingSpeed, (CACurrentMediaTime() - lastHoldEndMediaTime) > 0.25 else { return }
            parent.onSingleTap()
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                isHoldingSpeed = true
                parent.onHoldSpeedChanged(true)
            case .ended, .cancelled, .failed:
                if isHoldingSpeed {
                    isHoldingSpeed = false
                    lastHoldEndMediaTime = CACurrentMediaTime()
                    parent.onHoldSpeedChanged(false)
                }
            default:
                break
            }
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            switch recognizer.state {
            case .began:
                panStartLocation = recognizer.location(in: view)
                let translation = recognizer.translation(in: view)
                parent.onPanChanged(panStartLocation, translation)
            case .changed:
                let translation = recognizer.translation(in: view)
                parent.onPanChanged(panStartLocation, translation)
            case .ended, .cancelled, .failed:
                parent.onPanEnded(panStartLocation)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let view = gestureRecognizer.view else { return true }
            let loc = gestureRecognizer.location(in: view)
            let bounds = view.bounds
            // Keep screen-edge interactive swipe-back and bottom scrubber bar 100% native
            if gestureRecognizer === panRecognizer || gestureRecognizer === longPressRecognizer {
                guard loc.x >= parent.edgeDeadzone,
                      loc.x <= bounds.width - parent.edgeDeadzone,
                      loc.y <= bounds.height - parent.bottomDeadzone else {
                    return false
                }
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Never let our own tap/longPress/pan fire simultaneously with each other.
            let ours: [UIGestureRecognizer?] = [tapRecognizer, longPressRecognizer, panRecognizer]
            if ours.contains(where: { $0 === otherGestureRecognizer }) {
                return false
            }
            // Allow system edge-pop / scroll views outside our surface to coexist peacefully.
            return false
        }
    }
}

@MainActor
final class CinemaPlaybackClock: ObservableObject {
    @Published var seconds: Double = 0
    @Published var length: Double = 0
    @Published var bufferedSeconds: Double = 0
    @Published var isSliderScrubbing: Bool = false
}

@MainActor
private final class CinemaScrubOverlayState: ObservableObject {
    @Published var label: String? = nil
    @Published var thumbnail: UIImage? = nil
    var target: Double? = nil
    var lastThumbRequestSecond: Double = -10
    var pendingSeconds: Double? = nil
    var pumpTask: Task<Void, Never>? = nil

    func clear() {
        pumpTask?.cancel()
        pumpTask = nil
        pendingSeconds = nil
        lastThumbRequestSecond = -10
        label = nil
        target = nil
        thumbnail = nil
    }
}

private final class CinemaTickCounters {
    var liveStallTicks: Int = 0
    var liveHealthyTicks: Int = 0
    var lastTickSeconds: Double = -1

    func reset() {
        liveStallTicks = 0
        liveHealthyTicks = 0
        lastTickSeconds = -1
    }
}

private struct CinemaScrubPreviewLeaf: View {
    var state: CinemaScrubOverlayState
    var fallbackPosterURL: String? = nil

    var body: some View {
        if let label = state.label {
            VStack(spacing: 8) {
                ZStack {
                    Color.black.opacity(0.84)
                    if let thumb = state.thumbnail {
                        Image(uiImage: thumb)
                            .resizable()
                            .aspectRatio(16 / 9, contentMode: .fill)
                    } else if let poster = fallbackPosterURL, !poster.isEmpty {
                        CachedCoverImage(urlString: poster, fallbackSymbol: "film", maxPixelSize: 360)
                            .opacity(0.75)
                    } else {
                        Image(systemName: "film")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
                .frame(width: 176, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    MeineLiquidGlassRimOverlay(cornerRadius: 14, isDark: true, intensity: 1.0, pressGlow: 0.0)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                )
                Text(label)
                    .font(.title3.monospacedDigit().weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .meinePlayerGlassCapsule(tone: .pill)
            }
            .shadow(color: .black.opacity(0.45), radius: 16, y: 6)
            .allowsHitTesting(false)
        }
    }
}

private struct CinemaCaptionOverlay: View {
    var clock: CinemaPlaybackClock
    var liveSTT: LiveAudioSubtitleEngine
    var hardsubOCR: CinemaHardsubOCREngine
    var subtitleTranslator: MovieSubtitleTranslator
    var subtitleDisplayMode: SubtitleDisplayMode
    var cueFontChoice: String
    var cueFontSize: Double
    var cueInk: Color
    var cueInkOpacity: Double
    var cueBox: Color
    var cueBoxOpacity: Double
    var verticalOffsetPercent: Double
    var chrome: Bool
    var insets: EdgeInsets
    var hasCues: Bool = true
    var hasSecondaryCues: Bool = false
    var hdrSubtitleEnabled: Bool = false
    var embeddedLegibleText: String = ""
    var embeddedTranslatedText: String? = nil
    var cueAt: (Double) -> SubtitleCue?
    var secondaryCueAt: (Double) -> SubtitleCue? = { _ in nil }

    var body: some View {
        // Short-circuit BEFORE reading `clock.seconds` when no captions/secondary/embedded/STT/hardsub are active -> 0 redraws during 60fps video!
        if !hasCues && !hasSecondaryCues && embeddedLegibleText.isEmpty && !hardsubOCR.isLiveRunning && !liveSTT.isRunning && liveSTT.displayCaption == nil {
            Color.clear.allowsHitTesting(false)
        } else {
            activeCaptionBody
        }
    }

    private func embeddedDisplayLines() -> (primary: String, secondary: String?)? {
        let orig = embeddedLegibleText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !orig.isEmpty else { return nil }
        let trans = embeddedTranslatedText?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch subtitleDisplayMode {
        case .original:
            return (orig, nil)
        case .translated:
            if let trans, !trans.isEmpty {
                return (trans, nil)
            }
            return (orig, nil)
        case .bilingual:
            if let trans, !trans.isEmpty, trans != orig {
                return (trans, orig)
            }
            return (orig, nil)
        }
    }

    private var activeCaptionBody: some View {
        let nowSec = clock.seconds
        let cue: SubtitleCue? = hasCues ? cueAt(nowSec) : nil
        let independentSecCue: SubtitleCue? = hasSecondaryCues ? secondaryCueAt(nowSec) : nil
        let independentSecText = independentSecCue?.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasIndependentSecondary = (independentSecText?.isEmpty == false)
        let embedded = embeddedDisplayLines()
        let clampedPct = min(85.0, max(2.0, verticalOffsetPercent))

        let resolvedPrimaryLines: (primary: String, secondary: String?, horizontalPad: CGFloat)? = {
            if let cue,
               (!hardsubOCR.isLiveRunning || subtitleTranslator.translatedByCueID[cue.id] != nil || hardsubOCR.liveTranslatedText.isEmpty) {
                let rendered = subtitleTranslator.displayLines(for: cue, mode: subtitleDisplayMode)
                return (rendered.primary, rendered.secondary, 28)
            } else if let embedded,
                      (!hardsubOCR.isLiveRunning || embeddedTranslatedText != nil || hardsubOCR.liveTranslatedText.isEmpty) {
                return (embedded.primary, embedded.secondary, 28)
            } else if let hs = hardsubOCR.displayCaption, hardsubOCR.isLiveRunning {
                return (hs.primary, hs.secondary, 24)
            } else if let live = liveSTT.displayCaption, (liveSTT.isRunning || (cue == nil && embedded == nil)) {
                return (live.primary, live.secondary, 24)
            } else if let cue {
                let rendered = subtitleTranslator.displayLines(for: cue, mode: subtitleDisplayMode)
                return (rendered.primary, rendered.secondary, 28)
            } else if let embedded {
                return (embedded.primary, embedded.secondary, 28)
            }
            return nil
        }()

        return GeometryReader { geo in
            let safeBottom = max(insets.bottom, 12)
            let safeTop = max(insets.top, 16)
            let usableHeight = max(120, geo.size.height - safeBottom - safeTop - 44)
            let userBottomPad = safeBottom + usableHeight * (clampedPct / 100.0)
            // When chrome HUD is visible and user keeps subs near bottom (<20%), gently lift above the seek bar
            let resolvedBottomPad = (chrome && clampedPct < 20.0)
                ? max(userBottomPad, safeBottom + 116)
                : userBottomPad

            VStack {
                Spacer(minLength: safeTop)
                if let primaryLines = resolvedPrimaryLines {
                    if hasIndependentSecondary, let secText = independentSecText {
                        let stackedSecondary: String? = (secText == primaryLines.primary) ? primaryLines.secondary : secText
                        captionCard(
                            primary: primaryLines.primary,
                            secondary: stackedSecondary,
                            isIndependentSecondary: stackedSecondary == secText
                        )
                        .padding(.horizontal, max(insets.leading, insets.trailing) + primaryLines.horizontalPad)
                        .padding(.bottom, resolvedBottomPad)
                    } else {
                        captionCard(
                            primary: primaryLines.primary,
                            secondary: primaryLines.secondary,
                            isIndependentSecondary: false
                        )
                        .padding(.horizontal, max(insets.leading, insets.trailing) + primaryLines.horizontalPad)
                        .padding(.bottom, resolvedBottomPad)
                    }
                } else if hasIndependentSecondary, let secText = independentSecText {
                    captionCard(primary: secText, secondary: nil, isIndependentSecondary: true)
                        .padding(.horizontal, max(insets.leading, insets.trailing) + 28)
                        .padding(.bottom, resolvedBottomPad)
                } else if liveSTT.isRunning {
                    HStack(spacing: 6) {
                        Image(systemName: "ear.and.waveform")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.cyan)
                        Text(liveSTT.statusMessage ?? "AI đang nghe thoại…")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.56), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6))
                    .padding(.horizontal, max(insets.leading, insets.trailing) + 24)
                    .padding(.bottom, resolvedBottomPad)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
    }

    private func captionCard(primary: String, secondary: String?, isIndependentSecondary: Bool) -> some View {
        let primaryColor: Color = hdrSubtitleEnabled
            ? Color(red: 1.0, green: 1.0, blue: 1.0)
            : cueInk.opacity(cueInkOpacity)
        let secondaryColor: Color = {
            if hdrSubtitleEnabled {
                return isIndependentSecondary
                    ? Color(red: 1.0, green: 0.91, blue: 0.52)
                    : Color(red: 1.0, green: 0.96, blue: 0.80)
            }
            if isIndependentSecondary {
                return Color(hex: "#FDE68A").opacity(max(0.75, cueInkOpacity * 0.94))
            }
            return cueInk.opacity(cueInkOpacity * 0.86)
        }()
        let secondaryScale: Double = isIndependentSecondary ? 0.84 : 0.76
        let boxOpacity = hdrSubtitleEnabled ? max(cueBoxOpacity, 0.58) : cueBoxOpacity

        return VStack(spacing: isIndependentSecondary ? 5 : 4) {
            Text(primary)
                .font(
                    CustomFontManager.resolvedFont(
                        choice: cueFontChoice,
                        size: cueFontSize,
                        fallbackDesign: .default
                    ).weight(hdrSubtitleEnabled ? .bold : .semibold)
                )
                .foregroundStyle(primaryColor)
                .shadow(color: .black.opacity(hdrSubtitleEnabled ? 0.98 : 0.85), radius: hdrSubtitleEnabled ? 1.5 : 2, y: 1)
                .shadow(color: hdrSubtitleEnabled ? .black.opacity(0.86) : .clear, radius: hdrSubtitleEnabled ? 5.0 : 0, y: 0)
                .multilineTextAlignment(.center)
            if let secondary, !secondary.isEmpty {
                Text(secondary)
                    .font(
                        CustomFontManager.resolvedFont(
                            choice: cueFontChoice,
                            size: max(11, cueFontSize * secondaryScale),
                            fallbackDesign: .default
                        ).weight(isIndependentSecondary || hdrSubtitleEnabled ? .medium : .regular)
                    )
                    .foregroundStyle(secondaryColor)
                    .shadow(color: .black.opacity(hdrSubtitleEnabled ? 0.98 : 0.85), radius: hdrSubtitleEnabled ? 1.5 : 2, y: 1)
                    .shadow(color: hdrSubtitleEnabled ? .black.opacity(0.86) : .clear, radius: hdrSubtitleEnabled ? 4.5 : 0, y: 0)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(
            cueBox.opacity(boxOpacity),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    hdrSubtitleEnabled && boxOpacity > 0.05 ? Color.white.opacity(0.24) : Color.clear,
                    lineWidth: 0.7
                )
        )
        .accessibilityLabel(secondary.map { "\(primary). \($0)" } ?? primary)
    }
}

private struct CinemaFloatingSkipOverlay: View {
    var clock: CinemaPlaybackClock
    var smartSkipEnabled: Bool
    var introSkipCancelledForEpisode: Bool
    var didSkipIntroForEpisode: Bool
    var outroSkipCancelledForEpisode: Bool
    var sleepEndOfEpisode: Bool
    var activeSkipMarkers: SeriesSkipMarkers?
    var skipUndoLabel: String?
    var skipUndoReturnTo: Double?
    var burnInAdSuggestion: (durationSeconds: Double, targetSeconds: Double)?
    var introCountdownRemaining: Double?
    var outroCountdownRemaining: Double?
    var nextEpisode: CatalogItem?
    var hudCyan: Color
    var successColor: Color
    var pillShape: CompatAnyShape
    var reduceMotion: Bool
    var chrome: Bool
    var insets: EdgeInsets
    var onAcceptAdSkip: (Double, Int) -> Void
    var onDismissAdSuggestion: () -> Void
    var onUndoSkip: (Double) -> Void
    var onTriggerIntroSkip: (Double) -> Void
    var onCancelIntroSkip: () -> Void
    var onSwitchNextEpisode: (CatalogItem) -> Void
    var onTriggerOutroPostCreditsSkip: ((Double) -> Void)? = nil
    var onFinishStandaloneOutro: () -> Void
    var onCancelOutroSkip: () -> Void

    var body: some View {
        // Short-circuit BEFORE reading `clock.seconds` when no skip markers/undo/ad prompts exist!
        if activeSkipMarkers == nil && skipUndoLabel == nil && burnInAdSuggestion == nil {
            Color.clear.allowsHitTesting(false)
        } else {
            activeSkipBody
        }
    }

    private var activeSkipBody: some View {
        let sec = clock.seconds
        let len = clock.length
        let introTarget = (smartSkipEnabled && !introSkipCancelledForEpisode && !didSkipIntroForEpisode && skipUndoLabel == nil)
            ? IntroOutroHint.introSkipTarget(current: sec, duration: len, markers: activeSkipMarkers)
            : nil
        let showOutro = smartSkipEnabled
            && !outroSkipCancelledForEpisode
            && !sleepEndOfEpisode
            && IntroOutroHint.isInOutro(current: sec, duration: len, markers: activeSkipMarkers)
        let outroPostCreditsTarget = showOutro
            ? IntroOutroHint.postCreditsSeekTarget(current: sec, duration: len, markers: activeSkipMarkers)
            : nil

        return VStack {
            Spacer()
            VStack(alignment: .trailing, spacing: 10) {
                if let ad = burnInAdSuggestion {
                    HStack(spacing: 8) {
                        Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                            .foregroundStyle(hudCyan)
                        Text("Nghi QC (~\(Int(ad.durationSeconds))s)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Button {
                            onAcceptAdSkip(ad.targetSeconds, Int(ad.durationSeconds))
                        } label: {
                            Text("Bỏ qua")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(hudCyan.opacity(0.24), in: Capsule())
                                .overlay(Capsule().strokeBorder(hudCyan.opacity(0.75), lineWidth: 1))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            onDismissAdSuggestion()
                        } label: {
                            Text("Không phải")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(.horizontal, 8)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 8)
                    .meinePlayerGlass(in: pillShape, cornerRadius: 999, tone: .pill, interactive: true)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }

                if let label = skipUndoLabel, let back = skipUndoReturnTo {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(successColor)
                        Text(label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Button {
                            onUndoSkip(back)
                        } label: {
                            Text("Hoàn tác")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(hudCyan)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 8)
                    .meinePlayerGlass(in: pillShape, cornerRadius: 999, tone: .pill, interactive: true)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }

                if let target = introTarget {
                    HStack(spacing: 8) {
                        if let rem = introCountdownRemaining {
                            ZStack {
                                Circle().stroke(.white.opacity(0.22), lineWidth: 2.2)
                                Circle()
                                    .trim(from: 0, to: CGFloat(min(max(rem / 3.0, 0), 1)))
                                    .stroke(hudCyan, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                    .animation(reduceMotion ? nil : .linear(duration: 0.25), value: rem)
                                Text("\(max(1, Int(ceil(rem))))")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.white)
                            }
                            .frame(width: 24, height: 24)
                        } else {
                            Image(systemName: "forward.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(hudCyan)
                        }

                        Button {
                            onTriggerIntroSkip(target)
                        } label: {
                            Text(introCountdownRemaining != nil ? "Bỏ qua Intro ngay" : "Bỏ qua Intro (\(TimeCodes.format(target)))")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if introCountdownRemaining != nil {
                            Button {
                                onCancelIntroSkip()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white.opacity(0.84))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Hủy tự bỏ qua Intro")
                        }
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, introCountdownRemaining != nil ? 4 : 16)
                    .meinePlayerGlass(in: pillShape, cornerRadius: 999, tone: .pill, interactive: true)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }

                if showOutro {
                    if let postTarget = outroPostCreditsTarget, let onTriggerOutroPostCreditsSkip {
                        // Post-credits scene follows Outro (`duration - outroEnd > 15s`): seek to `outroEnd` instead of skipping past post-credits!
                        HStack(spacing: 10) {
                            if let rem = outroCountdownRemaining {
                                ZStack {
                                    Circle().stroke(Color.white.opacity(0.22), lineWidth: 2.2)
                                    Circle()
                                        .trim(from: 0, to: CGFloat(min(max(rem / 5.0, 0), 1)))
                                        .stroke(hudCyan, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                        .animation(reduceMotion ? nil : .linear(duration: 0.25), value: rem)
                                    Text("\(max(1, Int(ceil(rem))))")
                                        .font(.caption2.weight(.bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                }
                                .frame(width: 24, height: 24)
                            }

                            Button {
                                onTriggerOutroPostCreditsSkip(postTarget)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "forward.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(hudCyan)
                                    Text(outroCountdownRemaining != nil ? "Bỏ qua Outro ngay" : "Bỏ qua Outro (\(TimeCodes.format(postTarget)))")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                onCancelOutroSkip()
                            } label: {
                                Text("Ở lại")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .padding(.horizontal, 8)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 8)
                        .meinePlayerGlassCapsule(tone: .pill, interactive: true)
                        .overlay(Capsule().strokeBorder(hudCyan.opacity(0.55), lineWidth: 0.9))
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    } else if let next = nextEpisode {
                        HStack(spacing: 10) {
                            if let rem = outroCountdownRemaining {
                                ZStack {
                                    Circle().stroke(Color.white.opacity(0.22), lineWidth: 2.2)
                                    Circle()
                                        .trim(from: 0, to: CGFloat(min(max(rem / 5.0, 0), 1)))
                                        .stroke(hudCyan, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                        .animation(reduceMotion ? nil : .linear(duration: 0.25), value: rem)
                                    Text("\(max(1, Int(ceil(rem))))")
                                        .font(.caption2.weight(.bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                }
                                .frame(width: 24, height: 24)
                            }

                            Button {
                                onSwitchNextEpisode(next)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "forward.end.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(hudCyan)
                                    Text("Tập tiếp: \(next.title)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                onCancelOutroSkip()
                            } label: {
                                Text("Ở lại")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .padding(.horizontal, 8)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 8)
                        .meinePlayerGlassCapsule(tone: .pill, interactive: true)
                        .overlay(Capsule().strokeBorder(hudCyan.opacity(0.55), lineWidth: 0.9))
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    } else {
                        // Standalone film / final episode: still honor user's Outro marker visually!
                        HStack(spacing: 10) {
                            Button {
                                onFinishStandaloneOutro()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "forward.end.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(hudCyan)
                                    Text("Bỏ qua Outro")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                onCancelOutroSkip()
                            } label: {
                                Text("Ở lại")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .padding(.horizontal, 8)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 8)
                        .meinePlayerGlassCapsule(tone: .pill, interactive: true)
                        .overlay(Capsule().strokeBorder(hudCyan.opacity(0.55), lineWidth: 0.9))
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, max(insets.leading, 14) + 6)
            .padding(.trailing, max(insets.trailing, 14) + 6)
            .padding(.bottom, max(insets.bottom, 12) + (chrome ? 148 : 20))
        }
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: introTarget != nil)
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: showOutro)
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: skipUndoLabel)
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: burnInAdSuggestion?.targetSeconds)
    }
}

private struct CinemaTimelineScrubber: View {
    var clock: CinemaPlaybackClock
    var hudCyan: Color
    var skipMarkers: SeriesSkipMarkers? = nil
    var episodeID: String = ""
    var fallbackPosterURL: String? = nil
    var wideLayout: Bool = false
    var onCachedPreviewFrame: ((Double) -> UIImage?)? = nil
    var onRequestPreviewFrame: ((Double) async -> UIImage?)? = nil
    var onScrubPreview: ((Double) -> Void)? = nil
    var onSeekCommit: (Double) -> Void

    @GestureState private var isDragGestureActive: Bool = false
    @State private var sliderPreview: Double? = nil
    @State private var isScrubbing = false
    @State private var scrubSpeedTier: Double = 1.0
    @State private var anchorSeconds: Double? = nil
    @State private var lastAnchorLocationX: CGFloat = 0
    @State private var accumulatedDeltaSeconds: Double = 0
    @State private var lastPreviewSeekAt: Date = .distantPast
    @State private var previewFrame: UIImage? = nil
    @State private var pendingPreviewSeconds: Double? = nil
    @State private var lastRequestedBucket: Int = -1
    @State private var framePumpTask: Task<Void, Never>? = nil

    private func previewBucket(for seconds: Double) -> Int {
        let step = max(1.5, min(6.0, max(clock.length, 1) / 110.0))
        return max(0, Int((seconds / step).rounded()))
    }

    private func cancelActiveScrubWithoutSeek() {
        pendingPreviewSeconds = nil
        framePumpTask?.cancel()
        framePumpTask = nil
        withAnimation(.easeOut(duration: 0.12)) {
            isScrubbing = false
        }
        clock.isSliderScrubbing = false
        scrubSpeedTier = 1.0
        anchorSeconds = nil
        accumulatedDeltaSeconds = 0
        sliderPreview = nil
    }

    private func schedulePreviewFrame(for seconds: Double) {
        // 1) 0ms synchronous warm-cache hit keeps dragging locked at 120Hz with instant frame updates!
        if let warm = onCachedPreviewFrame?(seconds) {
            previewFrame = warm
        }
        guard let onRequestPreviewFrame else { return }
        let bucket = previewBucket(for: seconds)
        if bucket == lastRequestedBucket && previewFrame != nil && framePumpTask == nil { return }
        pendingPreviewSeconds = seconds

        // 2) Single coalesced decode pump: streams smooth frames continuously as the user drags
        //    and retries while the secondary HLS scrub decoder finishes cold warmup.
        guard framePumpTask == nil else { return }
        framePumpTask = Task { @MainActor in
            defer { framePumpTask = nil }
            var emptyRetries = 0
            while !Task.isCancelled, let target = pendingPreviewSeconds {
                pendingPreviewSeconds = nil
                let targetBucket = previewBucket(for: target)
                if targetBucket == lastRequestedBucket && previewFrame != nil {
                    continue
                }
                if let img = await onRequestPreviewFrame(target), !Task.isCancelled {
                    lastRequestedBucket = targetBucket
                    previewFrame = img
                    emptyRetries = 0
                } else if !Task.isCancelled && isScrubbing && pendingPreviewSeconds == nil && emptyRetries < 4 {
                    emptyRetries += 1
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    if !Task.isCancelled && isScrubbing && pendingPreviewSeconds == nil {
                        pendingPreviewSeconds = target
                    }
                    continue
                }
                // Micro-yield (16ms) so rapid sweeps coalesce naturally without starving the main run loop
                if pendingPreviewSeconds != nil {
                    try? await Task.sleep(nanoseconds: 16_000_000)
                }
            }
        }
    }

    var body: some View {
        let len = max(clock.length, 1)
        let shownSeconds = min(max(sliderPreview ?? clock.seconds, 0), len)
        let fraction = CGFloat(min(max(shownSeconds / len, 0), 1))
        let bufferedFrac = CGFloat(min(max(clock.bufferedSeconds / len, 0), 1))
        let trackH: CGFloat = isScrubbing ? 7 : 4.5
        let previewW: CGFloat = wideLayout ? 164 : 144
        let previewH: CGFloat = wideLayout ? 92 : 81
        let skipTeal = Color(hex: "#177A94")

        HStack(spacing: 10) {
            Text(TimeCodes.format(shownSeconds))
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 50, alignment: .leading)
                .opacity(isScrubbing ? 0 : 1)

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let thumbX = width * fraction
                let thumbW: CGFloat = isScrubbing ? 24 : 13
                let thumbH: CGFloat = isScrubbing ? 16 : 13
                let halfPreview = previewW * 0.5
                let clampedPreviewX = min(max(thumbX, halfPreview), max(halfPreview, width - halfPreview))
                let tickH: CGFloat = trackH + (isScrubbing ? 6.5 : 5.0)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                        .frame(height: trackH)

                    if bufferedFrac > fraction {
                        Capsule()
                            .fill(Color.white.opacity(0.38))
                            .frame(width: max(4, width * bufferedFrac), height: trackH)
                    }

                    // Subtle Ocean Teal (#177A94) Intro & Outro spans + boundary tick marks
                    if clock.length > 10, let m = skipMarkers {
                        if m.hasIntroRange, let end = m.introEnd {
                            let startVal = max(0, m.introStart ?? 0)
                            let sFrac = CGFloat(min(max(startVal / len, 0), 1))
                            let eFrac = CGFloat(min(max(end / len, sFrac), 1))
                            let segW = max(3, (eFrac - sFrac) * width)
                            Capsule()
                                .fill(skipTeal.opacity(0.55))
                                .frame(width: segW, height: trackH)
                                .offset(x: sFrac * width)
                                .allowsHitTesting(false)
                            if startVal > 0.5 {
                                RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                                    .fill(skipTeal.opacity(0.95))
                                    .frame(width: 2.2, height: tickH)
                                    .offset(x: min(max(sFrac * width - 1.1, 0), max(0, width - 2.2)))
                                    .allowsHitTesting(false)
                            }
                            RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                                .fill(skipTeal.opacity(0.95))
                                .frame(width: 2.2, height: tickH)
                                .offset(x: min(max(eFrac * width - 1.1, 0), max(0, width - 2.2)))
                                .allowsHitTesting(false)
                        }
                        if let outroStart = IntroOutroHint.resolvedOutroStart(duration: clock.length, markers: m) {
                            let resolvedEnd = min(len, max(outroStart, m.outroEnd ?? len))
                            let oFrac = CGFloat(min(max(outroStart / len, 0), 1))
                            let oeFrac = CGFloat(min(max(resolvedEnd / len, oFrac), 1))
                            let segW = max(3, (oeFrac - oFrac) * width)
                            Capsule()
                                .fill(skipTeal.opacity(0.55))
                                .frame(width: segW, height: trackH)
                                .offset(x: oFrac * width)
                                .allowsHitTesting(false)
                            RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                                .fill(skipTeal.opacity(0.95))
                                .frame(width: 2.2, height: tickH)
                                .offset(x: min(max(oFrac * width - 1.1, 0), max(0, width - 2.2)))
                                .allowsHitTesting(false)
                            if let explicitOutroEnd = m.outroEnd, explicitOutroEnd < clock.length - 2.0, explicitOutroEnd > outroStart + 3.0 {
                                RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                                    .fill(skipTeal.opacity(0.95))
                                    .frame(width: 2.2, height: tickH)
                                    .offset(x: min(max(oeFrac * width - 1.1, 0), max(0, width - 2.2)))
                                    .allowsHitTesting(false)
                            }
                        }
                    }

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [hudCyan.opacity(0.88), hudCyan],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(4, thumbX), height: trackH)

                    // Crisp 120Hz expanding scrub thumb
                    Capsule()
                        .fill(Color.white)
                        .overlay(
                            Capsule().strokeBorder(hudCyan.opacity(isScrubbing ? 0.85 : 0.3), lineWidth: isScrubbing ? 1.2 : 0.5)
                        )
                        .frame(width: thumbW, height: thumbH)
                        .shadow(color: Color.black.opacity(0.45), radius: isScrubbing ? 6 : 2, y: 1)
                        .offset(x: min(max(thumbX - thumbW * 0.5, 0), max(0, width - thumbW)))
                        .animation(.compatSpring(duration: 0.18, bounce: 0.2), value: isScrubbing)
                }
                .frame(height: 44)
                .contentShape(Rectangle())
                .overlay(alignment: .topLeading) {
                    if isScrubbing {
                        CinemaScrubPreviewBubble(
                            image: previewFrame,
                            fallbackPosterURL: fallbackPosterURL,
                            shownSeconds: shownSeconds,
                            totalSeconds: clock.length,
                            scrubSpeedTier: scrubSpeedTier,
                            hudCyan: hudCyan,
                            width: previewW,
                            height: previewH
                        )
                        .offset(x: clampedPreviewX - halfPreview, y: -(previewH + 34))
                        .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)))
                        .allowsHitTesting(false)
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .updating($isDragGestureActive) { _, state, _ in
                            state = true
                        }
                        .onChanged { value in
                            let dyAbs = abs(value.translation.height)
                            let newTier: Double
                            if dyAbs >= 105 {
                                newTier = 0.25
                            } else if dyAbs >= 48 {
                                newTier = 0.5
                            } else {
                                newTier = 1.0
                            }
                            if !isScrubbing {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    isScrubbing = true
                                }
                                clock.isSliderScrubbing = true
                                scrubSpeedTier = newTier
                                let tappedSec = min(max(Double(value.startLocation.x / width) * len, 0), len)
                                anchorSeconds = tappedSec
                                accumulatedDeltaSeconds = 0
                                lastAnchorLocationX = value.location.x
                                sliderPreview = tappedSec
                                schedulePreviewFrame(for: tappedSec)
                                HapticTap.light()
                            } else {
                                if newTier != scrubSpeedTier {
                                    scrubSpeedTier = newTier
                                    HapticTap.light()
                                }
                                let dxStep = value.location.x - lastAnchorLocationX
                                lastAnchorLocationX = value.location.x
                                let secStep = Double(dxStep / width) * len * scrubSpeedTier
                                accumulatedDeltaSeconds += secStep
                                let base = anchorSeconds ?? shownSeconds
                                let candidate = min(max(base + accumulatedDeltaSeconds, 0), len)
                                sliderPreview = candidate
                                schedulePreviewFrame(for: candidate)
                                let now = Date()
                                if let onScrubPreview, now.timeIntervalSince(lastPreviewSeekAt) >= 0.16 {
                                    lastPreviewSeekAt = now
                                    onScrubPreview(candidate)
                                }
                            }
                        }
                        .onEnded { value in
                            let target = sliderPreview ?? min(max(Double(value.location.x / width) * len, 0), len)
                            pendingPreviewSeconds = nil
                            framePumpTask?.cancel()
                            framePumpTask = nil
                            withAnimation(.easeOut(duration: 0.12)) {
                                isScrubbing = false
                            }
                            clock.isSliderScrubbing = false
                            scrubSpeedTier = 1.0
                            anchorSeconds = nil
                            accumulatedDeltaSeconds = 0
                            sliderPreview = nil
                            onSeekCommit(target)
                            HapticTap.light()
                        }
                )
            }
            .compatOnChange(of: isDragGestureActive) { _, active in
                if !active && isScrubbing {
                    cancelActiveScrubWithoutSeek()
                }
            }
            .compatOnChange(of: episodeID) { _, _ in
                previewFrame = nil
                lastRequestedBucket = -1
            }
            .compatOnChange(of: fallbackPosterURL) { _, _ in
                previewFrame = nil
                lastRequestedBucket = -1
            }
            .onDisappear {
                cancelActiveScrubWithoutSeek()
            }
            .frame(height: 44)
            .accessibilityLabel("Tiến trình phát")
            .accessibilityValue(TimeCodes.format(shownSeconds))

            Text(TimeCodes.format(clock.length))
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white.opacity(0.84))
                .frame(width: 50, alignment: .trailing)
                .opacity(isScrubbing ? 0 : 1)
        }
    }
}

/// Isolated GPU-composited mini-preview bubble so 120Hz finger drag translates a single cached texture with zero shadow re-rasterization hitch!
private struct CinemaScrubPreviewBubble: View {
    var image: UIImage?
    var fallbackPosterURL: String?
    var shownSeconds: Double
    var totalSeconds: Double
    var scrubSpeedTier: Double
    var hudCyan: Color
    var width: CGFloat
    var height: CGFloat

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Color.black.opacity(0.86)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.medium)
                        .scaledToFill()
                } else if let poster = fallbackPosterURL, !poster.isEmpty {
                    CachedCoverImage(urlString: poster, fallbackSymbol: "film")
                        .opacity(0.78)
                } else {
                    Image(systemName: "film")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
            )
            .compositingGroup()
            .shadow(color: .black.opacity(0.55), radius: 10, y: 4)

            HStack(spacing: 4) {
                Text(TimeCodes.format(shownSeconds))
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.white)
                Text("/ \(TimeCodes.format(totalSeconds))")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.white.opacity(0.72))
                if scrubSpeedTier < 0.99 {
                    Text(scrubSpeedTier <= 0.3 ? "· 0.25×" : "· 0.5×")
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(hudCyan)
                }
            }
            .shadow(color: .black.opacity(0.85), radius: 3, y: 1)
        }
        .fixedSize()
    }
}

private struct CinemaIntroTimestampButtons: View {
    var clock: CinemaPlaybackClock
    var savedMarkers: SeriesSkipMarkers?
    var accentColor: Color
    var onCaptureIntroStart: () -> Void
    var onCaptureIntroEnd: () -> Void
    var onCaptureOutroStart: () -> Void

    var body: some View {
        let sec = clock.seconds
        let len = clock.length
        let introStartLabel = savedMarkers?.introStart.map(TimeCodes.format) ?? "Chạm để đặt"
        let introEndLabel = savedMarkers?.introEnd.map(TimeCodes.format) ?? "Chạm để đặt"
        let outroLabel: String = {
            if let offset = savedMarkers?.outroOffsetFromEnd, offset >= 5 {
                return "-\(TimeCodes.format(offset))"
            }
            if let fixed = savedMarkers?.outroStart, fixed > 0 {
                return TimeCodes.format(fixed)
            }
            return "Chạm để đặt"
        }()

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "clock")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("Đang phát: \(TimeCodes.format(sec))\(len > 1 ? " / \(TimeCodes.format(len))" : "")")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
                Button {
                    HapticTap.light()
                    onCaptureIntroStart()
                } label: {
                    VStack(spacing: 2) {
                        HStack(spacing: 3) {
                            if savedMarkers?.introStart != nil {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(accentColor)
                            }
                            Text("Đầu Intro").font(.caption2.weight(.semibold))
                        }
                        Text(introStartLabel)
                            .font(.caption2.monospacedDigit().weight(savedMarkers?.introStart != nil ? .bold : .regular))
                            .foregroundStyle(savedMarkers?.introStart != nil ? accentColor : .secondary)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                Button {
                    HapticTap.medium()
                    onCaptureIntroEnd()
                } label: {
                    VStack(spacing: 2) {
                        HStack(spacing: 3) {
                            if savedMarkers?.introEnd != nil {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(accentColor)
                            }
                            Text("Hết Intro").font(.caption2.weight(.semibold))
                        }
                        Text(introEndLabel)
                            .font(.caption2.monospacedDigit().weight(savedMarkers?.introEnd != nil ? .bold : .regular))
                            .foregroundStyle(savedMarkers?.introEnd != nil ? accentColor : .secondary)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                Button {
                    HapticTap.light()
                    onCaptureOutroStart()
                } label: {
                    VStack(spacing: 2) {
                        HStack(spacing: 3) {
                            if savedMarkers?.hasOutroMarker == true {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(accentColor)
                            }
                            Text("Đầu Outro").font(.caption2.weight(.semibold))
                        }
                        Text(outroLabel)
                            .font(.caption2.monospacedDigit().weight(savedMarkers?.hasOutroMarker == true ? .bold : .regular))
                            .foregroundStyle(savedMarkers?.hasOutroMarker == true ? accentColor : .secondary)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
            }
        }
    }
}

/// Isolated manual timestamp editor that NEVER observes `clock.seconds` (zero 4 Hz Vietnamese IME/cursor jitter!).
/// Supports `MM:SS`, `HH:MM:SS`, `1p30s`, `1.30`, and `-01:30` (from end) for Outro, automatically converting
/// positive Outro timestamps (`22:30`) to duration-adaptive `outroOffsetFromEnd` when episode duration is known!
private struct CinemaSkipMarkersEditor: View {
    var savedMarkers: SeriesSkipMarkers?
    var episodeDuration: Double
    var accentColor: Color
    var chipFill: Color
    var borderColor: Color
    var cornerRadius: CGFloat
    var onSave: (_ introStart: Double?, _ introEnd: Double?, _ outroOffsetFromEnd: Double?, _ outroStart: Double?) -> Void

    private enum Field: Hashable {
        case introStart, introEnd, outro
    }

    @State private var isExpanded = false
    @State private var introStartDraft = ""
    @State private var introEndDraft = ""
    @State private var outroDraft = ""
    @State private var validationError: String? = nil
    @FocusState private var focusedField: Field?

    private var outroPreviewHint: String? {
        let trimmed = outroDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let parsed = TimeCodes.parseOutro(trimmed) else { return nil }
        switch parsed {
        case .fromEnd(let offset):
            if episodeDuration > offset + 5 {
                return "↳ Bắt đầu lúc \(TimeCodes.format(episodeDuration - offset)) trên tập này (-\(TimeCodes.format(offset)) cuối tập)"
            }
            return "↳ Tự kích hoạt trước cuối tập \(TimeCodes.format(offset))"
        case .atTimestamp(let ts):
            if episodeDuration > ts + 5 {
                let offset = episodeDuration - ts
                return "↳ -\(TimeCodes.format(offset)) cuối tập"
            }
            return "↳ Khóa mốc Outro cố định lúc \(TimeCodes.format(ts))"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                HapticTap.light()
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
                if isExpanded {
                    syncDraftsFromSaved()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "keyboard")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accentColor)
                    Text("Nhập mốc bằng tay (MM:SS)")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(chipFill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 0.65)
                )
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    // Row 1 (375pt & landscape safe): [Đầu Intro | Hết Intro]
                    HStack(spacing: 8) {
                        fieldBox(title: "Đầu Intro", placeholder: "00:00", text: $introStartDraft, field: .introStart)
                        fieldBox(title: "Hết Intro", placeholder: "01:30", text: $introEndDraft, field: .introEnd)
                    }

                    // Row 2: [Đầu Outro | Lưu mốc]
                    HStack(alignment: .bottom, spacing: 8) {
                        fieldBox(
                            title: "Đầu Outro (VD 22:30 hoặc -01:30)",
                            placeholder: episodeDuration > 100 ? TimeCodes.format(max(0, episodeDuration - 90)) : "-01:30",
                            text: $outroDraft,
                            field: .outro
                        )
                        Button {
                            HapticTap.medium()
                            commitManualEntry()
                        } label: {
                            Label("Lưu mốc", systemImage: "checkmark")
                                .font(.caption.weight(.bold))
                                .frame(minHeight: 38)
                        }
                        .buttonStyle(MeineButtonStyle(.primary, compact: true))
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    if let hint = outroPreviewHint {
                        Text(hint)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if let err = validationError {
                        Text(err)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.red)
                    } else {
                        Text("Hỗ trợ MM:SS, HH:MM:SS, 1p30s hoặc -MM:SS tính từ cuối tập.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .background(chipFill.opacity(0.65), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 0.65)
                )
            }
        }
        .onAppear {
            syncDraftsFromSaved()
        }
        .compatOnChange(of: savedMarkers) { _, _ in
            // Only overwrite drafts when user isn't actively typing in a field
            if focusedField == nil {
                syncDraftsFromSaved()
            }
        }
    }

    private func fieldBox(title: String, placeholder: String, text: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            TextField(placeholder, text: text)
                .font(.subheadline.monospacedDigit().weight(.medium))
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused($focusedField, equals: field)
                .onSubmit { commitManualEntry() }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: max(8, cornerRadius - 2), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: max(8, cornerRadius - 2), style: .continuous)
                        .strokeBorder(focusedField == field ? accentColor : borderColor, lineWidth: focusedField == field ? 1.2 : 0.65)
                )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func syncDraftsFromSaved() {
        validationError = nil
        if let s = savedMarkers?.introStart {
            introStartDraft = TimeCodes.format(s)
        } else if savedMarkers?.introEnd != nil {
            introStartDraft = "00:00"
        } else {
            introStartDraft = ""
        }
        if let e = savedMarkers?.introEnd {
            introEndDraft = TimeCodes.format(e)
        } else {
            introEndDraft = ""
        }
        if let offset = savedMarkers?.outroOffsetFromEnd, offset >= 5 {
            if episodeDuration > offset + 5 {
                outroDraft = TimeCodes.format(episodeDuration - offset)
            } else {
                outroDraft = "-\(TimeCodes.format(offset))"
            }
        } else if let fixed = savedMarkers?.outroStart, fixed > 0 {
            outroDraft = TimeCodes.format(fixed)
        } else {
            outroDraft = ""
        }
    }

    private func commitManualEntry() {
        validationError = nil
        let rawStart = introStartDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawEnd = introEndDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawOutro = outroDraft.trimmingCharacters(in: .whitespacesAndNewlines)

        if rawStart.isEmpty && rawEnd.isEmpty && rawOutro.isEmpty {
            validationError = "Nhập mốc Intro hoặc Outro."
            return
        }

        var parsedStart: Double? = nil
        var parsedEnd: Double? = nil
        if !rawStart.isEmpty {
            guard let s = TimeCodes.parse(rawStart) else {
                validationError = "Đầu Intro không hợp lệ. Nhập dạng MM:SS hoặc HH:MM:SS (VD: 00:15)."
                return
            }
            parsedStart = s
        }
        if !rawEnd.isEmpty {
            guard let e = TimeCodes.parse(rawEnd), e > 1 else {
                validationError = "Hết Intro không hợp lệ. Nhập dạng MM:SS (VD: 01:30)."
                return
            }
            parsedEnd = e
        }
        if let e = parsedEnd {
            let s = parsedStart ?? 0
            if e <= s + 1 {
                validationError = "Hết Intro (\(TimeCodes.format(e))) phải lớn hơn Đầu Intro (\(TimeCodes.format(s))) ít nhất 2 giây."
                return
            }
            if episodeDuration > 10 && e >= episodeDuration - 1 {
                validationError = "Hết Intro phải nhỏ hơn tổng thời lượng tập (\(TimeCodes.format(episodeDuration)))."
                return
            }
            if parsedStart == nil {
                parsedStart = 0
            }
        }

        var parsedOutroOffset: Double? = nil
        var parsedOutroStart: Double? = nil
        if !rawOutro.isEmpty {
            guard let parsedOutro = TimeCodes.parseOutro(rawOutro) else {
                validationError = "Đầu Outro không hợp lệ. Nhập mốc (VD: 22:30) hoặc từ cuối tập (VD: -01:30)."
                return
            }
            switch parsedOutro {
            case .fromEnd(let offset):
                if offset < 5 {
                    validationError = "Mốc Outro từ cuối tập cần tối thiểu 5 giây (VD: -00:30)."
                    return
                }
                if episodeDuration > 10 && offset >= episodeDuration - 5 {
                    validationError = "Mốc Outro (-\(TimeCodes.format(offset))) vượt quá thời lượng tập."
                    return
                }
                parsedOutroOffset = offset
            case .atTimestamp(let ts):
                if episodeDuration > 10 {
                    if ts >= episodeDuration - 5 {
                        validationError = "Đầu Outro phải nhỏ hơn cuối tập ít nhất 5 giây (tổng \(TimeCodes.format(episodeDuration)))."
                        return
                    }
                    // Convert positive episode timestamp to duration-adaptive offset so Ep 2/3/4 match cleanly!
                    parsedOutroOffset = episodeDuration - ts
                } else {
                    parsedOutroStart = ts
                }
            }
        }

        focusedField = nil
        onSave(parsedStart, parsedEnd, parsedOutroOffset, parsedOutroStart)
    }
}

// MARK: - Thread-Safe Off-Main-Thread OCR Frame Box

final class CinemaOCRGeneratorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var generator: AVAssetImageGenerator?

    func set(_ gen: AVAssetImageGenerator?) {
        lock.lock()
        generator?.cancelAllCGImageGeneration()
        generator = gen
        lock.unlock()
    }

    func generateFrame(at seconds: Double) async -> CGImage? {
        let gen = lock.withLock { generator }
        guard let gen else { return nil }
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        return await withCheckedContinuation { cont in
            if #available(iOS 16.0, *) {
                gen.generateCGImageAsynchronously(for: time) { cgImage, _, _ in
                    cont.resume(returning: cgImage)
                }
            } else {
                gen.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, cgImage, _, _, _ in
                    cont.resume(returning: cgImage)
                }
            }
        }
    }
}

/// Thread-safe parameter box shared between SwiftUI sliders and the CoreVideo/CoreImage render thread.
/// Reuses cached `CIFilter` instances and a single Metal `CIContext` so 60fps real-time grading stays zero-alloc.
final class CinemaColorGradeBox: @unchecked Sendable {
    static let sharedMetalContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false
    ])

    private let lock = NSLock()
    private var preset: CinemaColorPreset = CinemaColorPreset.builtInPresets[0]
    private var colorControlsFilter: CIFilter?
    private var gammaFilter: CIFilter?
    private var exposureFilter: CIFilter?
    private var tempTintFilter: CIFilter?
    private var hueFilter: CIFilter?
    private var softLightFilter: CIFilter?
    private var sharpenFilter: CIFilter?
    private var vignetteFilter: CIFilter?

    func set(_ value: CinemaColorPreset) {
        lock.lock()
        preset = value
        lock.unlock()
    }

    func current() -> CinemaColorPreset {
        lock.lock()
        let v = preset
        lock.unlock()
        return v
    }

    /// Applies real-time GPU CoreImage color grading filters to a video frame.
    func apply(to sourceImage: CIImage) -> CIImage {
        lock.lock()
        defer { lock.unlock() }
        let p = preset
        if p.isNeutral { return sourceImage }
        var output = sourceImage

        if abs(p.exposure) > 0.01 {
            if exposureFilter == nil { exposureFilter = CIFilter(name: "CIExposureAdjust") }
            if let f = exposureFilter {
                f.setValue(output, forKey: kCIInputImageKey)
                f.setValue(p.exposure, forKey: kCIInputEVKey)
                if let res = f.outputImage { output = res }
            }
        }

        if abs(p.gamma - 1.0) > 0.01 {
            if gammaFilter == nil { gammaFilter = CIFilter(name: "CIGammaAdjust") }
            if let f = gammaFilter {
                f.setValue(output, forKey: kCIInputImageKey)
                f.setValue(1.0 / max(0.25, p.gamma), forKey: "inputPower")
                if let res = f.outputImage { output = res }
            }
        }

        if abs(p.brightness) > 0.005 || abs(p.contrast - 1.0) > 0.005 || abs(p.saturation - 1.0) > 0.005 {
            if colorControlsFilter == nil { colorControlsFilter = CIFilter(name: "CIColorControls") }
            if let f = colorControlsFilter {
                f.setValue(output, forKey: kCIInputImageKey)
                f.setValue(p.brightness, forKey: kCIInputBrightnessKey)
                f.setValue(p.contrast, forKey: kCIInputContrastKey)
                f.setValue(p.saturation, forKey: kCIInputSaturationKey)
                if let res = f.outputImage { output = res }
            }
        }

        if abs(p.warmth) > 0.01 {
            if tempTintFilter == nil { tempTintFilter = CIFilter(name: "CITemperatureAndTint") }
            if let f = tempTintFilter {
                f.setValue(output, forKey: kCIInputImageKey)
                let targetTemp = 6500.0 + p.warmth * 2600.0
                f.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
                f.setValue(CIVector(x: CGFloat(targetTemp), y: CGFloat(p.warmth * 18.0)), forKey: "inputTargetNeutral")
                if let res = f.outputImage { output = res }
            }
        }

        if abs(p.hueShift) > 0.2 {
            if hueFilter == nil { hueFilter = CIFilter(name: "CIHueAdjust") }
            if let f = hueFilter {
                f.setValue(output, forKey: kCIInputImageKey)
                f.setValue(p.hueShift * .pi / 180.0, forKey: kCIInputAngleKey)
                if let res = f.outputImage { output = res }
            }
        }

        if let hex = p.tintHex, p.tintStrength > 0.005 {
            let rgb = HexColor.parse(hex)
            let ciColor = CIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: p.tintStrength)
            let tintImg = CIImage(color: ciColor).cropped(to: output.extent)
            if softLightFilter == nil { softLightFilter = CIFilter(name: "CISoftLightBlendMode") }
            if let blend = softLightFilter {
                blend.setValue(tintImg, forKey: kCIInputImageKey)
                blend.setValue(output, forKey: kCIInputBackgroundImageKey)
                if let res = blend.outputImage { output = res.cropped(to: sourceImage.extent) }
            }
        }

        if p.sharpen > 0.01 {
            if sharpenFilter == nil { sharpenFilter = CIFilter(name: "CISharpenLuminance") }
            if let f = sharpenFilter {
                f.setValue(output, forKey: kCIInputImageKey)
                f.setValue(p.sharpen * 1.4, forKey: kCIInputSharpnessKey)
                if let res = f.outputImage { output = res.cropped(to: sourceImage.extent) }
            }
        }

        if p.vignette > 0.01 {
            if vignetteFilter == nil { vignetteFilter = CIFilter(name: "CIVignette") }
            if let f = vignetteFilter {
                f.setValue(output, forKey: kCIInputImageKey)
                f.setValue(p.vignette * 2.4, forKey: kCIInputIntensityKey)
                f.setValue(1.4, forKey: kCIInputRadiusKey)
                if let res = f.outputImage { output = res.cropped(to: sourceImage.extent) }
            }
        }

        return output
    }
}

// MARK: - Hybrid VideoToolbox + VLCKit Playback Host (With Real-Time Spatial/Dolby Cinema DSP & Color Grading)

@MainActor
private final class CinemaLegibleOutputDelegate: NSObject, AVPlayerItemLegibleOutputPushDelegate {
    weak var owner: CinemaPlaybackHost?

    nonisolated func legibleOutput(
        _ output: AVPlayerItemLegibleOutput,
        didOutputAttributedStrings strings: [NSAttributedString],
        nativeSampleBuffers nativeSamples: [Any],
        forItemTime itemTime: CMTime
    ) {
        let joined = strings
            .map(\.string)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        MainActor.assumeIsolated {
            owner?.handleEmbeddedLegibleCue(joined)
        }
    }
}

@MainActor
final class CinemaPlaybackHost: ObservableObject {
    struct AudioTrackChoice: Identifiable, Equatable {
        let id: String
        let title: String
        let isSelected: Bool
    }

    struct EmbeddedSubtitleChoice: Identifiable, Equatable {
        let id: String
        let title: String
        let isSelected: Bool
    }

    let player = AVPlayer()
    let audioDSP = CinemaAudioDSPProcessor()
    let colorGradeBox = CinemaColorGradeBox()
    @Published var usingVLC = false
    @Published var usingWebPlayer = false
    weak var webBridge: CinemaWebVideoBridge? = nil
    @Published var isPlaying = false
    @Published var isMuted = false
    @Published var isOpeningStream = false
    @Published var isBuffering = false

    func syncWebBridgeState() {
        guard usingWebPlayer, let webBridge else { return }
        if isPlaying != webBridge.isPlaying { isPlaying = webBridge.isPlaying }
        let opening = !webBridge.isReady
        if isOpeningStream != opening { isOpeningStream = opening }
        let buf = webBridge.isReady && webBridge.isBuffering && !webBridge.isPlaying
        if isBuffering != buf { isBuffering = buf }
        if liveLegibleText != webBridge.activeCaptionText {
            liveLegibleText = webBridge.activeCaptionText
            liveLegibleSequence &+= 1
        }
    }
    @Published var vlcErrorOccurred = false
    @Published var hasLiveAudioTap = false
    @Published var hasLiveVideoComposition = false
    @Published var liveLegibleText: String = ""
    @Published var liveLegibleSequence: Int = 0
    @Published var mediaTrackRevision: Int = 0
    @Published var avUndecodableAudioDetected = false
    var preferEmbeddedLegibleAutoSelect = true
    private var loadedURLIsHLS = false
    private var loadedURLIsRemote = false
    private var loadedURLIsDriveStream = false
    private var loadedURLIsLive = false
    private var loadedUpstreamURL: URL? = nil
    private var audioTapLockedOut = false
    private var lockedOutAudioTapItemIDs: Set<ObjectIdentifier> = []
    private var lastSeekInitiatedAt: Date? = nil
    private var stablePlayingSince: Date? = nil
    private var didFastStartCurrentItem = false
    private var didRampBufferForCurrentItem = false
    private var inspectedReadyItemID: ObjectIdentifier? = nil
    private var avItemInspectionTask: Task<Void, Never>? = nil
    private nonisolated(unsafe) var avItemStallObserver: NSObjectProtocol? = nil
    private nonisolated(unsafe) var avItemFailedEndObserver: NSObjectProtocol? = nil
    private var avItemLikelyToKeepUpObserver: NSKeyValueObservation? = nil
    private var avItemStatusObserver: NSKeyValueObservation? = nil
    private var avItemLoadedRangesObserver: NSKeyValueObservation? = nil
    private var avLegibleOutput: AVPlayerItemLegibleOutput? = nil
    private let legibleDelegate = CinemaLegibleOutputDelegate()
    private var avAudibleGroup: AVMediaSelectionGroup? = nil
    private var avLegibleGroup: AVMediaSelectionGroup? = nil
    private var avStalledFlag = false
    private var avFailedEndFlag = false
    private var desiredRate: Float = 1.0
    private var subtitleDelaySeconds: Double = 0.0
    private var baseVolume: Float = 1.0
    private var sleepGain: Float = 1.0
    private var transitionGain: Float = 1.0
    private var dubbingGain: Float = 1.0
    private var currentAudioMode: CinemaAudioMode = .standard
    private var currentVolumeBoost: Double = 1.0
    private var currentPreampDB: Double = 0.0
    private weak var boundLayer: AVPlayerLayer?
    private var activeAsset: AVURLAsset?
    private var loadedPlayableURL: URL?
    private var loadedCustomHeaders: [String: String] = [:]
    private var loadedCleanHLSAds: Bool = true
    private var loadedUseInProcessHLSLoader: Bool = false
    private var hlsImageGeneratorUnsupported: Bool = false
    private var scrubPlayer: AVPlayer?
    private var scrubPlayerLayer: AVPlayerLayer?
    private var scrubVideoOutput: AVPlayerItemVideoOutput?
    private var scrubAssetURL: URL?
    private var scrubAudioDisabledForCurrentItem: Bool = false
    private var scrubIdleTeardownTask: Task<Void, Never>?
    private var scrubWarmupTask: Task<Void, Never>?
    private nonisolated(unsafe) var memoryWarningObserver: NSObjectProtocol?
    private static let scrubCIContext = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])
    private var imageGenerator: AVAssetImageGenerator?
    private var thumbnailCache: [Int: UIImage] = [:]
    private var thumbnailCacheOrder: [Int] = []
    private var thumbnailDecodeInFlight = false
    private var avVideoOutput: AVPlayerItemVideoOutput?
    let ocrBox = CinemaOCRGeneratorBox()
    #if canImport(VLCKitSPM)
    let vlcPlayer = VLCMediaPlayer()
    private nonisolated(unsafe) var vlcStateObserver: NSObjectProtocol?
    private var vlcDrawableAttached = false
    private var pendingVLCPlay = false
    private var vlcPlayRequested = false
    private var vlcExpectedPlaying = false
    private var pendingVLCSeekSeconds: Double?
    private var vlcHasEverPlayed = false
    private var vlcFirstPlayedAt: Date?
    private var vlcLoadStartedAt: Date?
    private var vlcSessionToken: UInt64 = 0
    private var vlcHasSeenOpening = false
    private var vlcAudioConfiguredForSession = false
    private var vlcUserDeselectedAudio = false
    private var vlcPendingMedia: (token: UInt64, media: VLCMedia)? = nil
    private var vlcAwaitingStopToStart = false
    private nonisolated(unsafe) var vlcStopSettleWork: DispatchWorkItem? = nil
    #endif

    var isLoadedURLHLS: Bool { loadedURLIsHLS }
    var isLoadedURLDriveStream: Bool { loadedURLIsDriveStream }
    var isLoadedURLLive: Bool { loadedURLIsLive }

    var hasVLCMediaLoaded: Bool {
        #if canImport(VLCKitSPM)
        return vlcPlayer.media != nil || vlcPendingMedia != nil
        #else
        return false
        #endif
    }

    var isVLCActivelyPlaying: Bool {
        #if canImport(VLCKitSPM)
        return usingVLC && vlcPlayer.state == .playing
        #else
        return false
        #endif
    }

    func consumeAVStalledFlag() -> Bool {
        let v = avStalledFlag
        avStalledFlag = false
        return v
    }

    func consumeAVFailedEndFlag() -> Bool {
        let v = avFailedEndFlag
        avFailedEndFlag = false
        return v
    }

    func consumeAVUndecodableAudioFlag() -> Bool {
        let v = avUndecodableAudioDetected
        avUndecodableAudioDetected = false
        return v
    }

    fileprivate func handleEmbeddedLegibleCue(_ text: String) {
        if liveLegibleText != text {
            liveLegibleText = text
            if !text.isEmpty {
                liveLegibleSequence &+= 1
            }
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
        contentType: String? = nil
    ) -> Bool {
        if let mime = contentType?.lowercased(), (mime.contains("m3u8") || mime.contains("mpegurl")) {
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
                if p.contains("/hls/") || p.contains("/sf/") || p.contains("proxy.m3u8") || p.contains("inline.m3u8") || p.contains("relay.m3u8") {
                    return true
                }
            }
        }
        return false
    }

    private static func isUndecodableAVPlayerAudioSubType(_ subType: FourCharCode) -> Bool {
        // MS WaveFormatEx FourCC tags embedded in AVI/MOV/MP4: 0x0050 = MP2, 0x0160..0x0163 = WMA1/WMA2/WMAPro/WMALossless
        if subType == 0x6D730050 || (subType >= 0x6D730160 && subType <= 0x6D730163) {
            return true
        }
        let b0 = UInt8((subType >> 24) & 0xFF)
        let b1 = UInt8((subType >> 16) & 0xFF)
        let b2 = UInt8((subType >> 8) & 0xFF)
        let b3 = UInt8(subType & 0xFF)
        guard let fourCC = String(bytes: [b0, b1, b2, b3], encoding: .isoLatin1)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() else {
            return false
        }
        switch fourCC {
        case "opus", "vorb", "flac", "dtsc", "dtsh", "dtsl", "dtsx", "dts",
             "wma", "wma1", "wma2", "wma3", "wmav", "wmap", "wmal", ".mp2", "mp2":
            return true
        default:
            return false
        }
    }

    init() {
        legibleDelegate.owner = self
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.teardownScrubPreviewPlayer()
                self?.thumbnailCache.removeAll()
                self?.thumbnailCacheOrder.removeAll()
            }
        }
        #if canImport(VLCKitSPM)
        vlcStateObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("VLCMediaPlayerStateChanged"),
            object: vlcPlayer,
            queue: .main
        ) { [weak self] _ in
            // Synchronous on `.main` so rapid `.opening -> .error -> .stopped` transitions are never dropped across Task hops!
            MainActor.assumeIsolated {
                self?.pollVLCState()
            }
        }
        #endif
    }

    deinit {
        if let obs = memoryWarningObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = avItemStallObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = avItemFailedEndObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        #if canImport(VLCKitSPM)
        vlcStopSettleWork?.cancel()
        if let obs = vlcStateObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        #endif
    }

    #if canImport(VLCKitSPM)
    func detachVLCDrawable() {
        vlcPlayer.drawable = nil
        vlcDrawableAttached = false
    }

    func attachVLCDrawable(_ view: UIView) {
        if (vlcPlayer.drawable as? UIView) !== view {
            vlcPlayer.drawable = view
        }
        vlcDrawableAttached = true
        if usingVLC && !vlcAwaitingStopToStart && pendingVLCPlay && !vlcPlayRequested && vlcPlayer.media != nil {
            startVLCPlaybackNow()
        }
    }

    private func commitPendingVLCMediaIfReady(expectedToken: UInt64) {
        guard usingVLC, vlcAwaitingStopToStart, vlcSessionToken == expectedToken, let pending = vlcPendingMedia, pending.token == expectedToken else {
            return
        }
        vlcStopSettleWork?.cancel()
        vlcStopSettleWork = nil
        vlcAwaitingStopToStart = false
        vlcPendingMedia = nil
        vlcHasSeenOpening = false
        vlcPlayer.media = pending.media
        vlcPlayer.audio?.isMuted = false
        applyEffectiveVolume()
        applyVLCModeEQ()
        applyVLCColorPreset(colorGradeBox.current())
        vlcPlayer.currentVideoSubTitleDelay = Int((subtitleDelaySeconds * 1_000_000.0).rounded())
        if (pendingVLCPlay || vlcExpectedPlaying) && vlcDrawableAttached && vlcPlayer.drawable != nil {
            startVLCPlaybackNow()
        }
    }

    private func startVLCPlaybackNow() {
        guard usingVLC, !vlcAwaitingStopToStart, vlcPlayer.media != nil, vlcDrawableAttached, vlcPlayer.drawable != nil else { return }
        let st = vlcPlayer.state
        let alreadyRequestedForSession = vlcPlayRequested
        pendingVLCPlay = false
        vlcPlayRequested = true
        vlcExpectedPlaying = true
        // Only skip if we ALREADY called play() for THIS loaded media session
        if alreadyRequestedForSession && (st == .opening || st == .playing) { return }
        vlcLoadStartedAt = Date()
        if !isOpeningStream { isOpeningStream = true }
        vlcPlayer.audio?.isMuted = false
        vlcPlayer.play()
    }
    #endif

    private func maybeTriggerFastStart(for observedItem: AVPlayerItem) {
        guard !usingVLC,
              isPlaying,
              loadedURLIsRemote,
              !loadedURLIsLive,
              !didFastStartCurrentItem,
              lastSeekInitiatedAt == nil,
              player.currentItem === observedItem,
              observedItem.status == .readyToPlay,
              player.timeControlStatus == .waitingToPlayAtSpecifiedRate else {
            return
        }
        let minForwardBuffer = loadedURLIsHLS ? 1.2 : 0.7
        let forwardBuffered = bufferedEndSeconds() - currentSeconds()
        if forwardBuffered >= minForwardBuffer {
            didFastStartCurrentItem = true
            player.playImmediately(atRate: max(0.5, desiredRate))
        }
    }

    private func inspectReadyAVPlayerItem(_ targetItem: AVPlayerItem) {
        let itemID = ObjectIdentifier(targetItem)
        guard inspectedReadyItemID != itemID else { return }
        inspectedReadyItemID = itemID
        avItemInspectionTask?.cancel()

        let asset = targetItem.asset
        let wasHLS = loadedURLIsHLS
        let wasLive = loadedURLIsLive
        let playU = loadedPlayableURL
        let upU = loadedUpstreamURL

        avItemInspectionTask = Task { @MainActor [weak self] in
            guard let self, !self.usingVLC, self.player.currentItem === targetItem else { return }

            let variants = (try? await (asset as? AVURLAsset)?.load(.variants)) ?? []
            guard !Task.isCancelled, !self.usingVLC, self.player.currentItem === targetItem else { return }
            if !variants.isEmpty {
                self.lockOutAudioTapPermanently(for: targetItem)
                self.audioTapLockedOut = true
                if targetItem.audioMix != nil {
                    targetItem.audioMix = nil
                    self.hasLiveAudioTap = false
                }
            }

            let audible = try? await asset.loadMediaSelectionGroup(for: .audible)
            let legible = try? await asset.loadMediaSelectionGroup(for: .legible)
            guard !Task.isCancelled, !self.usingVLC, self.player.currentItem === targetItem else { return }

            self.avAudibleGroup = audible
            self.avLegibleGroup = legible

            // Ensure an audible rendition is active if the HLS master playlist omitted DEFAULT=YES
            if let audible, !audible.options.isEmpty,
               targetItem.currentMediaSelection.selectedMediaOption(in: audible) == nil {
                let pick = audible.defaultOption ?? audible.options.first
                if let pick {
                    targetItem.select(pick, in: audible)
                }
            }

            // Auto-select Vietnamese -> English -> default embedded legible track when no external subtitles were loaded
            if self.preferEmbeddedLegibleAutoSelect,
               let legible,
               !legible.options.isEmpty,
               targetItem.currentMediaSelection.selectedMediaOption(in: legible) == nil {
                let nonForced = legible.options.filter { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
                let pool = nonForced.isEmpty ? legible.options : nonForced
                var chosen: AVMediaSelectionOption? = pool.first { opt in
                    let tag = (opt.extendedLanguageTag ?? opt.locale?.identifier ?? "").lowercased()
                    let name = opt.displayName.lowercased()
                    return tag.hasPrefix("vi") || name.contains("việt") || name.contains("viet")
                }
                if chosen == nil {
                    chosen = pool.first { opt in
                        let tag = (opt.extendedLanguageTag ?? opt.locale?.identifier ?? "").lowercased()
                        let name = opt.displayName.lowercased()
                        return tag.hasPrefix("en") || name.contains("english") || name.contains("tiếng anh")
                    }
                }
                if chosen == nil {
                    chosen = legible.defaultOption
                }
                if let chosen {
                    targetItem.select(chosen, in: legible)
                }
            }
            self.mediaTrackRevision &+= 1

            // Safe 0%-false-positive AVPlayer -> VLCKit undecodable-audio check (strictly non-HLS, non-Live, NEVER meine-abyss://)
            let isAbyss = (playU.map(AbyssHydraxStreamEngine.isAbyssScheme) ?? false)
                || (upU.map(AbyssHydraxStreamEngine.isAbyssScheme) ?? false)
            if !wasHLS && !wasLive && variants.isEmpty && !isAbyss {
                let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
                guard !Task.isCancelled, !self.usingVLC, self.player.currentItem === targetItem else { return }
                if !audioTracks.isEmpty {
                    var anyDecodableTrack = false
                    for track in audioTracks {
                        let playable = (try? await track.load(.isPlayable)) ?? true
                        let formatDescs = (try? await track.load(.formatDescriptions)) ?? []
                        guard playable else { continue }
                        if formatDescs.isEmpty {
                            anyDecodableTrack = true
                            break
                        }
                        let hasSupportedDesc = formatDescs.contains { desc in
                            !Self.isUndecodableAVPlayerAudioSubType(CMFormatDescriptionGetMediaSubType(desc))
                        }
                        if hasSupportedDesc {
                            anyDecodableTrack = true
                            break
                        }
                    }
                    if !anyDecodableTrack && self.player.currentItem === targetItem {
                        self.avUndecodableAudioDetected = true
                    }
                }
            }
        }
    }

    func syncAVPlayerState() {
        guard !usingVLC, let item = player.currentItem else { return }
        let status = player.timeControlStatus
        let waiting = (status == .waitingToPlayAtSpecifiedRate)
        if isOpeningStream != waiting {
            isOpeningStream = waiting
        }
        if isBuffering != waiting {
            isBuffering = waiting
        }
        let playingNow = (status == .playing || (waiting && player.rate > 0))
        if isPlaying != playingNow {
            isPlaying = playingNow
        }

        let now = Date()
        if status == .playing {
            didFastStartCurrentItem = true
            if stablePlayingSince == nil {
                stablePlayingSince = now
            }
            // Sync-Safe Fast-Start Ramp: after 2.5s of stable playback, ramp forward buffer to 20.0s (22.0s on Drive) & uncap peak bitrate!
            // Note: Secondary HLS scrub decoder is spawned strictly on-demand when the user touches the scrub bar so normal watching uses 1 decoder instead of 2.
            if !loadedURLIsLive && loadedURLIsRemote && !didRampBufferForCurrentItem,
               let since = stablePlayingSince,
               now.timeIntervalSince(since) >= 2.5 {
                didRampBufferForCurrentItem = true
                item.preferredForwardBufferDuration = loadedURLIsDriveStream ? 22.0 : 20.0
                item.preferredPeakBitRate = 0
            }
        } else {
            stablePlayingSince = nil
            if waiting && !loadedURLIsLive && loadedURLIsRemote {
                if let seekAt = lastSeekInitiatedAt {
                    // Post-seek quick-resume: require >= 2.5s forward buffer (or isPlaybackLikelyToKeepUp && >= 1.5s)
                    if now.timeIntervalSince(seekAt) <= 8.0,
                       player.reasonForWaitingToPlay == .toMinimizeStalls {
                        let forwardBuffered = bufferedEndSeconds() - currentSeconds()
                        if forwardBuffered >= 2.5 || (item.isPlaybackLikelyToKeepUp && forwardBuffered >= 1.5) {
                            lastSeekInitiatedAt = nil
                            player.playImmediately(atRate: max(0.5, desiredRate))
                        }
                    }
                } else if !didFastStartCurrentItem {
                    maybeTriggerFastStart(for: item)
                }
            }
        }
    }

    func bufferedEndSeconds() -> Double {
        if usingWebPlayer, let webBridge {
            let b = webBridge.bufferedEnd
            return b.isFinite && b >= 0 ? b : 0
        }
        if usingVLC { return 0 }
        guard let item = player.currentItem else { return 0 }
        let cur = currentSeconds()
        var bestEnd: Double = 0
        for val in item.loadedTimeRanges {
            let r = val.timeRangeValue
            let start = r.start.seconds
            let end = start + r.duration.seconds
            guard start.isFinite, end.isFinite else { continue }
            if cur >= start - 1.0 && cur <= end + 1.0 {
                bestEnd = max(bestEnd, end)
            } else if end > bestEnd && bestEnd == 0 {
                bestEnd = end
            }
        }
        return bestEnd
    }

    func pollVLCState() {
        #if canImport(VLCKitSPM)
        guard usingVLC else { return }
        let st = vlcPlayer.state

        // Event-driven Stop-Settle Barrier: consume stale async `.stopping`/`.stopped` from prior media cleanly!
        if vlcAwaitingStopToStart {
            if st == .stopped || st == .error {
                commitPendingVLCMediaIfReady(expectedToken: vlcSessionToken)
            }
            return
        }

        switch st {
        case .opening:
            vlcHasSeenOpening = true
            if vlcErrorOccurred { vlcErrorOccurred = false }
            if !vlcHasEverPlayed {
                if !isOpeningStream { isOpeningStream = true }
                if isBuffering { isBuffering = false }
            } else {
                if !isBuffering { isBuffering = true }
            }
        case .playing:
            if isOpeningStream { isOpeningStream = false }
            if isBuffering { isBuffering = false }
            if vlcErrorOccurred { vlcErrorOccurred = false }
            if !vlcHasEverPlayed {
                vlcHasEverPlayed = true
                vlcFirstPlayedAt = Date()
            }
            pendingVLCPlay = false
            if !isPlaying { isPlaying = true }
            // Apply VLC volume, unmute, auto-select first valid audio track, and equalizer ONCE per loaded media session
            if !vlcAudioConfiguredForSession {
                vlcAudioConfiguredForSession = true
                vlcPlayer.audio?.isMuted = false
                let aTracks = vlcPlayer.audioTracks
                if !vlcUserDeselectedAudio && !aTracks.isEmpty && !aTracks.contains(where: { $0.isSelected }) {
                    if let firstValid = aTracks.first(where: { $0.identifier != -1 }) ?? aTracks.first {
                        firstValid.isSelectedExclusively = true
                    }
                }
                applyEffectiveVolume()
                applyVLCModeEQ()
                applyVLCColorPreset(colorGradeBox.current())
                vlcPlayer.currentVideoSubTitleDelay = Int((subtitleDelaySeconds * 1_000_000.0).rounded())
                mediaTrackRevision &+= 1
            } else if !vlcUserDeselectedAudio {
                let aTracks = vlcPlayer.audioTracks
                if !aTracks.isEmpty && !aTracks.contains(where: { $0.isSelected }) {
                    if let firstValid = aTracks.first(where: { $0.identifier != -1 }) ?? aTracks.first {
                        firstValid.isSelectedExclusively = true
                        mediaTrackRevision &+= 1
                    }
                }
            }
            if !loadedURLIsLive && abs(vlcPlayer.rate - desiredRate) > 0.02 {
                vlcPlayer.rate = desiredRate
            }
            if let seekSec = pendingVLCSeekSeconds {
                if seekSec <= 0.5 {
                    pendingVLCSeekSeconds = nil
                } else if vlcPlayer.isSeekable {
                    pendingVLCSeekSeconds = nil
                    if let up = loadedUpstreamURL, !up.isFileURL, !loadedURLIsLive {
                        CloudMediaChunkBuffer.shared.notifySeekInitiated(for: up)
                    }
                    let ms = Int32(min(max(0, seekSec * 1000.0), Double(Int32.max)))
                    vlcPlayer.time = VLCTime(int: ms)
                } else if let firstAt = vlcFirstPlayedAt, Date().timeIntervalSince(firstAt) > 6.0 {
                    // Stream genuinely non-seekable after 6s of playing
                    pendingVLCSeekSeconds = nil
                }
            }
        case .paused:
            if isOpeningStream { isOpeningStream = false }
            if isBuffering { isBuffering = false }
            if isPlaying { isPlaying = false }
        case .error:
            if isOpeningStream { isOpeningStream = false }
            if isBuffering { isBuffering = false }
            if isPlaying { isPlaying = false }
            pendingVLCPlay = false
            vlcPlayRequested = false
            if !vlcErrorOccurred { vlcErrorOccurred = true }
        case .stopped, .stopping:
            if isOpeningStream { isOpeningStream = false }
            if isBuffering { isBuffering = false }
            if isPlaying { isPlaying = false }
            let elapsed = vlcLoadStartedAt.map { Date().timeIntervalSince($0) } ?? 0
            let hasUpstreamTerminalError = loadedUpstreamURL.flatMap { CloudMediaChunkBuffer.shared.lastTerminalError(for: $0) } != nil
            if loadedURLIsLive && vlcExpectedPlaying && vlcHasEverPlayed {
                // CRITICAL: Mid-stream live IPTV drop! `isPlaying` just became false, so flag `vlcErrorOccurred`
                // directly from `vlcExpectedPlaying` so auto-reconnect ALWAYS triggers!
                if !vlcErrorOccurred { vlcErrorOccurred = true }
                pendingVLCPlay = false
                vlcPlayRequested = false
            } else if !vlcHasEverPlayed && vlcPlayRequested {
                if hasUpstreamTerminalError || (st == .stopped && (vlcHasSeenOpening || elapsed > 1.2)) {
                    if !vlcErrorOccurred { vlcErrorOccurred = true }
                    pendingVLCPlay = false
                    vlcPlayRequested = false
                }
            } else {
                pendingVLCPlay = false
                vlcPlayRequested = false
            }
        default:
            break
        }
        #endif
    }

    func load(
        url: URL,
        preferVLC: Bool,
        isLive: Bool = false,
        badge: String? = nil,
        contentType: String? = nil,
        isDriveStream: Bool = false,
        startTime: Double? = nil,
        liveReconnectAttempt: Int = 0,
        cleanHLSAds: Bool = true
    ) {
        // Compute upstream URL BEFORE `stopAll(preservingURL:)` so freshly primed Drive streams & `moov`/`Cues` prefetches survive!
        let headerLookupURL = Self.resolveHeaderLookupURL(from: url)
        stopAll(preservingURL: headerLookupURL)

        // Reset mute & all volume gains cleanly on every fresh stream load (eliminates stuck muted/faded state!)
        isMuted = false
        player.isMuted = false
        baseVolume = 1.0
        sleepGain = 1.0
        transitionGain = 1.0
        dubbingGain = 1.0
        avUndecodableAudioDetected = false
        liveLegibleText = ""
        didFastStartCurrentItem = false
        didRampBufferForCurrentItem = false
        inspectedReadyItemID = nil
        avAudibleGroup = nil
        avLegibleGroup = nil
        mediaTrackRevision &+= 1

        #if canImport(VLCKitSPM)
        vlcSessionToken &+= 1
        let activeToken = vlcSessionToken
        vlcHasSeenOpening = false
        vlcHasEverPlayed = false
        vlcFirstPlayedAt = nil
        vlcAudioConfiguredForSession = false
        vlcUserDeselectedAudio = false
        vlcPlayer.audio?.isMuted = false
        #endif
        if hasLiveAudioTap { hasLiveAudioTap = false }
        if hasLiveVideoComposition { hasLiveVideoComposition = false }
        if vlcErrorOccurred { vlcErrorOccurred = false }
        if isBuffering { isBuffering = false }
        if !isOpeningStream { isOpeningStream = true }
        avStalledFlag = false
        avFailedEndFlag = false
        lastSeekInitiatedAt = nil
        stablePlayingSince = nil

        loadedUpstreamURL = headerLookupURL
        let lowerContentType = contentType?.lowercased() ?? ""
        let isHLSByMime = lowerContentType.contains("mpegurl") || lowerContentType.contains("m3u8")
        loadedURLIsHLS = isHLSByMime
            || HLSAdCleaner.isHLSURL(headerLookupURL)
            || MeineHLSResourceLoader.isCustomHLSScheme(url)
            || url.absoluteString.contains("/proxy.m3u8")
            || url.absoluteString.contains("/inline.m3u8")
            || url.absoluteString.contains("/relay.m3u8")
        audioTapLockedOut = loadedURLIsHLS
            || Self.shouldLockOutAudioTap(url: url, upstreamURL: headerLookupURL, contentType: contentType)
        loadedURLIsRemote = !headerLookupURL.isFileURL
        loadedURLIsDriveStream = isDriveStream
        loadedURLIsLive = isLive
        #if canImport(VLCKitSPM)
        let ampNeedsVLCBypass = (loadedURLIsHLS || audioTapLockedOut)
            && !AbyssHydraxStreamEngine.isAbyssScheme(url)
            && (currentVolumeBoost > 1.02 || currentPreampDB > 0.25)
        let effectivePreferVLC = preferVLC || ampNeedsVLCBypass
        if effectivePreferVLC {
            if !usingVLC { usingVLC = true }
            pendingVLCPlay = false
            vlcPlayRequested = false
            vlcExpectedPlaying = false
            pendingVLCSeekSeconds = nil
            vlcLoadStartedAt = Date()
            imageGenerator = nil
            ocrBox.set(nil)
            let vlcResolved = CloudHTTPAuthRegistry.shared.vlcMediaURLAndOptions(for: headerLookupURL)
            let isCustomLoaderScheme = url.scheme?.lowercased() == CloudStreamResourceLoader.customScheme
                || MeineHLSResourceLoader.isCustomHLSScheme(url)
                || AbyssHydraxStreamEngine.isAbyssScheme(url)
            let targetVLCURL = (!isCustomLoaderScheme && headerLookupURL != url) ? url : vlcResolved.url
            let media = VLCMedia(url: targetVLCURL)
            for opt in vlcResolved.options { media?.addOption(opt) }
            if targetVLCURL.host != "127.0.0.1" {
                for opt in MeineNetworkRoutingManager.shared.vlcProxyOptions(for: targetVLCURL) {
                    media?.addOption(opt)
                }
            }
            if isLive {
                // Escalate live jitter buffer only on reconnects (800ms -> 1800ms -> 2500ms) for snappy first zapping!
                let liveCacheMs = liveReconnectAttempt == 0 ? 800 : (liveReconnectAttempt == 1 ? 1800 : 2500)
                media?.addOption(":network-caching=\(liveCacheMs)")
                media?.addOption(":live-caching=\(liveCacheMs)")
                media?.addOption(":tcp-caching=\(liveCacheMs)")
                media?.addOption(":http-reconnect")
                // Apply `:http-continuous` ONLY to continuous non-HLS HTTP TS streams (NEVER HLS or RTSP/RTMP!)
                let schemeLower = headerLookupURL.scheme?.lowercased() ?? ""
                if !loadedURLIsHLS && (schemeLower == "http" || schemeLower == "https") {
                    media?.addOption(":http-continuous")
                }
                if schemeLower == "rtsp" || schemeLower == "rtsps" {
                    media?.addOption(":rtsp-tcp")
                }
                media?.addOption(":drop-late-frames")
                media?.addOption(":deinterlace=-1")
                media?.addOption(":deinterlace-mode=auto")
            } else {
                // Smooth 1800ms caching on chunk-buffered `127.0.0.1` Drive VOD (NEVER `:start-time`!), 2000ms on direct Drive, 1200ms elsewhere!
                let isChunkBufferedLocal = (targetVLCURL.host == "127.0.0.1" && (targetVLCURL.query?.contains("cb=1") ?? false))
                media?.addOption(":network-caching=\(isChunkBufferedLocal ? 1800 : (isDriveStream ? 2000 : 1200))")
                media?.addOption(":input-fast-seek")
                media?.addOption(":http-reconnect")
                media?.addOption(":drop-late-frames")
                if let startTime, startTime > 2.0 {
                    pendingVLCSeekSeconds = startTime
                }
            }

            // Event-driven Stop-Settle Barrier: 0ms cold open when already `.stopped`; wait cleanly if prior async `stop()` is unwinding!
            let curState = vlcPlayer.state
            if let media, curState != .stopped {
                vlcPendingMedia = (token: activeToken, media: media)
                vlcAwaitingStopToStart = true
                vlcStopSettleWork?.cancel()
                let settle = DispatchWorkItem { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.commitPendingVLCMediaIfReady(expectedToken: activeToken)
                    }
                }
                vlcStopSettleWork = settle
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: settle)
            } else {
                vlcAwaitingStopToStart = false
                vlcPendingMedia = nil
                vlcPlayer.media = media
                applyEffectiveVolume()
                applyVLCModeEQ()
                applyVLCColorPreset(colorGradeBox.current())
                vlcPlayer.currentVideoSubTitleDelay = Int((subtitleDelaySeconds * 1_000_000.0).rounded())
            }
            return
        }
        #endif
        if usingVLC { usingVLC = false }
        let isAbyssStream = AbyssHydraxStreamEngine.isAbyssScheme(url)
        let isResourceLoaderStream = url.scheme?.lowercased() == CloudStreamResourceLoader.customScheme
        let isPublicDriveFastVideo = CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(headerLookupURL)
        let customHdrs = CloudHTTPAuthRegistry.shared.headers(for: headerLookupURL)
        let useInProcessHLSLoader = !isAbyssStream
            && !isLive
            && !isDriveStream
            && !isPublicDriveFastVideo
            && !url.isFileURL
            && !CloudMediaTypeSniffer.isLocalNetworkHost(url)
            && (isHLSByMime || MeineHLSResourceLoader.isCustomHLSScheme(url) || HLSAdCleaner.isHLSURL(url))
        let asset: AVURLAsset
        if url.isFileURL {
            asset = AVURLAsset(url: url)
        } else if isAbyssStream {
            asset = AbyssHydraxStreamEngine.makeAVURLAsset(for: url)
        } else if isResourceLoaderStream {
            asset = AVURLAsset(url: url, options: nil)
            asset.resourceLoader.setDelegate(CloudStreamResourceLoader.shared, queue: CloudStreamResourceLoader.shared.loaderQueue)
        } else if useInProcessHLSLoader,
                  let hlsAsset = MeineHLSResourceLoader.shared.makeAVURLAsset(
                      for: url,
                      headers: customHdrs,
                      cleanAds: cleanHLSAds,
                      assumeHLS: isHLSByMime
                  ) {
            asset = hlsAsset
        } else {
            let customUA = customHdrs.first(where: { $0.key.caseInsensitiveCompare("User-Agent") == .orderedSame })?.value
            var baseOpts: [String: Any] = [
                "AVURLAssetHTTPUserAgentKey": customUA ?? "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
            ]
            if let mime = CinemaFormatSupport.mimeType(forBadge: badge, url: headerLookupURL, contentType: contentType) {
                baseOpts["AVURLAssetOverrideMIMETypeKey"] = mime
            }
            // NEVER inject ambient `HTTPCookieStorage.shared` cookies onto cookie-free `workspacevideo` URLs;
            // ONLY attach explicit `Cookie` header registered in `CloudHTTPAuthRegistry` (e.g. Tier-2 `DRIVE_STREAM` cookie!).
            var collectedCookies: [HTTPCookie] = isPublicDriveFastVideo ? [] : (HTTPCookieStorage.shared.cookies(for: headerLookupURL) ?? [])
            if let rawCookie = customHdrs.first(where: { $0.key.caseInsensitiveCompare("Cookie") == .orderedSame })?.value,
               let host = headerLookupURL.host {
                let lowerHostForCookie = host.lowercased()
                let cookieDomain: String = {
                    if lowerHostForCookie.hasSuffix(".drive.google.com") { return ".drive.google.com" }
                    if lowerHostForCookie.hasSuffix(".googlevideo.com") { return ".googlevideo.com" }
                    return host
                }()
                let isHTTPS = headerLookupURL.scheme?.lowercased() == "https"
                for pair in rawCookie.split(separator: ";") {
                    let kv = pair.split(separator: "=", maxSplits: 1)
                    guard kv.count == 2 else { continue }
                    let cName = String(kv[0]).trimmingCharacters(in: .whitespaces)
                    let cVal = String(kv[1]).trimmingCharacters(in: .whitespaces)
                    guard !cName.isEmpty else { continue }
                    var props: [HTTPCookiePropertyKey: Any] = [
                        .domain: cookieDomain,
                        .path: "/",
                        .name: cName,
                        .value: cVal
                    ]
                    if isHTTPS { props[.secure] = "TRUE" }
                    if let cookie = HTTPCookie(properties: props) {
                        collectedCookies.append(cookie)
                    }
                }
            }
            let lowerHost = (headerLookupURL.host ?? "").lowercased()
            if !isPublicDriveFastVideo && (lowerHost.contains("google") || lowerHost.contains("googleusercontent")) {
                for extraStr in ["https://drive.google.com", "https://drive.usercontent.google.com"] {
                    if let extraURL = URL(string: extraStr),
                       let extraCookies = HTTPCookieStorage.shared.cookies(for: extraURL) {
                        for c in extraCookies where !collectedCookies.contains(where: {
                            $0.name == c.name && $0.domain == c.domain && $0.path == c.path
                        }) {
                            collectedCookies.append(c)
                        }
                    }
                }
            }
            if !collectedCookies.isEmpty {
                baseOpts[AVURLAssetHTTPCookiesKey] = collectedCookies
            }
            let opts = CloudHTTPAuthRegistry.shared.avAssetOptions(for: headerLookupURL, base: baseOpts)
            asset = AVURLAsset(url: url, options: opts.isEmpty ? nil : opts)
        }
        activeAsset = asset
        loadedPlayableURL = url
        loadedCustomHeaders = customHdrs
        loadedCleanHLSAds = cleanHLSAds
        loadedUseInProcessHLSLoader = useInProcessHLSLoader
        if Self.shouldLockOutAudioTap(url: url, upstreamURL: headerLookupURL, assetURL: asset.url, contentType: contentType) {
            audioTapLockedOut = true
        }
        hlsImageGeneratorUnsupported = false
        thumbnailCache.removeAll()
        thumbnailCacheOrder.removeAll()
        thumbnailDecodeInFlight = false

        if !isLive && !loadedURLIsHLS {
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 288, height: 162)
            gen.requestedTimeToleranceBefore = CMTime(seconds: 2.5, preferredTimescale: 600)
            gen.requestedTimeToleranceAfter = CMTime(seconds: 2.5, preferredTimescale: 600)
            imageGenerator = gen
        } else {
            imageGenerator = nil
        }

        // Suppress background OCR frame-grabber on HLS/Drive/Cloud streams to prevent failing/random-access Range seek storms
        if !isLive && !loadedURLIsHLS && !isDriveStream && !isResourceLoaderStream {
            let ocrGen = AVAssetImageGenerator(asset: asset)
            ocrGen.appliesPreferredTrackTransform = true
            ocrGen.maximumSize = CGSize(width: 640, height: 360)
            ocrGen.requestedTimeToleranceBefore = CMTime(seconds: 1.5, preferredTimescale: 600)
            ocrGen.requestedTimeToleranceAfter = CMTime(seconds: 1.5, preferredTimescale: 600)
            ocrBox.set(ocrGen)
        } else {
            ocrBox.set(nil)
        }

        let item = AVPlayerItem(asset: asset)
        if audioTapLockedOut {
            lockOutAudioTapPermanently(for: item)
        }
        avVideoOutput = nil

        // Attach AVPlayerItemLegibleOutput(suppressesPlayerRendering: true) so embedded HLS/MP4 .legible tracks
        // pipe cleanly through CinemaCaptionOverlay with zero double-rendering + full AI translation & TTS dubbing!
        let legibleOut = AVPlayerItemLegibleOutput(mediaSubtypesForNativeRepresentation: [])
        legibleOut.suppressesPlayerRendering = true
        legibleOut.textStylingResolution = .sourceAndRulesOnly
        legibleOut.setDelegate(legibleDelegate, queue: .main)
        item.add(legibleOut)
        avLegibleOutput = legibleOut

        if isLive {
            item.preferredForwardBufferDuration = liveReconnectAttempt == 0 ? 2.0 : 4.5
            item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
        } else if !url.isFileURL {
            // Instant-Start: 1.5s initial buffer with high initial bitrate ceiling so AVPlayer renders HD immediately without rebuffering mid-ramp!
            item.preferredForwardBufferDuration = 1.5
            item.preferredPeakBitRate = 12_000_000
        }
        player.automaticallyWaitsToMinimizeStalling = !url.isFileURL
        player.replaceCurrentItem(with: item)
        player.actionAtItemEnd = .pause
        avItemStallObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.avStalledFlag = true
                self?.syncAVPlayerState()
            }
        }
        avItemFailedEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.avFailedEndFlag = true
            }
        }

        avItemStatusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            guard observedItem.status == .readyToPlay else { return }
            Task { @MainActor [weak self] in
                guard let self, !self.usingVLC, self.player.currentItem === observedItem else { return }
                self.inspectReadyAVPlayerItem(observedItem)
                self.maybeTriggerFastStart(for: observedItem)
            }
        }

        if !isLive && !headerLookupURL.isFileURL {
            avItemLoadedRangesObserver = item.observe(\.loadedTimeRanges, options: [.new]) { [weak self] observedItem, _ in
                Task { @MainActor [weak self] in
                    guard let self, !self.usingVLC, self.player.currentItem === observedItem else { return }
                    self.maybeTriggerFastStart(for: observedItem)
                }
            }
            // Post-seek quick-resume KVO gated on real forward decoded buffer (>= 1.5s) so paused/empty items NEVER auto-stall!
            avItemLikelyToKeepUpObserver = item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] observedItem, _ in
                let likely = observedItem.isPlaybackLikelyToKeepUp
                guard likely else { return }
                Task { @MainActor [weak self] in
                    guard let self,
                          !self.usingVLC,
                          self.isPlaying,
                          self.loadedURLIsRemote,
                          !self.loadedURLIsLive,
                          self.player.currentItem === observedItem,
                          let seekAt = self.lastSeekInitiatedAt,
                          Date().timeIntervalSince(seekAt) <= 8.0,
                          self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
                          self.player.reasonForWaitingToPlay == .toMinimizeStalls else { return }
                    let forwardBuffered = self.bufferedEndSeconds() - self.currentSeconds()
                    guard forwardBuffered >= 1.5 else { return }
                    self.lastSeekInitiatedAt = nil
                    self.player.playImmediately(atRate: max(0.5, self.desiredRate))
                }
            }
        }
        applyEffectiveVolume()
    }

    func isVLCFailedOrStopped(isLive: Bool = false) -> Bool {
        #if canImport(VLCKitSPM)
        guard usingVLC else { return false }
        if vlcAwaitingStopToStart { return false }
        // Do NOT call pollVLCState() again here (already polled once per tick in playbackTickLoop!)
        if vlcErrorOccurred { return true }
        let st = vlcPlayer.state
        if st == .error { return true }
        if st == .stopped || st == .stopping {
            let elapsed = vlcLoadStartedAt.map { Date().timeIntervalSince($0) } ?? 0
            let hasUpstreamTerminalError = loadedUpstreamURL.flatMap { CloudMediaChunkBuffer.shared.lastTerminalError(for: $0) } != nil
            if !vlcHasEverPlayed && vlcPlayRequested && (hasUpstreamTerminalError || (st == .stopped && (vlcHasSeenOpening || elapsed > 1.2))) {
                return true
            }
            if isLive && vlcExpectedPlaying && vlcHasEverPlayed { return true }
        }
        if vlcPlayRequested && !vlcHasEverPlayed,
           let started = vlcLoadStartedAt,
           Date().timeIntervalSince(started) > 22.0 {
            return true
        }
        return false
        #else
        return false
        #endif
    }

    func configureColorPreset(_ preset: CinemaColorPreset, attachNow: Bool = true) {
        colorGradeBox.set(preset)
        #if canImport(VLCKitSPM)
        if usingVLC {
            hasLiveVideoComposition = false
            applyVLCColorPreset(preset)
            return
        }
        #endif
        guard !usingVLC, !loadedURLIsHLS, let currentItem = player.currentItem else {
            hasLiveVideoComposition = false
            return
        }
        if preset.isNeutral {
            currentItem.videoComposition = nil
            hasLiveVideoComposition = false
        } else if attachNow && !hasLiveVideoComposition {
            Task { [weak self] in
                await self?.attachVideoColorCompositionIfNeeded()
            }
        }
    }

    #if canImport(VLCKitSPM)
    private func applyVLCColorPreset(_ preset: CinemaColorPreset) {
        guard usingVLC, !vlcAwaitingStopToStart else { return }
        let filter = vlcPlayer.adjustFilter
        let hasNativeChange = abs(preset.brightness) > 0.005
            || abs(preset.contrast - 1.0) > 0.005
            || abs(preset.saturation - 1.0) > 0.005
            || abs(preset.hueShift) > 0.2
            || abs(preset.gamma - 1.0) > 0.01
            || abs(preset.exposure) > 0.01
        if !hasNativeChange {
            _ = filter.resetParametersIfNeeded()
            if filter.isEnabled {
                filter.isEnabled = false
            }
            return
        }
        let vlcBrightness = min(2.0, max(0.0, 1.0 + Float(preset.brightness) + Float(preset.exposure) * 0.25))
        let vlcContrast = min(2.0, max(0.0, Float(preset.contrast)))
        let vlcHue = min(180.0, max(-180.0, Float(preset.hueShift)))
        let vlcSaturation = min(3.0, max(0.0, Float(preset.saturation)))
        let vlcGamma = min(10.0, max(0.01, Float(preset.gamma)))
        filter.brightness.value = NSNumber(value: vlcBrightness)
        filter.contrast.value = NSNumber(value: vlcContrast)
        filter.hue.value = NSNumber(value: vlcHue)
        filter.saturation.value = NSNumber(value: vlcSaturation)
        filter.gamma.value = NSNumber(value: vlcGamma)
        if !filter.isEnabled {
            filter.isEnabled = true
        }
    }
    #endif

    func suspendVideoCompositionForBackground() {
        guard !usingVLC else { return }
        if let currentItem = player.currentItem, currentItem.videoComposition != nil {
            currentItem.videoComposition = nil
        }
        hasLiveVideoComposition = false
    }

    func restoreVideoCompositionIfNeeded(isPiPActive: Bool) {
        guard !usingVLC, !isPiPActive, !loadedURLIsHLS, !loadedURLIsLive,
              !colorGradeBox.current().isNeutral,
              !hasLiveVideoComposition,
              player.currentItem != nil else {
            return
        }
        Task { [weak self] in
            await self?.attachVideoColorCompositionIfNeeded()
        }
    }

    func attachVideoColorCompositionIfNeeded() async {
        guard !usingVLC, !loadedURLIsHLS, !loadedURLIsLive,
              UIApplication.shared.applicationState == .active,
              let currentItem = player.currentItem,
              !colorGradeBox.current().isNeutral else {
            hasLiveVideoComposition = false
            return
        }
        let box = colorGradeBox
        do {
            let comp: AVVideoComposition
            if #available(iOS 16.0, *) {
                comp = try await AVVideoComposition.videoComposition(with: currentItem.asset) { request in
                    let src = request.sourceImage
                    let graded = box.apply(to: src).cropped(to: src.extent)
                    request.finish(with: graded, context: CinemaColorGradeBox.sharedMetalContext)
                }
            } else {
                comp = AVMutableVideoComposition(asset: currentItem.asset) { request in
                    let src = request.sourceImage
                    let graded = box.apply(to: src).cropped(to: src.extent)
                    request.finish(with: graded, context: CinemaColorGradeBox.sharedMetalContext)
                }
            }
            guard UIApplication.shared.applicationState == .active,
                  player.currentItem === currentItem,
                  !colorGradeBox.current().isNeutral else { return }
            currentItem.videoComposition = comp
            hasLiveVideoComposition = true
        } catch {
            hasLiveVideoComposition = false
        }
    }

    static func resolveHeaderLookupURL(from url: URL) -> URL {
        if let u = MeineHLSResourceLoader.decodeOriginalURL(from: url) { return u }
        if let u = LocalHLSProxyServer.decodeUpstreamURL(from: url) { return u }
        if let u = LocalMediaHeaderProxy.decodeUpstreamURL(from: url) { return u }
        if let u = CloudStreamResourceLoader.decodeOriginalURL(from: url) { return u }
        return url
    }

    func configureAudioDSP(mode: CinemaAudioMode, volumeBoost: Double, preampDB: Double = 0.0) {
        currentAudioMode = mode
        currentVolumeBoost = min(max(volumeBoost, 1.0), 3.0)
        currentPreampDB = min(max(preampDB, -12.0), 12.0)
        audioDSP.update(mode: mode, volumeBoost: currentVolumeBoost, preampDB: currentPreampDB)
        CinemaAudioDSPProcessor.applyAudioSessionTuning(for: mode)
        applyEffectiveVolume()
        applyVLCModeEQ()
        // Lazily attach MTAudioProcessingTap only when user enables Cinema DSP, Preamp, or Volume Boost (never on HLS, Live, or locked-out items!)
        let ampActive = currentVolumeBoost > 1.005 || abs(currentPreampDB) > 0.1
        if !usingVLC && !loadedURLIsHLS && !loadedURLIsLive && !audioTapLockedOut && !hasLiveAudioTap && (mode != .standard || ampActive) {
            Task { [weak self] in
                await self?.attachAudioMixIfPossible()
            }
        }
    }

    /// Seamlessly transitions an active HLS/tap-locked AVPlayer stream to VLCKit at the exact current timestamp
    /// when the user enables positive Audio Amplifier boost (`> 100%` or `> 0 dB`) so amplification actually works on HLS!
    @discardableResult
    func hotSwapToVLCForAmplifierIfNeeded() -> Bool {
        #if canImport(VLCKitSPM)
        guard !usingVLC, !usingWebPlayer,
              (loadedURLIsHLS || audioTapLockedOut),
              (currentVolumeBoost > 1.02 || currentPreampDB > 0.25),
              let targetURL = loadedPlayableURL ?? loadedUpstreamURL,
              !AbyssHydraxStreamEngine.isAbyssScheme(targetURL) else {
            return false
        }
        let resumeSec = loadedURLIsLive ? nil : (currentSeconds() > 1.0 ? currentSeconds() : nil)
        let wasPlaying = isPlaying
        let savedRate = desiredRate
        load(
            url: targetURL,
            preferVLC: true,
            isLive: loadedURLIsLive,
            isDriveStream: loadedURLIsDriveStream,
            startTime: resumeSec
        )
        desiredRate = savedRate
        applyEffectiveVolume()
        applyVLCModeEQ()
        if wasPlaying {
            play()
        }
        return true
        #else
        return false
        #endif
    }

    private func applyVLCModeEQ() {
        #if canImport(VLCKitSPM)
        guard usingVLC else { return }
        let extraBoostDB: Float = currentVolumeBoost > 2.0 ? Float(20.0 * log10(currentVolumeBoost / 2.0)) : 0.0
        let totalPreamp = min(20.0, max(-20.0, Float(currentPreampDB) + extraBoostDB + (currentAudioMode == .nightMode ? 2.5 : 0.0)))
        if currentAudioMode == .standard && abs(totalPreamp) < 0.1 {
            if vlcPlayer.equalizer != nil {
                vlcPlayer.equalizer = nil
            }
            return
        }
        let vlcEQ = VLCAudioEqualizer()
        let curve = currentAudioMode.vlcTenBandEQ
        vlcEQ.preAmplification = totalPreamp
        for (i, band) in vlcEQ.bands.enumerated() where curve.indices.contains(i) {
            band.amplification = curve[i]
        }
        vlcPlayer.equalizer = vlcEQ
        #endif
    }

    func attachAudioMixIfPossible(forceForLiveSTT: Bool = false) async {
        // Permanently lock out MTAudioProcessingTap on HLS/relayed/Abyss/Cloud playlists (CoreMedia rejects/mutes HLS taps), Live TV, or VLC
        guard !usingVLC, !loadedURLIsHLS, !loadedURLIsLive, !audioTapLockedOut, let currentItem = player.currentItem else {
            hasLiveAudioTap = false
            return
        }
        if lockedOutAudioTapItemIDs.contains(ObjectIdentifier(currentItem)) {
            if currentItem.audioMix != nil { currentItem.audioMix = nil }
            hasLiveAudioTap = false
            return
        }
        let assetURL = (currentItem.asset as? AVURLAsset)?.url
        if let probeURL = loadedPlayableURL ?? assetURL,
           Self.shouldLockOutAudioTap(url: probeURL, upstreamURL: loadedUpstreamURL, assetURL: assetURL) {
            lockOutAudioTapPermanently(for: currentItem)
            audioTapLockedOut = true
            if currentItem.audioMix != nil { currentItem.audioMix = nil }
            hasLiveAudioTap = false
            return
        }
        let needsDSP = (currentAudioMode != .standard) || (currentVolumeBoost > 1.005) || abs(currentPreampDB) > 0.1 || forceForLiveSTT
        guard needsDSP else {
            hasLiveAudioTap = false
            return
        }
        if hasLiveAudioTap && currentItem.audioMix != nil { return }
        let variants = (try? await (currentItem.asset as? AVURLAsset)?.load(.variants)) ?? []
        guard player.currentItem === currentItem else {
            hasLiveAudioTap = false
            return
        }
        if !variants.isEmpty {
            lockOutAudioTapPermanently(for: currentItem)
            audioTapLockedOut = true
            if currentItem.audioMix != nil { currentItem.audioMix = nil }
            hasLiveAudioTap = false
            return
        }
        let tracks = try? await currentItem.asset.loadTracks(withMediaType: .audio)
        guard let track = tracks?.first, player.currentItem === currentItem, !audioTapLockedOut,
              !lockedOutAudioTapItemIDs.contains(ObjectIdentifier(currentItem)) else {
            hasLiveAudioTap = false
            return
        }
        if let mix = audioDSP.makeAudioMix(for: track) {
            currentItem.audioMix = mix
            hasLiveAudioTap = true
        } else {
            hasLiveAudioTap = false
        }
    }

    func play() {
        if usingWebPlayer, let webBridge {
            webBridge.play()
            if !isPlaying { isPlaying = true }
            if isOpeningStream { isOpeningStream = false }
            return
        }
        #if canImport(VLCKitSPM)
        if usingVLC {
            if vlcErrorOccurred { vlcErrorOccurred = false }
            pendingVLCPlay = true
            vlcExpectedPlaying = true
            if vlcAwaitingStopToStart {
                if !isOpeningStream { isOpeningStream = true }
                return
            }
            if vlcDrawableAttached && vlcPlayer.drawable != nil && vlcPlayer.media != nil {
                startVLCPlaybackNow()
            } else if !isOpeningStream {
                isOpeningStream = true
            }
            return
        }
        #endif
        // Snap paused Live TV HLS streams right back to the live edge upon unpause!
        if loadedURLIsLive,
           let item = player.currentItem,
           let lastRange = item.seekableTimeRanges.last?.timeRangeValue {
            let liveEdge = CMTimeAdd(lastRange.start, lastRange.duration)
            if liveEdge.isValid && liveEdge.seconds.isFinite && liveEdge.seconds > 0 {
                let behind = liveEdge.seconds - currentSeconds()
                if behind > 8.0 {
                    player.seek(to: liveEdge, toleranceBefore: CMTime(seconds: 1.5, preferredTimescale: 600), toleranceAfter: .zero)
                }
            }
        }
        if abs(desiredRate - 1.0) < 0.01 {
            player.play()
        } else {
            player.playImmediately(atRate: desiredRate)
        }
        if !isPlaying { isPlaying = true }
        syncAVPlayerState()
    }

    func pause() {
        if usingWebPlayer, let webBridge {
            webBridge.pause()
            if isPlaying { isPlaying = false }
            if isOpeningStream { isOpeningStream = false }
            if isBuffering { isBuffering = false }
            return
        }
        #if canImport(VLCKitSPM)
        if usingVLC {
            pendingVLCPlay = false
            vlcPlayRequested = false
            vlcExpectedPlaying = false
            if !vlcAwaitingStopToStart {
                vlcPlayer.pause()
            }
            if isPlaying { isPlaying = false }
            if isBuffering { isBuffering = false }
            return
        }
        #endif
        player.pause()
        if isPlaying { isPlaying = false }
        if isOpeningStream { isOpeningStream = false }
        if isBuffering { isBuffering = false }
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func teardownScrubPreviewPlayer() {
        scrubWarmupTask?.cancel()
        scrubWarmupTask = nil
        scrubIdleTeardownTask?.cancel()
        scrubIdleTeardownTask = nil
        scrubPlayerLayer?.player = nil
        scrubPlayerLayer = nil
        scrubPlayer?.pause()
        scrubPlayer?.replaceCurrentItem(with: nil)
        scrubPlayer = nil
        scrubVideoOutput = nil
        scrubAssetURL = nil
        scrubAudioDisabledForCurrentItem = false
    }

    private func armScrubIdleTeardown() {
        scrubIdleTeardownTask?.cancel()
        scrubIdleTeardownTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            guard !Task.isCancelled else { return }
            self?.teardownScrubPreviewPlayer()
        }
    }

    func stopAll(preservingURL: URL? = nil) {
        if usingWebPlayer {
            webBridge?.pause()
            usingWebPlayer = false
        }
        teardownScrubPreviewPlayer()
        imageGenerator?.cancelAllCGImageGeneration()
        avItemInspectionTask?.cancel()
        avItemInspectionTask = nil
        if let obs = avItemStallObserver {
            NotificationCenter.default.removeObserver(obs)
            avItemStallObserver = nil
        }
        if let obs = avItemFailedEndObserver {
            NotificationCenter.default.removeObserver(obs)
            avItemFailedEndObserver = nil
        }
        avItemLikelyToKeepUpObserver?.invalidate()
        avItemLikelyToKeepUpObserver = nil
        avItemStatusObserver?.invalidate()
        avItemStatusObserver = nil
        avItemLoadedRangesObserver?.invalidate()
        avItemLoadedRangesObserver = nil
        avLegibleOutput = nil
        avAudibleGroup = nil
        avLegibleGroup = nil
        inspectedReadyItemID = nil
        loadedUpstreamURL = nil
        loadedPlayableURL = nil
        loadedCustomHeaders = [:]
        avStalledFlag = false
        avFailedEndFlag = false
        avUndecodableAudioDetected = false
        audioTapLockedOut = false
        didFastStartCurrentItem = false
        didRampBufferForCurrentItem = false
        lastSeekInitiatedAt = nil
        stablePlayingSince = nil
        isMuted = false
        player.isMuted = false
        baseVolume = 1.0
        sleepGain = 1.0
        transitionGain = 1.0
        dubbingGain = 1.0
        liveLegibleText = ""
        hasLiveAudioTap = false
        hasLiveVideoComposition = false
        mediaTrackRevision &+= 1
        player.pause()
        player.replaceCurrentItem(with: nil)
        activeAsset?.cancelLoading()
        activeAsset = nil
        CloudStreamResourceLoader.shared.cancelActiveTransfers(preservingURL: preservingURL)
        AbyssHydraxStreamEngine.shared.cancelActiveTransfers(preservingURL: preservingURL)
        LocalMediaHeaderProxy.shared.cancelAllRelays(preservingURL: preservingURL)
        ocrBox.set(nil)
        #if canImport(VLCKitSPM)
        vlcStopSettleWork?.cancel()
        vlcStopSettleWork = nil
        vlcPendingMedia = nil
        vlcAwaitingStopToStart = false
        vlcSessionToken &+= 1
        vlcHasSeenOpening = false
        vlcAudioConfiguredForSession = false
        vlcUserDeselectedAudio = false
        pendingVLCPlay = false
        vlcPlayRequested = false
        vlcExpectedPlaying = false
        pendingVLCSeekSeconds = nil
        vlcHasEverPlayed = false
        vlcFirstPlayedAt = nil
        vlcLoadStartedAt = nil
        vlcPlayer.audio?.isMuted = false
        // Idempotent VLC stop: skip redundant `stop()` if already `.stopped`/`.stopping` with `media == nil`!
        let curState = vlcPlayer.state
        if vlcPlayer.media != nil || vlcPlayer.isPlaying || (curState != .stopped && curState != .stopping) {
            vlcPlayer.stop()
            vlcPlayer.media = nil
        }
        #endif
        applyEffectiveVolume()
        if isOpeningStream { isOpeningStream = false }
        if isBuffering { isBuffering = false }
        if vlcErrorOccurred { vlcErrorOccurred = false }
        if isPlaying { isPlaying = false }
    }

    func seek(to seconds: Double, tolerance: CMTime? = nil) {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        if usingWebPlayer, let webBridge {
            webBridge.seek(to: safe)
            return
        }
        if let up = loadedUpstreamURL, !up.isFileURL, !loadedURLIsLive {
            CloudMediaChunkBuffer.shared.notifySeekInitiated(for: up)
        }
        #if canImport(VLCKitSPM)
        if usingVLC {
            let st = vlcPlayer.state
            if !vlcAwaitingStopToStart && (st == .playing || st == .paused) && vlcPlayer.isSeekable {
                let ms = Int32(min(max(0, safe * 1000.0), Double(Int32.max)))
                vlcPlayer.time = VLCTime(int: ms)
            } else {
                pendingVLCSeekSeconds = safe
            }
            return
        }
        #endif
        lastSeekInitiatedAt = Date()
        stablePlayingSince = nil
        if loadedURLIsDriveStream && !loadedURLIsLive {
            // 3.0s post-seek target on Drive keeps resume snappy while resetting ramp flag so buffer recovers back to 22.0s!
            didRampBufferForCurrentItem = false
            player.currentItem?.preferredForwardBufferDuration = 3.0
        }
        let defaultTol = loadedURLIsDriveStream ? CMTime(seconds: 3.0, preferredTimescale: 600) : (loadedURLIsRemote ? CMTime(seconds: 2.5, preferredTimescale: 600) : .zero)
        let resolvedTol = tolerance ?? defaultTol
        player.seek(to: CMTime(seconds: safe, preferredTimescale: 600), toleranceBefore: resolvedTol, toleranceAfter: resolvedTol)
    }

    func seekAsync(to seconds: Double, exact: Bool = false) async {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        if usingWebPlayer, let webBridge {
            await webBridge.seekAsync(to: safe)
            return
        }
        if let up = loadedUpstreamURL, !up.isFileURL, !loadedURLIsLive {
            CloudMediaChunkBuffer.shared.notifySeekInitiated(for: up)
        }
        #if canImport(VLCKitSPM)
        if usingVLC {
            let st = vlcPlayer.state
            if !vlcAwaitingStopToStart && (st == .playing || st == .paused) && vlcPlayer.isSeekable {
                let ms = Int32(min(max(0, safe * 1000.0), Double(Int32.max)))
                vlcPlayer.time = VLCTime(int: ms)
                try? await Task.sleep(nanoseconds: 60_000_000)
            } else {
                pendingVLCSeekSeconds = safe
            }
            return
        }
        #endif
        guard player.currentItem != nil else { return }
        lastSeekInitiatedAt = Date()
        stablePlayingSince = nil
        if loadedURLIsDriveStream && !loadedURLIsLive {
            didRampBufferForCurrentItem = false
            player.currentItem?.preferredForwardBufferDuration = 3.0
        }
        let tolBefore: CMTime
        let tolAfter: CMTime
        if exact {
            // Exact landing for Intro skip markers: NEVER undershoot before `introEnd`!
            tolBefore = .zero
            tolAfter = loadedURLIsDriveStream ? CMTime(seconds: 0.5, preferredTimescale: 600) : .zero
        } else {
            let tol: CMTime = loadedURLIsDriveStream
                ? CMTime(seconds: 3.0, preferredTimescale: 600)
                : (loadedURLIsRemote ? CMTime(seconds: 2.5, preferredTimescale: 600) : .zero)
            tolBefore = tol
            tolAfter = tol
        }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            player.seek(
                to: CMTime(seconds: safe, preferredTimescale: 600),
                toleranceBefore: tolBefore,
                toleranceAfter: tolAfter
            ) { _ in
                cont.resume()
            }
        }
    }

    func setVolume(_ value: Float) {
        let clamped = min(1, max(0, value))
        guard abs(baseVolume - clamped) >= 0.0005 else { return }
        baseVolume = clamped
        applyEffectiveVolume()
    }

    func setSleepGain(_ gain: Float) {
        let clamped = min(1, max(0, gain))
        guard abs(sleepGain - clamped) >= 0.0005 else { return }
        sleepGain = clamped
        applyEffectiveVolume()
    }

    func setTransitionGain(_ gain: Float) {
        let clamped = min(1, max(0, gain))
        guard abs(transitionGain - clamped) >= 0.0005 else { return }
        transitionGain = clamped
        applyEffectiveVolume()
    }

    func setDubbingGain(_ gain: Float) {
        let clamped = min(1, max(0.05, gain))
        guard abs(dubbingGain - clamped) >= 0.0005 else { return }
        dubbingGain = clamped
        applyEffectiveVolume()
    }

    private func applyEffectiveVolume() {
        let effective = min(1, max(0, baseVolume * sleepGain * transitionGain * dubbingGain))
        #if canImport(VLCKitSPM)
        if usingVLC {
            // VLC supports software pre-amp gain up to 200% smoothly; overflow > 200% + preampDB is applied in applyVLCModeEQ().
            let vlcVol = Int32(min(200, max(0, (effective * 100.0 * Float(min(2.0, currentVolumeBoost))).rounded())))
            if vlcPlayer.audio?.volume != vlcVol {
                vlcPlayer.audio?.volume = vlcVol
            }
            return
        }
        #endif
        let avAttenuation: Float = (!hasLiveAudioTap && currentPreampDB < -0.1)
            ? Float(pow(10.0, currentPreampDB / 20.0))
            : 1.0
        player.volume = min(1.0, max(0.0, effective * avAttenuation))
    }

    func setRate(_ rate: Float) {
        desiredRate = rate
        if usingWebPlayer, let webBridge {
            webBridge.setRate(rate)
            return
        }
        #if canImport(VLCKitSPM)
        if usingVLC {
            if !vlcAwaitingStopToStart && (vlcPlayer.state == .playing || vlcPlayer.state == .paused) {
                vlcPlayer.rate = rate
            }
            return
        }
        #endif
        if isPlaying { player.rate = rate }
    }

    func currentSeconds() -> Double {
        if usingWebPlayer, let webBridge {
            let s = webBridge.currentTime
            return s.isFinite ? max(0, s) : 0
        }
        #if canImport(VLCKitSPM)
        if usingVLC {
            if let pending = pendingVLCSeekSeconds, !vlcHasEverPlayed {
                return pending
            }
            let ms = Double(vlcPlayer.time.intValue)
            return ms >= 0 ? ms / 1000.0 : 0
        }
        #endif
        let s = player.currentTime().seconds
        return s.isFinite ? max(0, s) : 0
    }

    func durationSeconds() -> Double {
        if usingWebPlayer, let webBridge {
            let d = webBridge.duration
            return d.isFinite && d > 0 ? d : 0
        }
        #if canImport(VLCKitSPM)
        if usingVLC {
            let ms = Double(vlcPlayer.media?.length.intValue ?? 0)
            return ms > 0 ? ms / 1000.0 : 0
        }
        #endif
        let d = player.currentItem?.duration.seconds ?? 0
        return d.isFinite && d > 0 ? d : 0
    }

    private static func formattedAVOptionTitle(_ option: AVMediaSelectionOption, fallbackPrefix: String, index: Int) -> String {
        let display = option.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let tag = (option.extendedLanguageTag ?? option.locale?.identifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !display.isEmpty {
            if !tag.isEmpty && !display.lowercased().contains(tag.lowercased()) {
                return "\(display) (\(tag.uppercased()))"
            }
            return display
        }
        if !tag.isEmpty {
            return "\(fallbackPrefix) \(index + 1) (\(tag.uppercased()))"
        }
        return "\(fallbackPrefix) \(index + 1)"
    }

    #if canImport(VLCKitSPM)
    private static func formattedVLCTrackTitle(_ track: VLCMediaPlayer.Track, fallbackPrefix: String, index: Int) -> String {
        let name = track.trackName.trimmingCharacters(in: .whitespacesAndNewlines)
        let lang = (track.language ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            if !lang.isEmpty && !name.lowercased().contains(lang.lowercased()) {
                return "\(name) (\(lang.uppercased()))"
            }
            return name
        }
        if !lang.isEmpty {
            return "\(fallbackPrefix) \(index + 1) (\(lang.uppercased()))"
        }
        return "\(fallbackPrefix) \(index + 1)"
    }
    #endif

    func availableAudioTracks() -> [AudioTrackChoice] {
        _ = mediaTrackRevision
        #if canImport(VLCKitSPM)
        if usingVLC {
            guard !vlcAwaitingStopToStart else { return [] }
            let rawTracks = vlcPlayer.audioTracks.filter { $0.identifier != -1 }
            guard !rawTracks.isEmpty else { return [] }
            var choices: [AudioTrackChoice] = []
            choices.reserveCapacity(rawTracks.count)
            for (idx, tr) in rawTracks.enumerated() {
                choices.append(AudioTrackChoice(
                    id: "vlc-audio-\(tr.trackId)-\(tr.identifier)-\(idx)",
                    title: Self.formattedVLCTrackTitle(tr, fallbackPrefix: "Âm thanh", index: idx),
                    isSelected: tr.isSelected
                ))
            }
            return choices
        }
        #endif
        guard let item = player.currentItem, let group = avAudibleGroup, !group.options.isEmpty else {
            return []
        }
        let selected = item.currentMediaSelection.selectedMediaOption(in: group)
        var choices: [AudioTrackChoice] = []
        choices.reserveCapacity(group.options.count)
        for (idx, opt) in group.options.enumerated() {
            choices.append(AudioTrackChoice(
                id: "av-audio-\(idx)",
                title: Self.formattedAVOptionTitle(opt, fallbackPrefix: "Âm thanh", index: idx),
                isSelected: selected == opt
            ))
        }
        return choices
    }

    func selectAudioTrack(id: String) {
        #if canImport(VLCKitSPM)
        if usingVLC {
            guard !vlcAwaitingStopToStart else { return }
            let rawTracks = vlcPlayer.audioTracks.filter { $0.identifier != -1 }
            for (idx, tr) in rawTracks.enumerated() {
                let candidateID = "vlc-audio-\(tr.trackId)-\(tr.identifier)-\(idx)"
                if candidateID == id {
                    vlcUserDeselectedAudio = false
                    vlcPlayer.audio?.isMuted = false
                    tr.isSelectedExclusively = true
                    mediaTrackRevision &+= 1
                    return
                }
            }
            return
        }
        #endif
        guard id.hasPrefix("av-audio-"),
              let idx = Int(id.dropFirst("av-audio-".count)),
              let item = player.currentItem,
              let group = avAudibleGroup,
              group.options.indices.contains(idx) else {
            return
        }
        isMuted = false
        player.isMuted = false
        item.select(group.options[idx], in: group)
        mediaTrackRevision &+= 1
    }

    func availableEmbeddedSubtitleTracks() -> [EmbeddedSubtitleChoice] {
        _ = mediaTrackRevision
        #if canImport(VLCKitSPM)
        if usingVLC {
            guard !vlcAwaitingStopToStart else { return [] }
            let rawTracks = vlcPlayer.textTracks.filter { $0.identifier != -1 }
            guard !rawTracks.isEmpty else { return [] }
            var choices: [EmbeddedSubtitleChoice] = []
            choices.reserveCapacity(rawTracks.count)
            for (idx, tr) in rawTracks.enumerated() {
                choices.append(EmbeddedSubtitleChoice(
                    id: "vlc-sub-\(tr.trackId)-\(tr.identifier)-\(idx)",
                    title: Self.formattedVLCTrackTitle(tr, fallbackPrefix: "Phụ đề tích hợp", index: idx),
                    isSelected: tr.isSelected
                ))
            }
            return choices
        }
        #endif
        guard let item = player.currentItem, let group = avLegibleGroup, !group.options.isEmpty else {
            return []
        }
        let selected = item.currentMediaSelection.selectedMediaOption(in: group)
        var choices: [EmbeddedSubtitleChoice] = []
        choices.reserveCapacity(group.options.count)
        for (idx, opt) in group.options.enumerated() {
            choices.append(EmbeddedSubtitleChoice(
                id: "av-sub-\(idx)",
                title: Self.formattedAVOptionTitle(opt, fallbackPrefix: "Phụ đề tích hợp", index: idx),
                isSelected: selected == opt
            ))
        }
        return choices
    }

    var hasSelectedAVLegibleTrack: Bool {
        guard !usingVLC, let item = player.currentItem, let group = avLegibleGroup else { return false }
        return item.currentMediaSelection.selectedMediaOption(in: group) != nil
    }

    func setAVLegibleSuppressesPlayerRendering(_ suppresses: Bool) {
        guard !usingVLC else { return }
        if avLegibleOutput?.suppressesPlayerRendering != suppresses {
            avLegibleOutput?.suppressesPlayerRendering = suppresses
        }
    }

    func setSubtitleDelay(_ seconds: Double) {
        let clamped = min(max(seconds, -30.0), 30.0)
        subtitleDelaySeconds = clamped
        #if canImport(VLCKitSPM)
        if usingVLC && !vlcAwaitingStopToStart {
            vlcPlayer.currentVideoSubTitleDelay = Int((clamped * 1_000_000.0).rounded())
        }
        #endif
    }

    func selectEmbeddedSubtitleTrack(id: String?) {
        #if canImport(VLCKitSPM)
        if usingVLC {
            guard !vlcAwaitingStopToStart else { return }
            guard let id, !id.isEmpty else {
                vlcPlayer.deselectAllTextTracks()
                liveLegibleText = ""
                mediaTrackRevision &+= 1
                return
            }
            let rawTracks = vlcPlayer.textTracks.filter { $0.identifier != -1 }
            for (idx, tr) in rawTracks.enumerated() {
                let candidateID = "vlc-sub-\(tr.trackId)-\(tr.identifier)-\(idx)"
                if candidateID == id {
                    tr.isSelectedExclusively = true
                    vlcPlayer.currentVideoSubTitleDelay = Int((subtitleDelaySeconds * 1_000_000.0).rounded())
                    mediaTrackRevision &+= 1
                    return
                }
            }
            return
        }
        #endif
        guard let item = player.currentItem, let group = avLegibleGroup else {
            liveLegibleText = ""
            return
        }
        if let id,
           id.hasPrefix("av-sub-"),
           let idx = Int(id.dropFirst("av-sub-".count)),
           group.options.indices.contains(idx) {
            preferEmbeddedLegibleAutoSelect = true
            liveLegibleText = ""
            item.select(group.options[idx], in: group)
            mediaTrackRevision &+= 1
        } else {
            preferEmbeddedLegibleAutoSelect = false
            liveLegibleText = ""
            if group.allowsEmptySelection {
                item.select(nil, in: group)
            }
            mediaTrackRevision &+= 1
        }
    }

    #if canImport(VLCKitSPM)
    private func readVLCChapterSpansSnapshot() -> [RealSkipDetector.ChapterSpan] {
        guard usingVLC, !vlcAwaitingStopToStart else { return [] }
        let st = vlcPlayer.state
        guard st == .playing || st == .paused else { return [] }
        let titleCount = vlcPlayer.numberOfTitles
        guard titleCount > 0 else { return [] }
        let currentTitle = vlcPlayer.currentTitleIndex
        let targetTitle: Int32 = (currentTitle >= 0 && currentTitle < titleCount) ? currentTitle : 0
        let descriptions = vlcPlayer.chapterDescriptions(ofTitle: targetTitle)
        guard !descriptions.isEmpty else { return [] }
        let totalDur = durationSeconds()
        var spans: [RealSkipDetector.ChapterSpan] = []
        spans.reserveCapacity(descriptions.count)
        for (idx, ch) in descriptions.enumerated() {
            let start = Double(ch.timeOffset.intValue) / 1000.0
            let rawDur = Double(ch.durationTime.intValue) / 1000.0
            let end: Double
            if rawDur.isFinite && rawDur > 0.2 {
                end = start + rawDur
            } else if idx + 1 < descriptions.count {
                let nextStart = Double(descriptions[idx + 1].timeOffset.intValue) / 1000.0
                end = nextStart > start ? nextStart : (start + 90.0)
            } else if totalDur > start {
                end = totalDur
            } else {
                end = start + 90.0
            }
            guard start.isFinite, end.isFinite, start >= 0, end > start else { continue }
            let chapterTitle = (ch.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            spans.append(RealSkipDetector.ChapterSpan(title: chapterTitle, start: start, end: end))
        }
        return spans
    }
    #endif

    func loadChapterSpans() async -> [RealSkipDetector.ChapterSpan] {
        #if canImport(VLCKitSPM)
        if usingVLC {
            var spans = readVLCChapterSpansSnapshot()
            if spans.isEmpty {
                // MKV Matroska demuxer often populates chapter table ~1s after entering `.playing`
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled else { return [] }
                spans = readVLCChapterSpansSnapshot()
            }
            return spans
        }
        #endif
        guard let asset = player.currentItem?.asset else { return [] }
        guard let locales = try? await asset.load(.availableChapterLocales), !locales.isEmpty else { return [] }
        let groups = (try? await asset.loadChapterMetadataGroups(withTitleLocale: locales[0], containingItemsWithCommonKeys: [.commonKeyTitle])) ?? []
        var spans: [RealSkipDetector.ChapterSpan] = []
        spans.reserveCapacity(groups.count)
        for group in groups {
            let start = group.timeRange.start.seconds
            let dur = group.timeRange.duration.seconds
            guard start.isFinite, dur.isFinite, dur > 0 else { continue }
            var title = ""
            for meta in group.items {
                if let str = try? await meta.load(.stringValue), !str.isEmpty {
                    title = str
                    break
                }
            }
            spans.append(RealSkipDetector.ChapterSpan(title: title, start: start, end: start + dur))
        }
        return spans
    }

    private func thumbnailBucket(for seconds: Double, duration: Double) -> Int {
        let step = max(1.5, min(6.0, max(duration, 1.0) / 110.0))
        return max(0, Int((seconds / step).rounded()))
    }

    /// 0ms synchronous cache hit (exact bucket or nearest cached frame within ±4 buckets) for 120Hz scrub glide.
    func cachedThumbnail(near seconds: Double, duration: Double = 0) -> UIImage? {
        guard seconds.isFinite, seconds >= 0, !thumbnailCache.isEmpty else { return nil }
        let bucket = thumbnailBucket(for: seconds, duration: duration)
        if let exact = thumbnailCache[bucket] { return exact }
        for delta in 1...4 {
            if let lo = thumbnailCache[bucket - delta] { return lo }
            if let hi = thumbnailCache[bucket + delta] { return hi }
        }
        return nil
    }

    private func storeCachedThumbnail(_ image: UIImage, forBucket bucket: Int) {
        if thumbnailCache[bucket] == nil {
            thumbnailCacheOrder.append(bucket)
        }
        thumbnailCache[bucket] = image
        if thumbnailCacheOrder.count > 96 {
            let oldest = thumbnailCacheOrder.removeFirst()
            thumbnailCache.removeValue(forKey: oldest)
        }
    }

    private func ensureSecondaryScrubPlayer() -> (player: AVPlayer, item: AVPlayerItem, output: AVPlayerItemVideoOutput)? {
        guard !usingVLC, !loadedURLIsLive, let playURL = loadedPlayableURL else { return nil }
        if AbyssHydraxStreamEngine.isAbyssScheme(playURL)
            || playURL.scheme?.lowercased() == CloudStreamResourceLoader.customScheme {
            return nil
        }
        if let sp = scrubPlayer,
           let item = sp.currentItem,
           item.status != .failed,
           let out = scrubVideoOutput,
           scrubAssetURL == playURL {
            return (sp, item, out)
        }
        teardownScrubPreviewPlayer()
        let lookupURL = loadedUpstreamURL ?? playURL
        let scrubAsset: AVURLAsset
        if playURL.isFileURL {
            scrubAsset = AVURLAsset(url: playURL)
        } else if loadedUseInProcessHLSLoader,
                  let hlsAsset = MeineHLSResourceLoader.shared.makeAVURLAsset(
                      for: lookupURL,
                      headers: loadedCustomHeaders,
                      cleanAds: loadedCleanHLSAds,
                      assumeHLS: true,
                      isScrub: true
                  ) {
            scrubAsset = hlsAsset
        } else {
            let customUA = loadedCustomHeaders.first(where: { $0.key.caseInsensitiveCompare("User-Agent") == .orderedSame })?.value
            var baseOpts: [String: Any] = [
                "AVURLAssetHTTPUserAgentKey": customUA ?? "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
            ]
            var collectedCookies: [HTTPCookie] = HTTPCookieStorage.shared.cookies(for: lookupURL) ?? []
            if let rawCookie = loadedCustomHeaders.first(where: { $0.key.caseInsensitiveCompare("Cookie") == .orderedSame })?.value,
               !rawCookie.isEmpty,
               let host = lookupURL.host, !host.isEmpty {
                for pair in rawCookie.split(separator: ";") {
                    let kv = pair.split(separator: "=", maxSplits: 1)
                    guard kv.count == 2 else { continue }
                    let cName = String(kv[0]).trimmingCharacters(in: .whitespaces)
                    let cVal = String(kv[1]).trimmingCharacters(in: .whitespaces)
                    guard !cName.isEmpty else { continue }
                    var props: [HTTPCookiePropertyKey: Any] = [.domain: host, .path: "/", .name: cName, .value: cVal]
                    if lookupURL.scheme?.lowercased() == "https" { props[.secure] = "TRUE" }
                    if let c = HTTPCookie(properties: props) { collectedCookies.append(c) }
                }
            }
            if !collectedCookies.isEmpty {
                baseOpts[AVURLAssetHTTPCookiesKey] = collectedCookies
            }
            let opts = CloudHTTPAuthRegistry.shared.avAssetOptions(for: lookupURL, base: baseOpts)
            scrubAsset = AVURLAsset(url: playURL, options: opts.isEmpty ? nil : opts)
        }
        let scrubItem = AVPlayerItem(asset: scrubAsset)
        // Prefer low-bitrate rendition when multi-variant ABR exists; single-variant playlists ignore this cleanly.
        scrubItem.preferredPeakBitRate = 650_000
        scrubItem.preferredMaximumResolution = CGSize(width: 640, height: 360)
        scrubItem.preferredForwardBufferDuration = 1.0
        // Hardware-native NV12 (420YpCbCr8BiPlanarFullRange) works reliably across H.264, 10-bit HEVC, and HDR streams!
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

        // Attaching an offscreen 1x1 AVPlayerLayer ensures CoreMedia decodes paused seek keyframes immediately!
        let layer = AVPlayerLayer(player: sp)
        layer.frame = CGRect(x: 0, y: 0, width: 1, height: 1)

        scrubPlayer = sp
        scrubPlayerLayer = layer
        scrubVideoOutput = output
        scrubAssetURL = playURL
        scrubAudioDisabledForCurrentItem = false
        return (sp, scrubItem, output)
    }

    /// Pre-warms the secondary HLS scrub decoder only when explicitly requested under nominal thermal headroom.
    func warmScrubPreviewPlayerIfNeeded() {
        guard !usingVLC, !usingWebPlayer, !loadedURLIsLive, loadedURLIsHLS,
              ThermalGovernor.currentTier == .nominal,
              scrubPlayer == nil,
              scrubWarmupTask == nil,
              let playURL = loadedPlayableURL,
              !AbyssHydraxStreamEngine.isAbyssScheme(playURL),
              playURL.scheme?.lowercased() != CloudStreamResourceLoader.customScheme else {
            return
        }
        let targetAsset = activeAsset
        scrubWarmupTask = Task { @MainActor [weak self] in
            defer { self?.scrubWarmupTask = nil }
            guard let self, self.activeAsset === targetAsset, self.scrubPlayer == nil else { return }
            _ = self.ensureSecondaryScrubPlayer()
            self.armScrubIdleTeardown()
        }
    }

    private func generateHLSThumbnailViaScrubPlayer(at seconds: Double, expectedAsset: AVURLAsset?) async -> UIImage? {
        guard let (sp, scrubItem, output) = ensureSecondaryScrubPlayer() else { return nil }
        let expectedURL = scrubAssetURL
        if scrubItem.status == .unknown {
            // Up to 3.2s cancellation-aware wait on cold start (with 0ms VOD manifest cache, usually ready in <150ms!)
            for _ in 0..<106 {
                if Task.isCancelled || activeAsset !== expectedAsset || scrubAssetURL != expectedURL { return nil }
                if scrubItem.status != .unknown { break }
                try? await Task.sleep(nanoseconds: 30_000_000)
            }
        }
        guard !Task.isCancelled,
              activeAsset === expectedAsset,
              scrubAssetURL == expectedURL,
              scrubItem.status == .readyToPlay else {
            return nil
        }
        if !scrubAudioDisabledForCurrentItem && !scrubItem.tracks.isEmpty {
            for track in scrubItem.tracks where track.assetTrack?.mediaType == .audio {
                track.isEnabled = false
            }
            scrubAudioDisabledForCurrentItem = true
        }

        let targetTime = CMTime(seconds: max(0.05, seconds), preferredTimescale: 600)
        let tolerance = CMTime(seconds: 2.5, preferredTimescale: 600)
        let seekFinished: Bool = await withTaskCancellationHandler {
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
        guard seekFinished, !Task.isCancelled, activeAsset === expectedAsset, scrubAssetURL == expectedURL else {
            return nil
        }

        var capturedBuffer: CVPixelBuffer? = nil
        for attempt in 0..<14 {
            if Task.isCancelled || activeAsset !== expectedAsset || scrubAssetURL != expectedURL { return nil }
            let itemTime = scrubItem.currentTime()
            if itemTime.isValid && !itemTime.isIndefinite {
                if output.hasNewPixelBuffer(forItemTime: itemTime) || attempt >= 2 {
                    if let pb = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
                        capturedBuffer = pb
                        break
                    }
                }
            }
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        guard let pixelBuffer = capturedBuffer else { return nil }
        let ciCtx = Self.scrubCIContext
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            let ci = CIImage(cvPixelBuffer: pixelBuffer)
            let ext = ci.extent
            guard ext.width > 2, ext.height > 2 else { return nil }
            let scale = min(1.0, min(288.0 / ext.width, 162.0 / ext.height))
            let scaled = scale < 0.99 ? ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) : ci
            guard let cg = ciCtx.createCGImage(scaled, from: scaled.extent) else { return nil }
            let raw = UIImage(cgImage: cg)
            return raw.preparingForDisplay() ?? raw
        }.value
    }

    func generateThumbnail(at seconds: Double, duration: Double = 0) async -> UIImage? {
        guard !usingVLC, !loadedURLIsLive, seconds.isFinite, seconds >= 0 else { return nil }
        let bucket = thumbnailBucket(for: seconds, duration: duration)
        if let cached = thumbnailCache[bucket] {
            return cached
        }
        armScrubIdleTeardown()
        guard !thumbnailDecodeInFlight else {
            return cachedThumbnail(near: seconds, duration: duration)
        }
        thumbnailDecodeInFlight = true
        defer { thumbnailDecodeInFlight = false }

        let targetAsset = activeAsset
        if loadedURLIsDriveStream && !loadedURLIsHLS {
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard !Task.isCancelled, activeAsset === targetAsset else { return nil }
        }

        // Skip doomed `AVAssetImageGenerator` immediately on HLS assets (unsupported by CoreMedia on iOS)!
        if !loadedURLIsHLS, let gen = imageGenerator {
            let time = CMTime(seconds: max(0.05, seconds), preferredTimescale: 600)
            let decoded: UIImage? = await withTaskCancellationHandler {
                await Task.detached(priority: .userInitiated) { () -> UIImage? in
                    let cgImage: CGImage? = await withCheckedContinuation { cont in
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
                            try? await Task.sleep(nanoseconds: 2_400_000_000)
                            if once.claim() {
                                gen.cancelAllCGImageGeneration()
                                cont.resume(returning: nil)
                            }
                        }
                        if #available(iOS 16.0, *) {
                            gen.generateCGImageAsynchronously(for: time) { cg, _, _ in
                                watchdog.cancel()
                                if once.claim() {
                                    cont.resume(returning: cg)
                                }
                            }
                        } else {
                            gen.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, cg, _, _, _ in
                                watchdog.cancel()
                                if once.claim() {
                                    cont.resume(returning: cg)
                                }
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

            if let decoded, activeAsset === targetAsset {
                storeCachedThumbnail(decoded, forBucket: bucket)
                return decoded
            }
        }

        // Allow secondary HLS scrub decoder for all VOD HLS streams (including Drive HLS)!
        guard activeAsset === targetAsset, (!loadedURLIsDriveStream || loadedURLIsHLS) else { return nil }
        if let hlsDecoded = await generateHLSThumbnailViaScrubPlayer(at: seconds, expectedAsset: targetAsset),
           activeAsset === targetAsset {
            storeCachedThumbnail(hlsDecoded, forBucket: bucket)
            return hlsDecoded
        }
        return nil
    }

    /// Captures the currently displayed video frame (MUST be called BEFORE `pause()`!).
    /// - VLCKit: tries live `drawHierarchy` on the attached drawable, then falls back to `saveVideoSnapshot`.
    /// - AVPlayer: reads directly from the attached `AVPlayerItemVideoOutput` (without gating on `hasNewPixelBuffer`,
    ///   which returns `false` on still frames), falling back to `AVAssetImageGenerator` only on non-live, non-Drive, non-HLS items.
    func captureCurrentFrame(at fallbackSeconds: Double) async -> UIImage? {
        if usingWebPlayer, let webBridge {
            return await webBridge.captureSnapshot()
        }
        #if canImport(VLCKitSPM)
        if usingVLC {
            if let drawableView = vlcPlayer.drawable as? UIView,
               drawableView.bounds.width > 4,
               drawableView.bounds.height > 4 {
                let renderer = UIGraphicsImageRenderer(bounds: drawableView.bounds)
                let snap = renderer.image { _ in
                    drawableView.drawHierarchy(in: drawableView.bounds, afterScreenUpdates: false)
                }
                if snap.size.width > 4, snap.size.height > 4 {
                    return snap
                }
            }
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("meine_vlc_snap_\(UUID().uuidString).png")
            vlcPlayer.saveVideoSnapshot(at: tmpURL.path, withWidth: 0, andHeight: 0)
            try? await Task.sleep(nanoseconds: 120_000_000)
            let snapImg: UIImage? = await Task.detached(priority: .userInitiated) {
                defer { try? FileManager.default.removeItem(at: tmpURL) }
                guard let data = try? Data(contentsOf: tmpURL) else { return nil }
                return UIImage(data: data)
            }.value
            if let snapImg { return snapImg }
            return nil
        }
        #endif

        if let item = player.currentItem {
            let output: AVPlayerItemVideoOutput
            if let existing = avVideoOutput, item.outputs.contains(where: { $0 === existing }) {
                output = existing
            } else {
                let fresh = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
                ])
                item.add(fresh)
                avVideoOutput = fresh
                output = fresh
            }
            for attempt in 0..<4 {
                let itemTime = item.currentTime()
                if itemTime.isValid, !itemTime.isIndefinite,
                   let pixelBuffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
                    let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
                    let ctx = Self.scrubCIContext
                    if let cg = ctx.createCGImage(ciImage, from: ciImage.extent) {
                        return UIImage(cgImage: cg)
                    }
                }
                if attempt < 3 {
                    try? await Task.sleep(nanoseconds: 15_000_000)
                }
            }
        }

        // Safe fallback ONLY for non-live, non-Drive, non-HLS assets (never trigger random-access Range storms on Drive/HLS!)
        if !loadedURLIsLive && !loadedURLIsDriveStream && !loadedURLIsHLS {
            if let thumb = await generateThumbnail(at: fallbackSeconds) {
                return thumb
            }
        }
        return nil
    }

    nonisolated func generateOCRFrame(at seconds: Double) async -> CGImage? {
        await ocrBox.generateFrame(at: seconds)
    }

    func bind(layer: AVPlayerLayer, createPiP: Bool = true) {
        boundLayer = layer
        if layer.player !== player {
            layer.player = player
        }
    }
}

// MARK: - Video Surfaces (True Full-Bleed Bounds Layout — Zero Right-Edge Black Gap!)

struct CinemaVideoSurface: UIViewRepresentable {
    var host: CinemaPlaybackHost
    var aspectMode: CinemaAspectMode
    var videoSize: CGSize

    func makeUIView(context: Context) -> CinemaPlayerCanvas {
        let view = CinemaPlayerCanvas()
        view.backgroundColor = .black
        host.bind(layer: view.playerLayer)
        return view
    }

    func updateUIView(_ view: CinemaPlayerCanvas, context: Context) {
        if view.playerLayer.player !== host.player {
            host.bind(layer: view.playerLayer)
        }
        if view.aspectMode != aspectMode || view.videoSize != videoSize {
            view.aspectMode = aspectMode
            view.videoSize = videoSize
            view.setNeedsLayout()
        }
    }
}

/// Hosts AVPlayerLayer as a child sublayer and computes exact frame directly from `self.bounds`
/// so Portrait, Landscape, Notch/Dynamic Island, Fit, Smart Crop, and Full-Screen Fill align 100% edge-to-edge!
final class CinemaPlayerCanvas: UIView {
    let playerLayer = AVPlayerLayer()
    var aspectMode: CinemaAspectMode = .fit
    var videoSize: CGSize = CGSize(width: 16, height: 9)

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = .black
        layer.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        clipsToBounds = true
        backgroundColor = .black
        layer.addSublayer(playerLayer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        switch aspectMode {
        case .fit:
            playerLayer.videoGravity = .resizeAspect
            playerLayer.frame = bounds
        case .smartCrop:
            playerLayer.videoGravity = .resizeAspectFill
            playerLayer.frame = AspectFitCalculator.smartCropRect(video: videoSize, container: bounds.size)
        case .fill:
            playerLayer.videoGravity = .resizeAspectFill
            playerLayer.frame = bounds
        case .stretch:
            playerLayer.videoGravity = .resize
            playerLayer.frame = bounds
        case .ratio4x3, .ratio5x4, .ratio16x9, .ratio16x10, .ratio18x9, .ratio21x9, .ratio239x1:
            if let ratio = aspectMode.explicitAspectRatio {
                playerLayer.videoGravity = .resize
                playerLayer.frame = AspectFitCalculator.forcedAspectRect(ratio: ratio, container: bounds.size)
            } else {
                playerLayer.videoGravity = .resizeAspect
                playerLayer.frame = bounds
            }
        }
        CATransaction.commit()
    }
}

#if canImport(VLCKitSPM)
struct CinemaVLCSurface: UIViewRepresentable {
    var host: CinemaPlaybackHost
    var aspectMode: CinemaAspectMode

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.clipsToBounds = true
        view.backgroundColor = .black
        host.attachVLCDrawable(view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        host.attachVLCDrawable(uiView)
        PersistentVideoHostUIView.applyVLCAspectMode(aspectMode, to: host.vlcPlayer, containerSize: uiView.bounds.size)
    }
}
#endif

struct CinemaAirPlayButton: UIViewRepresentable {
    var tint: UIColor = .white
    var activeTint: UIColor = .systemBlue

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.tintColor = tint
        picker.activeTintColor = activeTint
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tint
        uiView.activeTintColor = activeTint
    }
}

struct CinemaVolumeHostView: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        view.clipsToBounds = true
        CinemaVolumeBridge.shared.attach(view)
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        CinemaVolumeBridge.shared.attach(uiView)
    }
}

@MainActor
final class CinemaVolumeBridge {
    static let shared = CinemaVolumeBridge()
    private weak var hostedVolumeView: MPVolumeView?
    private var outputVolumeObserver: NSKeyValueObservation?
    var onSystemVolumeChanged: ((Double) -> Void)?

    private init() {
        outputVolumeObserver = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let raw = change.newValue else { return }
            let val = Double(min(1, max(0, raw)))
            Task { @MainActor [weak self] in
                self?.onSystemVolumeChanged?(val)
            }
        }
    }

    var currentSystemVolume: Double {
        Double(min(1, max(0, AVAudioSession.sharedInstance().outputVolume)))
    }

    func attach(_ view: MPVolumeView) {
        hostedVolumeView = view
    }

    func apply(_ value: Double) {
        let clamped = Float(min(1, max(0, value)))
        if let slider = hostedVolumeView?.subviews.compactMap({ $0 as? UISlider }).first {
            slider.value = clamped
        }
    }
}

struct CinemaDanmakuLayer: View {
    var lines: [String]
    var speed: Double
    var opacity: Double
    var isPlaying: Bool = true
    var reduceMotion: Bool = false
    var topInset: CGFloat = 0
    var trailingInset: CGFloat = 0

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(Array(lines.suffix(3).enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(opacity))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.42), in: Capsule())
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.top, max(topInset, 12) + 8)
        .padding(.trailing, max(trailingInset, 14) + 14)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Universal real-time GPU color-grade overlay for HLS `.m3u8` and VLCKit/FFmpeg streams
/// where Apple's `AVVideoComposition` cannot attach directly to the video track.
private struct CinemaColorGradeOverlay: View {
    var preset: CinemaColorPreset
    var skipVLCNativeChannels: Bool = false

    var body: some View {
        ZStack {
            if !skipVLCNativeChannels {
                // 1. Brightness & Exposure lift / dim
                let effectiveLift = preset.brightness + preset.exposure * 0.22 + (preset.gamma - 1.0) * 0.14
                if effectiveLift > 0.005 {
                    Color.white.opacity(min(0.36, effectiveLift * 0.72))
                        .blendMode(.screen)
                } else if effectiveLift < -0.005 {
                    Color.black.opacity(min(0.48, abs(effectiveLift) * 1.05))
                }

                // 2. Contrast punch / soften
                if preset.contrast > 1.02 {
                    LinearGradient(
                        colors: [Color.white.opacity((preset.contrast - 1.0) * 0.24), Color.black.opacity((preset.contrast - 1.0) * 0.26)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .blendMode(.softLight)
                } else if preset.contrast < 0.98 {
                    Color.gray.opacity(min(0.32, (1.0 - preset.contrast) * 0.65))
                        .blendMode(.screen)
                }

                // 3. Monochrome Noir / Low-saturation wash
                if preset.saturation < 0.95 {
                    Color(white: 0.5)
                        .opacity(min(1.0, (1.0 - preset.saturation)))
                        .blendMode(.saturation)
                } else if preset.saturation > 1.05 {
                    Color(hex: preset.warmth >= 0 ? "#F59E0B" : "#38BDF8")
                        .opacity(min(0.20, (preset.saturation - 1.0) * 0.16))
                        .blendMode(.overlay)
                }
            }

            // 4. Warmth / Cool Color Temperature shift
            if preset.warmth > 0.02 {
                Color(red: 1.0, green: 0.68, blue: 0.28)
                    .opacity(min(0.34, preset.warmth * 0.30))
                    .blendMode(.softLight)
            } else if preset.warmth < -0.02 {
                Color(red: 0.22, green: 0.58, blue: 1.0)
                    .opacity(min(0.34, abs(preset.warmth) * 0.30))
                    .blendMode(.softLight)
            }

            // 5. Hue / Artistic LUT Tint Wash
            if let hex = preset.tintHex, preset.tintStrength > 0.005 {
                Color(hex: hex)
                    .opacity(min(0.36, preset.tintStrength * 1.15))
                    .blendMode(.softLight)
            } else if !skipVLCNativeChannels && abs(preset.hueShift) > 1.0 {
                let hueColor = preset.hueShift > 0 ? Color(hex: "#F472B6") : Color(hex: "#38BDF8")
                hueColor
                    .opacity(min(0.22, abs(preset.hueShift) / 180.0))
                    .blendMode(.color)
            }

            // 6. Cinematic Radial Lens Vignette
            if preset.vignette > 0.01 {
                RadialGradient(
                    colors: [.clear, .clear, Color.black.opacity(min(0.85, preset.vignette * 1.25))],
                    center: .center,
                    startRadius: 90,
                    endRadius: 520
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
