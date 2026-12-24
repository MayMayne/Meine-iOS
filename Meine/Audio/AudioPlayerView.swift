import AVFoundation
import AVKit
import CoreImage
import ImageIO
import MediaPlayer
import Combine
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
#if canImport(VLCKitSPM)
import VLCKitSPM
#endif

// MARK: - Unified Modal Enum (Zero Sibling .sheet Collisions!)

private enum AudioPlayerModal: String, Identifiable {
    case audioMode
    case eq
    case style
    case lyricsSettings
    case lyricColor
    case sleep
    case share
    case mixStudio
    case lyricImport
    case addToPlaylist
    case googleDriveAuth
    case googleDrivePreview
    case widgetStudio
    case spokenSpeed
    case spokenVoiceFX
    case spokenChaptersBookmarks
    case offlineMediaConverter
    case lyricsEditor

    var id: String { rawValue }
}

private enum LyricsSettingsSubSheet: String, Identifiable {
    case fontPicker
    case lyricPicker

    var id: String { rawValue }
}

/// Lock-backed O(1) precomputed `LyricSyncMode` side-table keyed by `LyricTrackOption` identity & payload length,
/// eliminating repeated full LRC/TTML/YRC parses on `@MainActor` during option sorting.
private final class LyricOptionSyncModeCache: @unchecked Sendable {
    static let shared = LyricOptionSyncModeCache()

    private let lock = NSLock()
    private var modes: [String: LyricSyncMode] = [:]

    private static func key(for opt: LyricTrackOption) -> String {
        "\(opt.id)|\(opt.formatRaw)|\(opt.isWordSynced ? 1 : 0)|\(opt.inlineText?.utf8.count ?? -1)|\(opt.url?.utf8.count ?? -1)"
    }

    func store(_ syncMode: LyricSyncMode, for opt: LyricTrackOption) {
        let k = Self.key(for: opt)
        lock.lock()
        if modes.count > 512 {
            modes.removeAll(keepingCapacity: true)
        }
        modes[k] = syncMode
        lock.unlock()
    }

    func syncMode(for opt: LyricTrackOption) -> LyricSyncMode? {
        let k = Self.key(for: opt)
        lock.lock()
        let val = modes[k]
        lock.unlock()
        return val
    }
}

private struct ParsedLyricBatchCandidate: Sendable {
    var option: LyricTrackOption
    var lines: [LyricLine]
    var format: LyricFormat
    var syncMode: LyricSyncMode
}

struct AudioPlayerView: View {
    var sourceID: SourceID
    var item: CatalogItem

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var queueEntries: [AudioQueueEntry] = []
    @State private var queueIndex = 0
    @State private var shuffle = false
    @State private var repeatMode: RepeatMode = .off
    @State private var order: [Int] = []

    // Multi-format lyrics state (Instant Local same-folder + 1ms Binary Embedded + Remote sidecars + User-imported!)
    @State private var availableLyricOptions: [LyricTrackOption] = []
    @State private var selectedLyricOptionID: String?
    @State private var userImportedLyricsByTrack: [String: [LyricTrackOption]] = [:]
    @State private var parsedLines: [LyricLine] = []
    @State private var lyricSyncMode: LyricSyncMode = .lineSynced
    @State private var lyricFormat: LyricFormat = .lrc
    @State private var loadingLyrics = false
    @State private var activeLyricLoadToken = UUID()
    @State private var lyricOptionLoadTask: Task<Void, Never>?

    // AI Bilingual Lyric Translation state (token-guarded to prevent lockout/clobber!)
    @State private var aiTranslatedLines: [Int: String] = [:]
    @State private var showAITranslation = true
    @State private var translatingLyrics = false
    @State private var activeTranslationToken = UUID()
    @State private var lyricTranslationTask: Task<Void, Never>?
    @State private var lyricTranslationError: String?

    @State private var embeddedArtist: String?
    @State private var embeddedTitle: String?
    @State private var resolvedMusicQuality: MeineMusicQuality?
    @State private var resolvedMusicIsPreview = false
    @State private var resolvedMusicProvider: String?
    @State private var metadataTask: Task<Void, Never>?
    @State private var prefetchTask: Task<Void, Never>?
    @State private var playTask: Task<Void, Never>?
    @State private var artworkTask: Task<Void, Never>?
    @State private var dspCacheTask: Task<Void, Never>?
    @State private var automixPrepTask: Task<Void, Never>?
    @State private var automixArmedTrackID: String?
    @StateObject private var scrubState = AudioScrubState()
    @State private var pollClock = AudioPollClockBox()
    @State private var trackedActiveLineIndex: Int = -1
    @State private var sleepLeftText: String?

    // Player Template, Landscape Template, 2-Mode Lyrics & Decoupled Cover / Backdrop + Live Blur
    @State private var playerTemplate: AudioPlayerTemplate = .appleMusic
    @State private var landscapeTemplate: AudioLandscapeTemplate = .splitStudio
    @State private var landscapeChromeVisible = true
    @State private var landscapeAutoHideTask: Task<Void, Never>?
    @State private var isLandscapeLocked = false
    @State private var currentIsLandscape = false
    @State private var lyricsFull = false
    @State private var isImmersiveFullScreen = false
    @State private var lyricViewStyle: LyricDisplayStyle = .standard
    @State private var showFullScreenExitHint = false
    @State private var fullScreenHintTask: Task<Void, Never>?
    @State private var showHalfLyrics = false
    @State private var lyricFontScale: Double = 1.0
    @State private var lyricTimeOffset: Double = 0
    @State private var isSearchingAllLyricsAPIs = false
    @State private var lastAutoSearchedLyricsTrackID: String? = nil
    @State private var lyricsSearchQuery = ""
    @State private var userPinnedLyricOptionForTrack: Bool = false
    @State private var lastValidatedLyricsDuration: Double = 0
    @State private var backdropMode: AudioBackdropMode = .blurredArtwork

    private var effectiveLyricTimeOffset: Double {
        let dev = app.deviceLyricOffset(forDeviceKey: engine.currentOutputDeviceKey)
        return min(max(lyricTimeOffset + dev, -8.0), 8.0)
    }
    @State private var effectPalette: AudioEffectPalette = .albumAuto
    @State private var customCoverItem: CompatPhotosPickerItem?
    @State private var customCoverImage: UIImage?
    @State private var customBackdropItem: CompatPhotosPickerItem?
    @State private var customBackdropImage: UIImage?
    @State private var customBackdropBlur: Double = 4.0
    @State private var artworkBackdropBlur: Double = 22.0
    @State private var lyricsBackdropBlur: Double = 18.0
    @State private var lyricsBlurMatchesPlayer: Bool = true
    @State private var customBackdropGlobal: Bool = false
    @State private var artworkImage: UIImage?
    @State private var preblurredBackdrop: UIImage?
    @State private var preblurredBackdropKey: String = ""
    @State private var meshColors: [Color] = ArtworkColorExtractor.deterministicPalette(for: "meine")
    @State private var backdropLuminance: Double = 0.22
    @State private var showQueue = false
    @State private var showPlayTip = false
    @State private var suppressPlayTap = false
    @State private var vinylClock = VinylRotationClock()

    private struct LyricGlossSheetItem: Identifiable {
        let id = UUID()
        let line: String
        let explanation: String
    }

    // Single Unified Modal Router (guarantees ZERO sibling .sheet collisions on iOS!)
    @State private var activeModal: AudioPlayerModal?
    @State private var pendingModal: AudioPlayerModal?
    @State private var activeLyricsSubSheet: LyricsSettingsSubSheet?
    @State private var lyricLoopRange: (start: Double, end: Double, label: String)? = nil
    @State private var glossSheetText: LyricGlossSheetItem? = nil
    @State private var isLoadingGloss = false
    @State private var customChibiPhotoItem: CompatPhotosPickerItem? = nil
    @State private var showChibiFileImporter = false
    @State private var appendingFrameChibiID: String? = nil

    // Real-time DSP & Automix state (mirrored to AppModel for background continuity)
    @State private var bands: [Float] = Array(repeating: 0, count: 10)
    @State private var bassBoost: Float = 0
    @State private var crossfade: Double = 3
    @State private var replayGainEnabled = true
    @State private var gaplessEnabled = true
    @State private var activePreset: AudioEQPreset = .flat
    @State private var spatialMode: SpatialAudioMode = .normal
    @State private var speedPreset: AudioSpeedPreset = .normal
    @State private var vibeMode: AudioVibeMode = .none
    @State private var ambientLayer: AmbientBeatLayer = .none
    @State private var ambientLevel: Float = 0.35

    // Lyric Share Card Studio state (4 exact ratios, 6 templates, custom backdrop, bilingual)
    @State private var sharePicks: Set<Int> = []
    @State private var shareAspect: LyricCardAspect = .story9x16
    @State private var shareTemplate: LyricShareTemplate = .glassLyrics
    @State private var shareBackdropSource: LyricShareBackdropSource = .songCover
    @State private var shareColorPreset: LyricShareColorPreset = .obsidianNight
    @State private var shareUseCustomColor = false
    @State private var shareCustomColor: Color = Color(hex: "#1B2845")
    @State private var shareCustomPhotoItem: CompatPhotosPickerItem?
    @State private var showLyricsVideoStudio = false
    @State private var studioInitialLineID: Int? = nil
    @State private var showKaraokePopover = false
    @State private var showVisualizerFullScreen = false
    @State private var aiDemucsSeparating = false
    @State private var aiDemucsProgress: Double = 0
    @State private var aiDemucsActiveTrackID: String? = nil
    @State private var aiDemucsErrorMessage: String? = nil
    @State private var aiDemucsTask: Task<Void, Never>? = nil
    @State private var shareCustomPhoto: UIImage?
    @State private var sharePhotoBlur = true
    @State private var shareIncludeTranslation = true
    @State private var shareExportItem: ShareImageItem?

    @State private var restored = false
    @State private var startTime = Date()
    @State private var embeddedChapters: [SpokenAudioChapter] = []
    @State private var trackedActiveChapterID: Int? = nil
    @State private var spokenBookmarks: [SpokenAudioBookmark] = []
    @State private var spokenBookmarksAnchorSeconds: Double = 0
    @State private var spokenDrawerTab: Int = 0

    private var engine: AudioPlaybackEngine { app.audioEngine }
    private var audioExperience: AudioExperienceKind {
        app.resolvedAudioExperience(for: current, in: currentSourceID)
    }
    private var isSpokenWordStage: Bool {
        audioExperience.isSpokenWord
    }
    private var spokenBookmarkMediaKey: String {
        "\(currentSourceID.rawValue)::\(current.id)"
    }
    private var lyricsAreSynced: Bool { lyricSyncMode != .unsynced }
    /// Song album cover artwork (completely decoupled from song backdrop photo).
    private var displayedArtwork: UIImage? { customCoverImage ?? artworkImage }
    /// Song background artwork (uses dedicated custom backdrop first, never overwritten when changing only cover art if original art exists).
    private var displayedBackdropImage: UIImage? { customBackdropImage ?? artworkImage ?? customCoverImage }
    private var backdropBlurCacheKey: String {
        let blurBucket = Int(round(effectiveBackdropBlurRadius))
        let sourceTag = customBackdropImage != nil ? "custom" : (artworkImage != nil ? "art" : "cover")
        let imgPtr = displayedBackdropImage.map { ObjectIdentifier($0).hashValue } ?? 0
        return "\(current.id)|\(sourceTag)|\(imgPtr)|\(blurBucket)"
    }
    private var queue: [CatalogItem] { queueEntries.map(\.item) }
    private var currentSourceID: SourceID {
        guard queueEntries.indices.contains(queueIndex) else { return sourceID }
        return queueEntries[queueIndex].sourceID
    }

    var body: some View {
        playerObserversAttachedStage
            .overlay(alignment: .top) {
                playbackErrorBannerOverlay
            }
            .onDisappear {
                handlePlayerDisappear()
            }
            .sheet(item: $activeModal, onDismiss: flushPendingModal) { modal in
                modalSheetContent(for: modal)
            }
            .sheet(item: $glossSheetText) { gloss in
                glossExplanationSheet(gloss)
            }
            .fullScreenCover(isPresented: $showLyricsVideoStudio) {
                LyricsVideoStudioView(
                    track: current,
                    sourceID: currentSourceID,
                    displayTitle: embeddedTitle ?? current.title,
                    displayArtist: embeddedArtist ?? current.artist ?? current.subtitle,
                    lines: lines,
                    syncMode: lyricSyncMode,
                    translations: aiTranslatedLines,
                    artwork: displayedArtwork,
                    fallbackBackdrop: displayedBackdropImage,
                    initialLineID: studioInitialLineID,
                    initialOffset: effectiveLyricTimeOffset,
                    engine: engine,
                    onSeek: { t in seekTrack(to: t) },
                    onImportFontURL: { url in importCustomLyricFont(url) }
                )
            }
    }

    private var playerGeometryStage: some View {
        let hideSystemChrome = showVisualizerFullScreen || (!isSpokenWordStage && (currentIsLandscape || (lyricsFull && isImmersiveFullScreen)))
        return GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let safe = MeineSafeArea.resolved(geo.safeAreaInsets, size: geo.size)
            let contentWidth = max(geo.size.width - 44, 240)
            let stageHeight = max(geo.size.height - safe.top - safe.bottom - 252, 260)

            playerStageContent(
                size: geo.size,
                safe: safe,
                isLandscape: isLandscape,
                contentWidth: contentWidth,
                stageHeight: stageHeight
            )
            .frame(width: geo.size.width, height: geo.size.height)
            .background {
                backdropView(size: geo.size)
            }
            .onAppear {
                if currentIsLandscape != isLandscape {
                    currentIsLandscape = isLandscape
                    if isLandscape && !isSpokenWordStage { scheduleLandscapeAutoHide() }
                }
            }
            .compatOnChange(of: isLandscape) { _, nowLandscape in
                currentIsLandscape = nowLandscape
                if nowLandscape && !isSpokenWordStage {
                    landscapeChromeVisible = true
                    scheduleLandscapeAutoHide()
                } else {
                    landscapeAutoHideTask?.cancel()
                    landscapeAutoHideTask = nil
                }
            }
        }
        .ignoresSafeArea()
        .statusBarHidden(hideSystemChrome)
        .compatPersistentSystemOverlaysHidden(hideSystemChrome )
        .environment(\.colorScheme, resolvedPlayerColorScheme)
        .preferredColorScheme(resolvedPlayerColorScheme)
        .compatToolbarHidden(true, forNavigationBar: true, forTabBar: false)
        .compatToolbarHidden(true, forNavigationBar: false, forTabBar: true)
        .enableInteractivePopBack()
    }

    @ViewBuilder
    private func playerStageContent(
        size: CGSize,
        safe: EdgeInsets,
        isLandscape: Bool,
        contentWidth: CGFloat,
        stageHeight: CGFloat
    ) -> some View {
        ZStack {
            if isSpokenWordStage {
                spokenWordStageContainer(size: size, safe: safe, isLandscape: isLandscape)
                    .transition(.opacity)
            } else if isLandscape {
                // TRUE IMMERSIVE EDGE-TO-EDGE LANDSCAPE FULLSCREEN STAGE
                landscapeStageContainer(size: size, safeInsets: safe)
                    .frame(width: size.width, height: size.height)
                    .transition(.opacity)
            } else if lyricsFull && isImmersiveFullScreen {
                immersiveFullScreenLyricsStage(size: size, safe: safe)
            } else {
                portraitPlayerStage(safe: safe, contentWidth: contentWidth, stageHeight: stageHeight)
            }
        }
    }

    @ViewBuilder
    private func immersiveFullScreenLyricsStage(size: CGSize, safe: EdgeInsets) -> some View {
        // MODE 2: Immersive Edge-to-Edge Full-Screen Lyrics — PRESERVES EXACT CHOSEN LYRIC EFFECT!
        let fsStyle = activeLyricEffect
        ZStack(alignment: .bottom) {
            if fsStyle == .centerSpotlight && lyricsAreSynced && !lines.isEmpty {
                AudioLiveObserverLeaf {
                    centerSpotlightLyricsStage(fullScreen: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { closeFullLyrics() }
                }
            } else {
                AudioLiveObserverLeaf {
                    dynamicLyricsList(
                        centered: fsStyle.isCenteredStyle,
                        fullScreenFlow: true,
                        viewportHeight: max(size.height - 16, 360),
                        displayStyle: fsStyle
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            if showFullScreenExitHint {
                Text("\(fsStyle.title)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(stageInk.opacity(0.88))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .meinePlayerGlassCapsule(tone: .pill, tint: isLightStageBackdrop ? .white : nil)
                    .padding(.bottom, max(safe.bottom, 18))
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, max(safe.top, 12))
        .padding(.bottom, max(safe.bottom, 8))
        .accessibilityAction(named: "Về trình phát nhạc") {
            closeFullLyrics()
        }
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
    }

    @ViewBuilder
    private func portraitPlayerStage(safe: EdgeInsets, contentWidth: CGFloat, stageHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            if lyricsFull {
                portraitLyricsPane
            } else {
                topChrome

                stageView(availableWidth: contentWidth, availableHeight: stageHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 10) {
                    timeline
                    transport
                    bottomChrome
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, max(safe.top, 12) + 6)
        .padding(.bottom, max(safe.bottom, 10))
        .transition(.opacity)
    }

    @ViewBuilder
    private var portraitLyricsPane: some View {
        // Interactive Kinetic Lyrics View (10 animated lyric effects + 1-tap Full-Screen preserving exact effect)
        let effectStyle = activeLyricEffect
        lyricsPinnedHeaderBar
            .padding(.bottom, 6)

        if let lyricTranslationError {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(app.theme.warningColor)
                Text(lyricTranslationError)
                    .font(.caption)
                    .foregroundStyle(stageInk)
                    .lineLimit(2)
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        self.lyricTranslationError = nil
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(stageSecondaryInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Đóng thông báo lỗi dịch")
            }
            .padding(.leading, 12)
            .padding(.trailing, 2)
            .padding(.vertical, 2)
            .meinePlayerGlass(
                in: RoundedRectangle(cornerRadius: 14, style: .continuous),
                cornerRadius: 14,
                tone: .hud,
                tint: isLightStageBackdrop ? .white : nil
            )
            .padding(.bottom, 6)
            .task(id: lyricTranslationError) {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    self.lyricTranslationError = nil
                }
            }
        }

        if effectStyle == .centerSpotlight && lyricsAreSynced && !lines.isEmpty {
            AudioLiveObserverLeaf {
                centerSpotlightLyricsStage(fullScreen: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            AudioLiveObserverLeaf {
                dynamicLyricsList(
                    centered: effectStyle.isCenteredStyle,
                    fullScreenFlow: false,
                    displayStyle: effectStyle
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }

        lyricsPinnedBottomBar
            .padding(.top, 8)
    }

    private var playerLifecycleCoreStage: some View {
        playerGeometryStage
            .onAppear {
                app.isAudioPlayerVisible = true
                boot()
            }
            .task { await playbackPollLoop() }
            .task(id: "\(backdropBlurCacheKey)|\(scenePhase == .active ? 1 : 0)") {
                await refreshPreblurredBackdropIfActive()
            }
            .compatOnChange(of: parsedLines) { _, _ in syncActiveLyricsToApp() }
            .compatOnChange(of: lyricSyncMode) { _, _ in
                applyAutoFormatLyricStyleIfEnabled()
                syncActiveLyricsToApp()
            }
            .compatOnChange(of: lyricFormat) { _, _ in
                applyAutoFormatLyricStyleIfEnabled()
                syncActiveLyricsToApp()
            }
            .compatOnChange(of: aiTranslatedLines) { _, _ in syncActiveLyricsToApp() }
            .compatOnChange(of: showAITranslation) { _, _ in syncActiveLyricsToApp() }
            .compatOnChange(of: lyricTimeOffset) { _, _ in syncActiveLyricsToApp() }
            .compatOnChange(of: resolvedMusicQuality) { _, _ in syncActiveLyricsToApp() }
            .compatOnChange(of: backdropLuminance) { _, _ in syncActiveLyricsToApp() }
            .fullScreenCover(isPresented: $showVisualizerFullScreen) {
                AudioLiveObserverLeaf {
                    AudioVisualizerFullScreenView(
                        trackTitle: embeddedTitle ?? current.title,
                        trackArtist: embeddedArtist ?? current.artist ?? current.subtitle,
                        artworkImage: displayedArtwork,
                        accentColors: meshColors,
                        isPlaying: engine.playing,
                        currentTime: engine.effectiveAudioSeconds + effectiveLyricTimeOffset,
                        trackDuration: engine.duration,
                        lyrics: app.isLyricsDisabled(forTrackID: current.id) ? [] : lines,
                        spectrumProvider: {
                            let snap = engine.stereoWaveformAndVU()
                            return snap.isLiveTap ? engine.fftSpectrum32() : []
                        },
                        waveformProvider: {
                            let snap = engine.stereoWaveformAndVU()
                            return snap.isLiveTap ? snap.left : []
                        },
                        preset: visualizerPresetBinding,
                        palette: visualizerPaletteBinding,
                        onPrevious: { skip(-1) },
                        onTogglePlay: {
                            engine.toggle()
                            updateNowPlaying()
                        },
                        onNext: { skip(1) },
                        onDismiss: {
                            showVisualizerFullScreen = false
                        }
                    )
                }
                .onAppear {
                    engine.isVisualizerActive = true
                }
                .onDisappear {
                    engine.isVisualizerActive = false
                }
            }
    }

    private var playerObserversAttachedStage: some View {
        playerLifecycleCoreStage
            .compatOnChange(of: app.activeAudioItem?.id) { _, newID in
                guard let newID, newID != current.id else { return }
                if let idx = queueEntries.firstIndex(where: { $0.item.id == newID }) {
                    queueIndex = idx
                    loadArtworkAndColors(for: current)
                    loadLyricsAndMetadata(for: current)
                    updateNowPlaying()
                }
            }
            .compatOnChange(of: scenePhase) { _, phase in
                if phase == .background || phase == .inactive {
                    app.syncHomeScreenWidgets(forceImmediate: true)
                    persist()
                }
            }
            .compatOnChange(of: engine.playing) { _, nowPlaying in
                if !nowPlaying { vinylClock.pause() }
                app.syncHomeScreenWidgets(forceImmediate: true)
            }
            .compatOnChange(of: customCoverItem) { _, picked in
                handlePickedCustomCover(picked)
            }
            .compatOnChange(of: customBackdropItem) { _, picked in
                handlePickedCustomBackdrop(picked)
            }
            .compatOnChange(of: shareCustomPhotoItem) { _, picked in
                handlePickedSharePhoto(picked)
            }
            .compatOnChange(of: app.audioQueueRefreshVersion) { _, _ in
                syncRefreshedQueueEntries()
            }
            .compatOnChange(of: engine.duration) { _, newDur in
                guard newDur > 15,
                      engine.loadedItemID == current.id,
                      !isSpokenWordStage,
                      !userPinnedLyricOptionForTrack,
                      !(selectedLyricOptionID?.hasPrefix("import:") ?? false) else { return }
                let metaDur = current.duration ?? 0
                let refDur = lastValidatedLyricsDuration > 15 ? lastValidatedLyricsDuration : metaDur
                let durationShifted = refDur <= 15 || abs(newDur - refDur) > 4.0
                guard durationShifted else { return }
                lastValidatedLyricsDuration = newDur
                let incompatible = !parsedLines.isEmpty && !LyricParser.isTimingCompatible(
                    lines: parsedLines,
                    syncMode: lyricSyncMode,
                    trackDuration: newDur
                )
                if incompatible {
                    parsedLines = []
                    trackedActiveLineIndex = -1
                    loadLyricsAndMetadata(for: current)
                } else if parsedLines.isEmpty && !loadingLyrics && !isSearchingAllLyricsAPIs {
                    loadLyricsAndMetadata(for: current)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: MeineNetworkRoutingManager.didChangeNotification)) { _ in
                guard !isSpokenWordStage else { return }
                MeineNativeMusicEngine.LyricsEndpointCircuitBreaker.shared.resetAll()
                if parsedLines.isEmpty && !loadingLyrics && !isSearchingAllLyricsAPIs {
                    loadLyricsAndMetadata(for: current)
                }
            }
    }

    private func refreshPreblurredBackdropIfActive() async {
        let key = backdropBlurCacheKey
        let radius = effectiveBackdropBlurRadius
        guard radius >= 0.5, let sourceImage = displayedBackdropImage else {
            preblurredBackdrop = nil
            preblurredBackdropKey = ""
            return
        }
        if let hit = AudioBlurredBackdropCache.shared.cached(for: key) {
            preblurredBackdrop = hit
            preblurredBackdropKey = key
            return
        }
        // Never submit GPU Metal CIContext blur work while backgrounded (prevents iOS PiP background GPU crash!)
        guard scenePhase == .active else { return }
        let blurred = await Task.detached(priority: .userInitiated) {
            AudioBlurredBackdropCache.shared.blur(sourceImage, radius: radius, key: key)
        }.value
        guard !Task.isCancelled, backdropBlurCacheKey == key else { return }
        preblurredBackdrop = blurred
        preblurredBackdropKey = key
    }

    private func handlePickedCustomCover(_ picked: CompatPhotosPickerItem?) {
        guard let picked else { return }
        customCoverItem = nil
        let trackID = current.id
        let fallbackSeed = current.title
        Task {
            guard let data = try? await picked.loadTransferable(type: Data.self) else { return }
            let processed = await Task.detached(priority: .userInitiated) { () -> (UIImage, [Color], Double)? in
                guard let res = Self.downsampleImageData(data, maxPixelSize: 1024, quality: 0.88) else {
                    return nil
                }
                PlayerCustomArtStore.saveCoverData(res.jpegData, for: trackID)
                let pal = ArtworkColorExtractor.palette(from: res.image, fallbackSeed: fallbackSeed)
                let lum = ArtworkColorExtractor.averageLuminance(of: res.image)
                return (res.image, pal, lum)
            }.value
            guard let (img, pal, lum) = processed, current.id == trackID else { return }
            customCoverImage = img
            app.activeAudioArtwork = img
            if customBackdropImage == nil {
                meshColors = pal
                backdropLuminance = lum
            }
            updateNowPlaying()
            app.showHUD("Đã đổi ảnh bìa bài hát")
        }
    }

    private func handlePickedCustomBackdrop(_ picked: CompatPhotosPickerItem?) {
        guard let picked else { return }
        customBackdropItem = nil
        let trackID = current.id
        let applyGlobal = customBackdropGlobal
        let fallbackSeed = current.title
        Task {
            guard let data = try? await picked.loadTransferable(type: Data.self) else { return }
            let processed = await Task.detached(priority: .userInitiated) { () -> (UIImage, [Color], Double)? in
                guard let res = Self.downsampleImageData(data, maxPixelSize: 1600, quality: 0.88) else {
                    return nil
                }
                if applyGlobal {
                    PlayerCustomArtStore.saveBackdropData(res.jpegData)
                } else {
                    PlayerCustomArtStore.saveTrackBackdropData(res.jpegData, for: trackID)
                }
                let pal = ArtworkColorExtractor.palette(from: res.image, fallbackSeed: fallbackSeed)
                let lum = ArtworkColorExtractor.averageLuminance(of: res.image)
                return (res.image, pal, lum)
            }.value
            guard let (img, pal, lum) = processed, current.id == trackID else { return }
            customBackdropImage = img
            backdropMode = .blurredArtwork
            app.audioBackdropMode = .blurredArtwork
            meshColors = pal
            backdropLuminance = lum
            app.persistSoon()
            app.showHUD(applyGlobal ? "Đã đổi ảnh nền chung cho trình phát" : "Đã đổi ảnh nền riêng cho bài hát")
        }
    }

    private func handlePickedSharePhoto(_ picked: CompatPhotosPickerItem?) {
        guard let picked else { return }
        shareCustomPhotoItem = nil
        Task {
            guard let data = try? await picked.loadTransferable(type: Data.self) else { return }
            let processed = await Task.detached(priority: .userInitiated) {
                Self.downsampleImageData(data, maxPixelSize: 1440, quality: 0.90)?.image
            }.value
            guard let img = processed else { return }
            shareCustomPhoto = img
            shareBackdropSource = .customPhoto
        }
    }

    private func syncRefreshedQueueEntries() {
        guard !app.activeAudioQueueEntries.isEmpty else { return }
        let byID = Dictionary(app.activeAudioQueueEntries.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        var updated = queueEntries
        var changed = false
        for i in updated.indices {
            if let fresh = byID[updated[i].id], fresh.item.streamURL != updated[i].item.streamURL {
                updated[i] = fresh
                changed = true
            }
        }
        if changed {
            queueEntries = updated
        }
    }

    private func handlePlayerDisappear() {
        playTask?.cancel()
        artworkTask?.cancel()
        metadataTask?.cancel()
        lyricOptionLoadTask?.cancel()
        // Keep active current-track caching/prefetch/DSP upgrade tasks running on AppModel when minimizing to mini-player!
        automixPrepTask?.cancel()
        lyricTranslationTask?.cancel()
        aiDemucsTask?.cancel()
        aiDemucsTask = nil
        aiDemucsSeparating = false
        fullScreenHintTask?.cancel()
        landscapeAutoHideTask?.cancel()
        landscapeAutoHideTask = nil
        if isLandscapeLocked {
            isLandscapeLocked = false
            requestPlayerOrientation(.all)
        }
        translatingLyrics = false
        if !showVisualizerFullScreen {
            engine.isVisualizerActive = false
        }
        if app.activeAudioDSPCacheTask == nil {
            engine.preparingLocalDSP = false
        }
        app.isAudioPlayerVisible = false
        persist()
    }

    @ViewBuilder
    private var playbackErrorBannerOverlay: some View {
        if let errMsg = engine.lastPlaybackErrorMessage,
           GoogleDriveAuthSession.isGoogleDriveQuotaOrAuthError(errMsg),
           let rawStream = current.streamURL,
           let streamURL = MediaLocator.url(for: rawStream),
           DrivePublicResolver.extractFileID(from: streamURL) != nil {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .font(.subheadline)
                    Text(errMsg)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(3)
                    Spacer(minLength: 4)
                    Button {
                        engine.lastPlaybackErrorMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 8) {
                    Button {
                        HapticTap.light()
                        activeModal = .googleDriveAuth
                    } label: {
                        Label(
                            GoogleDriveAuthSession.shared.hasSignedInSession ? "Đổi tài khoản Google" : "Đăng nhập Google",
                            systemImage: "person.crop.circle.badge.checkmark"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.accentColor, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        HapticTap.light()
                        engine.stop()
                        activeModal = .googleDrivePreview
                    } label: {
                        Label("Mở Drive", systemImage: "play.rectangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.white.opacity(0.20), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        HapticTap.light()
                        engine.lastPlaybackErrorMessage = nil
                        playCurrent(seek: max(0, engine.seconds))
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(.white.opacity(0.20), in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.black.opacity(0.78))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(.white.opacity(0.24), lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.top, 56)
            .transition(.move(edge: .top).combined(with: .opacity))
        } else if let errMsg = engine.lastPlaybackErrorMessage, !errMsg.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.subheadline)
                    Text(errMsg)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(3)
                    Spacer(minLength: 4)
                    Button {
                        engine.lastPlaybackErrorMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Đóng thông báo lỗi")
                }
                HStack(spacing: 8) {
                    Button {
                        HapticTap.light()
                        engine.lastPlaybackErrorMessage = nil
                        playCurrent(seek: max(0, engine.seconds))
                    } label: {
                        Label("Thử phát lại", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(app.theme.filledAccentColor, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.black.opacity(0.80))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(.white.opacity(0.24), lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.top, 56)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func modalSheetContent(for modal: AudioPlayerModal) -> AnyView {
        switch modal {
        case .audioMode:
            return AnyView(
                DrawerChrome { audioModeDrawer }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .eq:
            return AnyView(
                DrawerChrome { eqDrawer }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .style:
            return AnyView(
                DrawerChrome { styleDrawer }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
                    .compatPresentationBackgroundInteractionMedium()
            )
        case .lyricsSettings:
            return AnyView(
                DrawerChrome { lyricsSettingsDrawer }
                    .onAppear {
                        if availableLyricOptions.count <= 1,
                           !isSearchingAllLyricsAPIs,
                           !isSpokenWordStage,
                           lastAutoSearchedLyricsTrackID != current.id {
                            lastAutoSearchedLyricsTrackID = current.id
                            searchAllLyricsAPIsForCurrentTrack(customQuery: nil, silent: true)
                        }
                    }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
                    .compatPresentationBackgroundInteractionMedium()
            )
        case .lyricColor:
            return AnyView(
                DrawerChrome { lyricEffectColorDrawer }
                    .compatPresentationDetents([.height(270), .medium])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
                    .compatPresentationBackgroundInteractionMedium()
            )
        case .sleep:
            return AnyView(
                DrawerChrome { sleepDrawer }
                    .compatPresentationDetents([.medium])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .share:
            return AnyView(shareCardSheet)
        case .mixStudio:
            return AnyView(
                AudioMixStudioSheet(
                    currentTrack: current,
                    engine: engine,
                    spatialMode: $spatialMode,
                    speedPreset: $speedPreset,
                    vibeMode: $vibeMode,
                    ambientLayer: $ambientLayer,
                    ambientLevel: $ambientLevel,
                    bassBoost: $bassBoost,
                    bands: bands
                ) {
                    applyAllDSPAndUpgradeIfNeeded()
                }
            )
        case .lyricImport:
            return AnyView(
                MultiDocumentPicker(contentTypes: [.plainText, .xml, .data, .item]) { urls in
                    importUserLyricFiles(urls)
                }
            )
        case .addToPlaylist:
            return AnyView(AddToPlaylistSheet(sourceID: currentSourceID, item: current))
        case .googleDriveAuth:
            return AnyView(
                GoogleDriveSignInSheet {
                    Task { @MainActor in
                        engine.lastPlaybackErrorMessage = nil
                        await DrivePublicResolver.invalidateAllCachedDirectURLs()
                        if let raw = current.streamURL, let u = MediaLocator.url(for: raw) {
                            CloudMediaChunkBuffer.shared.invalidate(for: u)
                            LocalMediaHeaderProxy.shared.evictDriveCaches(for: u)
                        }
                        playCurrent(seek: max(0, engine.seconds))
                    }
                }
            )
        case .googleDrivePreview:
            let rawStr = current.streamURL ?? ""
            let fid = MediaLocator.url(for: rawStr).flatMap { DrivePublicResolver.extractFileID(from: $0) } ?? ""
            let rk = DrivePublicResolver.resourceKey(from: rawStr)
            return AnyView(GoogleDrivePreviewPlayerSheet(fileID: fid, resourceKey: rk, title: current.title))
        case .widgetStudio:
            return AnyView(MusicWidgetStudioSheet(editingWidget: app.activeHomeMusicWidget()))
        case .spokenSpeed:
            return AnyView(spokenSpeedSheet)
        case .spokenVoiceFX:
            return AnyView(spokenVoiceFXSheet)
        case .spokenChaptersBookmarks:
            return AnyView(spokenChaptersBookmarksSheet)
        case .offlineMediaConverter:
            return AnyView(
                CompatNavigationStack {
                    OfflineMediaConverterView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Đóng") { activeModal = nil }
                            }
                        }
                }
                .compatPresentationDetents([.large])
                .compatPresentationDragIndicator(.visible)
                .meineSheetPresentation()
            )
        case .lyricsEditor:
            return AnyView(
                LyricsEditorSheet(
                    trackTitle: embeddedTitle ?? current.title,
                    trackArtist: embeddedArtist ?? current.artist ?? current.subtitle,
                    trackID: lyricsPersistenceTrackID(for: current, sourceID: currentSourceID),
                    localAudioURL: resolvedLocalAudioFileURL(for: current, sourceID: currentSourceID),
                    initialText: currentEditableLyricsRawText,
                    embeddedInNavigationStack: false,
                    currentTimeProvider: { engine.currentLiveSeconds(at: Date()) },
                    onApplyLyrics: { rawText, parsed in
                        applyEditedLyrics(rawText: rawText, parsed: parsed)
                    }
                )
            )
        }
    }

    private func glossExplanationSheet(_ gloss: LyricGlossSheetItem) -> some View {
        CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(gloss.line)
                        .font(.headline)
                        .foregroundStyle(app.theme.inkColor)
                    Divider()
                    Text(gloss.explanation)
                        .font(.body)
                        .foregroundStyle(app.theme.inkColor.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
            }
            .navigationTitle("Giải thích & Dịch nghĩa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { glossSheetText = nil }
                }
            }
        }
        .compatPresentationDetents([.medium])
        .compatPresentationDragIndicator(.visible)
        .meineSheetPresentation()
    }

    private func flushPendingModal() {
        guard let next = pendingModal else { return }
        pendingModal = nil
        activeModal = next
    }

    private func transitionModal(to next: AudioPlayerModal) {
        if activeModal == nil {
            activeModal = next
        } else {
            pendingModal = next
            activeModal = nil
        }
    }

    private func openLyricsEditor() {
        transitionModal(to: .lyricsEditor)
    }

    private func playbackPollLoop() async {
        while !Task.isCancelled {
            let now = Date()
            let spoken = isSpokenWordStage
            let effectiveCrossfade = (spoken || app.audioAutomixEnabled || engine.isAutomixing) ? 0 : crossfade
            engine.tick(date: now, crossfade: effectiveCrossfade, replayGain: spoken ? false : replayGainEnabled)
            engine.syncAutomixState()
            if !spoken {
                syncTrackedActiveLine()
            } else if !embeddedChapters.isEmpty {
                syncTrackedActiveChapter()
            }
            if now.timeIntervalSince(pollClock.lastSleepTick) >= 0.25 {
                pollClock.lastSleepTick = now
                applySleep(now: now)
                let nextSleep = computeSleepLeft(now: now)
                if nextSleep != sleepLeftText {
                    sleepLeftText = nextSleep
                }
            }
            if engine.needsAutoFallbackUpgrade && app.activeAudioDSPCacheTask == nil {
                triggerLocalDSPFallbackUpgrade()
            }

            // F3: A–B Phrase Loop wraps cleanly and suspends Automix while active
            if let loop = lyricLoopRange {
                if engine.playing && engine.effectiveAudioSeconds >= loop.end - 0.08 {
                    engine.seek(to: loop.start)
                }
            }

            // DJ Automix, equal-power crossfade, and gapless orchestration (strictly disabled in Spoken-Word mode!)
            let automixDone = engine.consumeAutomixCompleted()
            if automixDone.completed {
                let plannedIdx = app.activeAutomixNextIndex
                app.activeAutomixNextIndex = nil
                automixArmedTrackID = nil
                if !spoken && lyricLoopRange == nil && repeatMode != .one && !app.sleepTimer.endOfTrack,
                   let nextIdx = plannedIdx ?? nextIndex(forward: true),
                   queueEntries.indices.contains(nextIdx) {
                    if automixDone.promoted {
                        completePromotedAutomixAdvance(to: nextIdx)
                    } else {
                        queueIndex = nextIdx
                        playCurrent(seek: max(0, automixDone.elapsedSeconds))
                    }
                } else if automixDone.promoted, let plannedIdx, queueEntries.indices.contains(plannedIdx) {
                    completePromotedAutomixAdvance(to: plannedIdx)
                    if app.sleepTimer.endOfTrack {
                        engine.pause()
                        app.sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
                        persist()
                    }
                } else {
                    engine.cancelAutomix()
                }
            } else if !spoken && lyricLoopRange == nil && repeatMode != .one && !app.sleepTimer.endOfTrack && engine.playing && !engine.isAutomixing && automixArmedTrackID != current.id {
                let isDJAutomix = app.audioAutomixEnabled
                let isCrossfade = !isDJAutomix && crossfade > 0.1
                let isGapless = !isDJAutomix && !isCrossfade && gaplessEnabled
                let mixDur: Double
                if isDJAutomix {
                    mixDur = min(max(3.5, app.audioAutomixDuration), max(3.5, engine.duration * 0.25))
                } else if isCrossfade {
                    mixDur = min(crossfade, max(0.5, engine.duration * 0.25))
                } else if isGapless {
                    mixDur = 0.08
                } else {
                    mixDur = 0
                }
                if mixDur > 0 {
                    let minTrackDur = isDJAutomix ? 18.0 : (isCrossfade ? 10.0 : 4.0)
                    let preArmLead = isDJAutomix ? max(mixDur + 14.0, 20.0) : (isCrossfade ? max(mixDur + 12.0, 16.0) : 6.0)
                    let remaining = engine.duration - engine.seconds
                    if engine.duration > minTrackDur && remaining <= preArmLead && remaining > 0.12 {
                        triggerAutomixIntoNextTrack(
                            duration: mixDur,
                            isDJAutomix: isDJAutomix,
                            isCrossfade: isCrossfade
                        )
                    }
                }
            }

            if engine.shouldAdvance {
                engine.shouldAdvance = false
                advance(automatic: true)
            }
            if now.timeIntervalSince(pollClock.lastSaved) >= ResumePolicy.autosaveInterval {
                persist()
                pollClock.lastSaved = now
            }
            let sleepNanos: UInt64 = {
                if scenePhase == .background {
                    return 1_200_000_000
                }
                if !(engine.playing || engine.isBuffering || scrubState.isScrubbing) {
                    return 850_000_000
                }
                let thermalTier = ThermalGovernor.shared.tier
                if (lyricsFull || showHalfLyrics || showVisualizerFullScreen) && engine.playing && lyricsAreSynced {
                    switch thermalTier {
                    case .nominal: return 50_000_000
                    case .moderate: return 80_000_000
                    case .throttled: return 140_000_000
                    case .critical: return 220_000_000
                    }
                }
                if engine.playing && lyricsAreSynced {
                    switch thermalTier {
                    case .nominal: return 95_000_000
                    case .moderate: return 130_000_000
                    case .throttled, .critical: return 220_000_000
                    }
                }
                switch thermalTier {
                case .nominal, .moderate: return 180_000_000
                case .throttled, .critical: return 280_000_000
                }
            }()
            try? await Task.sleep(nanoseconds: sleepNanos)
        }
    }

    // MARK: - Derived Properties

    private var current: CatalogItem {
        guard queueEntries.indices.contains(queueIndex) else { return item }
        return queueEntries[queueIndex].item
    }

    private var lines: [LyricLine] { parsedLines }

    private var activeLine: Int {
        guard lyricsAreSynced else { return -1 }
        return trackedActiveLineIndex
    }

    private func syncTrackedActiveLine(at pos: Double? = nil) {
        let next: Int
        if lyricsAreSynced && !parsedLines.isEmpty && !app.isLyricsDisabled(forTrackID: current.id) {
            let liveClock = pos ?? scrubState.previewSeconds ?? engine.currentLiveSeconds(at: Date())
            let livePos = liveClock + effectiveLyricTimeOffset
            next = LyricParser.activeLineIndex(in: parsedLines, at: livePos)
        } else {
            next = -1
        }
        if trackedActiveLineIndex != next {
            trackedActiveLineIndex = next
        }
    }

    private var currentLyricText: String? {
        guard lyricsAreSynced, activeLine >= 0, lines.indices.contains(activeLine) else { return nil }
        return lines[activeLine].text
    }

    private var nextLyricText: String? {
        guard lyricsAreSynced else { return nil }
        let nxt = activeLine + 1
        guard nxt >= 0, lines.indices.contains(nxt) else { return nil }
        return lines[nxt].text
    }

    private var unsyncedLyricPreview: String? {
        guard !lyricsAreSynced, !lines.isEmpty else { return nil }
        return lines.prefix(2).map(\.text).joined(separator: "\n")
    }

    private var playbackProgress: Double {
        let dur = max(engine.duration, 1.0)
        return min(max((scrubState.previewSeconds ?? engine.effectiveAudioSeconds) / dur, 0), 1)
    }

    private var stageInk: Color {
        if backdropMode == .solidHSB || backdropMode == .metallicSilk {
            return app.theme.hsbInkColor
        }
        return Color(hex: "#F5F5F7")
    }

    private var stageSecondaryInk: Color {
        stageInk.opacity(0.76)
    }

    /// Optimal contrasting ink rendered ON TOP of `stageInk` filled surfaces (Play/Pause button, active lyric chips, active vibe pills).
    private var stageInverseInk: Color {
        if backdropMode == .solidHSB || backdropMode == .metallicSilk {
            return app.theme.isDarkHSBCanvas ? Color(hex: "#0D131A") : Color(hex: "#F5F5F7")
        }
        return Color(hex: "#0D131A")
    }

    // MARK: - 6 Authored Landscape Music & Lyrics-Video Templates

    private var activeLyricLineModel: LyricLine? {
        guard !lines.isEmpty else { return nil }
        let idx = min(max(activeLine, 0), lines.count - 1)
        return lines[idx]
    }

    private var nextLyricLineModel: LyricLine? {
        guard !lines.isEmpty else { return nil }
        let idx = min(max(activeLine, 0), lines.count - 1) + 1
        return lines.indices.contains(idx) ? lines[idx] : nil
    }

    private func translationText(for line: LyricLine?) -> String? {
        guard showAITranslation, let line else { return nil }
        if let ai = aiTranslatedLines[line.id]?.trimmingCharacters(in: .whitespacesAndNewlines), !ai.isEmpty { return ai }
        if let embedded = line.translation?.trimmingCharacters(in: .whitespacesAndNewlines), !embedded.isEmpty { return embedded }
        let parts = line.text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return parts.count >= 2 ? parts.dropFirst().joined(separator: " ") : nil
    }

    private func primaryLyricText(for line: LyricLine) -> String {
        line.text.components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? line.text
    }

    private func requestPlayerOrientation(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.compatRequestOrientation(mask)
    }

    private func toggleLandscapeRotation(toLandscape: Bool) {
        HapticTap.light()
        if toLandscape {
            isLandscapeLocked = true
            requestPlayerOrientation(.landscapeRight)
        } else {
            isLandscapeLocked = false
            requestPlayerOrientation(.portrait)
            // Release lock shortly after rotation settles so physical rotation still works naturally
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 650_000_000)
                if !isLandscapeLocked {
                    requestPlayerOrientation(.all)
                }
            }
        }
    }

    private func scheduleLandscapeAutoHide() {
        landscapeAutoHideTask?.cancel()
        landscapeAutoHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            guard currentIsLandscape, !showQueue, !scrubState.isScrubbing, activeModal == nil else { return }
            withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeInOut(duration: 0.28)) {
                landscapeChromeVisible = false
            }
        }
    }

    private func revealLandscapeChromeTemporarily() {
        if !landscapeChromeVisible {
            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                landscapeChromeVisible = true
            }
        }
        scheduleLandscapeAutoHide()
    }

    private func toggleLandscapeChrome() {
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
            landscapeChromeVisible.toggle()
        }
        if landscapeChromeVisible {
            scheduleLandscapeAutoHide()
        } else {
            landscapeAutoHideTask?.cancel()
            landscapeAutoHideTask = nil
        }
    }

    @ViewBuilder
    private func landscapeStageContainer(size: CGSize, safeInsets: EdgeInsets) -> some View {
        let sideInset = max(max(safeInsets.leading, safeInsets.trailing), 18)
        let topInset = max(safeInsets.top, 14)
        let bottomInset = max(safeInsets.bottom, 12)
        let showHUD = landscapeChromeVisible || showQueue || scrubState.isScrubbing

        ZStack {
            // LAYER 0: 100% Full-Bleed Edge-to-Edge Stage across ALL 6 Landscape Templates
            Group {
                switch landscapeTemplate {
                case .splitStudio:
                    landscapeSplitStudio(size: size, sideInset: sideInset, topInset: topInset, bottomInset: bottomInset)
                case .lyricVideoCinema:
                    landscapeLyricVideoCinema(size: size, sideInset: sideInset, topInset: topInset, bottomInset: bottomInset)
                case .standByVinyl:
                    landscapeStandByVinyl(size: size, sideInset: sideInset, topInset: topInset, bottomInset: bottomInset)
                case .cassetteDeckHiFi:
                    landscapeCassetteDeckHiFi(size: size, sideInset: sideInset, topInset: topInset, bottomInset: bottomInset)
                case .magazinePoster:
                    landscapeMagazinePoster(size: size, sideInset: sideInset, topInset: topInset, bottomInset: bottomInset)
                case .minimalFocus:
                    landscapeMinimalFocus(size: size, sideInset: sideInset, topInset: topInset, bottomInset: bottomInset)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .onTapGesture {
                toggleLandscapeChrome()
            }

            // LAYER 1: Ultra-thin glowing progress hairline when HUD is tucked away
            if !showHUD {
                AudioLandscapeProgressHairline(
                    engine: engine,
                    scrubState: scrubState,
                    accent: lyricHighlightAccent,
                    stageInk: stageInk,
                    sideInset: sideInset,
                    bottomPadding: max(safeInsets.bottom * 0.55, 8)
                )
            }

            // LAYER 2: Auto-Hiding Floating Fullscreen Glass HUD (Top Header + Bottom Unified Dock)
            if showHUD {
                VStack(spacing: 0) {
                    landscapeTopBar
                        .padding(.horizontal, sideInset)
                        .padding(.top, topInset)
                        .padding(.bottom, 16)
                        .background(
                            LinearGradient(
                                colors: [Color.black.opacity(0.46), Color.black.opacity(0.16), .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .allowsHitTesting(false)
                        )

                    Spacer(minLength: 0)

                    landscapeFloatingBottomDock(maxWidth: min(size.width - sideInset * 2, 680))
                        .padding(.horizontal, sideInset)
                        .padding(.top, 14)
                        .padding(.bottom, bottomInset)
                        .background(
                            LinearGradient(
                                colors: [.clear, Color.black.opacity(0.18), Color.black.opacity(0.50)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .allowsHitTesting(false)
                        )
                }
                .frame(width: size.width, height: size.height)
                .transition(.opacity)
            }
        }
        .compatOnChange(of: showQueue) { _, isShowing in
            if isShowing {
                landscapeAutoHideTask?.cancel()
                landscapeChromeVisible = true
            } else if currentIsLandscape {
                scheduleLandscapeAutoHide()
            }
        }
        .compatOnChange(of: activeModal) { _, modal in
            if modal == nil, currentIsLandscape, landscapeChromeVisible {
                scheduleLandscapeAutoHide()
            }
        }
    }

    private var landscapeTopBar: some View {
        let glassTint: Color? = isLightStageBackdrop ? .white : nil
        return HStack(spacing: 10) {
            Button {
                HapticTap.light()
                persist()
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(stageInk)
                    .frame(width: 44, height: 44)
                    .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: glassTint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thu gọn trình phát")

            Button {
                toggleLandscapeRotation(toLandscape: false)
            } label: {
                Image(systemName: "rectangle.portrait.rotate")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(stageInk)
                    .frame(width: 44, height: 44)
                    .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: glassTint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Xoay dọc lại")

            // Compact Template Switcher Menu (zero bulky pill strip!)
            Menu {
                Section("Mẫu toàn màn hình ngang") {
                    ForEach(AudioLandscapeTemplate.allCases) { tpl in
                        Button {
                            HapticTap.selection()
                            landscapeTemplate = tpl
                            app.audioLandscapeTemplate = tpl
                            app.persistSoon()
                            scheduleLandscapeAutoHide()
                        } label: {
                            if landscapeTemplate == tpl {
                                Label(tpl.title, systemImage: "checkmark")
                            } else {
                                Label(tpl.title, systemImage: tpl.symbol)
                            }
                        }
                    }
                }
                Divider()
                Button {
                    HapticTap.light()
                    showVisualizerFullScreen = true
                } label: {
                    Label("Hiệu ứng sóng nhạc (\(AudioVisualizerPreset.allCases.count))", systemImage: "waveform.path.ecg")
                }
                Button {
                    activeModal = .lyricsSettings
                } label: {
                    Label("Hiệu ứng & cỡ chữ lời bài hát", systemImage: "textformat.size")
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: landscapeTemplate.symbol)
                        .font(.caption.weight(.semibold))
                    Text(landscapeTemplate.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .opacity(0.75)
                }
                .foregroundStyle(stageInk)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .meinePlayerGlassCapsule(tone: .pill, interactive: true, tint: glassTint)
            }
            .accessibilityLabel("Đổi mẫu phát toàn màn hình ngang")

            Spacer(minLength: 6)

            Button {
                HapticTap.light()
                showVisualizerFullScreen = true
            } label: {
                Image(systemName: "waveform.path.ecg")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(stageInk)
                    .frame(width: 44, height: 44)
                    .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: glassTint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hiệu ứng sóng nhạc (\(AudioVisualizerPreset.allCases.count))")

            Button {
                HapticTap.light()
                sharePicks = lines.isEmpty ? [] : [max(0, activeLine)]
                activeModal = .share
            } label: {
                Image(systemName: "text.quote")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(stageInk)
                    .frame(width: 44, height: 44)
                    .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: glassTint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Chia sẻ thiệp lời bài hát")

            Button {
                HapticTap.light()
                activeModal = .style
            } label: {
                Image(systemName: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(stageInk)
                    .frame(width: 44, height: 44)
                    .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: glassTint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tuỳ chỉnh bìa, nền và mẫu phát")
        }
    }

    private func landscapeFloatingBottomDock(maxWidth: CGFloat) -> some View {
        let hasDSP = spatialMode != .normal || vibeMode != .none || app.audioAutomixEnabled || bassBoost > 0.5 || bands.contains(where: { abs($0) > 0.5 })
        let aiActive = !aiTranslatedLines.isEmpty && showAITranslation

        return VStack(spacing: 6) {
            timeline

            HStack(spacing: 12) {
                // Left utility actions
                HStack(spacing: 6) {
                    landscapeHUDIconButton(
                        symbol: "quote.bubble.fill",
                        label: "Lời bài hát",
                        hasDot: !lines.isEmpty,
                        isSelected: false
                    ) {
                        if lines.isEmpty {
                            activeModal = .lyricImport
                        } else {
                            activeModal = .lyricsSettings
                        }
                    }

                    landscapeHUDIconButton(
                        symbol: "waveform.circle.fill",
                        label: activeDSPBadgeText ?? "Chế độ âm thanh",
                        hasDot: hasDSP,
                        isSelected: hasDSP
                    ) {
                        activeModal = .audioMode
                    }
                }

                Spacer(minLength: 4)

                // Center Transport Cluster
                landscapeCompactTransportRow

                Spacer(minLength: 4)

                // Right utility actions
                HStack(spacing: 6) {
                    landscapeHUDIconButton(
                        symbol: "sparkles",
                        label: "Dịch AI",
                        hasDot: false,
                        isSelected: aiActive
                    ) {
                        if !aiTranslatedLines.isEmpty {
                            showAITranslation.toggle()
                        } else {
                            translateCurrentLyricsWithAI(force: false)
                        }
                        scheduleLandscapeAutoHide()
                    }

                    landscapeHUDIconButton(
                        symbol: "list.bullet",
                        label: "Hàng đợi",
                        hasDot: false,
                        isSelected: showQueue
                    ) {
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                            showQueue.toggle()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: maxWidth)
        .meinePlayerGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous), cornerRadius: 24, tone: .hud)
    }

    private func landscapeHUDIconButton(
        symbol: String,
        label: String,
        hasDot: Bool,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            HapticTap.light()
            action()
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? stageAccent : stageInk.opacity(0.90))
                    .frame(width: 40, height: 40)
                    .background(
                        isSelected ? stageAccent.opacity(0.22) : stageInk.opacity(0.10),
                        in: Circle()
                    )
                    .overlay(
                        Circle().strokeBorder(
                            isSelected ? stageAccent.opacity(0.65) : stageInk.opacity(0.14),
                            lineWidth: isSelected ? 1.0 : 0.6
                        )
                    )
                if hasDot && !isSelected {
                    Circle()
                        .fill(stageAccent)
                        .frame(width: 6, height: 6)
                        .offset(x: -5, y: 6)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var landscapeCompactTransportRow: some View {
        HStack(spacing: 14) {
            Button {
                HapticTap.light()
                skip(-1)
                scheduleLandscapeAutoHide()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(stageInk)
                    .frame(width: 42, height: 42)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bài trước")

            Button {
                HapticTap.medium()
                engine.toggle()
                updateNowPlaying()
                scheduleLandscapeAutoHide()
            } label: {
                Image(systemName: engine.playing ? "pause.fill" : "play.fill")
                    .font(.title3.weight(.bold))
                    .compatContentTransitionSymbolReplace()
                    .offset(x: engine.playing ? 0 : 1.5)
                    .foregroundStyle(stageInverseInk)
                    .frame(width: 48, height: 48)
                    .background(stageInk, in: app.theme.uiTemplate.playOrbShape())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(engine.playing ? "Tạm dừng" : "Phát")

            Button {
                HapticTap.light()
                skip(1)
                scheduleLandscapeAutoHide()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(stageInk)
                    .frame(width: 42, height: 42)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bài tiếp")
        }
    }

    /// Landscape Template 1: Fullscreen 2-Column Apple Music Studio (Big Cover & Track Info Left · Edge-to-Edge Live Lyrics Right)
    private func landscapeSplitStudio(size: CGSize, sideInset: CGFloat, topInset: CGFloat, bottomInset: CGFloat) -> some View {
        let artSide = min(max(size.height * 0.56, 132), min(size.width * 0.28, 250))
        let inlineStyle = activeLyricEffect

        return HStack(spacing: 28) {
            VStack(spacing: 14) {
                Spacer(minLength: 0)
                PlayerCoverArtView(
                    artwork: displayedArtwork,
                    fallbackSymbol: current.symbol,
                    palette: meshColors,
                    size: artSide,
                    cornerRadius: (playerTemplate == .vinyl || playerTemplate == .cdCrystal) ? artSide / 2 : 22
                )
                .overlay(
                    RoundedRectangle(
                        cornerRadius: (playerTemplate == .vinyl || playerTemplate == .cdCrystal) ? artSide / 2 : 22,
                        style: .continuous
                    )
                    .strokeBorder(stageInk.opacity(0.16), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.36), radius: 18, y: 8)

                VStack(spacing: 4) {
                    Text(embeddedTitle ?? current.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(stageInk)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    Text(embeddedArtist ?? current.artist ?? current.subtitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(stageSecondaryInk)
                        .lineLimit(1)
                    if let status = playbackStatusText ?? activeDSPBadgeText {
                        Text(status)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(lyricHighlightAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(lyricHighlightAccent.opacity(0.14), in: Capsule())
                            .padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: max(artSide + 24, size.width * 0.33))

            Group {
                if showQueue {
                    queuePanel
                        .padding(.vertical, max(topInset + 38, 48))
                } else if inlineStyle == .centerSpotlight && lyricsAreSynced && !lines.isEmpty {
                    AudioLiveObserverLeaf {
                        centerSpotlightLyricsStage(fullScreen: true)
                    }
                } else {
                    AudioLiveObserverLeaf {
                        dynamicLyricsList(
                            centered: inlineStyle.isCenteredStyle,
                            fullScreenFlow: true,
                            viewportHeight: max(size.height - 24, 240),
                            displayStyle: inlineStyle,
                            onTapBackground: { toggleLandscapeChrome() }
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, sideInset + 10)
        .padding(.top, topInset)
        .padding(.bottom, bottomInset)
    }

    /// Landscape Template 2: Official Lyrics Video MV (100% Full-Bleed Widescreen Kinetic Lyrics + Minimal Ambient Badge)
    private func landscapeLyricVideoCinema(size: CGSize, sideInset: CGFloat, topInset: CGFloat, bottomInset: CGFloat) -> some View {
        let inlineStyle = activeLyricEffect
        return ZStack(alignment: .topLeading) {
            Group {
                if showQueue {
                    queuePanel
                        .frame(maxWidth: min(size.width - sideInset * 2, 620), maxHeight: .infinity)
                        .padding(.vertical, max(topInset + 44, 56))
                } else if lines.isEmpty {
                    VStack(spacing: 10) {
                        PlayerCoverArtView(
                            artwork: displayedArtwork,
                            fallbackSymbol: current.symbol,
                            palette: meshColors,
                            size: min(size.height * 0.42, 168),
                            cornerRadius: 20
                        )
                        .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
                        Text(embeddedTitle ?? current.title)
                            .font(.system(size: min(40, size.height * 0.115), weight: .heavy, design: .rounded))
                            .foregroundStyle(stageInk)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        Text(embeddedArtist ?? current.artist ?? current.subtitle)
                            .font(.title3.weight(.medium))
                            .foregroundStyle(stageSecondaryInk)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if inlineStyle == .centerSpotlight && lyricsAreSynced {
                    AudioLiveObserverLeaf {
                        centerSpotlightLyricsStage(fullScreen: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    AudioLiveObserverLeaf {
                        dynamicLyricsList(
                            centered: true,
                            fullScreenFlow: true,
                            viewportHeight: max(size.height - 20, 240),
                            displayStyle: inlineStyle,
                            onTapBackground: { toggleLandscapeChrome() }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .padding(.horizontal, sideInset + 18)

            // Discreet cinema album watermark top-left ONLY when HUD is hidden
            if !landscapeChromeVisible && !showQueue {
                HStack(spacing: 8) {
                    PlayerCoverArtView(
                        artwork: displayedArtwork,
                        fallbackSymbol: current.symbol,
                        palette: meshColors,
                        size: 32,
                        cornerRadius: 8
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text(embeddedTitle ?? current.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(stageInk.opacity(0.86))
                            .lineLimit(1)
                        Text(embeddedArtist ?? current.artist ?? current.subtitle)
                            .font(.caption2)
                            .foregroundStyle(stageSecondaryInk.opacity(0.76))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.24), in: Capsule())
                .padding(.leading, sideInset)
                .padding(.top, topInset)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
    }

    /// Landscape Template 3: Fullscreen StandBy Turntable Vinyl (Giant spinning record left · Bold editorial lyrics right)
    private func landscapeStandByVinyl(size: CGSize, sideInset: CGFloat, topInset: CGFloat, bottomInset: CGFloat) -> some View {
        let discSize = min(size.height * 0.84, size.width * 0.36, 310)
        return HStack(spacing: 30) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(hex: "#2B2D36"), Color(hex: "#101218"), Color(hex: "#07080C")],
                            center: .center,
                            startRadius: discSize * 0.14,
                            endRadius: discSize * 0.50
                        )
                    )
                    .overlay {
                        ForEach([0.46, 0.39, 0.32, 0.25], id: \.self) { frac in
                            Circle()
                                .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                                .frame(width: discSize * frac * 2, height: discSize * frac * 2)
                        }
                    }

                PlayerCoverArtView(
                    artwork: displayedArtwork,
                    fallbackSymbol: current.symbol,
                    palette: meshColors,
                    size: discSize * 0.44,
                    cornerRadius: discSize * 0.22
                )
                .overlay(Circle().stroke(Color.white.opacity(0.26), lineWidth: 1.5))

                Circle()
                    .fill(Color.black.opacity(0.85))
                    .frame(width: discSize * 0.08, height: discSize * 0.08)
            }
            .frame(width: discSize, height: discSize)

            VStack(alignment: .leading, spacing: 12) {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 3) {
                    Text(embeddedTitle ?? current.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(stageInk)
                        .lineLimit(2)
                    Text(embeddedArtist ?? current.artist ?? current.subtitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(stageSecondaryInk)
                        .lineLimit(1)
                }

                if showQueue {
                    queuePanel
                        .frame(maxHeight: .infinity)
                } else if let active = activeLyricLineModel {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(primaryLyricText(for: active))
                            .font(.system(size: min(30, max(20, size.height * 0.082)), weight: .bold, design: .rounded))
                            .foregroundStyle(stageInk)
                            .lineLimit(3)
                            .minimumScaleFactor(0.78)
                        if let trans = translationText(for: active) {
                            Text(trans)
                                .font(.subheadline.italic())
                                .foregroundStyle(lyricHighlightAccent)
                                .lineLimit(2)
                        }
                        if let nxt = nextLyricLineModel {
                            Text(primaryLyricText(for: nxt))
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(stageSecondaryInk.opacity(0.72))
                                .lineLimit(1)
                                .padding(.top, 2)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(stageInk.opacity(0.14), lineWidth: 0.7)
                    )
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.horizontal, sideInset + 12)
        .padding(.vertical, max(topInset, bottomInset))
    }

    /// Landscape Template 4: Fullscreen Retro Hi-Fi Cassette Deck (Wide tactile tape deck + 16-bar VU + oversized lyric ticker)
    private func landscapeCassetteDeckHiFi(size: CGSize, sideInset: CGFloat, topInset: CGFloat, bottomInset: CGFloat) -> some View {
        let deckH = min(max(size.height * 0.56, 148), 235)
        let spoolSize = deckH * 0.32

        return Group {
            if showQueue {
                HStack(spacing: 18) {
                    cassetteDeckUnit(deckH: min(deckH, 172), spoolSize: min(spoolSize, 52), maxWidth: min(size.width * 0.48, 420))
                    queuePanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, max(topInset + 40, 48))
                }
            } else {
                VStack(spacing: 16) {
                    Spacer(minLength: 0)
                    cassetteDeckUnit(deckH: deckH, spoolSize: spoolSize, maxWidth: min(size.width - sideInset * 2 - 20, 620))

                    if let active = activeLyricLineModel {
                        VStack(spacing: 4) {
                            Text(primaryLyricText(for: active))
                                .font(.system(size: min(26, max(17, size.height * 0.068)), weight: .bold, design: .rounded))
                                .foregroundStyle(stageInk)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.80)
                            if let trans = translationText(for: active) {
                                Text(trans)
                                    .font(.footnote.italic())
                                    .foregroundStyle(lyricHighlightAccent)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 24)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, sideInset)
        .padding(.vertical, max(topInset, bottomInset))
    }

    private func cassetteDeckUnit(deckH: CGFloat, spoolSize: CGFloat, maxWidth: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#262B38"), Color(hex: "#141720")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(0.20), lineWidth: 1.2)
                )

            HStack(spacing: 18) {
                PlayerCoverArtView(
                    artwork: displayedArtwork,
                    fallbackSymbol: current.symbol,
                    palette: meshColors,
                    size: deckH * 0.68,
                    cornerRadius: 14
                )
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white.opacity(0.22), lineWidth: 1))

                VStack(spacing: 10) {
                    HStack {
                        Text("SIDE A · HI-FI STEREO")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(lyricHighlightAccent)
                        Spacer()
                        Text(embeddedTitle ?? current.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }

                    HStack(spacing: 14) {
                        cassetteSpoolIcon(size: spoolSize, angle: 0)
                        HStack(alignment: .bottom, spacing: 3.5) {
                            ForEach(0..<16, id: \.self) { idx in
                                let level: Double = engine.playing ? (0.28 + 0.52 * abs(sin(Double(idx) * 0.65))) : 0.20
                                Capsule()
                                    .fill(idx > 11 ? lyricHighlightAccent : Color.white.opacity(0.84))
                                    .frame(width: 4, height: CGFloat(7 + level * Double(spoolSize * 0.68)))
                            }
                        }
                        .frame(height: spoolSize * 0.84, alignment: .bottom)
                        cassetteSpoolIcon(size: spoolSize, angle: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Text(embeddedArtist ?? current.artist ?? current.subtitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 18)
        }
        .frame(maxWidth: maxWidth, maxHeight: deckH)
    }

    private func cassetteSpoolIcon(size: CGFloat, angle: Double) -> some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.75), lineWidth: 2)
            ForEach(0..<3, id: \.self) { spoke in
                Rectangle()
                    .fill(Color.white.opacity(0.8))
                    .frame(width: 2, height: size * 0.72)
                    .rotationEffect(.degrees(Double(spoke) * 60))
            }
            Circle()
                .fill(Color(hex: "#151821"))
                .frame(width: size * 0.34, height: size * 0.34)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(angle))
    }

    /// Landscape Template 5: Fullscreen Editorial Magazine Poster (Gallery album art left + serif display headline & bilingual lyric right)
    private func landscapeMagazinePoster(size: CGSize, sideInset: CGFloat, topInset: CGFloat, bottomInset: CGFloat) -> some View {
        let posterSide = min(max(size.height * 0.80, 160), min(size.width * 0.36, 300))
        return HStack(spacing: 28) {
            PlayerCoverArtView(
                artwork: displayedArtwork,
                fallbackSymbol: current.symbol,
                palette: meshColors,
                size: posterSide,
                cornerRadius: 24
            )
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(stageInk.opacity(0.20), lineWidth: 1))
            .shadow(color: .black.opacity(0.40), radius: 18, y: 8)

            VStack(alignment: .leading, spacing: 10) {
                Spacer(minLength: 0)
                Text(embeddedTitle ?? current.title)
                    .font(.system(size: min(32, max(20, size.height * 0.088)), weight: .bold, design: .serif))
                    .foregroundStyle(stageInk)
                    .lineLimit(2)
                    .minimumScaleFactor(0.78)

                Text(embeddedArtist ?? current.artist ?? current.subtitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(stageSecondaryInk)
                    .lineLimit(1)

                if showQueue {
                    queuePanel
                        .frame(maxHeight: .infinity)
                } else if let active = activeLyricLineModel {
                    HStack(alignment: .top, spacing: 12) {
                        Capsule()
                            .fill(lyricHighlightAccent)
                            .frame(width: 3.5)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(primaryLyricText(for: active))
                                .font(.system(size: min(24, max(17, size.height * 0.068)), weight: .bold))
                                .foregroundStyle(stageInk)
                                .lineLimit(3)
                                .minimumScaleFactor(0.80)
                            if let trans = translationText(for: active) {
                                Text(trans)
                                    .font(.subheadline.italic())
                                    .foregroundStyle(lyricHighlightAccent)
                                    .lineLimit(2)
                            }
                            if let nxt = nextLyricLineModel {
                                Text(primaryLyricText(for: nxt))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(stageSecondaryInk.opacity(0.72))
                                    .lineLimit(1)
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.horizontal, sideInset + 14)
        .padding(.vertical, max(topInset, bottomInset))
    }

    /// Landscape Template 6: Fullscreen Zen Minimal Focus (Giant centered single lyric + AI translation + calm ambient footer)
    private func landscapeMinimalFocus(size: CGSize, sideInset: CGFloat, topInset: CGFloat, bottomInset: CGFloat) -> some View {
        Group {
            if showQueue {
                queuePanel
                    .frame(maxWidth: min(size.width - sideInset * 2, 600), maxHeight: .infinity)
                    .padding(.vertical, max(topInset + 44, 56))
            } else {
                VStack(spacing: 14) {
                    Spacer(minLength: 4)
                    if let active = activeLyricLineModel {
                        Text(primaryLyricText(for: active))
                            .font(.system(size: min(44, max(24, size.height * 0.132)), weight: .bold, design: .rounded))
                            .foregroundStyle(stageInk)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .minimumScaleFactor(0.72)
                            .padding(.horizontal, 28)
                            .shadow(color: .black.opacity(0.32), radius: 12, y: 3)

                        if let trans = translationText(for: active) {
                            Text(trans)
                                .font(.title3.weight(.medium).italic())
                                .foregroundStyle(lyricHighlightAccent)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.78)
                                .padding(.horizontal, 32)
                        }
                    } else {
                        Text(embeddedTitle ?? current.title)
                            .font(.system(size: min(42, max(24, size.height * 0.125)), weight: .bold, design: .rounded))
                            .foregroundStyle(stageInk)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 28)
                    }

                    Capsule()
                        .fill(lyricHighlightAccent.opacity(0.70))
                        .frame(width: 52, height: 3)

                    Text("\(embeddedTitle ?? current.title) — \(embeddedArtist ?? current.artist ?? current.subtitle)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(stageSecondaryInk)
                        .lineLimit(1)
                        .padding(.horizontal, 24)
                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, sideInset)
                .padding(.vertical, max(topInset, bottomInset))
            }
        }
    }

    private var playbackStatusText: String? {
        if engine.isAutomixing, let nxt = engine.automixNextTitle {
            return "Automix → \(nxt)"
        }
        if engine.isBuffering { return "Đang tải…" }
        if engine.preparingLocalDSP { return "Đang chuẩn bị…" }
        return nil
    }

    private var activeDSPBadgeText: String? {
        var parts: [String] = []
        if app.audioAutomixEnabled { parts.append("Automix") }
        if spatialMode != .normal { parts.append(spatialMode.shortLabel) }
        if vibeMode != .none { parts.append(vibeMode.shortLabel) }
        if speedPreset != .normal {
            parts.append(String(format: "%.2gx", speedPreset.varispeedRate))
        }
        if bassBoost > 0.5 || bands.contains(where: { abs($0) > 0.5 }) {
            parts.append("EQ")
        }
        guard let first = parts.first else { return nil }
        return parts.count == 1 ? first : "\(first) +\(parts.count - 1)"
    }

    /// Resolves the concrete kinetic/display effect without letting legacy `.fullScreenFlow` wipe the animation style.
    private var activeLyricEffect: LyricDisplayStyle {
        if lyricViewStyle == .fullScreenFlow {
            return LyricDisplayStyle.signatureStyle(for: lyricFormat, syncMode: lyricSyncMode)
        }
        return lyricViewStyle
    }

    private static func lyricFormatStyleKey(format: LyricFormat, syncMode: LyricSyncMode) -> String {
        "\(format.rawValue)_\(syncMode == .wordSynced ? "word" : "line")"
    }

    private var currentLyricFormatStyleKey: String {
        Self.lyricFormatStyleKey(format: lyricFormat, syncMode: lyricSyncMode)
    }

    private var autoFormatLyricStyleBinding: Binding<Bool> {
        Binding(
            get: { app.audioLyricAutoMatchFormat },
            set: { enabled in
                HapticTap.selection()
                app.audioLyricAutoMatchFormat = enabled
                if enabled {
                    applyAutoFormatLyricStyleIfEnabled()
                }
                app.persistSoon()
            }
        )
    }

    private func applyAutoFormatLyricStyleIfEnabled(format: LyricFormat? = nil, syncMode: LyricSyncMode? = nil) {
        guard app.audioLyricAutoMatchFormat else { return }
        let fmt = format ?? lyricFormat
        let mode = syncMode ?? lyricSyncMode
        let formatKey = Self.lyricFormatStyleKey(format: fmt, syncMode: mode)
        let resolved = app.audioLyricStyleByFormat[formatKey]
            ?? LyricDisplayStyle.signatureStyle(for: fmt, syncMode: mode)
        if lyricViewStyle != resolved {
            lyricViewStyle = resolved
        }
        if app.audioLyricDisplayStyle != resolved {
            app.audioLyricDisplayStyle = resolved
        }
    }

    private func recordManualLyricStyleSelection(_ style: LyricDisplayStyle) {
        guard style != .fullScreenFlow else { return }
        lyricViewStyle = style
        app.audioLyricDisplayStyle = style
        if app.audioLyricAutoMatchFormat {
            app.audioLyricStyleByFormat[currentLyricFormatStyleKey] = style
        }
        app.persistSoon()
    }

    private func openLyrics(style: LyricDisplayStyle? = nil) {
        let requested: LyricDisplayStyle
        if app.audioLyricAutoMatchFormat && !lines.isEmpty && style != .fullScreenFlow {
            let formatKey = currentLyricFormatStyleKey
            requested = app.audioLyricStyleByFormat[formatKey]
                ?? LyricDisplayStyle.signatureStyle(for: lyricFormat, syncMode: lyricSyncMode)
        } else {
            requested = style ?? lyricViewStyle
        }
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
            if requested == .fullScreenFlow {
                isImmersiveFullScreen = true
            } else {
                lyricViewStyle = requested
                app.audioLyricDisplayStyle = requested
                isImmersiveFullScreen = false
            }
            lyricsFull = true
        }
        if isImmersiveFullScreen {
            scheduleFullScreenExitHint()
        }
    }

    private func enterImmersiveFullScreenLyrics() {
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
            isImmersiveFullScreen = true
            lyricsFull = true
        }
        scheduleFullScreenExitHint()
    }

    private func openFullLyrics() {
        openLyrics(style: activeLyricEffect)
    }

    private func switchLyricStyle(to style: LyricDisplayStyle) {
        HapticTap.selection()
        if style == .fullScreenFlow {
            enterImmersiveFullScreenLyrics()
            return
        }
        recordManualLyricStyleSelection(style)
        isImmersiveFullScreen = false
        lyricsFull = true
        fullScreenHintTask?.cancel()
        showFullScreenExitHint = false
    }

    private func scheduleFullScreenExitHint() {
        fullScreenHintTask?.cancel()
        showFullScreenExitHint = true
        fullScreenHintTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.55)) {
                showFullScreenExitHint = false
            }
        }
    }

    private func closeFullLyrics() {
        HapticTap.light()
        fullScreenHintTask?.cancel()
        showFullScreenExitHint = false
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
            isImmersiveFullScreen = false
            lyricsFull = false
        }
    }

    // MARK: - 10 Eye-Friendly GPU & Custom Backdrops (Blurred Art, Bokeh Orbs, Nebula Mist, Prism Wave, Aurora, Hollow, Fluid Mesh...)

    private func resolvedEffectTriColors() -> (Color, Color, Color) {
        if effectPalette == .albumAuto {
            let c0 = meshColors.indices.contains(0) ? meshColors[0] : Color(hex: "#22D3EE")
            let c1 = meshColors.indices.contains(1) ? meshColors[1] : Color(hex: "#6366F1")
            let c2 = meshColors.indices.contains(2) ? meshColors[2] : Color(hex: "#38BDF8")
            return (c0, c1, c2)
        }
        return (
            Color(hex: effectPalette.primaryHex),
            Color(hex: effectPalette.secondaryHex),
            Color(hex: effectPalette.tertiaryHex)
        )
    }

    private var activePlayerBlurRadius: Double {
        let raw = customBackdropImage != nil ? customBackdropBlur : artworkBackdropBlur
        return min(max(raw, 0), 32)
    }

    private var effectiveBackdropBlurRadius: CGFloat {
        let base = activePlayerBlurRadius
        let resolved = lyricsFull
            ? (lyricsBlurMatchesPlayer ? base : min(max(lyricsBackdropBlur, 0), 32))
            : base
        return CGFloat(resolved)
    }

    @ViewBuilder
    private func backdropView(size: CGSize) -> some View {
        switch backdropMode {
        case .blurredArtwork:
            let c0 = meshColors.indices.contains(0) ? meshColors[0] : Color(hex: "#16324F")
            let c1 = meshColors.indices.contains(1) ? meshColors[1] : Color(hex: "#219EBC")
            let c2 = meshColors.indices.contains(2) ? meshColors[2] : Color(hex: "#0D1B2A")
            let hasCustomBG = customBackdropImage != nil
            let effectiveBlur = effectiveBackdropBlurRadius
            let blurKey = backdropBlurCacheKey
            let resolvedBackdrop: UIImage? = {
                guard let bgArt = displayedBackdropImage else { return nil }
                if effectiveBlur < 0.5 { return bgArt }
                if preblurredBackdropKey == blurKey, let preblurredBackdrop {
                    return preblurredBackdrop
                }
                return AudioBlurredBackdropCache.shared.cached(for: blurKey) ?? bgArt
            }()
            ZStack {
                LinearGradient(colors: [c0, c1.opacity(0.65), c2], startPoint: .topLeading, endPoint: .bottomTrailing)

                if let renderedBG = resolvedBackdrop {
                    Color.clear
                        .overlay {
                            Image(uiImage: renderedBG)
                                .resizable()
                                .scaledToFill()
                                .saturation(hasCustomBG ? 1.06 : 1.16)
                                .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: blurKey)
                        }
                        .clipped()
                }

                let brightBoost = backdropLuminance > 0.52 ? 0.22 : (backdropLuminance > 0.36 ? 0.10 : 0.0)
                LinearGradient(
                    colors: [
                        Color.black.opacity(min(0.84, (lyricsFull ? 0.46 : (hasCustomBG ? 0.24 : 0.30)) + brightBoost)),
                        Color.black.opacity(min(0.86, (lyricsFull ? 0.56 : (hasCustomBG ? 0.32 : 0.40)) + brightBoost)),
                        Color.black.opacity(min(0.90, (lyricsFull ? 0.68 : (hasCustomBG ? 0.50 : 0.58)) + brightBoost * 0.85))
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .allowsHitTesting(false)

        case .bokehOrbs:
            let (c0, c1, c2) = resolvedEffectTriColors()
            AudioLiveShaderBackdropView(
                kind: .bokehOrbs,
                c0: c0,
                c1: c1,
                c2: c2,
                c3: c2,
                paused: !engine.playing || reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
            )

        case .nebulaMist:
            let (c0, c1, c2) = resolvedEffectTriColors()
            AudioLiveShaderBackdropView(
                kind: .nebulaMist,
                c0: c0,
                c1: c1,
                c2: c2,
                c3: c2,
                paused: !engine.playing || reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
            )

        case .prismWave:
            let (c0, c1, c2) = resolvedEffectTriColors()
            AudioLiveShaderBackdropView(
                kind: .prismWave,
                c0: c0,
                c1: c1,
                c2: c2,
                c3: c2,
                paused: !engine.playing || reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
            )

        case .hollowGradient:
            let (c0, c1, c2) = resolvedEffectTriColors()
            AudioLiveShaderBackdropView(
                kind: .hollowGradient,
                c0: c0,
                c1: c1,
                c2: c2,
                c3: c2,
                paused: !engine.playing || reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
            )

        case .metallicSilk:
            let chosenFinish = app.theme.metallicFinish == .none ? .pearlOpal : app.theme.metallicFinish
            ZStack {
                MetallicSilkBackdropView(
                    finish: chosenFinish,
                    dark: app.theme.isDarkHSBCanvas,
                    animated: false
                )
                (app.theme.isDarkHSBCanvas ? Color.black.opacity(0.24) : Color.white.opacity(0.20))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .allowsHitTesting(false)

        case .auroraHalo:
            let (c0, c1, c2) = resolvedEffectTriColors()
            AudioLiveShaderBackdropView(
                kind: .auroraHalo,
                c0: c0,
                c1: c1,
                c2: c2,
                c3: c2,
                paused: !engine.playing || reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
            )

        case .fluidMesh:
            let c0 = meshColors.indices.contains(0) ? meshColors[0] : Color(hex: "#16324F")
            let c1 = meshColors.indices.contains(1) ? meshColors[1] : Color(hex: "#219EBC")
            let c2 = meshColors.indices.contains(2) ? meshColors[2] : Color(hex: "#0D1B2A")
            let c3 = meshColors.indices.contains(3) ? meshColors[3] : c1.opacity(0.85)
            AudioLiveShaderBackdropView(
                kind: .fluidMesh,
                c0: c0,
                c1: c1,
                c2: c2,
                c3: c3,
                paused: !engine.playing || reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
            )

        case .solidHSB:
            app.theme.backgroundColor.ignoresSafeArea()
        }
    }

    // MARK: - Pinned Standard Lyrics Header & Bottom Controls (With 1-Tap Full-Screen Flow Mode!)

    private var lyricsPinnedHeaderBar: some View {
        HStack(spacing: 8) {
            Button {
                closeFullLyrics()
            } label: {
                HStack(spacing: 10) {
                    PlayerCoverArtView(
                        artwork: displayedArtwork,
                        fallbackSymbol: current.symbol,
                        palette: meshColors,
                        size: 40,
                        cornerRadius: 9
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(embeddedTitle ?? current.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(stageInk)
                            .lineLimit(1)
                        Text(embeddedArtist ?? current.artist ?? current.subtitle)
                            .font(.caption)
                            .foregroundStyle(stageSecondaryInk)
                            .lineLimit(1)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quay lại giao diện phát nhạc")

            Spacer(minLength: 4)

            // Compact Lyrics Controls: Karaoke Vocal Remover · Effect & Color Menu · Settings · Close
            MeineGlassContainer(spacing: 8) {
                HStack(spacing: 6) {
                    if !isSpokenWordStage {
                        Button {
                            toggleKaraokeVocalRemoval()
                        } label: {
                            Image(systemName: engine.vocalRemovalEnabled ? "mic.slash.fill" : "mic")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(engine.vocalRemovalEnabled ? Color.white : stageInk)
                                .frame(width: 44, height: 44)
                                .background(
                                    engine.vocalRemovalEnabled ? app.theme.filledAccentColor.opacity(0.85) : Color.clear,
                                    in: Circle()
                                )
                                .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: isLightStageBackdrop ? .white : nil)
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(
                            LongPressGesture(minimumDuration: 0.42).onEnded { _ in
                                HapticTap.medium()
                                showKaraokePopover = true
                            }
                        )
                        .popover(isPresented: $showKaraokePopover) {
                            karaokeQuickPopover
                        }
                        .accessibilityLabel(engine.vocalRemovalEnabled ? "Đang tắt tiếng ca sĩ (Karaoke)" : "Bật chế độ Karaoke (tắt tiếng ca sĩ)")
                        .accessibilityHint("Nhấn để bật hoặc tắt; nhấn giữ để chỉnh mức độ tách giọng")
                    }

                    Menu {
                        Section {
                            Toggle(isOn: autoFormatLyricStyleBinding) {
                                Label("Tự động hiệu ứng theo định dạng", systemImage: "wand.and.stars")
                            }
                        }
                        Section("Hiệu ứng chạy lời") {
                            ForEach(LyricDisplayStyle.effectStyles) { style in
                                Button {
                                    switchLyricStyle(to: style)
                                } label: {
                                    if activeLyricEffect == style {
                                        Label(style.title, systemImage: "checkmark")
                                    } else {
                                        Label(style.title, systemImage: style.symbol)
                                    }
                                }
                            }
                        }
                        Section("Màu & Sáng tạo") {
                            Menu("Màu hiệu ứng lời") {
                                ForEach(LyricEffectColorMode.allCases) { mode in
                                    Button {
                                        HapticTap.selection()
                                        app.audioLyricEffectColorMode = mode
                                        app.persistSoon()
                                        if mode == .custom {
                                            activeModal = .lyricColor
                                        }
                                    } label: {
                                        if app.audioLyricEffectColorMode == mode {
                                            Label(mode.title, systemImage: "checkmark")
                                        } else {
                                            Text(mode.title)
                                        }
                                    }
                                }
                                Divider()
                                Button {
                                    HapticTap.light()
                                    activeModal = .lyricColor
                                } label: {
                                    Label("Bảng màu chi tiết…", systemImage: "paintpalette")
                                }
                            }
                            Button {
                                HapticTap.light()
                                openLyricsEditor()
                            } label: {
                                Label("Chỉnh sửa / Nhúng lời", systemImage: "square.and.pencil")
                            }
                            Button {
                                HapticTap.light()
                                studioInitialLineID = lines.indices.contains(activeLine) ? lines[activeLine].id : lines.first?.id
                                showLyricsVideoStudio = true
                            } label: {
                                Label("Thiết kế Lyrics Video", systemImage: "film.stack")
                            }
                            Button {
                                HapticTap.selection()
                                enterImmersiveFullScreenLyrics()
                            } label: {
                                Label("Lời toàn màn hình", systemImage: "arrow.up.left.and.arrow.down.right")
                            }
                        }
                    } label: {
                        Image(systemName: activeLyricEffect.symbol)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(lyricHighlightAccent)
                            .frame(width: 44, height: 44)
                            .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: isLightStageBackdrop ? .white : nil)
                    }
                    .accessibilityLabel("Chọn hiệu ứng chạy lời và màu chữ")

                    // 1-Tap Lyrics Settings Drawer (Sources, Font, Chibi, Blur, Offset)
                    Button {
                        HapticTap.light()
                        activeModal = .lyricsSettings
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(stageInk)
                                .frame(width: 44, height: 44)
                                .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: isLightStageBackdrop ? .white : nil)
                            Circle()
                                .fill(lyricSyncMode == .wordSynced ? app.theme.successColor : (lyricSyncMode == .lineSynced ? stageAccent : stageSecondaryInk))
                                .frame(width: 7, height: 7)
                                .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 0.8))
                                .offset(x: -4, y: 5)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tuỳ chỉnh lời bài hát, nguồn lời, font chữ và dịch AI")

                    Button {
                        closeFullLyrics()
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(stageInk)
                            .frame(width: 44, height: 44)
                            .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: isLightStageBackdrop ? .white : nil)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Thoát xem lời, về trình phát")
                }
            }
        }
        .padding(.vertical, 4)
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    if value.translation.height > 44 {
                        closeFullLyrics()
                    }
                }
        )
    }

    private func adjustLyricOffset(by delta: Double) {
        setLyricOffset(min(max(lyricTimeOffset + delta, -5.0), 5.0))
    }

    private func setLyricOffset(_ value: Double) {
        let rounded = (value * 10.0).rounded() / 10.0
        lyricTimeOffset = rounded
        syncTrackedActiveLine()
        let trackKey = "\(currentSourceID.rawValue)::\(current.id)"
        app.setTrackLyricOffset(rounded, forTrackKey: trackKey)
    }

    private var lyricsPinnedBottomBar: some View {
        let aiActive = !aiTranslatedLines.isEmpty && showAITranslation
        let pillShape = app.theme.uiTemplate.pillShape()
        let stageGlassTint: Color? = isLightStageBackdrop ? .white : nil
        return VStack(spacing: 8) {
            timeline

            MeineGlassContainer(spacing: 12) {
                HStack(spacing: 10) {
                    // 1-Tap AI Lyric Translation Toggle
                    Button {
                        HapticTap.light()
                        if !aiTranslatedLines.isEmpty {
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                                showAITranslation.toggle()
                            }
                        } else {
                            translateCurrentLyricsWithAI(force: false)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if translatingLyrics {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(stageInk)
                            } else {
                                Image(systemName: "sparkles")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(aiActive ? stageAccent : stageInk)
                            }
                            Text(translatingLyrics ? "Đang dịch…" : (aiActive ? "Dịch \(app.lyricTranslationLanguage.shortBadge)" : "Dịch AI"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(stageInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .meinePlayerGlass(
                            in: pillShape,
                            cornerRadius: 999,
                            tone: .pill,
                            interactive: true,
                            tint: aiActive ? stageAccent : stageGlassTint
                        )
                        .overlay {
                            if aiActive {
                                pillShape.strokeBorder(stageAccent.opacity(0.62), lineWidth: 1.0)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(lines.isEmpty || translatingLyrics)
                    .accessibilityLabel("Dịch lời bài hát bằng AI")

                    Spacer(minLength: 4)

                    Button {
                        HapticTap.medium()
                        engine.toggle()
                        updateNowPlaying()
                    } label: {
                        let orbShape = app.theme.uiTemplate.playOrbShape()
                        Image(systemName: engine.playing ? "pause.fill" : "play.fill")
                            .font(.headline.weight(.bold))
                            .compatContentTransitionSymbolReplace()
                            .offset(x: engine.playing ? 0 : 1.5)
                            .foregroundStyle(stageInk)
                            .frame(width: 48, height: 48)
                            .meinePlayerGlass(in: orbShape, cornerRadius: 999, tone: .orb, interactive: true, tint: stageGlassTint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(engine.playing ? "Tạm dừng" : "Phát")

                    Spacer(minLength: 4)

                    Menu {
                        Button {
                            HapticTap.light()
                            studioInitialLineID = lines.indices.contains(activeLine) ? lines[activeLine].id : lines.first?.id
                            showLyricsVideoStudio = true
                        } label: {
                            Label("Thiết kế Lyrics Video", systemImage: "film.stack")
                        }
                        Button {
                            HapticTap.light()
                            sharePicks = lines.isEmpty ? [] : [max(0, activeLine)]
                            activeModal = .share
                        } label: {
                            Label("Thiệp trích dẫn lời nhạc", systemImage: "text.quote")
                        }
                    } label: {
                        Image(systemName: "text.quote")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(stageInk)
                            .frame(width: 44, height: 44)
                            .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: stageGlassTint)
                    }
                    .accessibilityLabel("Tạo Lyrics Video hoặc thiệp lời nhạc")
                }
            }
            .foregroundStyle(stageInk)
        }
    }

    // MARK: - Editorial Apple Music-Grade Top & Bottom Chrome

    private var topChrome: some View {
        VStack(spacing: 8) {
            Capsule()
                .fill(stageInk.opacity(0.28))
                .frame(width: 36, height: 4.5)
                .accessibilityHidden(true)

            MeineGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    topChromeLeadingButtons
                    Spacer(minLength: 4)
                    topChromeTrailingButtons
                }
            }
        }
        .foregroundStyle(stageInk)
    }

    @ViewBuilder
    private var topChromeLeadingButtons: some View {
        let glassTint: Color? = isLightStageBackdrop ? .white : nil
        Button {
            HapticTap.light()
            persist()
            dismiss()
        } label: {
            Image(systemName: "chevron.down")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(stageInk)
                .frame(width: 40, height: 40)
                .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: glassTint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Thu gọn trình phát")
    }

    @ViewBuilder
    private var topChromeTrailingButtons: some View {
        let glassTint: Color? = isLightStageBackdrop ? .white : nil
        Button {
            HapticTap.light()
            showVisualizerFullScreen = true
        } label: {
            Image(systemName: "waveform.path.ecg")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(stageInk)
                .frame(width: 40, height: 40)
                .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: glassTint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hiệu ứng sóng nhạc (\(AudioVisualizerPreset.allCases.count))")

        Button {
            toggleLandscapeRotation(toLandscape: true)
        } label: {
            Image(systemName: "rectangle.landscape.rotate")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(stageInk)
                .frame(width: 40, height: 40)
                .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: glassTint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Xoay ngang toàn màn hình")

        topChromeOptionsMenu
    }

    private var topChromeOptionsMenu: some View {
        let glassTint: Color? = isLightStageBackdrop ? .white : nil
        return Menu {
            topChromeAudioMenuSection
            topChromeDisplayMenuSection
            topChromeQualityMenuSection
            topChromeLibraryMenuSection
        } label: {
            Image(systemName: "ellipsis")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(stageInk)
                .frame(width: 40, height: 40)
                .meinePlayerGlassCircle(tone: .orb, interactive: true, tint: glassTint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Tuỳ chọn trình phát nhạc")
    }

    private var topChromeAudioMenuSection: some View {
        Section("Âm thanh") {
            Button {
                activeModal = .audioMode
            } label: {
                Label("Chế độ nhạc", systemImage: "headphones")
            }
            Button {
                toggleAutomix()
            } label: {
                Label(
                    app.audioAutomixEnabled ? "Tắt DJ Automix" : "Bật DJ Automix",
                    systemImage: "infinity"
                )
            }
            Button {
                activeModal = .eq
            } label: {
                Label("Equalizer 10 dải", systemImage: "slider.vertical.3")
            }
            Button {
                activeModal = .mixStudio
            } label: {
                Label("Cắt, ghép & tự Mix", systemImage: "scissors")
            }
            Button {
                HapticTap.light()
                activeModal = .offlineMediaConverter
            } label: {
                Label("Cắt / Ghép & Chuyển định dạng", systemImage: "arrow.left.arrow.right.circle")
            }
        }
    }

    private var topChromeDisplayMenuSection: some View {
        Section("Hiển thị & Lời") {
            Button {
                HapticTap.light()
                showVisualizerFullScreen = true
            } label: {
                Label("Hiệu ứng sóng nhạc (\(AudioVisualizerPreset.allCases.count))", systemImage: "waveform.path.ecg")
            }
            Button {
                HapticTap.selection()
                switchPlayerExperienceMode(to: .spokenWord)
            } label: {
                Label("Chuyển giao diện Sách nói / Audio", systemImage: "headphones.circle")
            }
            Button {
                syncActiveLyricsToApp()
                activeModal = .widgetStudio
            } label: {
                Label("Widget âm nhạc tùy chỉnh", systemImage: "square.grid.2x2")
            }
            Button {
                activeModal = .style
            } label: {
                Label("Mẫu phát · Nền động · Ảnh bìa", systemImage: "paintbrush.pointed")
            }
            Menu {
                Toggle(isOn: autoFormatLyricStyleBinding) {
                    Label("Tự động hiệu ứng theo định dạng", systemImage: "wand.and.stars")
                }
                Divider()
                ForEach(LyricDisplayStyle.effectStyles) { style in
                    Button {
                        switchLyricStyle(to: style)
                    } label: {
                        if activeLyricEffect == style {
                            Label(style.title, systemImage: "checkmark")
                        } else {
                            Label(style.title, systemImage: style.symbol)
                        }
                    }
                }
                Divider()
                Button {
                    enterImmersiveFullScreenLyrics()
                } label: {
                    Label("Toàn màn hình (\(activeLyricEffect.title))", systemImage: "arrow.up.left.and.arrow.down.right")
                }
            } label: {
                Label("Mở lời · \(LyricDisplayStyle.effectStyles.count) hiệu ứng", systemImage: "text.quote")
            }
            Button {
                sharePicks = lines.isEmpty ? [] : [max(0, activeLine)]
                activeModal = .share
            } label: {
                Label("Tạo thiệp lời nhạc", systemImage: "text.quote")
            }
            Button {
                HapticTap.light()
                studioInitialLineID = lines.indices.contains(activeLine) ? lines[activeLine].id : lines.first?.id
                showLyricsVideoStudio = true
            } label: {
                Label("Thiết kế Lyrics Video", systemImage: "film.stack")
            }
            Button {
                HapticTap.light()
                openLyricsEditor()
            } label: {
                Label("Chỉnh sửa / Nhúng lời", systemImage: "square.and.pencil")
            }
            Button {
                activeModal = .lyricImport
            } label: {
                Label("Nhập tệp lời", systemImage: "doc.badge.plus")
            }
        }
    }

    private var topChromeQualityMenuSection: some View {
        Section("Chất lượng âm thanh") {
            ForEach(MeineMusicQuality.allCases) { q in
                Button {
                    HapticTap.selection()
                    if app.preferredMusicQuality != q {
                        app.preferredMusicQuality = q
                        let resumePos = max(0, engine.seconds)
                        if MeineMusicUpstreamEngine.isTrackScheme(current.streamURL) || MeineMusicUpstreamEngine.isTrackScheme(current.detailURL) {
                            app.showHUD("Đang chuyển chất lượng \(q.badge)…")
                            playCurrent(seek: resumePos)
                        } else {
                            app.showHUD("Ưu tiên chất lượng: \(q.title)")
                        }
                    }
                } label: {
                    if app.preferredMusicQuality == q {
                        Label(q.title, systemImage: "checkmark")
                    } else {
                        Label(q.title, systemImage: "waveform")
                    }
                }
            }
        }
    }

    private var topChromeLibraryMenuSection: some View {
        let isDownloaded = app.downloads.isDownloaded(sourceID: currentSourceID, itemID: current.id)
        return Section("Lưu & Tải về") {
            Button {
                HapticTap.light()
                if isDownloaded {
                    app.showHUD("Đã có sẵn trên máy")
                } else {
                    app.downloads.download(sourceID: currentSourceID, item: current, source: app.source(byID: currentSourceID)) { msg in
                        app.showHUD(msg)
                    }
                }
            } label: {
                Label(
                    isDownloaded ? "Đã tải offline" : "Tải về nghe offline",
                    systemImage: isDownloaded ? "checkmark.circle.fill" : "arrow.down.circle"
                )
            }
            Button {
                activeModal = .addToPlaylist
            } label: {
                Label("Thêm vào Playlist", systemImage: "text.badge.plus")
            }
            Button {
                app.toggleVault(sourceID: currentSourceID, item: current)
            } label: {
                Label(
                    app.inVault(sourceID: currentSourceID, item: current) ? "Bỏ khỏi Thư viện" : "Lưu vào Thư viện",
                    systemImage: app.inVault(sourceID: currentSourceID, item: current) ? "bookmark.fill" : "bookmark"
                )
            }
            Button {
                activeModal = .sleep
            } label: {
                Label("Hẹn giờ tắt", systemImage: "moon.zzz")
            }
        }
    }

    private var topChromeCenterPills: some View {
        HStack(spacing: 6) {
            topChromeTemplatePickerMenu
            if MeineMusicUpstreamEngine.isTrackScheme(current.streamURL) || MeineMusicUpstreamEngine.isTrackScheme(current.detailURL) {
                topChromeQualityBadgeMenu
            }
        }
    }

    private var topChromeTemplatePickerMenu: some View {
        let glassTint: Color? = isLightStageBackdrop ? .white : nil
        return Menu {
            Section("Phong cách trình phát") {
                ForEach(AudioPlayerTemplate.allCases) { tpl in
                    Button {
                        HapticTap.selection()
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                            playerTemplate = tpl
                        }
                        app.audioPlayerTemplate = tpl
                        app.persistSoon()
                    } label: {
                        if playerTemplate == tpl {
                            Label(tpl.title, systemImage: "checkmark")
                        } else {
                            Label(tpl.title, systemImage: tpl.symbol)
                        }
                    }
                }
            }
            Divider()
            Button {
                activeModal = .style
            } label: {
                Label("Nền động & Ảnh bìa", systemImage: "paintbrush.pointed")
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: playerTemplate.symbol)
                    .font(.caption.weight(.semibold))
                Text(playerTemplate.shortName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .opacity(0.72)
            }
            .foregroundStyle(stageInk)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 38)
            .meinePlayerGlassCapsule(tone: .pill, interactive: true, tint: glassTint)
        }
        .accessibilityLabel("Đổi mẫu trình phát nhạc")
    }

    private var topChromeQualityBadgeMenu: some View {
        let glassTint: Color? = isLightStageBackdrop ? .white : nil
        let badgeLabel: String = resolvedMusicIsPreview ? "30s" : (resolvedMusicQuality ?? app.preferredMusicQuality).badge
        return Menu {
            Section(resolvedMusicProvider.map { "Nguồn phát: \($0)" } ?? "Chất lượng nhạc") {
                ForEach(MeineMusicQuality.allCases) { q in
                    Button {
                        HapticTap.selection()
                        if app.preferredMusicQuality != q {
                            app.preferredMusicQuality = q
                            let resumePos = max(0, engine.seconds)
                            app.showHUD("Đang chuyển chất lượng \(q.badge)…")
                            playCurrent(seek: resumePos)
                        }
                    } label: {
                        if app.preferredMusicQuality == q {
                            Label(q.title, systemImage: "checkmark")
                        } else {
                            Label(q.title, systemImage: "waveform")
                        }
                    }
                }
            }
        } label: {
            Text(badgeLabel)
                .font(.caption2.weight(.bold))
                .foregroundStyle(resolvedMusicIsPreview ? Color.orange : stageInk)
                .padding(.horizontal, 9)
                .padding(.vertical, 8)
                .frame(minHeight: 38)
                .meinePlayerGlassCapsule(tone: .pill, interactive: true, tint: glassTint)
        }
        .accessibilityLabel("Chọn chất lượng âm thanh")
    }

    private var bottomChrome: some View {
        HStack(spacing: 6) {
            bottomDockButton(
                symbol: "quote.bubble",
                activeSymbol: "quote.bubble.fill",
                label: "Lời bài hát",
                hasIndicator: !lines.isEmpty
            ) {
                openLyrics(style: app.audioLyricDisplayStyle)
            }

            bottomDockButton(
                symbol: "waveform",
                activeSymbol: "waveform.circle.fill",
                label: activeDSPBadgeText ?? "Chế độ âm thanh & FX",
                hasIndicator: spatialMode != .normal || vibeMode != .none || app.audioAutomixEnabled || bassBoost > 0.5 || bands.contains(where: { abs($0) > 0.5 })
            ) {
                activeModal = .audioMode
            }

            ZStack {
                AirPlayRoutePickerButton(
                    tintColor: UIColor(stageInk.opacity(0.86)),
                    activeTintColor: UIColor(stageAccent)
                )
                .frame(width: 22, height: 22)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityLabel("Chọn thiết bị phát AirPlay")

            bottomDockButton(
                symbol: "list.bullet",
                activeSymbol: "list.bullet",
                label: "Hàng đợi phát",
                isSelected: showQueue
            ) {
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                    showQueue.toggle()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .meinePlayerGlass(
            in: app.theme.uiTemplate.pillShape(),
            cornerRadius: 999,
            tone: .hud,
            tint: isLightStageBackdrop ? .white : nil
        )
        .padding(.top, 4)
        .foregroundStyle(stageInk)
    }

    private var isLightStageBackdrop: Bool {
        (backdropMode == .solidHSB || backdropMode == .metallicSilk) && !app.theme.isDarkHSBCanvas
    }

    private var resolvedPlayerColorScheme: ColorScheme {
        isLightStageBackdrop ? .light : .dark
    }

    private var stageAccent: Color {
        Color(hex: isLightStageBackdrop ? app.theme.lightFilledAccentHex : app.theme.darkFilledAccentHex)
    }

    private var stageAccentInk: Color {
        isLightStageBackdrop ? .white : Color(hex: "#0D1117")
    }

    private func bottomDockButton(
        symbol: String,
        activeSymbol: String? = nil,
        label: String,
        hasIndicator: Bool = false,
        isSelected: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            HapticTap.light()
            action()
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: (isSelected || hasIndicator) ? (activeSymbol ?? symbol) : symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(isSelected ? stageInk : stageInk.opacity(0.86))
                if hasIndicator && !isSelected {
                    Circle()
                        .fill(stageAccent)
                        .frame(width: 5.5, height: 5.5)
                        .offset(x: 6, y: -2)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if isSelected {
                    Capsule().fill(stageInk.opacity(0.16))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - 10 Multi-Template Stage View with Smooth Morphing Transitions

    @ViewBuilder
    private func stageView(availableWidth: CGFloat, availableHeight: CGFloat) -> some View {
        if showQueue {
            queuePanel
                .padding(.vertical, 8)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
        } else {
            ZStack {
                Group {
                    switch playerTemplate {
                    case .appleMusic:
                        AppleMusicStageView(
                            title: embeddedTitle ?? current.title,
                            subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                            statusText: playbackStatusText,
                            artwork: displayedArtwork,
                            fallbackSymbol: current.symbol,
                            palette: meshColors,
                            isPlaying: engine.playing,
                            isBookmarked: app.inVault(sourceID: currentSourceID, item: current),
                            stageInk: stageInk,
                            secondaryInk: stageSecondaryInk,
                            accent: stageAccent,
                            reduceMotion: reduceMotion,
                            availableWidth: availableWidth,
                            availableHeight: availableHeight,
                            onTapArtwork: { openLyrics(style: app.audioLyricDisplayStyle) },
                            onToggleBookmark: { app.toggleVault(sourceID: currentSourceID, item: current) },
                            onOpenAudioMode: { activeModal = .audioMode }
                        )

                    case .vinyl:
                        VStack(spacing: 14) {
                            if showHalfLyrics && !lines.isEmpty {
                                dynamicLyricsList(centered: activeLyricEffect.isCenteredStyle, fullScreenFlow: false, displayStyle: activeLyricEffect)
                                    .frame(maxHeight: min(210, max(120, availableHeight * 0.42)))
                            }
                            VinylTurntableStageView(
                                title: embeddedTitle ?? current.title,
                                subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                                statusText: playbackStatusText,
                                artwork: displayedArtwork,
                                palette: meshColors,
                                discSize: (showHalfLyrics && !lines.isEmpty) ? 164 : min(availableWidth - 36, availableHeight - 130, 252),
                                isPlaying: engine.playing,
                                speedRate: engine.effectiveVarispeedRate,
                                rotationClock: vinylClock,
                                stageInk: stageInk,
                                secondaryInk: stageSecondaryInk,
                                accent: stageAccent,
                                reduceMotion: reduceMotion
                            ) {
                                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
                                    showHalfLyrics.toggle()
                                }
                            }
                        }
                        .padding(.vertical, 8)

                    case .cdCrystal:
                        CDCrystalStageView(
                            title: embeddedTitle ?? current.title,
                            subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                            statusText: playbackStatusText,
                            artwork: displayedArtwork,
                            palette: meshColors,
                            discSize: min(availableWidth - 48, availableHeight - 134, 256),
                            isPlaying: engine.playing,
                            speedRate: engine.effectiveVarispeedRate,
                            rotationClock: vinylClock,
                            stageInk: stageInk,
                            secondaryInk: stageSecondaryInk,
                            accent: stageAccent,
                            reduceMotion: reduceMotion
                        ) {
                            openLyrics(style: app.audioLyricDisplayStyle)
                        }

                    case .airpods:
                        AirPodsSpatialStageView(
                            title: embeddedTitle ?? current.title,
                            subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                            statusText: playbackStatusText,
                            artwork: displayedArtwork,
                            fallbackSymbol: current.symbol,
                            palette: meshColors,
                            isPlaying: engine.playing,
                            engine: engine,
                            stageInk: stageInk,
                            secondaryInk: stageSecondaryInk,
                            accent: stageAccent,
                            reduceMotion: reduceMotion,
                            availableWidth: availableWidth
                        ) {
                            openLyrics(style: app.audioLyricDisplayStyle)
                        }

                    case .musicPlayer:
                        AudioLiveObserverLeaf {
                            MusicPlayerDAPStageView(
                                title: embeddedTitle ?? current.title,
                                subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                                statusText: playbackStatusText,
                                artwork: displayedArtwork,
                                fallbackSymbol: current.symbol,
                                palette: meshColors,
                                isPlaying: engine.playing,
                                progress: playbackProgress,
                                stageInk: stageInk,
                                secondaryInk: stageSecondaryInk,
                                accent: Color(hex: app.theme.darkFilledAccentHex),
                                availableWidth: availableWidth,
                                onTogglePlay: {
                                    engine.toggle()
                                    updateNowPlaying()
                                },
                                onPrevious: { skip(-1) },
                                onNext: { advance(automatic: false) },
                                onOpenCustomize: { activeModal = .style },
                                onOpenLyrics: { openLyrics(style: app.audioLyricDisplayStyle) }
                            )
                        }

                    case .cassette:
                        AudioLiveObserverLeaf {
                            CassetteDeckStageView(
                                title: embeddedTitle ?? current.title,
                                subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                                statusText: playbackStatusText,
                                artwork: displayedArtwork,
                                fallbackSymbol: current.symbol,
                                palette: meshColors,
                                isPlaying: engine.playing,
                                speedRate: engine.effectiveVarispeedRate,
                                progress: playbackProgress,
                                rotationClock: vinylClock,
                                stageInk: stageInk,
                                secondaryInk: stageSecondaryInk,
                                accent: stageAccent,
                                accentInk: stageAccentInk,
                                reduceMotion: reduceMotion,
                                availableWidth: availableWidth
                            ) {
                                openLyrics(style: app.audioLyricDisplayStyle)
                            }
                        }

                    case .hifiSpeaker:
                        HiFiSpeakerStageView(
                            title: embeddedTitle ?? current.title,
                            subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                            statusText: playbackStatusText,
                            artwork: displayedArtwork,
                            fallbackSymbol: current.symbol,
                            palette: meshColors,
                            isPlaying: engine.playing,
                            engine: engine,
                            stageInk: stageInk,
                            secondaryInk: stageSecondaryInk,
                            accent: Color(hex: app.theme.darkFilledAccentHex),
                            reduceMotion: reduceMotion,
                            availableWidth: availableWidth
                        ) {
                            openLyrics(style: app.audioLyricDisplayStyle)
                        }

                    case .spotify:
                        AudioLiveObserverLeaf {
                            SpotifyStageView(
                                title: embeddedTitle ?? current.title,
                                subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                                statusText: playbackStatusText,
                                artwork: displayedArtwork,
                                fallbackSymbol: current.symbol,
                                palette: meshColors,
                                isBookmarked: app.inVault(sourceID: currentSourceID, item: current),
                                currentLyric: currentLyricText,
                                nextLyric: nextLyricText,
                                activeLineID: activeLine,
                                isSynced: lyricsAreSynced,
                                unsyncedPreview: unsyncedLyricPreview,
                                lyricBadge: lines.isEmpty ? nil : lyricFormat.precisionBadge(syncMode: lyricSyncMode),
                                stageInk: stageInk,
                                secondaryInk: stageSecondaryInk,
                                accent: stageAccent,
                                reduceMotion: reduceMotion,
                                availableWidth: availableWidth,
                                availableHeight: availableHeight,
                                onToggleBookmark: { app.toggleVault(sourceID: currentSourceID, item: current) },
                                onOpenFullLyrics: { openLyrics(style: app.audioLyricDisplayStyle) }
                            )
                        }

                    case .lmp:
                        AudioLiveObserverLeaf {
                            LMPMinimalStageView(
                                title: embeddedTitle ?? current.title,
                                subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                                statusText: playbackStatusText,
                                currentLyric: lyricsAreSynced ? currentLyricText : unsyncedLyricPreview,
                                artwork: displayedArtwork,
                                fallbackSymbol: current.symbol,
                                palette: meshColors,
                                stageInk: stageInk,
                                secondaryInk: stageSecondaryInk,
                                accent: stageAccent,
                                availableWidth: availableWidth,
                                availableHeight: availableHeight,
                                onOpenFullLyrics: { openLyrics(style: app.audioLyricDisplayStyle) }
                            )
                        }

                    case .everPlay:
                        EverPlayStudioStageView(
                            title: embeddedTitle ?? current.title,
                            subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                            statusText: playbackStatusText,
                            artwork: displayedArtwork,
                            fallbackSymbol: current.symbol,
                            palette: meshColors,
                            isPlaying: engine.playing,
                            engine: engine,
                            spatialMode: spatialMode,
                            vibeMode: vibeMode,
                            stageInk: stageInk,
                            secondaryInk: stageSecondaryInk,
                            stageInverseInk: stageInverseInk,
                            accent: stageAccent,
                            accentInk: stageAccentInk,
                            reduceMotion: reduceMotion,
                            availableWidth: availableWidth,
                            availableHeight: availableHeight,
                            onQuickSelectSpatial: { mode in
                                spatialMode = mode
                                engine.clearCustomReverbOverride()
                                applyAllDSPAndUpgradeIfNeeded()
                            },
                            onQuickSelectVibe: { mode in
                                vibeMode = mode
                                applyAllDSPAndUpgradeIfNeeded()
                            },
                            onOpenMixStudio: {
                                activeModal = .mixStudio
                            }
                        )
                    }
                }
                .id(playerTemplate)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .scale(scale: 0.92).combined(with: .opacity),
                            removal: .scale(scale: 1.05).combined(with: .opacity)
                        )
                )
            }
        }
    }

    // MARK: - Queue Panel

    private var queuePanel: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Text("Hàng đợi (\(queueEntries.count))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(stageSecondaryInk)
                        Spacer()
                        Button {
                            HapticTap.light()
                            activeModal = .addToPlaylist
                        } label: {
                            Label("Lưu Playlist", systemImage: "text.badge.plus")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(stageInk)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(stageInk.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 4)

                    ForEach(Array(queueEntries.enumerated()), id: \.offset) { idx, entry in
                        let track = entry.item
                        let isPlayingTrack = idx == queueIndex
                        Button {
                            HapticTap.light()
                            queueIndex = idx
                            playCurrent(seek: 0)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isPlayingTrack ? "waveform" : "music.note")
                                    .foregroundStyle(isPlayingTrack ? stageAccent : stageSecondaryInk)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.subheadline.weight(isPlayingTrack ? .semibold : .regular))
                                        .foregroundStyle(stageInk)
                                        .lineLimit(1)
                                    Text(track.artist ?? track.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(stageSecondaryInk)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if let tag = lyricBadgeLabel(for: track) {
                                    Text(tag)
                                        .font(.system(.caption2, design: .monospaced).weight(.semibold))
                                        .foregroundStyle(stageAccent)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(stageInk.opacity(0.08), in: Capsule())
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .frame(minHeight: 44)
                            .background(
                                isPlayingTrack ? stageInk.opacity(0.16) : stageInk.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            SourceDownloadContextMenuItems(sourceID: entry.sourceID, item: track)
                        }
                        .id(idx)
                    }
                }
            }
            .meineCenterActiveItem(
                proxy: proxy,
                id: queueEntries.indices.contains(queueIndex) ? queueIndex : nil,
                totalCount: queueEntries.count,
                trigger: queueIndex,
                reduceMotion: reduceMotion
            )
        }
    }

    private func lyricBadgeLabel(for track: CatalogItem) -> String? {
        if !track.lyricOptions.isEmpty {
            let count = track.lyricOptions.count
            let top = track.lyricOptions[0].formatRaw.uppercased()
            return count > 1 ? "\(top) +\(count - 1)" : top
        }
        let known: [String] = ["TTML", "YRC", "KRC", "QRC", "ELRC", "LRC", "ASS", "SRT", "LYRIC"]
        if let found = track.tags.first(where: { known.contains($0.uppercased()) }) {
            return found.uppercased()
        }
        if let rawURL = track.lyricsURL, let fmt = LyricParser.formatFromFilename(rawURL) {
            return fmt.badge
        }
        if track.lyrics != nil || track.lyricsURL != nil {
            return "LRC"
        }
        return nil
    }

    // MARK: - Multi-Format 6-Style Kinetic Lyrics Engine (Zero Edge Clipping, 120fps Live Sync)

    private var lyricHighlightAccent: Color {
        let isLightBackdrop = (backdropMode == .solidHSB || backdropMode == .metallicSilk) && !app.theme.isDarkHSBCanvas
        let themeHex = isLightBackdrop ? app.theme.lightFilledAccentHex : app.theme.darkFilledAccentHex
        let themeRGB = LyricEffectRGB.parse(hex: themeHex) ?? LyricEffectRGB(r: 0.49, g: 0.83, b: 0.99)
        let artworkRGB = extractVibrantArtworkRGB(isLightBackdrop: isLightBackdrop)
        let resolved = LyricEffectColorMode.resolveRGB(
            mode: app.audioLyricEffectColorMode,
            customHex: app.audioLyricEffectColorHex,
            themeAccentRGB: themeRGB,
            artworkRGB: artworkRGB,
            isLightBackdrop: isLightBackdrop
        )
        return Color(red: resolved.r, green: resolved.g, blue: resolved.b)
    }

    private func extractVibrantArtworkRGB(isLightBackdrop: Bool) -> LyricEffectRGB? {
        var best: (rgb: LyricEffectRGB, score: Double)?
        for color in meshColors {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { continue }
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0
            UIColor(color).getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            // Prefer vibrant artwork colors; gently boost brightness on dark canvases so highlights stay luminous
            let boostedV = isLightBackdrop ? min(max(v, 0.25), 0.72) : max(v, 0.78)
            let boostedS = max(s, 0.35)
            let tuned = UIColor(hue: h, saturation: boostedS, brightness: boostedV, alpha: 1.0)
            var tr: CGFloat = 0, tg: CGFloat = 0, tb: CGFloat = 0, ta: CGFloat = 0
            guard tuned.getRed(&tr, green: &tg, blue: &tb, alpha: &ta) else { continue }
            let score = Double(s) * 0.7 + Double(v) * 0.3
            if best == nil || score > best!.score {
                best = (LyricEffectRGB(r: Double(tr), g: Double(tg), b: Double(tb)), score)
            }
        }
        return best?.rgb
    }

    private func effectiveTranslation(for line: LyricLine) -> String? {
        if showAITranslation, let ai = aiTranslatedLines[line.id], !ai.isEmpty {
            return ai
        }
        return line.translation
    }

    private func lineDuration(for line: LyricLine) -> Double {
        if let end = line.endTime, end > line.time + 0.15 {
            return min(end - line.time, 14.0)
        }
        if let idx = lines.firstIndex(where: { $0.id == line.id }), idx + 1 < lines.count {
            let gap = lines[idx + 1].time - line.time
            if gap > 0.15 { return min(gap, 12.0) }
        }
        return 3.8
    }

    private func resolveMultiAgentStageRoles(in targetLines: [LyricLine]) -> (hasMultiAgent: Bool, primaryAgentID: String?) {
        let hasExplicitRole = targetLines.contains { $0.agentRole != .primary }
        var uniqueAgents: [String] = []
        for rawAgent in targetLines.compactMap(\.agent) where !rawAgent.isEmpty {
            if !uniqueAgents.contains(rawAgent) {
                uniqueAgents.append(rawAgent)
            }
        }
        return (hasExplicitRole || uniqueAgents.count > 1, uniqueAgents.first)
    }

    private func resolvedExplicitAgentRole(
        for line: LyricLine,
        hasMultiAgent: Bool,
        primaryAgentID: String?
    ) -> LyricAgentRole? {
        if line.agentRole != .primary {
            return line.agentRole
        }
        if hasMultiAgent {
            if let agent = line.agent, !agent.isEmpty, let primaryAgentID, agent != primaryAgentID {
                return .secondary
            }
            return .primary
        }
        return nil
    }

    private static func textAlignment(for role: LyricAgentRole?, fallback: TextAlignment) -> TextAlignment {
        guard let role else { return fallback }
        switch role {
        case .primary: return .leading
        case .secondary: return .trailing
        case .chorus: return .center
        }
    }

    private static func frameAlignment(for role: LyricAgentRole?, fallback: Alignment) -> Alignment {
        guard let role else { return fallback }
        switch role {
        case .primary: return .leading
        case .secondary: return .trailing
        case .chorus: return .center
        }
    }

    private static func horizontalAlignment(for role: LyricAgentRole?, fallback: HorizontalAlignment) -> HorizontalAlignment {
        guard let role else { return fallback }
        switch role {
        case .primary: return .leading
        case .secondary: return .trailing
        case .chorus: return .center
        }
    }

    private static func unitPointAnchor(for alignment: Alignment) -> UnitPoint {
        switch alignment {
        case .leading: return .leading
        case .trailing: return .trailing
        default: return .center
        }
    }

    private static func cleanWhisperDisplayText(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while (s.hasPrefix("(") && s.hasSuffix(")")) || (s.hasPrefix("（") && s.hasSuffix("）")) {
            let inner = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            if inner.isEmpty { break }
            s = inner
        }
        return s
    }

    private func centerSpotlightLyricsStage(fullScreen: Bool) -> some View {
        let currentActive = activeLine
        let activeIdx = lines.firstIndex(where: { $0.id == currentActive })
        let prevLine: LyricLine? = activeIdx.flatMap { $0 > 0 ? lines[$0 - 1] : nil }
        let activeObj: LyricLine? = activeIdx.map { lines[$0] }
        let nextLine1: LyricLine? = activeIdx.flatMap { $0 + 1 < lines.count ? lines[$0 + 1] : nil }
        let nextLine2: LyricLine? = activeIdx.flatMap { $0 + 2 < lines.count ? lines[$0 + 2] : nil }
        let agentInfo = resolveMultiAgentStageRoles(in: lines)
        let spotlightKineticStyle: LyricDisplayStyle = (activeLyricEffect == .centerSpotlight)
            ? LyricDisplayStyle.signatureStyle(for: lyricFormat, syncMode: lyricSyncMode)
            : activeLyricEffect

        return VStack(spacing: fullScreen ? 24 : 18) {
            Spacer(minLength: 8)

            // Previous Verse Echo (tap to jump back or exit in portrait full-screen)
            Group {
                if let prev = prevLine {
                    let prevRole = resolvedExplicitAgentRole(for: prev, hasMultiAgent: agentInfo.hasMultiAgent, primaryAgentID: agentInfo.primaryAgentID)
                    Button {
                        if fullScreen && !currentIsLandscape {
                            closeFullLyrics()
                        } else {
                            HapticTap.light()
                            seekTrack(to: max(0, prev.time - effectiveLyricTimeOffset))
                        }
                    } label: {
                        Text(prev.text)
                            .font(CustomFontManager.resolvedFont(choice: app.theme.lyricFontName, size: (fullScreen ? 20 : 17) * lyricFontScale, fallbackDesign: .default).weight(.medium))
                            .foregroundStyle(stageSecondaryInk.opacity(0.44))
                            .multilineTextAlignment(Self.textAlignment(for: prevRole, fallback: .center))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: Self.frameAlignment(for: prevRole, fallback: .center))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(height: 44)
                }
            }

            // Center Spotlight Active Verse (120Hz ProMotion Word-by-Word Kinetic Renderer)
            Group {
                if let active = activeObj {
                    let activeRole = resolvedExplicitAgentRole(
                        for: active,
                        hasMultiAgent: agentInfo.hasMultiAgent,
                        primaryAgentID: agentInfo.primaryAgentID
                    )
                    ActiveKineticLyricRowView(
                        line: active,
                        nextLineTime: nextLine1?.time,
                        translation: effectiveTranslation(for: active),
                        displayStyle: spotlightKineticStyle,
                        syncMode: lyricSyncMode,
                        lyricFormat: lyricFormat,
                        chibi: app.audioLyricChibi,
                        customChibiID: app.audioCustomChibiID,
                        isPlaying: engine.playing,
                        accent: lyricHighlightAccent,
                        stageInk: stageInk,
                        secondaryInk: stageSecondaryInk,
                        fontName: app.theme.lyricFontName,
                        fontSize: (fullScreen ? 32 : 28) * lyricFontScale,
                        centered: activeRole == nil || activeRole == .chorus,
                        isSecondaryDuetAgent: activeRole == .secondary,
                        agentRole: activeRole,
                        userAlignment: .center,
                        vocalEnergyProvider: {
                            engine.liveVocalEnergy()
                        },
                        liveTimeProvider: { date in
                            (scrubState.previewSeconds ?? engine.currentLiveSeconds(at: date)) + effectiveLyricTimeOffset
                        }
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, fullScreen ? 22 : 18)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(stageInk.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .strokeBorder(lyricHighlightAccent.opacity(0.28), lineWidth: 0.9)
                            )
                    )
                    .id(active.id)
                    .transition(
                        reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 16)),
                            removal: .opacity.combined(with: .offset(y: -16))
                        )
                    )
                } else {
                    VStack(spacing: 12) {
                        LyricInterludeBreathingDotsView(
                            isPlaying: engine.playing,
                            accent: lyricHighlightAccent,
                            dotSize: 9,
                            spacing: 10
                        )
                        if let first = lines.first {
                            Text(first.text)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(stageSecondaryInk.opacity(0.62))
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(.vertical, 24)
                    .id(-1)
                }
            }

            // Upcoming 2 Lines Preview (tap to jump ahead or exit in portrait full-screen)
            VStack(spacing: 10) {
                if let next1 = nextLine1 {
                    let next1Role = resolvedExplicitAgentRole(for: next1, hasMultiAgent: agentInfo.hasMultiAgent, primaryAgentID: agentInfo.primaryAgentID)
                    Button {
                        if fullScreen && !currentIsLandscape {
                            closeFullLyrics()
                        } else {
                            HapticTap.light()
                            seekTrack(to: max(0, next1.time - effectiveLyricTimeOffset))
                        }
                    } label: {
                        Text(next1.text)
                            .font(CustomFontManager.resolvedFont(choice: app.theme.lyricFontName, size: (fullScreen ? 21 : 18) * lyricFontScale, fallbackDesign: .default).weight(.medium))
                            .foregroundStyle(stageInk.opacity(0.52))
                            .multilineTextAlignment(Self.textAlignment(for: next1Role, fallback: .center))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: Self.frameAlignment(for: next1Role, fallback: .center))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if let next2 = nextLine2 {
                    let next2Role = resolvedExplicitAgentRole(for: next2, hasMultiAgent: agentInfo.hasMultiAgent, primaryAgentID: agentInfo.primaryAgentID)
                    Button {
                        if fullScreen && !currentIsLandscape {
                            closeFullLyrics()
                        } else {
                            HapticTap.light()
                            seekTrack(to: max(0, next2.time - effectiveLyricTimeOffset))
                        }
                    } label: {
                        Text(next2.text)
                            .font(CustomFontManager.resolvedFont(choice: app.theme.lyricFontName, size: (fullScreen ? 17 : 15) * lyricFontScale, fallbackDesign: .default))
                            .foregroundStyle(stageSecondaryInk.opacity(0.32))
                            .multilineTextAlignment(Self.textAlignment(for: next2Role, fallback: .center))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: Self.frameAlignment(for: next2Role, fallback: .center))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 6)
    }

    private func dynamicLyricsList(
        centered: Bool,
        fullScreenFlow: Bool,
        viewportHeight: CGFloat = 0,
        displayStyle: LyricDisplayStyle = .standard,
        onTapBackground: (() -> Void)? = nil
    ) -> some View {
        let currentActive = activeLine
        let effectiveCentered = centered || displayStyle.isCenteredStyle
        let rowSpacing: CGFloat = {
            if fullScreenFlow { return 26 }
            if displayStyle == .appleVocalStage { return lyricsFull ? 22 : 16 }
            if displayStyle == .editorialCinemaWave { return lyricsFull ? 22 : 16 }
            if displayStyle == .bilingualFocus { return 16 }
            if displayStyle == .editorialWave { return 22 }
            if displayStyle == .kineticFlip { return 24 }
            return lyricsFull ? 20 : 14
        }()

        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: app.audioLyricAlignment.swiftUIAlignment, spacing: rowSpacing) {
                    if app.isLyricsDisabled(forTrackID: current.id) {
                        VStack(spacing: 12) {
                            Image(systemName: "text.badge.xmark")
                                .font(.title2)
                                .foregroundStyle(stageSecondaryInk.opacity(0.75))
                            Text("Đã tắt lời cho bài hát này")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(stageSecondaryInk)
                            Button {
                                HapticTap.light()
                                app.setLyricsDisabled(false, forTrackID: current.id)
                                syncActiveLyricsToApp()
                            } label: {
                                Label("Bật lại lời bài hát", systemImage: "text.quote")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(stageInk)
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 40)
                                    .background(stageInk.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, fullScreenFlow ? 140 : 48)
                    } else if loadingLyrics && lines.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().tint(stageInk)
                            Text("Đang tải lời bài hát…")
                                .font(.subheadline)
                                .foregroundStyle(stageSecondaryInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, fullScreenFlow ? 140 : 56)
                    } else if lines.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "quote.bubble")
                                .font(.title2)
                                .foregroundStyle(stageSecondaryInk.opacity(0.75))
                            Text("Chưa có lời bài hát")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(stageSecondaryInk)
                            if !fullScreenFlow {
                                Button {
                                    HapticTap.light()
                                    activeModal = .lyricImport
                                } label: {
                                    Label("Nhập tệp lời", systemImage: "doc.badge.plus")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(stageInk)
                                        .padding(.horizontal, 16)
                                        .frame(minHeight: 44)
                                        .background(stageInk.opacity(0.14), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, fullScreenFlow ? 140 : 48)
                    } else {
                        Color.clear.frame(height: fullScreenFlow ? 130 : (lyricsFull ? 14 : 6))

                        if let loop = lyricLoopRange {
                            HStack(spacing: 8) {
                                Image(systemName: "repeat")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(lyricHighlightAccent)
                                Text("Lặp A–B · \(loop.label)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(stageInk)
                                    .lineLimit(1)
                                Button {
                                    HapticTap.light()
                                    lyricLoopRange = nil
                                } label: {
                                    Text("Dừng")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(stageInverseInk)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(lyricHighlightAccent, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(stageInk.opacity(0.10), in: Capsule())
                            .frame(maxWidth: .infinity, alignment: effectiveCentered ? .center : .leading)
                        }

                        if lyricsAreSynced && currentActive < 0 {
                            LyricInterludeBreathingDotsView(
                                isPlaying: engine.playing,
                                accent: displayStyle == .appleVocalStage ? stageInk : lyricHighlightAccent,
                                dotSize: 8,
                                spacing: 8
                            )
                            .frame(maxWidth: .infinity, alignment: effectiveCentered ? .center : .leading)
                            .padding(.vertical, 8)
                            .id(-1)
                        }

                        let agentInfo = resolveMultiAgentStageRoles(in: lines)
                        let fallbackRowAlign: Alignment = effectiveCentered ? .center : app.audioLyricAlignment.frameAlignment

                        ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                            let isActive = lyricsAreSynced ? (line.id == currentActive) : true
                            let nextTime = (idx + 1 < lines.count) ? lines[idx + 1].time : nil
                            let explicitRole = resolvedExplicitAgentRole(
                                for: line,
                                hasMultiAgent: agentInfo.hasMultiAgent,
                                primaryAgentID: agentInfo.primaryAgentID
                            )
                            let isSecondaryDuet = (explicitRole == .secondary)
                            let rowFrameAlignment = Self.frameAlignment(for: explicitRole, fallback: fallbackRowAlign)
                            let signedDistance = lyricsAreSynced
                                ? (currentActive < 0 ? (line.id + 1) : (line.id - currentActive))
                                : 0
                            let distance = max(1, abs(signedDistance))
                            let isUpcoming = signedDistance > 0
                            let lineOpacity: Double = !lyricsAreSynced
                                ? 0.92
                                : {
                                    if isActive { return 1.0 }
                                    if distance == 1 { return isUpcoming ? 0.60 : 0.42 }
                                    if distance == 2 { return isUpcoming ? 0.44 : 0.30 }
                                    return max(0.24, (isUpcoming ? 0.36 : 0.26) - Double(distance - 2) * 0.04)
                                }()
                            let inactiveScale: CGFloat = (!isActive && lyricsAreSynced && (displayStyle == .editorialCinemaWave || displayStyle == .appleVocalStage) && !reduceMotion)
                                ? 0.96
                                : 1.0

                            // Active line uses isolated 120Hz ProMotion TimelineView + Chibi rail while non-active rows stay 0Hz!
                            lyricRowView(
                                line: line,
                                nextLineTime: nextTime,
                                isActive: isActive && lyricsAreSynced,
                                centered: effectiveCentered,
                                fullScreenFlow: fullScreenFlow,
                                displayStyle: displayStyle,
                                isSecondaryDuetAgent: isSecondaryDuet,
                                explicitAgentRole: explicitRole
                            )
                            .padding(.horizontal, fullScreenFlow ? 10 : 4)
                            .scaleEffect(inactiveScale, anchor: Self.unitPointAnchor(for: rowFrameAlignment))
                            .opacity(lineOpacity)
                            .frame(maxWidth: .infinity, alignment: rowFrameAlignment)
                            .id(line.id)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if let onTapBackground {
                                    if lyricsAreSynced {
                                        HapticTap.light()
                                        seekTrack(to: max(0, line.time - effectiveLyricTimeOffset))
                                    } else {
                                        onTapBackground()
                                    }
                                } else if fullScreenFlow {
                                    closeFullLyrics()
                                } else if lyricsAreSynced {
                                    HapticTap.light()
                                    seekTrack(to: max(0, line.time - effectiveLyricTimeOffset))
                                }
                            }
                            .contextMenu {
                                if lyricsAreSynced {
                                    Button {
                                        toggleLyricLoop(line: line, nextLineTime: nextTime)
                                    } label: {
                                        let isThisLoop = lyricLoopRange.map { abs($0.start - max(0, line.time - effectiveLyricTimeOffset)) < 0.1 } ?? false
                                        Label(isThisLoop ? "Tắt lặp câu (A–B)" : "Lặp câu này (A–B)", systemImage: "repeat")
                                    }
                                }
                                Button {
                                    requestAILyricGloss(line: line)
                                } label: {
                                    Label("Giải thích & dịch nghĩa AI", systemImage: "sparkles")
                                }
                                Button {
                                    studioInitialLineID = line.id
                                    showLyricsVideoStudio = true
                                } label: {
                                    Label("Tạo video từ câu này", systemImage: "film.stack")
                                }
                                Button {
                                    sharePicks = [line.id]
                                    transitionModal(to: .share)
                                } label: {
                                    Label("Chia sẻ thẻ lời", systemImage: "square.and.arrow.up")
                                }
                            }
                        }
                        Color.clear.frame(height: fullScreenFlow ? 190 : (lyricsFull ? 84 : 18))
                    }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: fullScreenFlow ? viewportHeight : 0, alignment: .top)
                .contentShape(Rectangle())
                .onTapGesture {
                    if let onTapBackground {
                        onTapBackground()
                    } else if fullScreenFlow {
                        closeFullLyrics()
                    }
                }
            }
            .onAppear {
                guard lyricsAreSynced, !lines.isEmpty else { return }
                let targetID = currentActive >= 0 ? currentActive : lines[0].id
                DispatchQueue.main.async {
                    proxy.scrollTo(targetID, anchor: .center)
                }
            }
            .compatOnChange(of: lines.count) { _, _ in
                guard lyricsAreSynced, !lines.isEmpty else { return }
                let targetID = activeLine >= 0 ? activeLine : lines[0].id
                DispatchQueue.main.async {
                    proxy.scrollTo(targetID, anchor: .center)
                }
            }
            .compatOnChange(of: currentActive) { _, id in
                guard lyricsAreSynced, id >= 0 else { return }
                withAnimation(reduceMotion ? .easeInOut(duration: 0.20) : .spring(response: 0.44, dampingFraction: 0.88)) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func lyricRowView(
        line: LyricLine,
        nextLineTime: Double? = nil,
        isActive: Bool,
        centered: Bool,
        fullScreenFlow: Bool,
        displayStyle: LyricDisplayStyle = .standard,
        isSecondaryDuetAgent: Bool = false,
        explicitAgentRole: LyricAgentRole? = nil
    ) -> some View {
        let baseSize: Double = fullScreenFlow
            ? (isActive ? 29 : 21)
            : (lyricsFull ? (isActive ? 26 : 20) : (isActive ? 19 : 15))
        let scaledSize = baseSize * lyricFontScale
        let fallbackDesign: Font.Design = (displayStyle == .editorialWave) ? .serif : (displayStyle == .typewriterGlow ? .monospaced : .default)
        let font = CustomFontManager.resolvedFont(choice: app.theme.lyricFontName, size: scaledSize, fallbackDesign: fallbackDesign)
        let translation = effectiveTranslation(for: line)

        if isActive && lyricsAreSynced {
            let coreActive = ActiveKineticLyricRowView(
                line: line,
                nextLineTime: nextLineTime,
                translation: translation,
                displayStyle: displayStyle,
                syncMode: lyricSyncMode,
                lyricFormat: lyricFormat,
                chibi: app.audioLyricChibi,
                customChibiID: app.audioCustomChibiID,
                isPlaying: engine.playing,
                accent: lyricHighlightAccent,
                stageInk: stageInk,
                secondaryInk: stageSecondaryInk,
                fontName: app.theme.lyricFontName,
                fontSize: scaledSize,
                centered: centered,
                isSecondaryDuetAgent: isSecondaryDuetAgent,
                agentRole: explicitAgentRole,
                userAlignment: app.audioLyricAlignment,
                vocalEnergyProvider: {
                    engine.liveVocalEnergy()
                },
                liveTimeProvider: { date in
                    (scrubState.previewSeconds ?? engine.currentLiveSeconds(at: date)) + effectiveLyricTimeOffset
                }
            )

            switch displayStyle {
            case .bilingualFocus:
                coreActive
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .modifier(ActiveLyricGlassCardModifier(active: true, accent: lyricHighlightAccent))
            case .editorialWave:
                HStack(alignment: .top, spacing: 12) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(LinearGradient(colors: [lyricHighlightAccent, stageInk.opacity(0.85)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 3.5)
                        .padding(.vertical, 3)
                    coreActive
                        .padding(.leading, 4)
                }
            default:
                coreActive
                    .padding(.vertical, 4)
            }
        } else {
            let fallbackHoriz: HorizontalAlignment = centered ? .center : app.audioLyricAlignment.swiftUIAlignment
            let fallbackText: TextAlignment = centered ? .center : app.audioLyricAlignment.textAlignment
            let inactiveAlign = Self.horizontalAlignment(for: explicitAgentRole ?? (isSecondaryDuetAgent ? .secondary : nil), fallback: fallbackHoriz)
            let inactiveTextAlign = Self.textAlignment(for: explicitAgentRole ?? (isSecondaryDuetAgent ? .secondary : nil), fallback: fallbackText)

            VStack(alignment: inactiveAlign, spacing: 6) {
                Text(line.text)
                    .font(font.weight(displayStyle == .bilingualFocus || displayStyle == .kineticFlip || displayStyle == .appleVocalStage || displayStyle == .editorialCinemaWave ? .semibold : .medium))
                    .foregroundStyle(stageInk)
                    .fixedSize(horizontal: false, vertical: true)

                if !line.backgroundLines.isEmpty {
                    ForEach(line.backgroundLines) { bg in
                        let cleanBg = Self.cleanWhisperDisplayText(bg.text)
                        if displayStyle == .appleVocalStage {
                            Text(cleanBg)
                                .font(CustomFontManager.resolvedFont(choice: app.theme.lyricFontName, size: max(11, scaledSize * 0.72), fallbackDesign: .default).italic())
                                .foregroundStyle(stageSecondaryInk.opacity(0.68))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3.5)
                                .background(stageInk.opacity(0.07), in: Capsule())
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("(\(cleanBg))")
                                .font(CustomFontManager.resolvedFont(choice: app.theme.lyricFontName, size: max(11, scaledSize * 0.72), fallbackDesign: .default).italic())
                                .foregroundStyle(stageSecondaryInk.opacity(0.62))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if let trans = translation, !trans.isEmpty {
                    Text(trans)
                        .font(CustomFontManager.resolvedFont(choice: app.theme.lyricFontName, size: max(12, scaledSize * 0.64), fallbackDesign: .default))
                        .foregroundStyle(stageSecondaryInk.opacity(0.72))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(inactiveTextAlign)
            .padding(.horizontal, displayStyle == .bilingualFocus ? 10 : 0)
            .padding(.vertical, displayStyle == .bilingualFocus ? 6 : 0)
        }
    }

    // MARK: - Crisp Zero-Animation Active Lyric Styles

    @ViewBuilder
    private func waveRippleText(line: LyricLine, font: Font) -> some View {
        let accent = lyricHighlightAccent
        if lyricSyncMode == .wordSynced && !line.words.isEmpty {
            let liveNow = (scrubState.previewSeconds ?? engine.currentLiveSeconds(at: Date())) + effectiveLyricTimeOffset
            wordSyncedText(words: line.words, now: liveNow, font: font, highlightColor: accent)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(line.text)
                .font(font.weight(.bold))
                .foregroundStyle(stageInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func typewriterGlowText(line: LyricLine, font: Font) -> some View {
        Text(line.text)
            .font(font.weight(.bold))
            .foregroundColor(stageInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func cometSweepText(line: LyricLine, font: Font) -> some View {
        let accent = lyricHighlightAccent
        VStack(spacing: 8) {
            Text(line.text)
                .font(font.weight(.bold))
                .foregroundStyle(stageInk)
                .fixedSize(horizontal: false, vertical: true)
            Capsule()
                .fill(LinearGradient(colors: [accent.opacity(0.45), accent], startPoint: .leading, endPoint: .trailing))
                .frame(maxWidth: 160, minHeight: 2.5, maxHeight: 2.5)
        }
    }

    @ViewBuilder
    private func liquidPulseText(line: LyricLine, font: Font) -> some View {
        let accent = lyricHighlightAccent
        let liveNow = (scrubState.previewSeconds ?? engine.currentLiveSeconds(at: Date())) + effectiveLyricTimeOffset
        Group {
            if lyricSyncMode == .wordSynced && !line.words.isEmpty {
                wordSyncedText(words: line.words, now: liveNow, font: font, highlightColor: accent)
            } else {
                Text(line.text)
                    .font(font.weight(.bold))
                    .foregroundStyle(stageInk)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(accent.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(accent.opacity(0.28), lineWidth: 0.9)
                )
        )
    }

    @ViewBuilder
    private func karaokeSweepText(line: LyricLine, font: Font, centered: Bool, showGlowBar: Bool) -> some View {
        let accent = lyricHighlightAccent
        let liveNow = (scrubState.previewSeconds ?? engine.currentLiveSeconds(at: Date())) + effectiveLyricTimeOffset
        VStack(alignment: centered ? .center : .leading, spacing: 8) {
            if lyricSyncMode == .wordSynced && !line.words.isEmpty {
                wordSyncedText(words: line.words, now: liveNow, font: font, highlightColor: accent)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(line.text)
                    .font(font.weight(.bold))
                    .foregroundStyle(stageInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if showGlowBar && lyricsAreSynced {
                Capsule()
                    .fill(accent.opacity(0.75))
                    .frame(width: 96, height: 3)
            }
        }
        .multilineTextAlignment(centered ? .center : .leading)
    }

    private func wordSyncedText(words: [LyricWord], now: Double, font: Font, highlightColor: Color? = nil) -> Text {
        var combined = Text("")
        for (idx, word) in words.enumerated() {
            let end = max(word.time + 0.06, word.endTime ?? (word.time + 0.30))
            let progress = min(max((now - word.time) / (end - word.time), 0), 1)
            let opacity: Double
            if progress >= 0.85 {
                opacity = 1.0
            } else if progress > 0 {
                opacity = 0.56 + 0.44 * progress
            } else {
                opacity = 0.36
            }
            let spacer = (idx + 1 < words.count && word.trailingSpace) ? " " : ""
            let resolvedColor: Color
            if let highlightColor, progress > 0.02 && progress < 0.92 {
                resolvedColor = highlightColor
            } else {
                resolvedColor = stageInk.opacity(opacity)
            }
            let segment = Text(word.text + spacer)
                .font(font.weight(.bold))
                .foregroundColor(resolvedColor)
            combined = combined + segment
        }
        return combined
    }

    // MARK: - Timeline & Transport

    private var timeline: some View {
        AudioTimelineBarView(
            engine: engine,
            trackID: current.id,
            tint: stageAccent,
            stageInk: stageInk,
            secondaryInk: stageSecondaryInk,
            reduceMotion: reduceMotion,
            onPreviewChange: { preview in
                scrubState.setPreview(preview)
                syncTrackedActiveLine(at: preview)
            },
            onCommitSeek: { target in
                seekTrack(to: target)
                updateNowPlaying()
                if currentIsLandscape {
                    scheduleLandscapeAutoHide()
                }
            }
        )
    }

    private var transport: some View {
        let pillShape = app.theme.uiTemplate.pillShape()

        return VStack(spacing: 6) {
            if let left = sleepLeftText {
                HStack(spacing: 5) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(stageAccent)
                    Text("Hẹn tắt · \(left)")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(stageInk)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .meinePlayerGlass(in: pillShape, cornerRadius: 999, tone: .pill, tint: isLightStageBackdrop ? .white : nil)
                .overlay(pillShape.strokeBorder(stageAccent.opacity(0.42), lineWidth: 0.7))
            }

            HStack(spacing: 22) {
                IconButton(
                    systemName: repeatSymbol,
                    tooltip: repeatTip,
                    isActive: repeatMode != .off,
                    activeColor: stageAccent,
                    foregroundColor: stageInk
                ) {
                    cycleRepeat()
                }
                IconButton(
                    systemName: "backward.fill",
                    tooltip: "Bài trước",
                    foregroundColor: stageInk
                ) {
                    skip(-1)
                }
                Button {
                    if suppressPlayTap {
                        suppressPlayTap = false
                        return
                    }
                    HapticTap.medium()
                    engine.toggle()
                    updateNowPlaying()
                } label: {
                    let orbShape = app.theme.uiTemplate.playOrbShape()
                    Image(systemName: engine.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 26, weight: .bold))
                        .compatContentTransitionSymbolReplace()
                        .offset(x: engine.playing ? 0 : 2)
                        .foregroundStyle(stageInk)
                        .frame(width: 68, height: 68)
                        .background(stageInk.opacity(0.20), in: orbShape)
                        .overlay(
                            orbShape
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [stageInk.opacity(0.52), stageInk.opacity(0.14)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1.0
                                )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(engine.playing ? "Tạm dừng" : "Phát")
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
                    Text(engine.playing ? "Tạm dừng phát nhạc" : "Phát nhạc")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .compatPresentationCompactAdaptationPopover()
                        .meineSheetPresentation()
                }
                IconButton(
                    systemName: "forward.fill",
                    tooltip: "Bài sau",
                    foregroundColor: stageInk
                ) {
                    advance(automatic: false)
                }
                IconButton(
                    systemName: "shuffle",
                    tooltip: shuffle ? "Tắt phát ngẫu nhiên" : "Bật phát ngẫu nhiên",
                    isActive: shuffle,
                    activeColor: stageAccent,
                    foregroundColor: stageInk
                ) {
                    shuffle.toggle()
                    app.activeAudioShuffle = shuffle
                    rebuildOrder()
                    pinCurrentNeighbors()
                    if !engine.isAutomixing {
                        automixPrepTask?.cancel()
                        automixPrepTask = nil
                        automixArmedTrackID = nil
                    }
                }
            }
            .foregroundStyle(stageInk)
        }
    }

    // MARK: - Drawer 1: 10-Band Real-Time Audiophile EQ & Low-Shelf Bass Boost

    private var eqDrawer: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Bộ chỉnh âm EQ")
                .font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AudioEQPreset.allCases) { preset in
                        let selected = activePreset == preset
                        Button {
                            HapticTap.selection()
                            activePreset = preset
                            bands = preset.gains
                            app.audioPreset = preset
                            app.audioBands = bands
                            applyAllDSPAndUpgradeIfNeeded()
                        } label: {
                            Text(preset.title)
                                .font(.caption.weight(selected ? .semibold : .medium))
                                .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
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

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(AudioEQBands.frequencies.indices, id: \.self) { index in
                        VerticalEQBar(
                            label: hzLabel(AudioEQBands.frequencies[index]),
                            gain: Binding(
                                get: { bands[index] },
                                set: {
                                    bands[index] = $0
                                    app.audioBands = bands
                                    applyAllDSPAndUpgradeIfNeeded()
                                }
                            ),
                            accent: app.theme.filledAccentColor
                        )
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(height: 170)

            Divider()

            MeineAudioAmplifierCard(
                preampDB: Binding(
                    get: { app.audioPreampDB },
                    set: { app.audioPreampDB = min(max($0, -12.0), 12.0) }
                ),
                volumeBoost: Binding(
                    get: { app.audioVolumeBoost },
                    set: { app.audioVolumeBoost = min(max($0, 1.0), 3.0) }
                ),
                accent: app.theme.filledAccentColor,
                onChanged: {
                    engine.applyAmplifier(preampDB: Float(app.audioPreampDB), volumeBoost: Float(app.audioVolumeBoost))
                    if !engine.isCurrentStreamHLS && engine.needsAutoFallbackUpgrade {
                        triggerLocalDSPFallbackUpgrade()
                    }
                },
                onCommit: {
                    app.persistSoon()
                    if engine.hotSwapToVLCForHLSAmplifierIfNeeded() {
                        app.showHUD("Đã bật khuếch đại âm thanh (VLC DSP)")
                    }
                }
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Tăng Bass")
                    Spacer()
                    Text("+\(Int(bassBoost)) dB").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(bassBoost) },
                        set: {
                            bassBoost = Float($0)
                            app.audioBassBoost = bassBoost
                            applyAllDSPAndUpgradeIfNeeded()
                        }
                    ),
                    in: 0...12,
                    step: 0.5
                )
                .tint(app.theme.filledAccentColor)

                HStack {
                    Text("Chuyển bài mượt")
                    Spacer()
                    Text(crossfade <= 0.1 ? "Tắt" : "\(Int(crossfade))s").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { crossfade },
                        set: {
                            crossfade = $0
                            app.audioCrossfade = $0
                            app.persistSoon()
                            if !engine.isAutomixing {
                                automixPrepTask?.cancel()
                                automixPrepTask = nil
                                automixArmedTrackID = nil
                            }
                        }
                    ),
                    in: 0...12,
                    step: 1
                )
                .tint(app.theme.filledAccentColor)
            }

            Toggle("Cân bằng âm lượng", isOn: Binding(
                get: { replayGainEnabled },
                set: {
                    replayGainEnabled = $0
                    app.audioReplayGainEnabled = $0
                    app.persistSoon()
                }
            ))
            .tint(app.theme.filledAccentColor)

            Toggle("Phát liền mạch", isOn: Binding(
                get: { gaplessEnabled },
                set: {
                    gaplessEnabled = $0
                    app.audioGaplessEnabled = $0
                    app.persistSoon()
                    if !engine.isAutomixing {
                        automixPrepTask?.cancel()
                        automixPrepTask = nil
                        automixArmedTrackID = nil
                    }
                }
            ))
            .tint(app.theme.filledAccentColor)
        }
    }

    // MARK: - Drawer 2: 10 Templates, Custom Cover/Backdrop Photos, Dynamic Backdrops, Lyrics & Fonts

    private var styleCoverSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                PlayerCoverArtView(
                    artwork: displayedArtwork,
                    fallbackSymbol: current.symbol,
                    palette: meshColors,
                    size: 44,
                    cornerRadius: 10
                )
                Text("Ảnh bìa")
                    .font(.subheadline.weight(.semibold))
                Spacer()
            }

            HStack(spacing: 10) {
                CompatPhotosPicker(selection: $customCoverItem, matching: .images) {
                    Label(customCoverImage == nil ? "Đổi ảnh bìa" : "Đổi lại", systemImage: "square.stack.fill")
                }
                .buttonStyle(MeineButtonStyle(.primary, compact: true))

                if customCoverImage != nil {
                    Button(role: .destructive) {
                        let trackID = current.id
                        customCoverImage = nil
                        customCoverItem = nil
                        app.activeAudioArtwork = artworkImage
                        Task.detached(priority: .utility) {
                            PlayerCustomArtStore.clearCover(for: trackID)
                        }
                        if customBackdropImage == nil {
                            if let art = artworkImage {
                                meshColors = ArtworkColorExtractor.palette(from: art, fallbackSeed: current.title)
                            } else {
                                meshColors = ArtworkColorExtractor.deterministicPalette(for: current.title + (current.artist ?? ""))
                            }
                        }
                        updateNowPlaying()
                        app.showHUD("Đã khôi phục ảnh bìa")
                    } label: {
                        Label("Mặc định", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                }
            }
        }
    }

    private var styleBackdropSection: some View {
        let hasCustomPhoto = customBackdropImage != nil
        let activeBlurBinding = Binding<Double>(
            get: { hasCustomPhoto ? customBackdropBlur : artworkBackdropBlur },
            set: { newVal in
                let clamped = min(max(newVal, 0), 32)
                if hasCustomPhoto {
                    customBackdropBlur = clamped
                    app.audioCustomBackdropBlur = clamped
                } else {
                    artworkBackdropBlur = clamped
                    app.audioArtworkBackdropBlur = clamped
                }
                if backdropMode != .blurredArtwork {
                    backdropMode = .blurredArtwork
                    app.audioBackdropMode = .blurredArtwork
                }
                app.persistSoon()
            }
        )
        let currentBlur = activeBlurBinding.wrappedValue

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Group {
                    if let bg = displayedBackdropImage {
                        Image(uiImage: bg)
                            .resizable()
                            .scaledToFill()
                            .scaleEffect(currentBlur > 0.5 ? 1.16 : 1.0)
                            .blur(radius: CGFloat(min(currentBlur * 0.45, 14)))
                    } else {
                        LinearGradient(colors: meshColors.isEmpty ? [.indigo, .black] : meshColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(app.theme.uiTemplate.controlShape())
                .overlay(
                    app.theme.uiTemplate.controlShape()
                        .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.8)
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Ảnh nền & Độ mờ")
                        .font(.subheadline.weight(.semibold))
                    Text(hasCustomPhoto ? "Ảnh cá nhân đang áp dụng" : "Ảnh bìa bài hát làm nền")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 10) {
                CompatPhotosPicker(selection: $customBackdropItem, matching: .images) {
                    Label(hasCustomPhoto ? "Đổi ảnh khác" : "Chọn ảnh nền", systemImage: "photo.on.rectangle.angled")
                }
                .buttonStyle(MeineButtonStyle(.primary, compact: true))

                if hasCustomPhoto {
                    Button(role: .destructive) {
                        let trackID = current.id
                        let wasGlobal = customBackdropGlobal
                        customBackdropImage = nil
                        customBackdropItem = nil
                        Task.detached(priority: .utility) {
                            PlayerCustomArtStore.clearTrackBackdrop(for: trackID)
                            if wasGlobal { PlayerCustomArtStore.clearBackdrop() }
                        }
                        if let art = displayedArtwork {
                            meshColors = ArtworkColorExtractor.palette(from: art, fallbackSeed: current.title)
                        } else {
                            meshColors = ArtworkColorExtractor.deterministicPalette(for: current.title + (current.artist ?? ""))
                        }
                        app.showHUD("Đã khôi phục ảnh nền")
                    } label: {
                        Label("Mặc định", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                }
            }

            if hasCustomPhoto {
                Toggle("Dùng ảnh này cho mọi bài hát", isOn: $customBackdropGlobal)
                    .font(.caption)
                    .tint(app.theme.filledAccentColor)
                    .compatOnChange(of: customBackdropGlobal) { _, newVal in
                        app.audioCustomBackdropGlobal = newVal
                        app.persistSoon()
                        let trackID = current.id
                        let activeBg = customBackdropImage
                        Task.detached(priority: .utility) {
                            if newVal {
                                if let activeBg, let jpg = activeBg.jpegData(compressionQuality: 0.88) {
                                    PlayerCustomArtStore.saveBackdropData(jpg)
                                }
                            } else {
                                if let activeBg, let jpg = activeBg.jpegData(compressionQuality: 0.88) {
                                    PlayerCustomArtStore.saveTrackBackdropData(jpg, for: trackID)
                                }
                                PlayerCustomArtStore.clearBackdrop()
                            }
                        }
                    }
            }

            // Always-available Live 0–32 pt Blur Slider (works on BOTH Personal Photo & Album Artwork!)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(hasCustomPhoto ? "Độ mờ ảnh nền" : "Độ mờ nền trình phát")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(currentBlur < 0.5 ? "Rõ nét (0 pt)" : "\(Int(currentBlur.rounded())) pt")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
                Slider(value: activeBlurBinding, in: 0...32, step: 1)
                    .tint(app.theme.filledAccentColor)
                    .accessibilityLabel("Độ mờ ảnh nền trình phát")

                HStack(spacing: 8) {
                    ForEach([(0.0, "Rõ nét"), (8.0, "Nhẹ"), (18.0, "Vừa"), (28.0, "Sâu")], id: \.0) { preset, label in
                        let selected = abs(currentBlur - preset) < 1.5
                        Button {
                            HapticTap.selection()
                            activeBlurBinding.wrappedValue = preset
                        } label: {
                            Text(label)
                                .font(.caption2.weight(selected ? .bold : .medium))
                                .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(
                                    selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                    in: app.theme.uiTemplate.pillShape()
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var styleLandscapeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Xoay ngang")
                .font(.subheadline.weight(.semibold))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AudioLandscapeTemplate.allCases) { tpl in
                        let selected = landscapeTemplate == tpl
                        Button {
                            HapticTap.selection()
                            landscapeTemplate = tpl
                            app.audioLandscapeTemplate = tpl
                            app.persistSoon()
                        } label: {
                            Label(tpl.title, systemImage: tpl.symbol)
                                .font(.caption.weight(selected ? .semibold : .medium))
                                .lineLimit(1)
                                .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .background(
                                    selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                    in: app.theme.uiTemplate.pillShape()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// Clean Player Appearance Drawer ONLY (all Lyrics settings live inside the Lyrics screen!)
    private var styleDrawer: some View {
        @CompatBindable var theme = app.theme
        let controlShape = app.theme.uiTemplate.controlShape()
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Giao diện phát")
                    .font(.headline)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(AudioPlayerTemplate.allCases) { tpl in
                        let selected = playerTemplate == tpl
                        Button {
                            HapticTap.selection()
                            playerTemplate = tpl
                            app.audioPlayerTemplate = tpl
                            app.persistSoon()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: tpl.symbol)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                                    .frame(width: 22)
                                Text(tpl.shortName)
                                    .font(.subheadline.weight(selected ? .bold : .medium))
                                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 48)
                            .background(
                                selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                in: controlShape
                            )
                            .overlay(
                                controlShape
                                    .strokeBorder(selected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: selected ? 1 : 0.65)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()
            styleCoverSection
            Divider()
            styleBackdropSection
            Divider()
            styleLandscapeSection
            Divider()

            VStack(alignment: .leading, spacing: 12) {
                Text("Nền động")
                    .font(.subheadline.weight(.semibold))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AudioBackdropMode.allCases) { mode in
                            let selected = backdropMode == mode
                            Button {
                                HapticTap.selection()
                                backdropMode = mode
                                app.audioBackdropMode = mode
                                app.persistSoon()
                            } label: {
                                Label(mode.title, systemImage: mode.symbol)
                                    .font(.caption.weight(selected ? .semibold : .medium))
                                    .lineLimit(1)
                                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(
                                        selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                        in: controlShape
                                    )
                                    .overlay(
                                        controlShape
                                            .strokeBorder(selected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: selected ? 1 : 0.65)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if backdropMode.usesPaletteTint {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(AudioEffectPalette.allCases) { pal in
                                let picked = effectPalette == pal
                                Button {
                                    HapticTap.selection()
                                    effectPalette = pal
                                    app.audioEffectPalette = pal
                                    app.persistSoon()
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(
                                                LinearGradient(
                                                    colors: [Color(hex: pal.primaryHex), Color(hex: pal.secondaryHex)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                            .frame(width: 14, height: 14)
                                        Text(pal.title)
                                            .font(.caption.weight(picked ? .semibold : .medium))
                                            .lineLimit(1)
                                            .foregroundStyle(picked ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(
                                        picked ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                        in: controlShape
                                    )
                                    .overlay(
                                        controlShape
                                            .strokeBorder(picked ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: picked ? 1 : 0.65)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else if backdropMode == .metallicSilk {
                    MetallicFinishPickerView(selection: $theme.metallicFinish) {
                        app.persistSoon()
                    }
                } else if backdropMode == .solidHSB {
                    HSBColorMatrixView(color: $theme.background) {
                        app.persistSoon()
                    }
                }
            }
        }
    }

    // MARK: - Self-Contained Lyrics Settings Drawer (Opened 1-Tap Directly Inside Lyrics Screen!)

    private var lyricsSettingsDrawer: some View {
        let controlShape = app.theme.uiTemplate.controlShape()
        let pillShape = app.theme.uiTemplate.pillShape()
        let lyricsBlurBinding = Binding<Double>(
            get: { lyricsBlurMatchesPlayer ? activePlayerBlurRadius : lyricsBackdropBlur },
            set: { newVal in
                let clamped = min(max(newVal, 0), 32)
                if lyricsBlurMatchesPlayer {
                    lyricsBlurMatchesPlayer = false
                    app.audioLyricsBlurMatchesPlayer = false
                }
                lyricsBackdropBlur = clamped
                app.audioLyricsBackdropBlur = clamped
                if backdropMode != .blurredArtwork {
                    backdropMode = .blurredArtwork
                    app.audioBackdropMode = .blurredArtwork
                }
                app.persistSoon()
            }
        )
        let fontScaleBinding = Binding<Double>(
            get: { lyricFontScale },
            set: { newVal in
                let clamped = min(max(newVal, 0.85), 1.35)
                lyricFontScale = clamped
                app.audioLyricFontScale = clamped
                app.persistSoon()
            }
        )

        let devKey = engine.currentOutputDeviceKey
        let devOffset = app.deviceLyricOffset(forDeviceKey: devKey)
        let isDisabledHere = app.isLyricsDisabled(forTrackID: current.id)

        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Tuỳ chỉnh lời bài hát")
                    .font(.headline)
                Spacer()
                Text(lyricFormat.precisionBadge(syncMode: lyricSyncMode))
                    .font(.system(.caption2, design: .monospaced).weight(.bold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(app.theme.chipUnselectedFill, in: pillShape)
            }

            // IMG_5168 Quick Controls: Alignment + Search All APIs, Size Presets, Delay + Per-Device Delay, Stacked API Picker
            LyricsQuickControlTopBar(
                alignment: app.audioLyricAlignment,
                isSearching: isSearchingAllLyricsAPIs,
                accent: app.theme.filledAccentColor,
                ink: app.theme.inkColor,
                selectedInk: app.theme.filledAccentInkColor,
                chipFill: app.theme.chipUnselectedFill,
                borderColor: app.theme.hairlineBorderColor,
                onSelectAlignment: { align in
                    app.audioLyricAlignment = align
                    app.persistSoon()
                },
                onSearchAllAPIs: {
                    let q = lyricsSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                    searchAllLyricsAPIsForCurrentTrack(customQuery: q.isEmpty ? nil : q)
                }
            )

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField(
                        "Tìm lời bài hát, ca sĩ (VD: \(MeineNativeMusicEngine.stripTrackNoise(embeddedTitle ?? current.title)))",
                        text: $lyricsSearchQuery
                    )
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit {
                        let q = lyricsSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        searchAllLyricsAPIsForCurrentTrack(customQuery: q.isEmpty ? nil : q)
                    }
                    if !lyricsSearchQuery.isEmpty {
                        Button {
                            lyricsSearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 40)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65))

                Button {
                    HapticTap.light()
                    let q = lyricsSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                    searchAllLyricsAPIsForCurrentTrack(customQuery: q.isEmpty ? nil : q)
                } label: {
                    Text("Tìm")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .background(app.theme.filledAccentColor, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isSearchingAllLyricsAPIs)
            }

            LyricsSizePresetRow(
                fontScale: lyricFontScale,
                accent: app.theme.filledAccentColor,
                ink: app.theme.inkColor,
                selectedInk: app.theme.filledAccentInkColor,
                chipFill: app.theme.chipUnselectedFill,
                borderColor: app.theme.hairlineBorderColor,
                onSelectScale: { scale in
                    let clamped = min(max(scale, 0.85), 1.35)
                    lyricFontScale = clamped
                    app.audioLyricFontScale = clamped
                    app.persistSoon()
                }
            )

            LyricsDelayAndDeviceCard(
                globalDelay: lyricTimeOffset,
                deviceName: engine.currentOutputDeviceName,
                deviceSymbol: engine.currentOutputDeviceSymbol,
                deviceDelay: devOffset,
                accent: app.theme.filledAccentColor,
                ink: app.theme.inkColor,
                chipFill: app.theme.chipUnselectedFill,
                borderColor: app.theme.hairlineBorderColor,
                onStepGlobal: { delta in
                    adjustLyricOffset(by: delta)
                },
                onResetGlobal: {
                    setLyricOffset(0)
                },
                onStepDevice: { delta in
                    app.setDeviceLyricOffset(devOffset + delta, forDeviceKey: devKey)
                    syncActiveLyricsToApp()
                },
                onResetDevice: {
                    app.setDeviceLyricOffset(0, forDeviceKey: devKey)
                    syncActiveLyricsToApp()
                }
            )

            LyricsAPICandidatePickerCard(
                options: availableLyricOptions,
                selectedID: selectedLyricOptionID,
                isDisabledForTrack: isDisabledHere,
                accent: app.theme.filledAccentColor,
                ink: app.theme.inkColor,
                chipFill: app.theme.chipUnselectedFill,
                borderColor: app.theme.hairlineBorderColor,
                onSelectOption: { opt in
                    userPinnedLyricOptionForTrack = true
                    if app.isLyricsDisabled(forTrackID: current.id) {
                        app.setLyricsDisabled(false, forTrackID: current.id)
                    }
                    selectLyricOption(opt)
                },
                onToggleDisableForTrack: { disabled in
                    app.setLyricsDisabled(disabled, forTrackID: current.id)
                    syncActiveLyricsToApp()
                },
                onImportFile: {
                    activeLyricsSubSheet = .lyricPicker
                }
            )

            Button {
                HapticTap.light()
                openLyricsEditor()
            } label: {
                Label("Chỉnh sửa / Nhúng lời", systemImage: "square.and.pencil")
            }
            .buttonStyle(MeineButtonStyle(.secondary, compact: true))

            Divider()

            // 1. Format-Matched Kinetic Lyric Effects + Chibi Companion
            let recommendedSet = Set(LyricDisplayStyle.recommendedStyles(for: lyricFormat, syncMode: lyricSyncMode))
            let bestSuggested = LyricDisplayStyle.signatureStyle(for: lyricFormat, syncMode: lyricSyncMode)
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: autoFormatLyricStyleBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Image(systemName: "wand.and.stars")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(app.theme.filledAccentColor)
                            Text("Tự chọn hiệu ứng")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.inkColor)
                        }
                    }
                }
                .tint(app.theme.filledAccentColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
                )

                HStack {
                    Text("Hiệu ứng chạy lời")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if activeLyricEffect != bestSuggested {
                        Button {
                            HapticTap.selection()
                            app.audioLyricStyleByFormat.removeValue(forKey: currentLyricFormatStyleKey)
                            lyricViewStyle = bestSuggested
                            app.audioLyricDisplayStyle = bestSuggested
                            app.persistSoon()
                        } label: {
                            Label("Dùng gợi ý \(lyricFormat.badge)", systemImage: "wand.and.stars")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("Phù hợp \(lyricFormat.badge)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 8
                ) {
                    ForEach(LyricDisplayStyle.effectStyles) { style in
                        let selected = activeLyricEffect == style
                        let isRecommended = recommendedSet.contains(style)
                        Button {
                            HapticTap.selection()
                            recordManualLyricStyleSelection(style)
                        } label: {
                            HStack(spacing: 4) {
                                Label(style.title, systemImage: style.symbol)
                                    .font(.caption.weight(selected ? .semibold : .medium))
                                    .lineLimit(1)
                                if isRecommended {
                                    Text("Hợp")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(
                                            (selected ? Color.white.opacity(0.24) : app.theme.filledAccentColor.opacity(0.16)),
                                            in: Capsule()
                                        )
                                }
                            }
                            .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(
                                selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                in: controlShape
                            )
                            .overlay(
                                controlShape
                                    .strokeBorder(selected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: selected ? 1 : 0.65)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Nhân vật Chibi nhảy trên chữ")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        CompatPhotosPicker(
                            selection: $customChibiPhotoItem,
                            matching: .images,
                            photoLibrary: .shared()
                        ) {
                            Label("PNG Ảnh", systemImage: "photo.badge.plus")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: pillShape)
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticTap.light()
                            appendingFrameChibiID = nil
                            showChibiFileImporter = true
                        } label: {
                            Label("Tệp PNG", systemImage: "doc.badge.plus")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: pillShape)
                        }
                        .buttonStyle(.plain)
                    }

                    // Built-in mascots row
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(LyricChibiMascot.allCases) { mascot in
                                let picked = app.audioCustomChibiID == nil && app.audioLyricChibi == mascot
                                Button {
                                    HapticTap.selection()
                                    app.audioCustomChibiID = nil
                                    app.audioLyricChibi = mascot
                                    app.persistSoon()
                                } label: {
                                    HStack(spacing: 6) {
                                        if mascot != .none {
                                            LyricChibiSpriteView(
                                                mascot: mascot,
                                                phase: 0.25,
                                                hopHeight: 0,
                                                reduceMotion: true
                                            )
                                            .scaleEffect(0.72)
                                            .frame(width: 26, height: 26)
                                        } else {
                                            Image(systemName: "eye.slash")
                                                .font(.caption.weight(.semibold))
                                        }
                                        Text(mascot.title)
                                            .font(.caption.weight(picked ? .bold : .medium))
                                    }
                                    .foregroundStyle(picked ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(
                                        picked ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                        in: pillShape
                                    )
                                    .overlay(
                                        pillShape.strokeBorder(
                                            picked ? app.theme.filledAccentColor : app.theme.hairlineBorderColor,
                                            lineWidth: picked ? 1 : 0.65
                                        )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // User-imported Transparent PNG Chibis
                    let customChibis = CustomChibiManager.shared.profiles
                    if !customChibis.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(customChibis) { profile in
                                    let picked = app.audioCustomChibiID == profile.id
                                    let thumb = CustomChibiManager.shared.frames(for: profile.id).first
                                    Button {
                                        HapticTap.selection()
                                        app.audioCustomChibiID = profile.id
                                        app.audioLyricChibi = .none
                                        app.persistSoon()
                                    } label: {
                                        HStack(spacing: 7) {
                                            ZStack {
                                                TransparentCheckerboardBackdrop(tileSize: 5)
                                                if let thumb {
                                                    Image(uiImage: thumb)
                                                        .resizable()
                                                        .scaledToFit()
                                                        .padding(2)
                                                }
                                            }
                                            .frame(width: 28, height: 28)
                                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(profile.name)
                                                    .font(.caption.weight(picked ? .bold : .medium))
                                                    .lineLimit(1)
                                                if profile.frameFileNames.count > 1 {
                                                    Text("\(profile.frameFileNames.count) khung")
                                                        .font(.caption2)
                                                        .opacity(0.75)
                                                }
                                            }
                                        }
                                        .foregroundStyle(picked ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                        .padding(.leading, 8)
                                        .padding(.trailing, 12)
                                        .frame(minHeight: 44)
                                        .background(
                                            picked ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                            in: pillShape
                                        )
                                        .overlay(
                                            pillShape.strokeBorder(
                                                picked ? app.theme.filledAccentColor : app.theme.hairlineBorderColor,
                                                lineWidth: picked ? 1 : 0.65
                                            )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if let activeCID = app.audioCustomChibiID,
                           let activeProf = CustomChibiManager.shared.profile(for: activeCID) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Kích thước Chibi")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(Int(activeProf.scale * 100))%")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Slider(
                                    value: Binding(
                                        get: { activeProf.scale },
                                        set: { CustomChibiManager.shared.update(id: activeCID, scale: $0) }
                                    ),
                                    in: 0.75...1.60,
                                    step: 0.05
                                )
                                .tint(app.theme.filledAccentColor)

                                HStack {
                                    Text("Độ nảy khi nhảy chữ")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(Int(activeProf.bounceHeight * 100))%")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Slider(
                                    value: Binding(
                                        get: { activeProf.bounceHeight },
                                        set: { CustomChibiManager.shared.update(id: activeCID, bounceHeight: $0) }
                                    ),
                                    in: 0.40...1.60,
                                    step: 0.10
                                )
                                .tint(app.theme.filledAccentColor)

                                HStack(spacing: 10) {
                                    Button {
                                        HapticTap.light()
                                        appendingFrameChibiID = activeCID
                                        showChibiFileImporter = true
                                    } label: {
                                        Label("+ Thêm khung động", systemImage: "square.stack.3d.up")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))

                                    Spacer()

                                    Button(role: .destructive) {
                                        HapticTap.light()
                                        CustomChibiManager.shared.delete(id: activeCID)
                                        app.audioCustomChibiID = nil
                                        app.persistSoon()
                                        app.showHUD("Đã xóa Chibi tùy chỉnh")
                                    } label: {
                                        Label("Xóa Chibi", systemImage: "trash")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                            .padding(10)
                            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    } else {
                        Text("Ảnh PNG/WebP tách nền.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .compatOnChange(of: customChibiPhotoItem) { _, pickedItem in
                    guard let pickedItem else { return }
                    Task {
                        defer { customChibiPhotoItem = nil }
                        if let data = try? await pickedItem.loadTransferable(type: Data.self) {
                            do {
                                let created = try CustomChibiManager.shared.importTransparentPNG(data: data, name: "Chibi #\(CustomChibiManager.shared.profiles.count + 1)")
                                app.audioCustomChibiID = created.id
                                app.audioLyricChibi = .none
                                app.persistSoon()
                                app.showHUD("Đã thêm Chibi PNG tách nền!")
                            } catch {
                                app.showError(error.localizedDescription)
                            }
                        }
                    }
                }
                .fileImporter(
                    isPresented: $showChibiFileImporter,
                    allowedContentTypes: [.png, .image],
                    allowsMultipleSelection: false
                ) { result in
                    defer { appendingFrameChibiID = nil }
                    switch result {
                    case .success(let urls):
                        guard let url = urls.first else { return }
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        guard let data = try? Data(contentsOf: url) else {
                            app.showError("Không đọc được tệp ảnh PNG đã chọn.")
                            return
                        }
                        do {
                            if let targetID = appendingFrameChibiID {
                                try CustomChibiManager.shared.appendFrame(data: data, to: targetID)
                                app.showHUD("Đã thêm khung hoạt ảnh cho Chibi!")
                            } else {
                                let baseName = url.deletingPathExtension().lastPathComponent
                                let created = try CustomChibiManager.shared.importTransparentPNG(data: data, name: baseName)
                                app.audioCustomChibiID = created.id
                                app.audioLyricChibi = .none
                                app.persistSoon()
                                app.showHUD("Đã nạp Chibi PNG: \(created.name)")
                            }
                        } catch {
                            app.showError(error.localizedDescription)
                        }
                    case .failure(let err):
                        app.showError("Lỗi nạp tệp PNG: \(err.localizedDescription)")
                    }
                }

                lyricEffectColorPickerSection
            }

            Divider()

            // 2. Independent or Synced Lyrics Backdrop Blur (0–32 pt live preview behind half-sheet!)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Độ mờ ảnh nền lời")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    let shownBlur = lyricsBlurBinding.wrappedValue
                    Text(shownBlur < 0.5 ? "Rõ nét (0 pt)" : "\(Int(shownBlur.rounded())) pt")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }

                Toggle("Đồng bộ với độ mờ trình phát", isOn: Binding(
                    get: { lyricsBlurMatchesPlayer },
                    set: { syncOn in
                        lyricsBlurMatchesPlayer = syncOn
                        app.audioLyricsBlurMatchesPlayer = syncOn
                        app.persistSoon()
                    }
                ))
                .font(.caption)
                .tint(app.theme.filledAccentColor)

                Slider(value: lyricsBlurBinding, in: 0...32, step: 1)
                    .tint(app.theme.filledAccentColor)
                    .accessibilityLabel("Độ mờ ảnh nền màn hình lời")

                HStack(spacing: 8) {
                    ForEach([(0.0, "Rõ nét"), (10.0, "Nhẹ"), (18.0, "Vừa"), (28.0, "Sâu")], id: \.0) { preset, label in
                        let selected = !lyricsBlurMatchesPlayer && abs(lyricsBackdropBlur - preset) < 1.5
                        Button {
                            HapticTap.selection()
                            lyricsBlurBinding.wrappedValue = preset
                        } label: {
                            Text(label)
                                .font(.caption2.weight(selected ? .bold : .medium))
                                .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(
                                    selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                    in: pillShape
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            // 3. Fonts & Persisted Font Scale
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Phông chữ & Cỡ chữ")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        HapticTap.light()
                        activeLyricsSubSheet = .fontPicker
                    } label: {
                        Label("Thêm font", systemImage: "plus.circle")
                    }
                    .buttonStyle(MeineButtonStyle(.subtle, fullWidth: false, compact: true))
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        lyricFontChip("system-sans", "SF Pro", vnOK: true)
                        lyricFontChip("system-rounded", "SF Rounded", vnOK: true)
                        lyricFontChip("system-serif", "Serif", vnOK: true)
                        ForEach(CustomFontManager.curatedLyricFonts.filter { $0.fileName != nil }) { spec in
                            lyricFontChip(spec.id, spec.displayName, vnOK: spec.supportsVietnamese)
                        }
                        ForEach(app.customFonts) { rec in
                            lyricFontChip(rec.postScriptName, rec.displayName, vnOK: rec.supportsVietnamese)
                        }
                    }
                }

                HStack {
                    Text("Cỡ chữ lời")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int((lyricFontScale * 100).rounded()))%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
                Slider(value: fontScaleBinding, in: 0.85...1.35, step: 0.05)
                    .tint(app.theme.filledAccentColor)
                    .accessibilityLabel("Cỡ chữ lời bài hát")
            }

            Divider()

            // 4. Sync Offset (Quick Nudges + Fine Slider)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Cân chỉnh nhịp lời")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(String(format: "%+.1fs", lyricTimeOffset))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }

                HStack(spacing: 6) {
                    ForEach([(-0.5, "-0.5s"), (-0.1, "-0.1s"), (0.0, "0s"), (0.1, "+0.1s"), (0.5, "+0.5s")], id: \.1) { delta, title in
                        Button {
                            HapticTap.selection()
                            if delta == 0 {
                                setLyricOffset(0)
                            } else {
                                adjustLyricOffset(by: delta)
                            }
                        } label: {
                            Text(title)
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(app.theme.inkColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(app.theme.chipUnselectedFill, in: pillShape)
                                .overlay(pillShape.strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.6))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Slider(
                    value: Binding(
                        get: { lyricTimeOffset },
                        set: { setLyricOffset($0) }
                    ),
                    in: -5.0...5.0,
                    step: 0.1
                )
                .tint(app.theme.filledAccentColor)
            }

            Divider()

            // 5. AI Bilingual Translation
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Dịch song ngữ AI")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if !aiTranslatedLines.isEmpty {
                        Toggle("", isOn: $showAITranslation)
                            .labelsHidden()
                            .tint(app.theme.filledAccentColor)
                    }
                }

                if !app.textCapableAIProviders.isEmpty {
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
                                    if !aiTranslatedLines.isEmpty {
                                        translateCurrentLyricsWithAI(force: true)
                                    }
                                }
                            }
                        }
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(LyricTranslationLanguage.allCases) { lang in
                            let selected = app.lyricTranslationLanguage == lang
                            Button {
                                HapticTap.selection()
                                app.lyricTranslationLanguage = lang
                                app.persistSoon()
                                translateCurrentLyricsWithAI(force: true)
                            } label: {
                                Text(lang.title)
                                    .font(.caption.weight(selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(
                                        selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                        in: pillShape
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button {
                    HapticTap.light()
                    translateCurrentLyricsWithAI(force: true)
                } label: {
                    Label(translatingLyrics ? "Đang dịch…" : "Dịch lại bằng AI", systemImage: "sparkles")
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                .disabled(lines.isEmpty || translatingLyrics)
            }
        }
        .sheet(item: $activeLyricsSubSheet) { sub in
            switch sub {
            case .fontPicker:
                DocumentPicker(contentTypes: [.font, .data, .item]) { url in
                    importCustomLyricFont(url)
                }
            case .lyricPicker:
                MultiDocumentPicker(contentTypes: [.plainText, .xml, .data, .item]) { urls in
                    importUserLyricFiles(urls)
                }
            }
        }
    }

    private var lyricEffectColorDrawer: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Màu hiệu ứng chạy lời")
                .font(.headline)
            lyricEffectColorPickerSection
        }
    }

    private var lyricEffectColorPickerSection: some View {
        let customColorBinding = Binding<Color>(
            get: { Color(hex: app.audioLyricEffectColorHex) },
            set: { newColor in
                app.audioLyricEffectColorHex = LyricEffectColorMode.normalizeHex(newColor.toHexString())
                app.audioLyricEffectColorMode = .custom
                app.persistSoon()
            }
        )

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Màu hiệu ứng")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(lyricHighlightAccent)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.6))
                    Text(app.audioLyricEffectColorMode.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(app.theme.chipUnselectedFill, in: Capsule())
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(LyricEffectColorMode.allCases) { mode in
                        let selected = app.audioLyricEffectColorMode == mode
                        Button {
                            HapticTap.selection()
                            app.audioLyricEffectColorMode = mode
                            app.persistSoon()
                        } label: {
                            VStack(spacing: 5) {
                                ZStack {
                                    Circle()
                                        .strokeBorder(selected ? app.theme.filledAccentColor : Color.clear, lineWidth: 2)
                                        .frame(width: 38, height: 38)
                                    lyricColorSwatchFill(for: mode)
                                        .frame(width: 30, height: 30)
                                        .clipShape(Circle())
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.7)
                                        )
                                    if mode == .artworkAuto {
                                        Image(systemName: "sparkles")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.white)
                                            .shadow(color: .black.opacity(0.35), radius: 2)
                                    } else if mode == .custom {
                                        Image(systemName: "eyedropper")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(Color.contrastingInk(forHex: app.audioLyricEffectColorHex))
                                    }
                                }
                                .frame(minWidth: 44, minHeight: 44)
                                Text(mode.title)
                                    .font(.caption2.weight(selected ? .bold : .medium))
                                    .foregroundStyle(selected ? app.theme.filledAccentColor : .secondary)
                                    .lineLimit(1)
                            }
                            .frame(minWidth: 48)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Màu hiệu ứng lời \(mode.title)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }

            if app.audioLyricEffectColorMode == .custom {
                ColorPicker("Chọn màu tự do", selection: customColorBinding, supportsOpacity: false)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        app.theme.chipUnselectedFill,
                        in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65)
                    )
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func lyricColorSwatchFill(for mode: LyricEffectColorMode) -> some View {
        switch mode {
        case .artworkAuto:
            AngularGradient(
                colors: meshColors.count >= 2 ? meshColors + [meshColors[0]] : [Color(hex: "#7DD3FC"), Color(hex: "#F472B6"), Color(hex: "#FCD34D"), Color(hex: "#7DD3FC")],
                center: .center
            )
        case .matchTheme:
            app.theme.filledAccentColor
        case .custom:
            Color(hex: app.audioLyricEffectColorHex)
        default:
            Color(hex: mode.swatchHex ?? "#7DD3FC")
        }
    }

    private func lyricFontChip(_ id: String, _ title: String, vnOK: Bool) -> some View {
        let selected = app.theme.lyricFontName == id
        return Button {
            HapticTap.selection()
            app.theme.lyricFontName = id
            app.persistSoon()
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.caption.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                    .lineLimit(1)
                if !id.hasPrefix("system-") {
                    Image(systemName: vnOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(vnOK ? (selected ? app.theme.filledAccentInkColor : app.theme.filledAccentColor) : app.theme.warningColor)
                }
            }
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

    // MARK: - Drawer 3: Âm thanh & Hiệu ứng

    private var audioModeDrawer: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "headphones")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(width: 40, height: 40)
                    .background(app.theme.chipUnselectedFill, in: Circle())
                Text("Âm thanh")
                    .font(.headline)
                Spacer()
            }

            if engine.preparingLocalDSP {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Đang chuẩn bị âm thanh…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
            }

            MeineAudioAmplifierCard(
                preampDB: Binding(
                    get: { app.audioPreampDB },
                    set: { app.audioPreampDB = min(max($0, -12.0), 12.0) }
                ),
                volumeBoost: Binding(
                    get: { app.audioVolumeBoost },
                    set: { app.audioVolumeBoost = min(max($0, 1.0), 3.0) }
                ),
                accent: app.theme.filledAccentColor,
                onChanged: {
                    engine.applyAmplifier(preampDB: Float(app.audioPreampDB), volumeBoost: Float(app.audioVolumeBoost))
                    if !engine.isCurrentStreamHLS && engine.needsAutoFallbackUpgrade {
                        triggerLocalDSPFallbackUpgrade()
                    }
                },
                onCommit: {
                    app.persistSoon()
                    if engine.hotSwapToVLCForHLSAmplifierIfNeeded() {
                        app.showHUD("Đã bật khuếch đại âm thanh (VLC DSP)")
                    }
                }
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: engine.vocalRemovalEnabled ? "mic.slash.fill" : "mic")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(engine.vocalRemovalEnabled ? app.theme.filledAccentColor : .secondary)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Karaoke · Tắt tiếng ca sĩ")
                            .font(.subheadline.weight(.semibold))
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { engine.vocalRemovalEnabled },
                        set: { enabled in
                            HapticTap.selection()
                            if !enabled && (engine.isPlayingAIInstrumentalStem || aiDemucsActiveTrackID == current.id) {
                                restoreOriginalFromAIDemucsStem(keepKaraokeToggleOn: false)
                                return
                            }
                            engine.applyVocalRemoval(enabled: enabled)
                            if enabled && engine.isCurrentStreamHLS {
                                app.showHUD("HLS chưa hỗ trợ tách giọng")
                            } else if enabled && engine.needsAutoFallbackUpgrade {
                                triggerLocalDSPFallbackUpgrade()
                            }
                        }
                    ))
                    .labelsHidden()
                    .tint(app.theme.filledAccentColor)
                }
                if engine.vocalRemovalEnabled {
                    karaokeStrengthControls
                }
            }
            .padding(14)
            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                    .strokeBorder(engine.vocalRemovalEnabled ? app.theme.filledAccentColor.opacity(0.6) : app.theme.hairlineBorderColor, lineWidth: engine.vocalRemovalEnabled ? 1 : 0.65)
            )

            VStack(alignment: .leading, spacing: 8) {
                Text("Không gian")
                    .font(.subheadline.weight(.semibold))
                ForEach(SpatialAudioMode.allCases) { mode in
                    let selected = spatialMode == mode
                    Button {
                        HapticTap.selection()
                        spatialMode = mode
                        engine.clearCustomReverbOverride()
                        applyAllDSPAndUpgradeIfNeeded()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: mode.symbol)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(selected ? app.theme.filledAccentColor : .secondary)
                                .frame(width: 26)
                            Text(mode.title)
                                .font(.subheadline.weight(selected ? .semibold : .regular))
                                .foregroundStyle(app.theme.inkColor)
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .frame(minHeight: 46)
                        .background(
                            selected ? app.theme.filledAccentColor.opacity(0.14) : app.theme.chipUnselectedFill,
                            in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                .strokeBorder(selected ? app.theme.filledAccentColor.opacity(0.65) : app.theme.hairlineBorderColor, lineWidth: selected ? 1 : 0.65)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Hiệu ứng")
                    .font(.subheadline.weight(.semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 106), spacing: 8)], spacing: 8) {
                    ForEach(AudioVibeMode.allCases) { mode in
                        let selected = vibeMode == mode
                        Button {
                            HapticTap.selection()
                            vibeMode = mode
                            applyAllDSPAndUpgradeIfNeeded()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: mode.symbol).font(.caption)
                                Text(mode.title)
                                    .font(.caption.weight(selected ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.horizontal, 8)
                            .background(
                                selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Tốc độ")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(String(format: "%.2gx", engine.effectiveVarispeedRate))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                    ForEach(AudioSpeedPreset.allCases) { preset in
                        let selected = speedPreset == preset
                        Button {
                            HapticTap.selection()
                            speedPreset = preset
                            engine.clearCustomVarispeedOverride()
                            engine.clearCustomReverbOverride()
                            applyAllDSPAndUpgradeIfNeeded()
                        } label: {
                            Text(preset.title)
                                .font(.caption.weight(selected ? .semibold : .medium))
                                .lineLimit(1)
                                .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .padding(.horizontal, 10)
                                .background(
                                    selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Toggle(isOn: Binding(
                    get: { engine.preservePitchForMusic },
                    set: { keepPitch in
                        HapticTap.selection()
                        engine.applyMusicPitchSettings(
                            preservePitch: keepPitch,
                            pitchCents: engine.musicPitchCents
                        )
                        if engine.needsAutoFallbackUpgrade {
                            triggerLocalDSPFallbackUpgrade()
                        }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Giữ cao độ tự nhiên")
                            .font(.caption.weight(.semibold))
                        Text("Đổi tốc độ không làm méo giọng ca sĩ")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(app.theme.filledAccentColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(engine.preservePitchForMusic ? app.theme.filledAccentColor.opacity(0.55) : app.theme.hairlineBorderColor, lineWidth: engine.preservePitchForMusic ? 1 : 0.65)
                )

                let currentSemitones = Int((engine.musicPitchCents / 100.0).rounded())
                let pitchBadge = currentSemitones == 0
                    ? "Gốc (0)"
                    : (currentSemitones > 0 ? "+\(currentSemitones) bán cung" : "\(currentSemitones) bán cung")
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cao độ (Pitch)")
                            .font(.caption.weight(.semibold))
                        Text(pitchBadge)
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(currentSemitones == 0 ? .secondary : app.theme.filledAccentColor)
                    }
                    Spacer(minLength: 4)
                    if currentSemitones != 0 {
                        Button {
                            HapticTap.selection()
                            engine.applyMusicPitchSettings(
                                preservePitch: engine.preservePitchForMusic,
                                pitchCents: 0
                            )
                        } label: {
                            Text("0")
                                .font(.caption2.monospacedDigit().weight(.bold))
                                .foregroundStyle(app.theme.inkColor)
                                .padding(.horizontal, 9)
                                .frame(minHeight: 32)
                                .background(app.theme.chipUnselectedFill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Đặt lại cao độ về gốc")
                    }
                    Stepper(
                        "",
                        value: Binding(
                            get: { Int((engine.musicPitchCents / 100.0).rounded()) },
                            set: { newSemi in
                                HapticTap.selection()
                                let clamped = min(max(newSemi, -12), 12)
                                engine.applyMusicPitchSettings(
                                    preservePitch: engine.preservePitchForMusic,
                                    pitchCents: Float(clamped) * 100.0
                                )
                                if abs(engine.musicPitchCents) > 1 && engine.requiresLocalEngineFallback && !engine.isCurrentStreamHLS {
                                    triggerLocalDSPFallbackUpgrade()
                                }
                            }
                        ),
                        in: -12...12,
                        step: 1
                    )
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(currentSemitones != 0 ? app.theme.filledAccentColor.opacity(0.55) : app.theme.hairlineBorderColor, lineWidth: currentSemitones != 0 ? 1 : 0.65)
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "infinity")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(app.audioAutomixEnabled ? app.theme.filledAccentColor : .secondary)
                    Text("Automix")
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                    Toggle("", isOn: Binding(
                        get: { app.audioAutomixEnabled },
                        set: { newValue in
                            if newValue != app.audioAutomixEnabled {
                                toggleAutomix()
                            }
                        }
                    ))
                    .labelsHidden()
                    .tint(app.theme.filledAccentColor)
                }

                if app.audioAutomixEnabled {
                    HStack {
                        Text("Thời lượng nối")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(app.audioAutomixDuration.rounded()))s")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    Slider(
                        value: Binding(
                            get: { app.audioAutomixDuration },
                            set: {
                                app.audioAutomixDuration = $0
                                app.persistSoon()
                            }
                        ),
                        in: 4...12,
                        step: 1
                    )
                    .tint(app.theme.filledAccentColor)
                }
            }
            .padding(14)
            .background(
                app.audioAutomixEnabled ? app.theme.filledAccentColor.opacity(0.12) : app.theme.chipUnselectedFill,
                in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(app.audioAutomixEnabled ? app.theme.filledAccentColor.opacity(0.45) : app.theme.hairlineBorderColor, lineWidth: 1)
            )

            Button {
                HapticTap.light()
                transitionModal(to: .eq)
            } label: {
                Label("Bộ chỉnh âm EQ", systemImage: "slider.vertical.3")
            }
            .buttonStyle(MeineButtonStyle(.secondary))

            Button {
                HapticTap.medium()
                transitionModal(to: .mixStudio)
            } label: {
                Label("Phòng thu Mix", systemImage: "scissors")
            }
            .buttonStyle(MeineButtonStyle(.primary))

            Button {
                HapticTap.light()
                transitionModal(to: .offlineMediaConverter)
            } label: {
                Label("Cắt / Ghép & Chuyển định dạng", systemImage: "arrow.left.arrow.right.circle")
            }
            .buttonStyle(MeineButtonStyle(.secondary))
        }
    }

    // MARK: - Drawer 4: Sleep Timer

    private var sleepDrawer: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Hẹn giờ tắt")
                .font(.headline)

            HStack(spacing: 8) {
                ForEach([15, 30, 45, 60], id: \.self) { minutes in
                    Button("\(minutes)p") {
                        HapticTap.selection()
                        app.sleepTimer = SleepTimerState(
                            deadline: Date().addingTimeInterval(TimeInterval(minutes * 60)),
                            endOfTrack: false,
                            fadeStarted: nil
                        )
                        activeModal = nil
                        app.showHUD("Hẹn tắt sau \(minutes) phút")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary))
                }
            }

            Button {
                HapticTap.selection()
                app.sleepTimer = SleepTimerState(deadline: nil, endOfTrack: true, fadeStarted: nil)
                automixPrepTask?.cancel()
                automixPrepTask = nil
                automixArmedTrackID = nil
                app.activeAutomixNextIndex = nil
                engine.cancelAutomix()
                activeModal = nil
                app.showHUD("Tự dừng khi hết bài hiện tại")
            } label: {
                Label("Dừng khi hết bài này", systemImage: "stop.circle")
            }
            .buttonStyle(MeineButtonStyle(.primary))

            if app.sleepTimer.deadline != nil || app.sleepTimer.endOfTrack {
                Button("Tắt hẹn giờ", role: .destructive) {
                    app.sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
                    engine.setSleepGain(1.0)
                    activeModal = nil
                }
                .buttonStyle(MeineButtonStyle(.destructive))
            }
        }
    }

    // MARK: - Lyric Share Card Sheet

    private var hasBilingualLyricsAvailable: Bool {
        !aiTranslatedLines.isEmpty
            || lines.contains { !($0.translation ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.text.contains("\n") }
    }

    private var shareTemplateSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mẫu thiệp (\(LyricShareTemplate.allCases.count))")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricShareTemplate.allCases) { tpl in
                        let on = shareTemplate == tpl
                        Button {
                            HapticTap.selection()
                            shareTemplate = tpl
                        } label: {
                            Label(tpl.title, systemImage: tpl.symbol)
                                .font(.caption.weight(on ? .bold : .medium))
                                .foregroundStyle(on ? app.theme.filledAccentInkColor : .primary)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(
                                    on ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                                    in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                        .strokeBorder(on ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: on ? 1 : 0.65)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var shareBackdropSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ảnh nền thiệp")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricShareBackdropSource.allCases) { src in
                        let on = shareBackdropSource == src
                        Button {
                            HapticTap.selection()
                            shareBackdropSource = src
                        } label: {
                            Label(src.title, systemImage: src.symbol)
                                .font(.caption.weight(on ? .bold : .medium))
                                .foregroundStyle(on ? app.theme.filledAccentInkColor : .primary)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(
                                    on ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                                    in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                        .strokeBorder(on ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: on ? 1 : 0.65)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if shareBackdropSource == .customPhoto {
                CompatPhotosPicker(selection: $shareCustomPhotoItem, matching: .images) {
                    Label(shareCustomPhoto == nil ? "Chọn ảnh từ Thư viện" : "Đổi ảnh nền thiệp khác", systemImage: "photo.badge.plus")
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
            }

            if shareBackdropSource == .solidColor {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(LyricShareColorPreset.allCases) { preset in
                            let picked = !shareUseCustomColor && shareColorPreset == preset
                            Button {
                                HapticTap.selection()
                                shareUseCustomColor = false
                                shareColorPreset = preset
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(
                                            LinearGradient(
                                                colors: preset.gradientHexes.map { Color(hex: $0) },
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 18, height: 18)
                                        .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 0.8))
                                    Text(preset.title)
                                        .font(.caption2.weight(picked ? .bold : .medium))
                                }
                                .foregroundStyle(picked ? app.theme.filledAccentInkColor : .primary)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(
                                    picked ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                                    in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                        .strokeBorder(picked ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: picked ? 1 : 0.65)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                ColorPicker("Hoặc chọn màu nền tự do", selection: $shareCustomColor, supportsOpacity: false)
                    .font(.caption.weight(.medium))
                    .compatOnChange(of: shareCustomColor) { _, _ in
                        shareUseCustomColor = true
                    }
            } else {
                Toggle("Làm mờ nền", isOn: $sharePhotoBlur)
                    .font(.caption)
                    .tint(app.theme.filledAccentColor)
            }
        }
    }

    private var shareBilingualSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Kèm bản dịch", isOn: $shareIncludeTranslation)
                .font(.subheadline.weight(.semibold))
                .tint(app.theme.filledAccentColor)

            if shareIncludeTranslation && !hasBilingualLyricsAvailable {
                HStack(spacing: 10) {
                    Text("Chưa có bản dịch cho bài này.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        HapticTap.medium()
                        translateCurrentLyricsWithAI(force: false)
                    } label: {
                        HStack(spacing: 5) {
                            if translatingLyrics {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(app.theme.filledAccentInkColor)
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text(translatingLyrics ? "Đang dịch…" : "Dịch AI ngay")
                        }
                    }
                    .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                    .disabled(translatingLyrics || lines.isEmpty)
                }
            }
        }
        .padding(12)
        .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
    }

    private var shareLinesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Chọn dòng lời (\(sharePicks.count)/5)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !sharePicks.isEmpty {
                    Button("Bỏ chọn") {
                        HapticTap.light()
                        sharePicks.removeAll()
                    }
                    .font(.caption.weight(.semibold))
                    .frame(minHeight: 44)
                }
            }

            if lines.isEmpty {
                Text("Bài hát chưa có dòng lời để chọn.")
                    .foregroundStyle(.secondary)
            }
            ForEach(lines) { line in
                let chosen = sharePicks.contains(line.id)
                let pair = LyricShareLine.make(
                    from: line,
                    aiTranslation: aiTranslatedLines[line.id],
                    includeTranslation: shareIncludeTranslation
                )
                Button {
                    HapticTap.selection()
                    togglePick(line.id)
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(chosen ? app.theme.filledAccentColor : .secondary)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pair.original)
                                .font(.subheadline.weight(chosen ? .semibold : .regular))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            if let trans = pair.translation, !trans.isEmpty {
                                Text(trans)
                                    .font(.caption.italic())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 6)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var shareCardSheet: some View {
        let canvas = shareAspect.renderSize
        let previewScale = shareAspect.previewScale(fitting: 300, maxHeight: 248)

        return CompatNavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    SheetFeedbackBanner()

                    VStack(spacing: 6) {
                        cardPreview
                            .frame(width: canvas.width, height: canvas.height)
                            .scaleEffect(previewScale)
                            .frame(width: canvas.width * previewScale, height: canvas.height * previewScale)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                        Text("\(shareAspect.title) · \(shareAspect.subtitle)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)

                    Picker("Tỉ lệ thiệp", selection: $shareAspect) {
                        ForEach(LyricCardAspect.allCases) { ratio in
                            Text(ratio.title).tag(ratio)
                        }
                    }
                    .pickerStyle(.segmented)

                    shareTemplateSection
                    shareBackdropSection
                    shareBilingualSection
                    shareLinesSection
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button {
                        guard let img = renderCardImage() else {
                            app.showError("Không thể kết xuất ảnh thiệp lời.")
                            return
                        }
                        let ratioTitle = shareAspect.title
                        PhotoAlbumSaveBridge.save(img) { error in
                            if let error {
                                app.showError("Không lưu được vào Ảnh: \(error.localizedDescription)")
                            } else {
                                app.showHUD("Đã lưu thiệp \(ratioTitle) vào Ảnh")
                            }
                        }
                    } label: {
                        Label("Lưu Ảnh", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary))

                    Button {
                        if let img = renderCardImage() {
                            shareExportItem = ShareImageItem(image: img)
                        } else {
                            app.showError("Không thể kết xuất ảnh thiệp lời.")
                        }
                    } label: {
                        Label("Chia sẻ", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(MeineButtonStyle(.primary))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)
            }
            .navigationTitle("Thiệp lời nhạc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { activeModal = nil }
                        .tint(app.theme.filledAccentColor)
                }
            }
            .sheet(item: $shareExportItem) { item in
                ShareSheet(items: [item.image])
            }
        }
        .tint(app.theme.filledAccentColor)
        .compatPresentationDetents([.large])
    }

    private var resolvedShareBackdropImage: UIImage? {
        switch shareBackdropSource {
        case .songCover:
            return displayedArtwork
        case .songBackdrop:
            return displayedBackdropImage
        case .customPhoto:
            return shareCustomPhoto ?? displayedBackdropImage
        case .solidColor:
            return nil
        }
    }

    private var cardPreview: some View {
        AudioShareCard(
            title: embeddedTitle ?? current.title,
            artist: embeddedArtist ?? current.artist ?? current.subtitle,
            lines: pickedShareLines,
            coverArtwork: displayedArtwork,
            backdropImage: resolvedShareBackdropImage,
            backdropSource: shareBackdropSource,
            colorPreset: shareColorPreset,
            customColor: shareUseCustomColor ? shareCustomColor : nil,
            blurBackdropPhoto: sharePhotoBlur,
            template: shareTemplate,
            aspect: shareAspect,
            palette: meshColors
        )
    }

    private var pickedShareLines: [LyricShareLine] {
        let chosen = lines
            .filter { sharePicks.contains($0.id) }
            .prefix(5)
            .map { line in
                LyricShareLine.make(
                    from: line,
                    aiTranslation: aiTranslatedLines[line.id],
                    includeTranslation: shareIncludeTranslation
                )
            }
        if chosen.isEmpty {
            return [LyricShareLine(id: -1, original: embeddedTitle ?? current.title, translation: nil)]
        }
        return Array(chosen)
    }

    private func togglePick(_ id: Int) {
        if sharePicks.contains(id) {
            sharePicks.remove(id)
        } else if sharePicks.count < 5 {
            sharePicks.insert(id)
        } else {
            app.showHUD("Chọn tối đa 5 dòng lời")
        }
    }

    private func renderCardImage() -> UIImage? {
        let size = shareAspect.renderSize
        return CompatViewSnapshotter.renderImage(cardPreview, size: size, scale: 3)
    }

    // MARK: - Playback Coordination, Real-Time DSP & Multi-Format Lyrics Loading

    nonisolated static func resolveInitialQueue(
        sourceID: SourceID,
        item: CatalogItem,
        pendingPlaylist: [AudioQueueEntry]?,
        activeQueueEntries: [AudioQueueEntry],
        loadedItemID: String?,
        activeQueueIndex: Int,
        seriesItems: [CatalogItem],
        browseMusicItems: [CatalogItem],
        catalogMusicItems: [CatalogItem]
    ) -> (entries: [AudioQueueEntry], index: Int, consumedPendingPlaylist: Bool) {
        var entries: [AudioQueueEntry]
        var consumedPendingPlaylist = false

        if let pending = pendingPlaylist, !pending.isEmpty {
            entries = pending
            consumedPendingPlaylist = true
        } else if !activeQueueEntries.isEmpty,
                  loadedItemID == item.id,
                  activeQueueEntries.contains(where: { $0.sourceID == sourceID && $0.item.id == item.id }) {
            entries = activeQueueEntries
        } else if !seriesItems.isEmpty, seriesItems.contains(where: { $0.id == item.id }) {
            entries = seriesItems.map { AudioQueueEntry(sourceID: sourceID, item: $0) }
        } else if !browseMusicItems.isEmpty, browseMusicItems.contains(where: { $0.id == item.id }) {
            entries = browseMusicItems.map { AudioQueueEntry(sourceID: sourceID, item: $0) }
        } else if !catalogMusicItems.isEmpty, catalogMusicItems.contains(where: { $0.id == item.id }) {
            entries = catalogMusicItems.map { AudioQueueEntry(sourceID: sourceID, item: $0) }
        } else {
            // Remote search hit or unlisted track not present in `src.catalog`:
            // ALWAYS place the tapped track first so `queueIndex` plays the exact tapped song, never `src.catalog[0]`!
            let trailing = seriesItems.isEmpty
                ? catalogMusicItems.filter { $0.id != item.id }
                : seriesItems.filter { $0.id != item.id }
            let combined = [item] + trailing
            entries = combined.map { AudioQueueEntry(sourceID: sourceID, item: $0) }
        }

        // Ironclad invariant: never allow `entries` to omit the tapped `item` unless `consumedPendingPlaylist` already carries it.
        if !entries.contains(where: { $0.sourceID == sourceID && $0.item.id == item.id }) &&
           !entries.contains(where: { $0.item.id == item.id }) {
            entries.insert(AudioQueueEntry(sourceID: sourceID, item: item), at: 0)
        }

        let resolvedIndex: Int
        if (consumedPendingPlaylist || loadedItemID == item.id),
           entries.indices.contains(activeQueueIndex),
           entries[activeQueueIndex].item.id == item.id {
            resolvedIndex = activeQueueIndex
        } else if let idx = entries.firstIndex(where: { $0.sourceID == sourceID && $0.item.id == item.id }) {
            resolvedIndex = idx
        } else if let idx = entries.firstIndex(where: { $0.item.id == item.id }) {
            resolvedIndex = idx
        } else {
            resolvedIndex = 0
        }

        return (entries, resolvedIndex, consumedPendingPlaylist)
    }

    private func boot() {
        bands = app.audioBands
        bassBoost = app.audioBassBoost
        crossfade = app.audioCrossfade
        replayGainEnabled = app.audioReplayGainEnabled
        gaplessEnabled = app.audioGaplessEnabled
        activePreset = app.audioPreset
        repeatMode = app.activeAudioRepeatMode
        shuffle = app.activeAudioShuffle
        spatialMode = app.audioSpatialMode
        speedPreset = app.audioSpeedPreset
        vibeMode = app.audioVibeMode
        ambientLayer = app.audioAmbientLayer
        ambientLevel = app.audioAmbientLevel
        playerTemplate = app.audioPlayerTemplate
        landscapeTemplate = app.audioLandscapeTemplate
        backdropMode = app.audioBackdropMode
        customBackdropBlur = app.audioCustomBackdropBlur
        artworkBackdropBlur = app.audioArtworkBackdropBlur
        lyricsBackdropBlur = app.audioLyricsBackdropBlur
        lyricsBlurMatchesPlayer = app.audioLyricsBlurMatchesPlayer
        customBackdropGlobal = app.audioCustomBackdropGlobal
        lyricViewStyle = app.audioLyricDisplayStyle
        lyricFontScale = app.audioLyricFontScale
        effectPalette = app.audioEffectPalette
        lyricTimeOffset = app.trackLyricOffset(forTrackKey: "\(sourceID.rawValue)::\(item.id)")
        syncTrackedActiveLine()

        engine.apply(bands: bands, bass: bassBoost)
        engine.applyAmplifier(preampDB: Float(app.audioPreampDB), volumeBoost: Float(app.audioVolumeBoost))
        engine.applyAudioMode(
            spatial: spatialMode,
            speed: speedPreset,
            vibe: vibeMode,
            ambientLayer: ambientLayer,
            ambientLevel: ambientLevel
        )

        let seriesItems: [CatalogItem] = item.seriesID.map { app.itemsForSeries($0, sourceID: sourceID) } ?? []
        let browseMusicItems: [CatalogItem] = {
            let sidRaw = sourceID.rawValue
            let prefix = "\(sidRaw)::"
            for (bKey, bState) in app.browseStates where bKey == sidRaw || bKey.hasPrefix(prefix) {
                if bState.items.contains(where: { $0.kind == .music && $0.id == item.id }) {
                    return bState.items.filter { $0.kind == .music }
                }
            }
            return []
        }()
        let catalogMusicItems: [CatalogItem] = app.sources
            .first(where: { $0.id == sourceID })?
            .catalog
            .filter { $0.kind == .music } ?? []

        let resolvedQueue = Self.resolveInitialQueue(
            sourceID: sourceID,
            item: item,
            pendingPlaylist: app.pendingPlaylistEntries,
            activeQueueEntries: app.activeAudioQueueEntries,
            loadedItemID: engine.loadedItemID,
            activeQueueIndex: app.activeAudioQueueIndex,
            seriesItems: seriesItems,
            browseMusicItems: browseMusicItems,
            catalogMusicItems: catalogMusicItems
        )
        if resolvedQueue.consumedPendingPlaylist {
            app.pendingPlaylistEntries = nil
        }
        queueEntries = resolvedQueue.entries
        queueIndex = resolvedQueue.index
        if shuffle && app.audioShuffleOrder.count == queue.count && app.audioShuffleOrder.contains(queueIndex) {
            order = app.audioShuffleOrder
        } else {
            rebuildOrder()
        }
        let appModel = app
        engine.installedMusicUpstreamsProvider = { [weak appModel] in
            appModel?.allInstalledMusicUpstreams() ?? []
        }
        configureRemoteCommands()

        let shouldForceResume = app.forceResumeOnPlayerOpen
        app.forceResumeOnPlayerOpen = false

        if engine.loadedItemID == current.id && (engine.playing || engine.seconds > 0.5) {
            restored = true
            if app.activeAudioDSPCacheTask == nil {
                engine.preparingLocalDSP = false
            }
            app.activeAudioSourceID = currentSourceID
            app.activeAudioItem = current
            app.activeAudioQueueEntries = queueEntries
            app.activeAudioQueue = queue
            app.activeAudioQueueIndex = queueIndex
            pinCurrentNeighbors()
            AudioSessionCoordinator.shared.applySynchronously(.music, owner: .music)
        MediaRemoteCoordinator.shared.activate(.music)
            if app.activeLyrics.trackID == current.id {
                if !app.activeLyrics.lines.isEmpty && parsedLines.isEmpty {
                    parsedLines = app.activeLyrics.lines
                    lyricSyncMode = app.activeLyrics.syncMode
                    lyricFormat = app.activeLyrics.format
                    aiTranslatedLines = app.activeLyrics.aiTranslations
                    applyAutoFormatLyricStyleIfEnabled(format: app.activeLyrics.format, syncMode: app.activeLyrics.syncMode)
                    syncTrackedActiveLine()
                }
                if !app.activeLyrics.artworkPalette.isEmpty {
                    meshColors = app.activeLyrics.artworkPalette
                    backdropLuminance = app.activeLyrics.artworkLuminance
                }
                if resolvedMusicQuality == nil {
                    resolvedMusicQuality = app.activeLyrics.resolvedQuality
                    resolvedMusicProvider = app.activeLyrics.resolvedProvider
                    resolvedMusicIsPreview = app.activeLyrics.resolvedIsPreview
                }
            }
            if shouldForceResume && !engine.playing {
                engine.resume()
            }
            loadArtworkAndColors(for: current)
            loadLyricsAndMetadata(for: current)
            if engine.needsAutoFallbackUpgrade {
                triggerLocalDSPFallbackUpgrade()
            } else {
                updateNowPlaying()
            }
            return
        }

        AudioSessionCoordinator.shared.applySynchronously(.music, owner: .music)
        MediaRemoteCoordinator.shared.activate(.music)
        let seekTo = restoreProgress()
        playCurrent(seek: seekTo)
    }

    private func applyAllDSPAndUpgradeIfNeeded() {
        app.audioSpatialMode = spatialMode
        app.audioSpeedPreset = speedPreset
        app.audioVibeMode = vibeMode
        app.audioAmbientLayer = ambientLayer
        app.audioAmbientLevel = ambientLevel
        app.audioBands = bands
        app.audioBassBoost = bassBoost
        app.persistSoon()

        engine.apply(bands: bands, bass: bassBoost)
        engine.applyAmplifier(preampDB: Float(app.audioPreampDB), volumeBoost: Float(app.audioVolumeBoost))
        engine.applyAudioMode(
            spatial: spatialMode,
            speed: speedPreset,
            vibe: vibeMode,
            ambientLayer: ambientLayer,
            ambientLevel: ambientLevel
        )
        updateNowPlaying()

        if engine.needsAutoFallbackUpgrade {
            triggerLocalDSPFallbackUpgrade()
        } else if !engine.requiresLocalEngineFallback {
            engine.preparingLocalDSP = false
        }
    }

    private func toggleKaraokeVocalRemoval() {
        HapticTap.selection()
        let next = !engine.vocalRemovalEnabled
        if !next && (engine.isPlayingAIInstrumentalStem || aiDemucsActiveTrackID == current.id) {
            restoreOriginalFromAIDemucsStem(keepKaraokeToggleOn: false)
            app.showHUD("Đã tắt chế độ Karaoke")
            return
        }
        engine.applyVocalRemoval(enabled: next)
        if next {
            if engine.isCurrentStreamHLS {
                app.showHUD("HLS chưa hỗ trợ tách giọng")
            } else {
                app.showHUD("Đã tắt tiếng ca sĩ (\(Int(engine.vocalRemovalStrength * 100))%)")
                if engine.needsAutoFallbackUpgrade {
                    triggerLocalDSPFallbackUpgrade()
                }
            }
        } else {
            app.showHUD("Đã tắt chế độ Karaoke")
        }
    }

    @ViewBuilder
    private var karaokeStrengthControls: some View {
        let aiManager = LocalAIModelManager.shared
        let demucsPackID = "htdemucs-ft-vocals-onnx"
        let demucsInstalled = aiManager.installedPackIDs.contains(demucsPackID)
        let demucsDownloadProgress = aiManager.activeDownloads[demucsPackID]
        let isPlayingAIStemHere = engine.isPlayingAIInstrumentalStem && aiDemucsActiveTrackID == current.id

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Mức độ tách giọng")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(engine.vocalRemovalStrength * 100))%")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
            }
            Slider(
                value: Binding(
                    get: { Double(engine.vocalRemovalStrength) },
                    set: { engine.applyVocalRemoval(enabled: true, strength: Float($0)) }
                ),
                in: 0.25...1.0
            )
            .tint(app.theme.filledAccentColor)

            HStack(spacing: 6) {
                ForEach([("Nhẹ", Float(0.55)), ("Karaoke", Float(0.85)), ("Tối đa", Float(1.0))], id: \.0) { label, val in
                    let active = abs(engine.vocalRemovalStrength - val) < 0.05
                    Button {
                        HapticTap.selection()
                        engine.applyVocalRemoval(enabled: true, strength: val)
                    } label: {
                        Text(label)
                            .font(.caption2.weight(active ? .bold : .medium))
                            .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.inkColor)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(active ? app.theme.filledAccentColor : app.theme.chipUnselectedFill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Toggle("Giữ âm Bass & Trống (<140 Hz)", isOn: Binding(
                get: { engine.vocalRemovalPreserveBass },
                set: { engine.applyVocalRemoval(enabled: engine.vocalRemovalEnabled, preserveBass: $0) }
            ))
            .font(.caption)
            .tint(app.theme.filledAccentColor)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.badge.magnifyingglass")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(demucsInstalled ? app.theme.filledAccentColor : .secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Tách giọng AI · HT-Demucs")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Text(
                            isPlayingAIStemHere
                                ? "Đang phát Beat AI sạch 44.1 kHz"
                                : (demucsInstalled ? "Mô hình ONNX đã sẵn sàng trên máy" : "Gói tùy chọn 166 MB · Tách beat phòng thu")
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    }
                    Spacer(minLength: 4)

                    if let dlProg = demucsDownloadProgress {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.mini)
                            Text("\(Int((dlProg * 100).rounded()))%")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                    } else if !demucsInstalled {
                        Button {
                            HapticTap.light()
                            if let pack = LocalAIModelCatalog.allPacks.first(where: { $0.id == demucsPackID }) {
                                aiManager.downloadPack(pack)
                                app.showHUD("Đang tải mô hình HT-Demucs…")
                            }
                        } label: {
                            Text("Tải gói AI")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(app.theme.filledAccentInkColor)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 30)
                                .background(app.theme.filledAccentColor, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    } else if aiDemucsSeparating {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("\(Int((aiDemucsProgress * 100).rounded()))%")
                                .font(.caption2.monospacedDigit().weight(.bold))
                                .foregroundStyle(app.theme.filledAccentColor)
                            Button {
                                HapticTap.selection()
                                aiDemucsTask?.cancel()
                                aiDemucsTask = nil
                                aiDemucsSeparating = false
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Huỷ tách giọng AI")
                        }
                    } else if isPlayingAIStemHere {
                        Button {
                            HapticTap.selection()
                            restoreOriginalFromAIDemucsStem(keepKaraokeToggleOn: true)
                        } label: {
                            Text("Về bản gốc")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(app.theme.inkColor)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 30)
                                .background(app.theme.chipUnselectedFill, in: Capsule())
                                .overlay(Capsule().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.65))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            HapticTap.medium()
                            runAIDemucsVocalSeparation()
                        } label: {
                            Text("Tách AI")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(app.theme.filledAccentInkColor)
                                .padding(.horizontal, 11)
                                .frame(minHeight: 30)
                                .background(app.theme.filledAccentColor, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(engine.isCurrentStreamHLS)
                    }
                }

                if let err = aiDemucsErrorMessage, !err.isEmpty {
                    Text(err)
                        .font(.caption2)
                        .foregroundStyle(app.theme.warningColor)
                        .lineLimit(2)
                }
            }

            if engine.isMonoTrackDetected && !isPlayingAIStemHere {
                Text("Nhạc Mono không tách được giọng bằng Mid-Side (hãy dùng HT-Demucs AI).")
                    .font(.caption2)
                    .foregroundStyle(app.theme.warningColor)
            } else if engine.isCurrentStreamHLS {
                Text("Luồng nhạc HLS (.m3u8) chưa hỗ trợ tách giọng trực tiếp.")
                    .font(.caption2)
                    .foregroundStyle(app.theme.warningColor)
            }
        }
    }

    private func runAIDemucsVocalSeparation() {
        guard !aiDemucsSeparating else { return }
        guard LocalAIModelManager.shared.installedPackIDs.contains("htdemucs-ft-vocals-onnx") else {
            aiDemucsErrorMessage = "Vui lòng tải gói HT-Demucs trước."
            return
        }
        let track = current
        let trackID = track.id
        let sid = currentSourceID
        let qTag = app.preferredMusicQuality.rawValue
        let resolvedDirect = engine.resolvedActiveStreamURL
        let directLocal = resolvedLocalAudioFileURL(for: track, sourceID: sid) ?? engine.resolvedLocalEngineURL

        aiDemucsTask?.cancel()
        aiDemucsSeparating = true
        aiDemucsProgress = 0.02
        aiDemucsErrorMessage = nil

        let appModel = app
        aiDemucsTask = Task {
            defer {
                aiDemucsSeparating = false
                aiDemucsTask = nil
            }
            var sourceURL = directLocal
            if sourceURL == nil {
                if let cached = await AudioStreamCache.shared.cachedURL(for: track, qualityTag: qTag) {
                    sourceURL = cached
                } else {
                    var remote: URL? = (resolvedDirect?.isFileURL == true) ? nil : resolvedDirect
                    if remote == nil && (AudioStreamCache.isVirtualTrackScheme(track.streamURL) || AudioStreamCache.isVirtualTrackScheme(track.detailURL)) {
                        remote = await appModel.resolveDirectStreamURLIfNeeded(for: track, sourceIDKey: sid.rawValue)
                    }
                    sourceURL = await AudioStreamCache.shared.cacheInBackground(
                        item: track,
                        sourceIDKey: sid.rawValue,
                        resolvedDirectURL: (remote?.isFileURL == true) ? nil : remote,
                        qualityTag: qTag
                    )
                }
            }
            guard !Task.isCancelled, current.id == trackID else { return }
            guard let audioFileURL = sourceURL, audioFileURL.isFileURL else {
                aiDemucsErrorMessage = "Không tải được tệp âm thanh cục bộ để tách giọng AI."
                return
            }

            do {
                let stems = try await LocalAIRuntimeEngine.shared.separateVocalsDemucs(audioURL: audioFileURL) { p in
                    Task { @MainActor in
                        aiDemucsProgress = min(max(p, 0), 1)
                    }
                }
                guard !Task.isCancelled, current.id == trackID else { return }
                engine.isPlayingAIInstrumentalStem = true
                engine.applyVocalRemoval(enabled: true)
                try await engine.swapToSeparatedLocalStem(url: stems.instrumentalURL)
                aiDemucsActiveTrackID = trackID
                aiDemucsProgress = 1.0
                HapticTap.success()
                app.showHUD("Đã tách giọng bằng HT-Demucs AI")
            } catch is CancellationError {
                return
            } catch {
                guard current.id == trackID else { return }
                engine.isPlayingAIInstrumentalStem = false
                aiDemucsErrorMessage = error.localizedDescription
                HapticTap.warning()
            }
        }
    }

    private func restoreOriginalFromAIDemucsStem(keepKaraokeToggleOn: Bool) {
        aiDemucsTask?.cancel()
        aiDemucsTask = nil
        aiDemucsSeparating = false
        aiDemucsActiveTrackID = nil
        aiDemucsErrorMessage = nil
        let resumeAt = max(0, engine.effectiveAudioSeconds)
        engine.isPlayingAIInstrumentalStem = false
        engine.applyVocalRemoval(enabled: keepKaraokeToggleOn)
        playCurrent(seek: resumeAt)
    }

    private var karaokeQuickPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Tắt tiếng ca sĩ", systemImage: "mic.slash.fill")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Toggle("", isOn: Binding(
                    get: { engine.vocalRemovalEnabled },
                    set: { enabled in
                        if !enabled && (engine.isPlayingAIInstrumentalStem || aiDemucsActiveTrackID == current.id) {
                            restoreOriginalFromAIDemucsStem(keepKaraokeToggleOn: false)
                            return
                        }
                        engine.applyVocalRemoval(enabled: enabled)
                    }
                ))
                .labelsHidden()
                .tint(app.theme.filledAccentColor)
            }
            karaokeStrengthControls
        }
        .padding(16)
        .frame(width: 280)
        .compatPresentationCompactAdaptationPopover()
    }

    private func triggerLocalDSPFallbackUpgrade() {
        let track = current
        let trackID = track.id
        let srcKey = currentSourceID.rawValue
        let resolvedDirect = engine.resolvedActiveStreamURL
        let qTag = app.preferredMusicQuality.rawValue
        engine.markFallbackAttempted()
        dspCacheTask?.cancel()
        dspCacheTask = nil
        app.activeAudioDSPCacheTask?.cancel()
        engine.preparingLocalDSP = true
        let appModel = app
        app.activeAudioDSPCacheTask = Task { [weak appModel] in
            defer {
                if let appModel, appModel.activeAudioItem?.id == trackID {
                    appModel.activeAudioDSPCacheTask = nil
                }
            }
            guard let appModel else { return }
            let cached = await AudioStreamCache.shared.cachedURL(for: track, qualityTag: qTag)
            let local: URL?
            if let cached {
                local = cached
            } else {
                var direct: URL? = (resolvedDirect?.isFileURL == true) ? nil : resolvedDirect
                if direct == nil && (AudioStreamCache.isVirtualTrackScheme(track.streamURL) || AudioStreamCache.isVirtualTrackScheme(track.detailURL)) {
                    direct = await appModel.resolveDirectStreamURLIfNeeded(for: track, sourceIDKey: srcKey)
                }
                local = await AudioStreamCache.shared.cacheInBackground(
                    item: track,
                    sourceIDKey: srcKey,
                    resolvedDirectURL: (direct?.isFileURL == true) ? nil : direct,
                    qualityTag: qTag
                )
            }
            guard !Task.isCancelled, appModel.activeAudioItem?.id == trackID else { return }
            if let local {
                await appModel.audioEngine.upgradeToLocalDSPIfNeeded(localURL: local, originalItem: track)
                appModel.publishBackgroundNowPlaying()
            } else {
                appModel.audioEngine.preparingLocalDSP = false
            }
        }
    }

    // MARK: - DJ Automix & AI Bilingual Lyric Translation

    private func toggleAutomix() {
        app.audioAutomixEnabled.toggle()
        app.persistSoon()
        automixPrepTask?.cancel()
        automixPrepTask = nil
        automixArmedTrackID = nil
        if !app.audioAutomixEnabled {
            app.activeAutomixNextIndex = nil
            engine.cancelAutomix()
            app.showHUD("Đã tắt DJ Automix")
        } else {
            app.showHUD("Đã bật Automix (\(Int(app.audioAutomixDuration.rounded()))s)")
            scheduleBackgroundCacheAndPrefetch(
                currentTrack: current,
                sourceIDKey: currentSourceID.rawValue,
                qualityTag: app.preferredMusicQuality.rawValue
            )
        }
    }

    private func triggerAutomixIntoNextTrack(
        duration mixDuration: Double,
        isDJAutomix: Bool = true,
        isCrossfade: Bool = false
    ) {
        guard let nextIdx = peekNextIndex(forward: true),
              queue.indices.contains(nextIdx) else { return }
        let track = current
        let trackID = track.id
        let nextTrack = queue[nextIdx]
        guard nextTrack.id != trackID else { return }
        let currentSrcID = currentSourceID
        let currentSrcKey = currentSrcID.rawValue
        let nextSrcID = queueEntries.indices.contains(nextIdx) ? queueEntries[nextIdx].sourceID : currentSrcID
        let nextSrcKey = nextSrcID.rawValue
        let qTag = app.preferredMusicQuality.rawValue

        automixArmedTrackID = trackID
        automixPrepTask?.cancel()
        automixPrepTask = Task {
            let offlineNext = app.downloads.localMediaURL(sourceID: nextSrcID, itemID: nextTrack.id)
            var nextDirectURL: URL? = nil
            var nextLocalURL: URL? = offlineNext
            if nextLocalURL == nil, let raw = nextTrack.streamURL, let url = MediaLocator.url(for: raw), url.isFileURL {
                nextLocalURL = url
            }
            if nextLocalURL == nil {
                nextLocalURL = await AudioStreamCache.shared.cachedURL(for: nextTrack, qualityTag: qTag)
            }
            if nextLocalURL == nil {
                nextDirectURL = await app.resolveDirectStreamURLIfNeeded(for: nextTrack, sourceIDKey: nextSrcKey)
                guard !Task.isCancelled, current.id == trackID else { return }
                let isDriveOrDeferred = nextDirectURL.map {
                    DrivePublicResolver.isGoogleDriveDownloadURL($0)
                        || CloudDriveResolver.isDeferredCloudURL($0)
                        || CloudMediaTypeSniffer.isGoogleHTTPSHost($0)
                } ?? false
                let isCloud = nextDirectURL.map { CloudMediaTypeSniffer.isCloudHost($0) } ?? false
                let shouldDownloadNext = !isDriveOrDeferred && (isDJAutomix || engine.isUsingLocalDSPEngine || !isCloud)
                if shouldDownloadNext, let direct = nextDirectURL, !HLSAdCleaner.isHLSURL(direct) {
                    nextLocalURL = await AudioStreamCache.shared.cacheInBackground(
                        item: nextTrack,
                        sourceIDKey: nextSrcKey,
                        resolvedDirectURL: direct,
                        qualityTag: qTag
                    )
                }
            }
            guard !Task.isCancelled,
                  !app.sleepTimer.endOfTrack,
                  current.id == trackID else { return }

            let nextIsExtended = nextLocalURL.map {
                AudioFormatSupport.requiresExtendedDecoder(badge: nextTrack.badge, url: $0)
            } ?? false
            let usableNextLocal: URL? = nextIsExtended ? nil : nextLocalURL

            // Ensure current track is on RingBuffer when DJ Automix is active and a local file is available.
            var currentLocalURL: URL? = engine.resolvedLocalEngineURL
            if currentLocalURL == nil, let raw = track.streamURL, let url = MediaLocator.url(for: raw), url.isFileURL {
                currentLocalURL = url
            }
            if currentLocalURL == nil {
                currentLocalURL = app.downloads.localMediaURL(sourceID: currentSrcID, itemID: track.id)
            }
            if currentLocalURL == nil {
                currentLocalURL = await AudioStreamCache.shared.cachedURL(for: track, qualityTag: qTag)
            }
            if !engine.isUsingLocalDSPEngine && isDJAutomix && usableNextLocal != nil {
                if currentLocalURL == nil {
                    var curDirect = engine.resolvedActiveStreamURL
                    if curDirect?.isFileURL == true { curDirect = nil }
                    if curDirect == nil {
                        curDirect = await app.resolveDirectStreamURLIfNeeded(for: track, sourceIDKey: currentSrcKey)
                    }
                    if let curDirect, !HLSAdCleaner.isHLSURL(curDirect) {
                        currentLocalURL = await AudioStreamCache.shared.cacheInBackground(
                            item: track,
                            sourceIDKey: currentSrcKey,
                            resolvedDirectURL: curDirect,
                            qualityTag: qTag
                        )
                    }
                }
                if let currentLocalURL, !Task.isCancelled, current.id == trackID {
                    await engine.ensureLocalStudioEngine(localURL: currentLocalURL, originalItem: track)
                }
            }

            // Analyze intro/outro cue points & gated ReplayGain off MainActor for local files.
            var currentOutroCue: Double = 0
            if isDJAutomix, let curLocal = currentLocalURL ?? engine.resolvedLocalEngineURL {
                let cueA = await Task.detached(priority: .utility) {
                    analyzeAudioCuePoints(at: curLocal)
                }.value
                currentOutroCue = cueA.outroCueSeconds
            }
            var nextCue = AudioCueAnalysis(introCueSeconds: 0, outroCueSeconds: 0, replayGainLinear: 1.0, rms: 0.24, peak: 0.92, duration: 0)
            if let localB = usableNextLocal {
                nextCue = await Task.detached(priority: .utility) {
                    analyzeAudioCuePoints(at: localB)
                }.value
            }
            let introOffset = isDJAutomix ? nextCue.introCueSeconds : 0

            guard !Task.isCancelled, current.id == trackID, !app.sleepTimer.endOfTrack else { return }

            let fallbackStreamTarget: URL? = usableNextLocal ?? nextDirectURL
            let nextIsDrive = fallbackStreamTarget.map {
                !$0.isFileURL && (DrivePublicResolver.isGoogleDriveDownloadURL($0) || CloudMediaTypeSniffer.isGoogleHTTPSHost($0))
            } ?? false
            if !engine.isUsingLocalDSPEngine {
                guard let streamTarget = fallbackStreamTarget,
                      !(nextIsDrive && !isDJAutomix && !isCrossfade) else { return }
                engine.prepareCrossfadeNext(
                    url: streamTarget,
                    itemID: nextTrack.id,
                    title: nextTrack.title,
                    badge: nextTrack.badge,
                    sourceIDKey: nextSrcKey,
                    startOffset: introOffset
                )
            } else if usableNextLocal == nil {
                return
            }

            // Wait during early pre-arm until we actually reach the mix point (respecting Track A outro cue in DJ Automix).
            while !Task.isCancelled {
                guard current.id == trackID,
                      !app.sleepTimer.endOfTrack,
                      repeatMode != .one,
                      lyricLoopRange == nil,
                      !engine.isAutomixing else { return }
                if engine.playing {
                    let targetEnd = (isDJAutomix && currentOutroCue > 0)
                        ? min(engine.duration, currentOutroCue)
                        : engine.duration
                    let liveRemaining = targetEnd - engine.seconds
                    if liveRemaining <= mixDuration {
                        break
                    }
                }
                try? await Task.compatSleep(milliseconds: 100)
            }

            let modeStillOn = isDJAutomix
                ? app.audioAutomixEnabled
                : (isCrossfade ? (!app.audioAutomixEnabled && crossfade > 0.1) : (!app.audioAutomixEnabled && crossfade <= 0.1 && gaplessEnabled))
            guard !Task.isCancelled,
                  modeStillOn,
                  !app.sleepTimer.endOfTrack,
                  repeatMode != .one,
                  lyricLoopRange == nil,
                  engine.playing,
                  current.id == trackID,
                  !engine.isAutomixing else { return }

            let liveRemaining = max(0.06, engine.duration - engine.seconds - 0.05)
            let safeMixDuration = min(mixDuration, liveRemaining)
            let showBanner = isDJAutomix || isCrossfade
            if engine.isUsingLocalDSPEngine, let localB = usableNextLocal {
                app.activeAutomixNextIndex = nextIdx
                engine.startAutomix(
                    nextURL: localB,
                    nextTitle: nextTrack.title,
                    duration: safeMixDuration,
                    deckBOffsetSeconds: introOffset,
                    nextItemID: nextTrack.id,
                    nextRMS: nextCue.rms,
                    nextPeak: nextCue.peak,
                    nextReplayGain: nextCue.replayGainLinear,
                    nextBadge: nextTrack.badge,
                    nextSourceIDKey: nextSrcKey,
                    showBanner: showBanner
                )
                updateNowPlaying()
            } else if !engine.isUsingLocalDSPEngine, let streamTarget = fallbackStreamTarget {
                app.activeAutomixNextIndex = nextIdx
                engine.startAutomix(
                    nextURL: streamTarget,
                    nextTitle: nextTrack.title,
                    duration: safeMixDuration,
                    deckBOffsetSeconds: introOffset,
                    nextItemID: nextTrack.id,
                    nextRMS: nextCue.rms,
                    nextPeak: nextCue.peak,
                    nextReplayGain: nextCue.replayGainLinear,
                    nextBadge: nextTrack.badge,
                    nextSourceIDKey: nextSrcKey,
                    showBanner: showBanner
                )
                updateNowPlaying()
            }
        }
    }

    private func lyricTranslationCacheKey(
        trackID: String,
        optionKey: String,
        language: LyricTranslationLanguage,
        lines targetLines: [LyricLine]
    ) -> String {
        var hash: UInt64 = 14695981039346656037
        for line in targetLines {
            for byte in line.text.utf8 {
                hash ^= UInt64(byte)
                hash &*= 1099511628211
            }
            hash ^= 0x0A
            hash &*= 1099511628211
        }
        return "lyric-trans:\(trackID):\(optionKey):\(language.rawValue):\(targetLines.count):\(String(hash, radix: 16))"
    }

    private func restoreCachedAITranslationIfAvailable(
        for trackID: String,
        optionKey: String,
        expectedLyricToken: UUID,
        lines targetLines: [LyricLine]
    ) {
        guard !targetLines.isEmpty else { return }
        let lang = app.lyricTranslationLanguage
        let cacheKey = lyricTranslationCacheKey(
            trackID: trackID,
            optionKey: optionKey,
            language: lang,
            lines: targetLines
        )
        Task {
            guard let data = await LRUDiskCache.shared.get(key: cacheKey),
                  let cachedArray = try? JSONDecoder().decode([String].self, from: data),
                  cachedArray.count == targetLines.count,
                  current.id == trackID,
                  activeLyricLoadToken == expectedLyricToken,
                  app.lyricTranslationLanguage == lang else { return }
            var map: [Int: String] = [:]
            for (idx, line) in targetLines.enumerated() {
                map[line.id] = cachedArray[idx]
            }
            aiTranslatedLines = map
        }
    }

    private func toggleLyricLoop(line: LyricLine, nextLineTime: Double?) {
        HapticTap.selection()
        let start = max(0, line.time - effectiveLyricTimeOffset)
        if let existing = lyricLoopRange, abs(existing.start - start) < 0.1 {
            lyricLoopRange = nil
            app.showHUD("Đã tắt lặp câu (A–B)")
            return
        }
        let rawEnd = line.endTime ?? nextLineTime ?? (line.time + 5.0)
        let end = max(start + 0.8, rawEnd - effectiveLyricTimeOffset)
        automixPrepTask?.cancel()
        automixPrepTask = nil
        automixArmedTrackID = nil
        app.activeAutomixNextIndex = nil
        engine.cancelAutomix()
        lyricLoopRange = (start: start, end: end, label: line.text)
        seekTrack(to: start)
        app.showHUD("Đang lặp câu A–B")
    }

    private func requestAILyricGloss(line: LyricLine) {
        guard !isLoadingGloss else { return }
        let lineText = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lineText.isEmpty else { return }
        HapticTap.light()
        isLoadingGloss = true
        let title = embeddedTitle ?? current.title
        let artist = embeddedArtist ?? current.artist
        Task {
            defer { isLoadingGloss = false }
            let cfg = await app.ensureFreshActiveAIConfig()
            do {
                let answer: String
                if cfg.provider == .localOnDevice {
                    answer = try await OnDeviceLocalTextAIEngine.shared.explainLyricLine(
                        line: lineText,
                        songTitle: title,
                        artist: artist
                    )
                } else {
                    let sys = "Bạn là trợ lý ngôn ngữ & dịch thuật âm nhạc ngắn gọn bằng tiếng Việt."
                    let usr = "Bài hát: \"\(title)\"\(artist.map { " — \($0)" } ?? "")\nCâu hát: \"\(lineText)\"\n\nHãy giải thích ngắn gọn (2–4 câu) nghĩa tiếng Việt tự nhiên, từ khóa/thành ngữ đáng chú ý (nếu có) và sắc thái cảm xúc."
                    answer = try await AIGatewayClient.shared.completePrompt(system: sys, user: usr, using: cfg, timeoutSeconds: 25)
                }
                let cleaned = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    glossSheetText = LyricGlossSheetItem(line: lineText, explanation: cleaned)
                }
            } catch {
                app.showError("Không tải được giải thích AI: \(error.localizedDescription)")
            }
        }
    }

    private func translateCurrentLyricsWithAI(force: Bool) {
        let snapshotLines = lines
        guard !snapshotLines.isEmpty else {
            app.showHUD("Chưa có lời bài hát để dịch")
            return
        }
        let trackID = current.id
        let title = embeddedTitle ?? current.title
        let artist = embeddedArtist ?? current.artist
        let lang = app.lyricTranslationLanguage
        let optionKey = selectedLyricOptionID ?? "default"
        let expectedLyricToken = activeLyricLoadToken
        let cacheKey = lyricTranslationCacheKey(
            trackID: trackID,
            optionKey: optionKey,
            language: lang,
            lines: snapshotLines
        )

        lyricTranslationTask?.cancel()
        let token = UUID()
        activeTranslationToken = token
        lyricTranslationError = nil
        translatingLyrics = true

        lyricTranslationTask = Task {
            defer {
                if activeTranslationToken == token {
                    translatingLyrics = false
                }
            }

            if !force,
               let cachedData = await LRUDiskCache.shared.get(key: cacheKey),
               let cachedArray = try? JSONDecoder().decode([String].self, from: cachedData),
               cachedArray.count == snapshotLines.count {
                guard !Task.isCancelled,
                      activeTranslationToken == token,
                      activeLyricLoadToken == expectedLyricToken,
                      current.id == trackID else { return }
                var map: [Int: String] = [:]
                for (idx, line) in snapshotLines.enumerated() {
                    map[line.id] = cachedArray[idx]
                }
                aiTranslatedLines = map
                showAITranslation = true
                return
            }

            do {
                _ = await app.ensureFreshActiveAIConfig()
                let translated = try await AIGatewayClient.shared.translateLyrics(
                    lines: snapshotLines.map(\.text),
                    title: title,
                    artist: artist,
                    targetLanguage: lang
                )
                guard !Task.isCancelled,
                      activeTranslationToken == token,
                      activeLyricLoadToken == expectedLyricToken,
                      current.id == trackID else { return }
                var map: [Int: String] = [:]
                var cacheList: [String] = []
                cacheList.reserveCapacity(snapshotLines.count)
                for (idx, line) in snapshotLines.enumerated() {
                    let text = translated.indices.contains(idx) ? translated[idx] : line.text
                    map[line.id] = text
                    cacheList.append(text)
                }
                aiTranslatedLines = map
                showAITranslation = true
                if let encoded = try? JSONEncoder().encode(cacheList) {
                    try? await LRUDiskCache.shared.put(key: cacheKey, data: encoded)
                }
                app.showHUD("Đã dịch \(snapshotLines.count) câu sang \(lang.title)")
            } catch let err as AIGatewayError {
                guard !Task.isCancelled,
                      activeTranslationToken == token,
                      current.id == trackID else { return }
                lyricTranslationError = err.hudText
                if !lyricsFull || isImmersiveFullScreen {
                    app.showError(err.hudText)
                }
            } catch {
                guard !Task.isCancelled,
                      activeTranslationToken == token,
                      current.id == trackID else { return }
                let msg = "Không thể dịch lời bài hát: \(error.localizedDescription)"
                lyricTranslationError = msg
                if !lyricsFull || isImmersiveFullScreen {
                    app.showError(msg)
                }
            }
        }
    }

    private func importCustomLyricFont(_ url: URL) {
        do {
            let record = try CustomFontManager.importFont(from: url)
            app.customFonts.removeAll { $0.postScriptName == record.postScriptName }
            app.customFonts.append(record)
            app.theme.lyricFontName = record.postScriptName
            app.persistSoon()
            let pct = Int((record.vietnameseCoverage * 100).rounded())
            app.showHUD(
                record.supportsVietnamese
                    ? "Đã nạp font lời \(record.displayName) (Tiếng Việt \(pct)%)"
                    : "Đã nạp \(record.displayName) · Thiếu vài dấu tiếng Việt (\(pct)%)"
            )
        } catch {
            app.showError("Không đọc được tệp font .ttf/.otf.")
        }
    }

    private func importUserLyricFiles(_ urls: [URL]) {
        let trackID = current.id
        var added: [LyricTrackOption] = []
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), !data.isEmpty else { continue }
            let fmt = LyricParser.formatFromFilename(url.lastPathComponent)
            let parsed = LyricParser.parseData(data, filenameHint: url.lastPathComponent, formatHint: fmt)
            guard !parsed.lines.isEmpty else { continue }
            let decodedText: String? = KRCBinaryDecoder.isBinaryKRC(data)
                ? KRCBinaryDecoder.decodeIfBinaryKRC(data)
                : TextEncodingDecoder.decode(data)
            let hasTrans = parsed.lines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) }
            let preview = parsed.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
            let opt = LyricTrackOption(
                id: "import:\(url.lastPathComponent):\(UUID().uuidString.prefix(6))",
                label: "\(parsed.format.badge) · \(url.deletingPathExtension().lastPathComponent)",
                formatRaw: parsed.format.rawValue,
                url: nil,
                inlineText: decodedText,
                isEmbedded: false,
                isWordSynced: parsed.syncMode == .wordSynced,
                hasTranslation: hasTrans,
                previewLine: preview
            )
            LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: opt)
            added.append(opt)
        }
        guard !added.isEmpty else {
            app.showError("Không đọc được lời từ các tệp đã chọn.")
            return
        }
        var bucket = userImportedLyricsByTrack[trackID] ?? []
        bucket.insert(contentsOf: added, at: 0)
        userImportedLyricsByTrack[trackID] = bucket

        for opt in added.reversed() where !availableLyricOptions.contains(where: { $0.id == opt.id }) {
            availableLyricOptions.insert(opt, at: 0)
        }
        if let first = added.first {
            let persistKey = lyricsPersistenceTrackID(for: current, sourceID: currentSourceID)
            let localAudioURL = resolvedLocalAudioFileURL(for: current, sourceID: currentSourceID)
            if let rawToSave = first.inlineText,
               !rawToSave.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                _ = try? UserSavedLyricsStore.save(rawToSave, trackID: persistKey, trackURL: localAudioURL)
                let sidRaw = currentSourceID.rawValue
                let iid = current.id
                let titleCopy = current.title
                let artistCopy = current.artist
                Task.detached(priority: .utility) {
                    _ = try? await PersonalOverlayVault.shared.savePersonalEdit(
                        kind: .lyrics,
                        sourceID: sidRaw,
                        itemID: iid,
                        displayTitle: titleCopy,
                        creatorName: artistCopy,
                        textPayload: rawToSave
                    )
                }
            }
            selectLyricOption(first)
        }
        app.showHUD("Đã thêm \(added.count) định dạng lời")
    }

    private var visualizerPresetBinding: Binding<AudioVisualizerPreset> {
        Binding(
            get: { AudioVisualizerPreset(rawValue: app.audioVisualizerPresetRaw) ?? .audioTunnel },
            set: { newPreset in
                app.audioVisualizerPresetRaw = newPreset.rawValue
            }
        )
    }

    private var visualizerPaletteBinding: Binding<AudioVisualizerPalette> {
        Binding(
            get: { AudioVisualizerPalette(rawValue: app.audioVisualizerPaletteRaw) ?? .neonCyber },
            set: { newPalette in
                app.audioVisualizerPaletteRaw = newPalette.rawValue
            }
        )
    }

    private func lyricsPersistenceTrackID(for track: CatalogItem, sourceID sid: SourceID) -> String {
        "\(sid.rawValue)::\(track.id)"
    }

    private func resolvedLocalAudioFileURL(for track: CatalogItem, sourceID sid: SourceID) -> URL? {
        if let offline = app.downloads.localMediaURL(sourceID: sid, itemID: track.id),
           offline.isFileURL,
           FileManager.default.fileExists(atPath: offline.path) {
            return offline
        }
        if let raw = track.streamURL,
           let u = MediaLocator.url(for: raw),
           u.isFileURL,
           FileManager.default.fileExists(atPath: u.path) {
            return u
        }
        return nil
    }

    private var currentEditableLyricsRawText: String {
        let persistKey = lyricsPersistenceTrackID(for: current, sourceID: currentSourceID)
        let localAudioURL = resolvedLocalAudioFileURL(for: current, sourceID: currentSourceID)
        if let selected = availableLyricOptions.first(where: { $0.id == selectedLyricOptionID }),
           let inline = selected.inlineText,
           !inline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return inline
        }
        if !parsedLines.isEmpty {
            return UserSavedLyricsStore.serializeToLRC(lines: parsedLines)
        }
        if let saved = UserSavedLyricsStore.load(trackID: persistKey, trackURL: localAudioURL) {
            return saved
        }
        return ""
    }

    private func applyEditedLyrics(rawText: String, parsed: LyricParseResult) {
        let trackID = current.id
        let hasTrans = parsed.lines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) }
        let preview = parsed.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
        let savedOpt = LyricTrackOption(
            id: "import:saved:\(trackID)",
            label: "\(parsed.format.badge) · Đã lưu",
            formatRaw: parsed.format.rawValue,
            url: nil,
            inlineText: rawText,
            isEmbedded: false,
            isWordSynced: parsed.syncMode == .wordSynced,
            hasTranslation: hasTrans,
            previewLine: preview
        )
        LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: savedOpt)
        availableLyricOptions.removeAll { $0.id == savedOpt.id }
        availableLyricOptions.insert(savedOpt, at: 0)
        sortLyricOptions(&availableLyricOptions)
        selectedLyricOptionID = savedOpt.id
        userPinnedLyricOptionForTrack = true

        if app.isLyricsDisabled(forTrackID: trackID) {
            app.setLyricsDisabled(false, forTrackID: trackID)
        }
        parsedLines = parsed.lines
        lyricSyncMode = parsed.syncMode
        lyricFormat = parsed.format
        aiTranslatedLines = [:]
        lyricTranslationError = nil
        applyAutoFormatLyricStyleIfEnabled(format: parsed.format, syncMode: parsed.syncMode)
        syncTrackedActiveLine(at: engine.currentLiveSeconds(at: Date()))
        syncActiveLyricsToApp()
    }

    private static func normalizeLineForTranslationRemap(_ text: String) -> String {
        let folded = text
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
        var scalars = String.UnicodeScalarView()
        var lastSpace = true
        for sc in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(sc) {
                scalars.append(sc)
                lastSpace = false
            } else if !lastSpace {
                scalars.append(" ")
                lastSpace = true
            }
        }
        return String(scalars).trimmingCharacters(in: .whitespaces)
    }

    private func remapAITranslations(
        existingTranslations: [Int: String],
        oldLines: [LyricLine],
        newLines: [LyricLine]
    ) -> [Int: String] {
        guard !existingTranslations.isEmpty, !oldLines.isEmpty, !newLines.isEmpty else { return [:] }
        var queuesByNorm: [String: [String]] = [:]
        var firstByNorm: [String: String] = [:]
        for old in oldLines {
            guard let trans = existingTranslations[old.id], !trans.isEmpty else { continue }
            let key = Self.normalizeLineForTranslationRemap(old.text)
            guard !key.isEmpty else { continue }
            queuesByNorm[key, default: []].append(trans)
            if firstByNorm[key] == nil {
                firstByNorm[key] = trans
            }
        }
        var cursorByNorm: [String: Int] = [:]
        var remapped: [Int: String] = [:]
        for line in newLines {
            let key = Self.normalizeLineForTranslationRemap(line.text)
            guard !key.isEmpty else { continue }
            if let list = queuesByNorm[key] {
                let idx = cursorByNorm[key, default: 0]
                if idx < list.count {
                    remapped[line.id] = list[idx]
                    cursorByNorm[key] = idx + 1
                } else if let fallback = firstByNorm[key] {
                    remapped[line.id] = fallback
                }
            }
        }
        return remapped
    }

    private func attemptCrossProviderTTMLWordFusion(
        ttmlLines: [LyricLine],
        excludingOptionID: String?
    ) -> [LyricLine]? {
        guard !ttmlLines.isEmpty else { return nil }
        let sortedPeers = sortedLyricOptions(availableLyricOptions.filter { $0.id != excludingOptionID })
        for peer in sortedPeers {
            let peerFmt = LyricFormat(rawValue: peer.formatRaw.lowercased())
            let rawText: String?
            if let inline = peer.inlineText, !inline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                rawText = LyricsAPIResolver.extractLyrics(from: Data(inline.utf8)) ?? inline
            } else if let rawURL = peer.url, rawURL.hasPrefix("inline-lyrics:") {
                rawText = String(rawURL.dropFirst("inline-lyrics:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                rawText = nil
            }
            guard let rawText, !rawText.isEmpty else { continue }
            let peerParsed = LyricParser.parseWithMode(rawText, formatHint: peerFmt)
            guard peerParsed.syncMode == .wordSynced, !peerParsed.lines.isEmpty else { continue }
            if let fused = LyricParser.fuseWordTimingsIntoLineTTML(ttmlLines: ttmlLines, wordLines: peerParsed.lines) {
                return fused
            }
        }
        return nil
    }

    private func markOptionHydratedSyncState(
        optionID: String,
        format: LyricFormat,
        isWordSynced: Bool,
        syncMode: LyricSyncMode? = nil,
        inlineText: String? = nil,
        hasTranslation: Bool? = nil,
        previewLine: String? = nil
    ) {
        guard let idx = availableLyricOptions.firstIndex(where: { $0.id == optionID }) else { return }
        var updated = availableLyricOptions[idx]
        updated.formatRaw = format.rawValue
        updated.isWordSynced = isWordSynced
        if let inlineText, updated.inlineText == nil {
            updated.inlineText = inlineText
        }
        if let hasTranslation {
            updated.hasTranslation = hasTranslation
        }
        if let previewLine, (updated.previewLine?.isEmpty ?? true) {
            updated.previewLine = previewLine
        }
        if let syncMode {
            LyricOptionSyncModeCache.shared.store(syncMode, for: updated)
        } else if isWordSynced {
            LyricOptionSyncModeCache.shared.store(.wordSynced, for: updated)
        }
        availableLyricOptions[idx] = updated
        sortLyricOptions(&availableLyricOptions)
    }

    private func performLiveHotUpgrade(
        optionID: String,
        upgradedLines: [LyricLine],
        upgradedFormat: LyricFormat,
        upgradedSyncMode: LyricSyncMode
    ) {
        let trackID = current.id
        let preservedAI = remapAITranslations(
            existingTranslations: aiTranslatedLines,
            oldLines: parsedLines,
            newLines: upgradedLines
        )
        lyricOptionLoadTask?.cancel()
        lyricOptionLoadTask = nil
        let loadToken = UUID()
        activeLyricLoadToken = loadToken
        selectedLyricOptionID = optionID
        parsedLines = upgradedLines
        lyricSyncMode = upgradedSyncMode
        lyricFormat = upgradedFormat
        aiTranslatedLines = preservedAI
        loadingLyrics = false
        applyAutoFormatLyricStyleIfEnabled(format: upgradedFormat, syncMode: upgradedSyncMode)
        syncTrackedActiveLine(at: engine.currentLiveSeconds(at: Date()))
        if preservedAI.isEmpty && !translatingLyrics {
            restoreCachedAITranslationIfAvailable(
                for: trackID,
                optionKey: optionID,
                expectedLyricToken: loadToken,
                lines: upgradedLines
            )
        }
    }

    private func selectLyricOption(_ opt: LyricTrackOption, triedIDs: Set<String> = []) {
        let nextTried = triedIDs.union([opt.id])
        selectedLyricOptionID = opt.id
        aiTranslatedLines = [:]
        lyricTranslationError = nil
        lyricTranslationTask?.cancel()
        lyricTranslationTask = nil
        activeTranslationToken = UUID()
        translatingLyrics = false
        lyricOptionLoadTask?.cancel()
        lyricOptionLoadTask = nil
        let loadToken = UUID()
        activeLyricLoadToken = loadToken
        let hint = LyricFormat(rawValue: opt.formatRaw)
        let trackID = current.id

        if let rawInline = opt.inlineText, !rawInline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let decodedInline = LyricsAPIResolver.extractLyrics(from: Data(rawInline.utf8)) ?? rawInline
            let parsed = LyricParser.parseWithMode(decodedInline, formatHint: hint)
            var finalLines = parsed.lines
            var finalSyncMode = parsed.syncMode
            let finalFormat = parsed.format
            if finalFormat == .ttml && finalSyncMode == .lineSynced,
               let fused = attemptCrossProviderTTMLWordFusion(ttmlLines: finalLines, excludingOptionID: opt.id) {
                finalLines = fused
                finalSyncMode = .wordSynced
            }
            markOptionHydratedSyncState(
                optionID: opt.id,
                format: finalFormat,
                isWordSynced: finalSyncMode == .wordSynced,
                syncMode: finalSyncMode,
                hasTranslation: finalLines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) },
                previewLine: finalLines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
            )
            parsedLines = finalLines
            lyricSyncMode = finalSyncMode
            lyricFormat = finalFormat
            applyAutoFormatLyricStyleIfEnabled(format: finalFormat, syncMode: finalSyncMode)
            syncTrackedActiveLine(at: engine.currentLiveSeconds(at: Date()))
            loadingLyrics = false
            restoreCachedAITranslationIfAvailable(
                for: trackID,
                optionKey: opt.id,
                expectedLyricToken: loadToken,
                lines: finalLines
            )
            return
        }
        if let rawURL = opt.url {
            if rawURL.hasPrefix("inline-lyrics:") {
                let text = String(rawURL.dropFirst("inline-lyrics:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                let parsed = LyricParser.parseWithMode(text, formatHint: hint)
                var finalLines = parsed.lines
                var finalSyncMode = parsed.syncMode
                let finalFormat = parsed.format
                if finalFormat == .ttml && finalSyncMode == .lineSynced,
                   let fused = attemptCrossProviderTTMLWordFusion(ttmlLines: finalLines, excludingOptionID: opt.id) {
                    finalLines = fused
                    finalSyncMode = .wordSynced
                }
                markOptionHydratedSyncState(
                    optionID: opt.id,
                    format: finalFormat,
                    isWordSynced: finalSyncMode == .wordSynced,
                    syncMode: finalSyncMode,
                    inlineText: text,
                    hasTranslation: finalLines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) },
                    previewLine: finalLines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
                )
                parsedLines = finalLines
                lyricSyncMode = finalSyncMode
                lyricFormat = finalFormat
                applyAutoFormatLyricStyleIfEnabled(format: finalFormat, syncMode: finalSyncMode)
                syncTrackedActiveLine(at: engine.currentLiveSeconds(at: Date()))
                loadingLyrics = false
                restoreCachedAITranslationIfAvailable(
                    for: trackID,
                    optionKey: opt.id,
                    expectedLyricToken: loadToken,
                    lines: finalLines
                )
                return
            }
            if let url = MediaLocator.url(for: rawURL) {
                let sourceLyricsPath: String? = app.source(byID: currentSourceID)?
                    .activeUpstreams(includeNSFW: true)
                    .compactMap { DynamicAPIConfig.parse(from: $0.config).lyricsPath }
                    .first(where: { !$0.isEmpty })
                let sidRaw = currentSourceID.rawValue
                loadingLyrics = true
                lyricOptionLoadTask = Task {
                    var resolved = false
                    if let rawData = await Self.fetchLyricData(from: url, sourceIDKey: sidRaw) {
                        let unwrappedText = LyricsAPIResolver.extractLyrics(from: rawData, lyricsPath: sourceLyricsPath)
                        let effectiveData = unwrappedText.map { Data($0.utf8) } ?? rawData
                        let hintName = url.lastPathComponent.isEmpty ? rawURL : url.lastPathComponent
                        let decodedHydratedText: String? = unwrappedText
                            ?? (KRCBinaryDecoder.isBinaryKRC(effectiveData)
                                ? KRCBinaryDecoder.decodeIfBinaryKRC(effectiveData)
                                : TextEncodingDecoder.decode(effectiveData))
                        let parsed = await Task.detached(priority: .userInitiated) {
                            LyricParser.parseData(effectiveData, filenameHint: hintName, formatHint: hint)
                        }.value
                        if !Task.isCancelled, current.id == trackID, activeLyricLoadToken == loadToken, !parsed.lines.isEmpty {
                            var finalLines = parsed.lines
                            var finalSyncMode = parsed.syncMode
                            let finalFormat = parsed.format
                            if finalFormat == .ttml && finalSyncMode == .lineSynced,
                               let fused = attemptCrossProviderTTMLWordFusion(ttmlLines: finalLines, excludingOptionID: opt.id) {
                                finalLines = fused
                                finalSyncMode = .wordSynced
                            }
                            markOptionHydratedSyncState(
                                optionID: opt.id,
                                format: finalFormat,
                                isWordSynced: finalSyncMode == .wordSynced,
                                syncMode: finalSyncMode,
                                inlineText: decodedHydratedText,
                                hasTranslation: finalLines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) },
                                previewLine: finalLines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
                            )
                            // If this unverified URL turned out to be line-only and couldn't fuse, prefer an already-verified word-synced peer unless pinned
                            if !userPinnedLyricOptionForTrack,
                               finalSyncMode != .wordSynced,
                               let superiorWordPeer = availableLyricOptions.first(where: { $0.id != opt.id && $0.isWordSynced && !nextTried.contains($0.id) }) {
                                selectLyricOption(superiorWordPeer, triedIDs: nextTried)
                                return
                            }
                            parsedLines = finalLines
                            lyricSyncMode = finalSyncMode
                            lyricFormat = finalFormat
                            applyAutoFormatLyricStyleIfEnabled(format: finalFormat, syncMode: finalSyncMode)
                            syncTrackedActiveLine(at: engine.currentLiveSeconds(at: Date()))
                            resolved = true
                            restoreCachedAITranslationIfAvailable(
                                for: trackID,
                                optionKey: opt.id,
                                expectedLyricToken: loadToken,
                                lines: finalLines
                            )
                        }
                    }
                    if !Task.isCancelled, current.id == trackID, activeLyricLoadToken == loadToken {
                        if !resolved,
                           let fallback = availableLyricOptions.first(where: { !nextTried.contains($0.id) && ($0.inlineText != nil || $0.url != nil) }) {
                            selectLyricOption(fallback, triedIDs: nextTried)
                            return
                        }
                        loadingLyrics = false
                    }
                }
            }
        }
    }

    private func restoreProgress() -> Double {
        guard !restored else { return 0 }
        restored = true
        let ref = app.mediaRef(sourceID: currentSourceID, item: current)
        guard let snapshot = app.progress(for: ref),
              case .music(let sec, _, let mode, let shuf, let savedDur) = snapshot.payload else { return 0 }
        repeatMode = mode
        shuffle = shuf
        app.activeAudioRepeatMode = mode
        app.activeAudioShuffle = shuf
        if audioExperience == .liveRadio { return 0 }
        let knownDur = savedDur ?? current.duration ?? 0
        if knownDur > 0 {
            let ratio = ResumePolicy.effectiveAudioCompletionRatio(forDuration: knownDur)
            if (sec / knownDur) >= ratio {
                return 0
            }
        }
        if let toast = ResumePolicy.musicResumeToast(seconds: sec, duration: knownDur) {
            app.showHUD(toast)
            return sec
        }
        return sec > ResumePolicy.minResumeSeconds ? sec : 0
    }

    private nonisolated static func downsampleImageData(
        _ rawData: Data,
        maxPixelSize: Int,
        quality: CGFloat
    ) -> (image: UIImage, jpegData: Data)? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if let src = CGImageSourceCreateWithData(rawData as CFData, sourceOptions as CFDictionary) {
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(256, maxPixelSize)
            ]
            if let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOptions as CFDictionary) {
                let uiImg = UIImage(cgImage: cgImg)
                let jpeg = uiImg.jpegData(compressionQuality: quality) ?? rawData
                return (uiImg, jpeg)
            }
        }
        guard let fallback = UIImage(data: rawData) else { return nil }
        return (fallback, fallback.jpegData(compressionQuality: quality) ?? rawData)
    }

    private func loadArtworkAndColors(for track: CatalogItem) {
        artworkTask?.cancel()
        customCoverImage = nil
        customBackdropImage = nil
        artworkImage = nil
        backdropLuminance = 0.22
        app.activeAudioArtwork = nil
        meshColors = ArtworkColorExtractor.deterministicPalette(for: track.title + (track.artist ?? ""))
        let trackID = track.id
        let sid = currentSourceID
        let fallbackSeed = track.title
        let offlineCoverURL = app.downloads.localCoverURL(sourceID: sid, itemID: trackID)?.absoluteString
        let rawCover = offlineCoverURL ?? track.coverURL
        let allowGlobalBackdrop = app.audioCustomBackdropGlobal
        artworkTask = Task {
            let savedAssets = await Task.detached(priority: .userInitiated) { () -> (
                cover: (UIImage, [Color], Double)?,
                backdrop: (UIImage, [Color], Double)?
            ) in
                let coverData = PlayerCustomArtStore.loadCoverData(for: trackID)
                let bgData = PlayerCustomArtStore.loadTrackBackdropData(for: trackID)
                    ?? (allowGlobalBackdrop ? PlayerCustomArtStore.loadBackdropData() : nil)
                let decodedCover: (UIImage, [Color], Double)? = coverData.flatMap { d in
                    guard let img = CoverImagePipeline.downsample(data: d, maxPixelSize: 1024) else { return nil }
                    return (
                        img,
                        ArtworkColorExtractor.palette(from: img, fallbackSeed: fallbackSeed),
                        ArtworkColorExtractor.averageLuminance(of: img)
                    )
                }
                let decodedBg: (UIImage, [Color], Double)? = bgData.flatMap { d in
                    guard let img = CoverImagePipeline.downsample(data: d, maxPixelSize: 1280) else { return nil }
                    return (
                        img,
                        ArtworkColorExtractor.palette(from: img, fallbackSeed: fallbackSeed),
                        ArtworkColorExtractor.averageLuminance(of: img)
                    )
                }
                return (decodedCover, decodedBg)
            }.value
            if !Task.isCancelled, current.id == trackID {
                if let (bgImg, bgPal, bgLum) = savedAssets.backdrop {
                    customBackdropImage = bgImg
                    meshColors = bgPal
                    backdropLuminance = bgLum
                }
                if let (customImg, coverPal, coverLum) = savedAssets.cover {
                    customCoverImage = customImg
                    app.activeAudioArtwork = customImg
                    if customBackdropImage == nil {
                        meshColors = coverPal
                        backdropLuminance = coverLum
                    }
                    updateNowPlaying()
                }
            }

            guard let rawCover, let url = MediaLocator.url(for: rawCover) else {
                if !Task.isCancelled, current.id == trackID {
                    artworkImage = nil
                    if customCoverImage == nil { app.activeAudioArtwork = nil }
                }
                return
            }
            if url.isFileURL {
                let decoded = await Task.detached(priority: .userInitiated) { () -> (UIImage, [Color], Double)? in
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url),
                          let img = CoverImagePipeline.downsample(data: data, maxPixelSize: 1024) else { return nil }
                    let pal = ArtworkColorExtractor.palette(from: img, fallbackSeed: fallbackSeed)
                    let lum = ArtworkColorExtractor.averageLuminance(of: img)
                    return (img, pal, lum)
                }.value
                guard !Task.isCancelled, current.id == trackID, let (img, pal, lum) = decoded else { return }
                artworkImage = img
                if customCoverImage == nil {
                    app.activeAudioArtwork = img
                    if customBackdropImage == nil {
                        meshColors = pal
                        backdropLuminance = lum
                    }
                }
                updateNowPlaying()
                return
            }
            let key = "cover_\(StableHash.sha256Hex(of: url.absoluteString))"
            if let cached = await LRUDiskCache.shared.get(key: key) {
                let decoded = await Task.detached(priority: .userInitiated) { () -> (UIImage, [Color], Double)? in
                    guard let img = CoverImagePipeline.downsample(data: cached, maxPixelSize: 1024) else { return nil }
                    let pal = ArtworkColorExtractor.palette(from: img, fallbackSeed: fallbackSeed)
                    let lum = ArtworkColorExtractor.averageLuminance(of: img)
                    return (img, pal, lum)
                }.value
                guard !Task.isCancelled, current.id == trackID, let (img, pal, lum) = decoded else { return }
                artworkImage = img
                if customCoverImage == nil {
                    app.activeAudioArtwork = img
                    if customBackdropImage == nil {
                        meshColors = pal
                        backdropLuminance = lum
                    }
                }
                updateNowPlaying()
                return
            }
            var fetchArtURL = url
            if CloudDriveResolver.isDeferredCloudURL(fetchArtURL) {
                let resolved = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(fetchArtURL, sourceIDKey: currentSourceID.rawValue)
                guard !Task.isCancelled, current.id == trackID, resolved.errorMessage == nil else { return }
                fetchArtURL = resolved.url
            }
            var artReq = URLRequest(url: fetchArtURL)
            artReq.timeoutInterval = 14
            CloudHTTPAuthRegistry.shared.apply(to: &artReq)
            if let (data, _) = try? await MeineNetwork.imageSession.data(for: artReq) {
                let decoded = await Task.detached(priority: .userInitiated) { () -> (UIImage, [Color], Double)? in
                    guard let img = CoverImagePipeline.downsample(data: data, maxPixelSize: 1024) else { return nil }
                    let pal = ArtworkColorExtractor.palette(from: img, fallbackSeed: fallbackSeed)
                    let lum = ArtworkColorExtractor.averageLuminance(of: img)
                    return (img, pal, lum)
                }.value
                if let (img, pal, lum) = decoded {
                    try? await LRUDiskCache.shared.put(key: key, data: data)
                    guard !Task.isCancelled, current.id == trackID else { return }
                    artworkImage = img
                    if customCoverImage == nil {
                        app.activeAudioArtwork = img
                        if customBackdropImage == nil {
                            meshColors = pal
                            backdropLuminance = lum
                        }
                    }
                    updateNowPlaying()
                }
            }
        }
    }

    private func optionSyncRank(_ opt: LyricTrackOption) -> Int {
        if opt.id.hasPrefix("import:saved:") { return 450 }
        if opt.id.hasPrefix("import:") { return 400 }
        let fmt = LyricFormat(rawValue: opt.formatRaw.lowercased()) ?? .lrc
        let formatBonus = fmt.syncPriority * 6
        let syncTier: Int = {
            if opt.isWordSynced { return 200 }
            if let cachedMode = LyricOptionSyncModeCache.shared.syncMode(for: opt) {
                switch cachedMode {
                case .wordSynced: return 200
                case .lineSynced: return 100
                case .unsynced: return 0
                }
            }
            if let inline = opt.inlineText, !inline.isEmpty {
                let parsed = LyricParser.parseWithMode(inline, formatHint: fmt)
                LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: opt)
                switch parsed.syncMode {
                case .wordSynced: return 200
                case .lineSynced: return 100
                case .unsynced: return 0
                }
            }
            if let rawURL = opt.url, rawURL.hasPrefix("inline-lyrics:") {
                let text = String(rawURL.dropFirst("inline-lyrics:".count))
                let parsed = LyricParser.parseWithMode(text, formatHint: fmt)
                LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: opt)
                switch parsed.syncMode {
                case .wordSynced: return 200
                case .lineSynced: return 100
                case .unsynced: return 0
                }
            }
            if fmt == .krc || fmt == .qrc || fmt == .yrc {
                return 200
            }
            let lowLabel = opt.label.lowercased()
            if fmt == .ttml || fmt == .elrc || lowLabel.contains("từng chữ") {
                return 150
            }
            return fmt == .plain ? 0 : 100
        }()
        let translationBonus: Int = {
            if opt.hasTranslation || opt.label.lowercased().contains("song ngữ") || (opt.inlineText?.contains("x-translation") == true) {
                return 18
            }
            return 0
        }()
        // Match-confidence band takes precedence over sync format so a verified exact song NEVER loses to a fuzzy wrong-song hit!
        let matchBonus: Int = {
            guard let ms = opt.matchScore else { return 85 }
            if ms >= 115 { return 165 }
            if ms >= 96 { return 140 }
            if ms >= 84 { return 105 }
            if ms >= 72 { return 45 }
            return -130
        }()
        // Duration-lock band dominates the 100pt word-vs-line tier gap so an out-of-sync (±6–22s) or unverified-duration
        // word-synced TTML NEVER replaces a verified ≤2.5s exact-duration line-synced LRC!
        let durationBonus: Int = {
            guard let diff = opt.durationDiff else { return 0 }
            if diff <= 2.0 { return 145 }
            if diff <= 4.0 { return 80 }
            if diff <= 7.0 { return -20 }
            return -150
        }()
        let base = syncTier + formatBonus + translationBonus + matchBonus + durationBonus
        return opt.isEmbedded ? max(0, base - 2) : base + 4
    }

    private func sortedLyricOptions(_ list: [LyricTrackOption]) -> [LyricTrackOption] {
        guard list.count > 1 else { return list }
        return list.map { ($0, optionSyncRank($0)) }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    private func sortLyricOptions(_ list: inout [LyricTrackOption]) {
        guard list.count > 1 else { return }
        list = sortedLyricOptions(list)
    }

    /// Sub-50ms Offline + Local Sidecar + Remote Drive + 1ms Binary Embedded Lyrics Discovery + Two-Stage Word-Synced Waterfall.
    private func loadLyricsAndMetadata(for track: CatalogItem) {
        metadataTask?.cancel()
        embeddedArtist = nil
        embeddedTitle = nil
        embeddedChapters = []
        trackedActiveChapterID = nil
        spokenBookmarks = SpokenAudioBookmarkStore.load(for: "\(currentSourceID.rawValue)::\(track.id)")
        lyricTimeOffset = app.trackLyricOffset(forTrackKey: "\(currentSourceID.rawValue)::\(track.id)")
        lastValidatedLyricsDuration = (engine.loadedItemID == track.id && engine.duration > 15) ? engine.duration : (track.duration ?? 0)
        availableLyricOptions = []
        selectedLyricOptionID = nil
        userPinnedLyricOptionForTrack = false
        lastAutoSearchedLyricsTrackID = nil
        parsedLines = []
        trackedActiveLineIndex = -1
        aiTranslatedLines = [:]
        lyricTranslationError = nil

        if isSpokenWordStage {
            loadingLyrics = false
            syncActiveLyricsToApp()
            let trackID = track.id
            metadataTask = Task {
                if let chaps = await loadEmbeddedSpokenChapters(for: track), !Task.isCancelled, current.id == trackID {
                    embeddedChapters = chaps
                    syncTrackedActiveChapter()
                }
            }
            return
        }

        loadingLyrics = true
        let initialToken = UUID()
        activeLyricLoadToken = initialToken

        let trackID = track.id
        let sid = currentSourceID
        let offlineLyricURL = app.downloads.localLyricURL(sourceID: sid, itemID: trackID)
        var collected: [LyricTrackOption] = []
        var seenKey = Set<String>()

        func addOption(_ opt: LyricTrackOption) {
            let dedupe = opt.url ?? opt.id
            guard seenKey.insert(dedupe).inserted else { return }
            collected.append(opt)
        }

        // Phase 0 (0ms): Persisted UserSavedLyricsStore edits (PersonalOverlayVault loads async at top of metadataTask)
        let persistKey = lyricsPersistenceTrackID(for: track, sourceID: sid)
        let localAudioURL = resolvedLocalAudioFileURL(for: track, sourceID: sid)
        if let savedRaw = UserSavedLyricsStore.load(trackID: persistKey, trackURL: localAudioURL),
           !savedRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = LyricParser.parseWithMode(savedRaw)
            if !parsed.lines.isEmpty {
                let hasTrans = parsed.lines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) }
                let preview = parsed.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
                let savedOpt = LyricTrackOption(
                    id: "import:saved:\(trackID)",
                    label: "\(parsed.format.badge) · Đã lưu",
                    formatRaw: parsed.format.rawValue,
                    url: nil,
                    inlineText: savedRaw,
                    isEmbedded: false,
                    isWordSynced: parsed.syncMode == .wordSynced,
                    hasTranslation: hasTrans,
                    previewLine: preview
                )
                LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: savedOpt)
                addOption(savedOpt)
            }
        }
        for imp in userImportedLyricsByTrack[trackID] ?? [] {
            addOption(imp)
        }
        for opt in track.lyricOptions {
            addOption(opt)
        }

        let tagFormatHint: LyricFormat? = {
            for tag in track.tags {
                if let fmt = LyricFormat(rawValue: tag.lowercased()) { return fmt }
            }
            return track.lyricsURL.flatMap(LyricParser.formatFromFilename)
        }()

        if let rawURL = track.lyricsURL, !rawURL.isEmpty {
            let fmt = tagFormatHint ?? LyricParser.formatFromFilename(rawURL) ?? .lrc
            addOption(LyricTrackOption(
                id: "url:\(StableHash.sha256Hex(of: rawURL))",
                label: "\(fmt.badge) · Đi kèm",
                formatRaw: fmt.rawValue,
                url: rawURL,
                inlineText: nil,
                isEmbedded: false
            ))
        }
        if let inline = track.lyrics,
           !inline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !collected.contains(where: { $0.inlineText == inline }) {
            let parsed = LyricParser.parseWithMode(inline, formatHint: tagFormatHint)
            let hasTrans = parsed.lines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) }
            let preview = parsed.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
            let inlineOpt = LyricTrackOption(
                id: "inline:\(track.id)",
                label: "\(parsed.format.badge) · Có sẵn",
                formatRaw: parsed.format.rawValue,
                url: nil,
                inlineText: inline,
                isEmbedded: false,
                isWordSynced: parsed.syncMode == .wordSynced,
                hasTranslation: hasTrans,
                previewLine: preview
            )
            LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: inlineOpt)
            addOption(inlineOpt)
        }

        // Always sort Word-Synced > Unverified TTML/ELRC URL > Line-Synced > Plain Text!
        sortLyricOptions(&collected)
        availableLyricOptions = collected
        if let first = collected.first {
            selectLyricOption(first)
        }

        let rawStreamURL = track.streamURL.flatMap(MediaLocator.url)
        let isMeineMusicTrack = MeineMusicUpstreamEngine.isTrackScheme(track.streamURL) || MeineMusicUpstreamEngine.isTrackScheme(track.detailURL)
        let activeAsset = engine.activeURLAsset

        metadataTask = Task {
            defer {
                if current.id == trackID && activeLyricLoadToken == initialToken {
                    loadingLyrics = false
                }
            }

            // Phase 0.2 (PersonalOverlayVault — Local > Cloud/Drive synced > Community Repo > Live Source)
            if let overlayHit = await PersonalOverlayVault.shared.loadOverlayText(
                kind: .lyrics,
                sourceID: sid.rawValue,
                itemID: track.id,
                title: track.title,
                creator: track.artist
            ), !Task.isCancelled, current.id == trackID, activeLyricLoadToken == initialToken {
                let parsed = LyricParser.parseWithMode(overlayHit.text)
                if !parsed.lines.isEmpty {
                    let hasTrans = parsed.lines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) }
                    let preview = parsed.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
                    let originBadge = overlayHit.meta.isCommunityEntry ? "Kho chia sẻ" : "Kho cá nhân"
                    let vaultOpt = LyricTrackOption(
                        id: "overlay:\(overlayHit.meta.id)",
                        label: "\(parsed.format.badge) · \(originBadge)",
                        formatRaw: parsed.format.rawValue,
                        url: nil,
                        inlineText: overlayHit.text,
                        isEmbedded: false,
                        isWordSynced: parsed.syncMode == .wordSynced,
                        hasTranslation: hasTrans,
                        previewLine: preview
                    )
                    LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: vaultOpt)
                    var updated = availableLyricOptions.filter { $0.id != vaultOpt.id }
                    updated.insert(vaultOpt, at: 0)
                    availableLyricOptions = updated
                    selectLyricOption(vaultOpt)
                }
            }

            // Phase 0.5 (off MainActor): Load & decode offline downloaded lyric file without stalling UI frames
            if let offlineRef = offlineLyricURL {
                let offlineURL = offlineRef.url
                let offlineExt = offlineRef.ext.isEmpty ? offlineURL.pathExtension.lowercased() : offlineRef.ext.lowercased()
                let offlineOpt: LyricTrackOption? = await Task.detached(priority: .userInitiated) {
                    guard let data = try? Data(contentsOf: offlineURL), !data.isEmpty else { return nil }
                    let ext = offlineExt
                    let fmtHint = LyricFormat(rawValue: ext) ?? LyricParser.formatFromFilename("x.\(ext)")
                    let parsed = LyricParser.parseData(data, filenameHint: "offline.\(ext)", formatHint: fmtHint)
                    guard !parsed.lines.isEmpty else { return nil }
                    let decodedText = KRCBinaryDecoder.isBinaryKRC(data)
                        ? KRCBinaryDecoder.decodeIfBinaryKRC(data)
                        : TextEncodingDecoder.decode(data)
                    let hasTrans = parsed.lines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) }
                    let preview = parsed.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
                    let opt = LyricTrackOption(
                        id: "offline:\(trackID)",
                        label: "\(parsed.format.badge) · Offline",
                        formatRaw: parsed.format.rawValue,
                        url: nil,
                        inlineText: decodedText,
                        isEmbedded: false,
                        isWordSynced: parsed.syncMode == .wordSynced,
                        hasTranslation: hasTrans,
                        previewLine: preview
                    )
                    LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: opt)
                    return opt
                }.value
                if let offlineOpt, !Task.isCancelled, current.id == trackID {
                    if !availableLyricOptions.contains(where: { $0.id == offlineOpt.id }) {
                        availableLyricOptions.append(offlineOpt)
                        sortLyricOptions(&availableLyricOptions)
                    }
                    let currentSelected = availableLyricOptions.first(where: { $0.id == selectedLyricOptionID })
                    let isImportPinned = currentSelected?.id.hasPrefix("import:") ?? false
                    let shouldAdoptOffline = !userPinnedLyricOptionForTrack && !isImportPinned && (
                        currentSelected == nil
                        || parsedLines.isEmpty
                        || (!lyricsAreSynced && optionSyncRank(offlineOpt) > optionSyncRank(currentSelected!))
                        || (lyricSyncMode == .lineSynced && offlineOpt.isWordSynced)
                    )
                    if shouldAdoptOffline {
                        selectLyricOption(offlineOpt)
                    }
                }
            }

            func registerEmbeddedLyrics(_ rawText: String) {
                let parsed = LyricParser.parseWithMode(rawText)
                guard !parsed.lines.isEmpty, !Task.isCancelled, current.id == trackID else { return }
                let hasTrans = parsed.lines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) }
                let preview = parsed.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
                let embOpt = LyricTrackOption(
                    id: "embedded:\(track.id)",
                    label: "\(parsed.format.badge) · Nhúng trong file",
                    formatRaw: parsed.format.rawValue,
                    url: nil,
                    inlineText: rawText,
                    isEmbedded: true,
                    isWordSynced: parsed.syncMode == .wordSynced,
                    hasTranslation: hasTrans,
                    previewLine: preview
                )
                LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: embOpt)
                if !availableLyricOptions.contains(where: { $0.isEmbedded }) {
                    availableLyricOptions.append(embOpt)
                    sortLyricOptions(&availableLyricOptions)
                }
                let isImportPinned = selectedLyricOptionID?.hasPrefix("import:") ?? false
                guard !userPinnedLyricOptionForTrack, !isImportPinned else { return }
                if (parsedLines.isEmpty && selectedLyricOptionID == nil) || (!lyricsAreSynced && parsed.isSynced) {
                    selectLyricOption(embOpt)
                } else if lyricSyncMode == .lineSynced && parsed.syncMode == .wordSynced {
                    if lyricFormat == .ttml,
                       let activeID = selectedLyricOptionID,
                       let fused = LyricParser.fuseWordTimingsIntoLineTTML(ttmlLines: parsedLines, wordLines: parsed.lines) {
                        markOptionHydratedSyncState(optionID: activeID, format: .ttml, isWordSynced: true, syncMode: .wordSynced)
                        performLiveHotUpgrade(
                            optionID: activeID,
                            upgradedLines: fused,
                            upgradedFormat: .ttml,
                            upgradedSyncMode: .wordSynced
                        )
                    } else {
                        performLiveHotUpgrade(
                            optionID: embOpt.id,
                            upgradedLines: parsed.lines,
                            upgradedFormat: parsed.format,
                            upgradedSyncMode: .wordSynced
                        )
                    }
                }
            }

            // Phase 1 (< 1ms off MainActor): Instant same-folder local sidecar discovery (zero content read!)
            if let fileURL = rawStreamURL, fileURL.isFileURL {
                let localSidecars = await Task.detached(priority: .userInitiated) {
                    LocalFolderScanner.findAllSidecarLyrics(near: fileURL)
                }.value
                guard !Task.isCancelled, current.id == trackID else { return }
                for diskOpt in localSidecars {
                    let dedupe = diskOpt.url ?? diskOpt.id
                    if !availableLyricOptions.contains(where: { ($0.url ?? $0.id) == dedupe }) {
                        availableLyricOptions.append(diskOpt)
                    }
                }
                sortLyricOptions(&availableLyricOptions)
                if !userPinnedLyricOptionForTrack,
                   (selectedLyricOptionID == nil || !lyricsAreSynced),
                   let firstDisk = localSidecars.first {
                    selectLyricOption(firstDisk)
                }
            }

            // Phase 2 (< 1ms): Cached embedded lyrics lookup
            var foundEmbeddedLyrics = false
            if let cachedEmb = await LRUDiskCache.shared.get(key: "embedded-lyrics:\(track.id)"),
               let embText = TextEncodingDecoder.decode(cachedEmb),
               !embText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                registerEmbeddedLyrics(embText)
                foundEmbeddedLyrics = true
            }

            // Phase 3 (< 2ms local / 0-RTT from CloudMediaChunkBuffer head bytes / bounded probe for non-Drive):
            // Skip remote header probing for HLS playlists & `meine-music://` plugin tracks!
            let localOrCachedURL: URL? = await {
                if let offline = app.downloads.localMediaURL(sourceID: sid, itemID: trackID) { return offline }
                if let fileURL = rawStreamURL, fileURL.isFileURL { return fileURL }
                return await AudioStreamCache.shared.cachedURL(for: track, qualityTag: app.preferredMusicQuality.rawValue)
            }()

            if !foundEmbeddedLyrics {
                let fastLyrics: String?
                if let localURL = localOrCachedURL {
                    fastLyrics = await Task.detached(priority: .userInitiated) {
                        FastEmbeddedLyricReader.readLocal(url: localURL)
                    }.value
                } else if let remoteURL = rawStreamURL,
                          !isMeineMusicTrack,
                          !HLSAdCleaner.isHLSURL(remoteURL) {
                    fastLyrics = await FastEmbeddedLyricReader.readRemoteHeader(url: remoteURL)
                } else {
                    fastLyrics = nil
                }
                guard !Task.isCancelled, current.id == trackID else { return }
                if let fastLyrics, !fastLyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    try? await LRUDiskCache.shared.put(key: "embedded-lyrics:\(track.id)", data: Data(fastLyrics.utf8))
                    registerEmbeddedLyrics(fastLyrics)
                    foundEmbeddedLyrics = true
                }
            }

            if current.id == trackID && activeLyricLoadToken == initialToken && (!parsedLines.isEmpty || foundEmbeddedLyrics) {
                loadingLyrics = false
            }

            // Phase 4 (Background fallback): Reuse the active streaming AVURLAsset (NEVER open a 2nd raw Drive/plugin AVURLAsset!)
            let needsAssetProbe = (!foundEmbeddedLyrics || artworkImage == nil || track.artist == nil) && !isMeineMusicTrack
            if needsAssetProbe {
                let isRemoteCloudURL: Bool = {
                    guard let remoteURL = rawStreamURL, !remoteURL.isFileURL else { return false }
                    return CloudDriveResolver.isDeferredCloudURL(remoteURL)
                        || DrivePublicResolver.isGoogleDriveDownloadURL(remoteURL)
                        || CloudMediaTypeSniffer.isCloudHost(remoteURL)
                }()
                if isRemoteCloudURL && localOrCachedURL == nil {
                    for _ in 0..<10 {
                        if !engine.isBuffering && engine.playing { break }
                        try? await Task.compatSleep(milliseconds: 300)
                        guard !Task.isCancelled, current.id == trackID else { return }
                    }
                    try? await Task.compatSleep(milliseconds: 450)
                    guard !Task.isCancelled, current.id == trackID else { return }
                }
                let asset: AVURLAsset?
                if let activeAsset {
                    asset = activeAsset
                } else if let localOrCachedURL {
                    asset = AVURLAsset(url: localOrCachedURL)
                } else if let remoteURL = rawStreamURL, !isRemoteCloudURL, !HLSAdCleaner.isHLSURL(remoteURL) {
                    var baseOpts: [String: Any] = [:]
                    if let mime = AudioFormatSupport.mimeType(forBadge: track.badge, url: remoteURL) {
                        baseOpts["AVURLAssetOverrideMIMETypeKey"] = mime
                    }
                    let opts = CloudHTTPAuthRegistry.shared.avAssetOptions(for: remoteURL, base: baseOpts)
                    asset = AVURLAsset(url: remoteURL, options: opts.isEmpty ? nil : opts)
                } else {
                    asset = nil
                }
                if let asset, !Task.isCancelled {
                    let extracted = await Self.extractEmbeddedMetadata(from: asset)
                    guard !Task.isCancelled, current.id == trackID else { return }

                    if !foundEmbeddedLyrics,
                       let rawEmbedded = extracted.lyrics,
                       !rawEmbedded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        try? await LRUDiskCache.shared.put(key: "embedded-lyrics:\(track.id)", data: Data(rawEmbedded.utf8))
                        registerEmbeddedLyrics(rawEmbedded)
                    }
                    if artworkImage == nil, let art = extracted.artwork {
                        artworkImage = art
                        if customCoverImage == nil {
                            app.activeAudioArtwork = art
                            if customBackdropImage == nil {
                                meshColors = ArtworkColorExtractor.palette(from: art, fallbackSeed: track.title)
                            }
                        }
                    }
                    if let artist = extracted.artist, !artist.isEmpty, track.artist == nil {
                        embeddedArtist = MediaFolderGrouper.decodeHTMLEntities(artist)
                    }
                    if let title = extracted.title, !title.isEmpty {
                        embeddedTitle = MediaFolderGrouper.decodeHTMLEntities(title)
                    }
                    updateNowPlaying()
                }
            }

            // Phase 5: Always attempt Word-Synced upgrade whenever `lyricSyncMode != .wordSynced` (never clobbering user imports or manual pins!)
            // Runs custom Lyrics API template + Two-Stage Meine Music Waterfall (Owning plugin + Paxsenix Apple TTML + Boidu + NetEase YRC + LRCMux + QQ QRC + KuGou KRC + lrc.red + LRCLIB)!
            guard !Task.isCancelled, current.id == trackID else { return }
            let userImportedActive = selectedLyricOptionID?.hasPrefix("import:") ?? false
            if !userImportedActive && (parsedLines.isEmpty || lyricSyncMode != .wordSynced) {
                let resolvedTitle = embeddedTitle ?? track.title
                let resolvedArtist = embeddedArtist ?? track.artist
                let trackDuration: Double? = (track.duration ?? 0) > 10
                    ? track.duration
                    : ((engine.loadedItemID == track.id && engine.duration > 10) ? engine.duration : nil)

                @MainActor
                func applyCandidateSelectionIfEligible(
                    option opt: LyricTrackOption,
                    lines effectiveLines: [LyricLine],
                    format parsedFormat: LyricFormat,
                    syncMode effectiveSyncMode: LyricSyncMode
                ) -> Bool {
                    let isImportPinned = selectedLyricOptionID?.hasPrefix("import:") ?? false
                    guard !userPinnedLyricOptionForTrack, !isImportPinned else {
                        return effectiveSyncMode == .wordSynced
                    }

                    let currentSelected = availableLyricOptions.first(where: { $0.id == selectedLyricOptionID })
                    if parsedLines.isEmpty || currentSelected == nil || (!lyricsAreSynced && effectiveSyncMode != .unsynced) {
                        selectLyricOption(opt)
                        return effectiveSyncMode == .wordSynced
                    }

                    // Live mid-song hot-upgrade: Stage-2 `.wordSynced` arrives while current active is `.lineSynced`.
                    // ONLY upgrade when the word-synced candidate also passes timing-first rank comparison!
                    if lyricSyncMode == .lineSynced && effectiveSyncMode == .wordSynced,
                       let currentSelected,
                       optionSyncRank(opt) >= optionSyncRank(currentSelected) {
                        if lyricFormat == .ttml,
                           let activeID = selectedLyricOptionID,
                           let fusedActive = LyricParser.fuseWordTimingsIntoLineTTML(ttmlLines: parsedLines, wordLines: effectiveLines) {
                            markOptionHydratedSyncState(optionID: activeID, format: .ttml, isWordSynced: true, syncMode: .wordSynced)
                            performLiveHotUpgrade(
                                optionID: activeID,
                                upgradedLines: fusedActive,
                                upgradedFormat: .ttml,
                                upgradedSyncMode: .wordSynced
                            )
                        } else {
                            performLiveHotUpgrade(
                                optionID: opt.id,
                                upgradedLines: effectiveLines,
                                upgradedFormat: parsedFormat,
                                upgradedSyncMode: .wordSynced
                            )
                        }
                        return true
                    }

                    if let currentSelected, optionSyncRank(opt) > optionSyncRank(currentSelected) {
                        performLiveHotUpgrade(
                            optionID: opt.id,
                            upgradedLines: effectiveLines,
                            upgradedFormat: parsedFormat,
                            upgradedSyncMode: effectiveSyncMode
                        )
                    }
                    return effectiveSyncMode == .wordSynced
                }

                @MainActor
                func registerAPILyrics(_ rawText: String, idPrefix: String, sourceLabel: String, explicitFormat: String? = nil) -> Bool {
                    let hint = explicitFormat.flatMap { LyricFormat(rawValue: $0.lowercased()) }
                    let parsed = LyricParser.parseWithMode(rawText, formatHint: hint)
                    guard !parsed.lines.isEmpty,
                          LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: trackDuration),
                          !Task.isCancelled,
                          current.id == trackID else { return false }

                    let optionID = "\(idPrefix):\(track.id)"
                    var effectiveLines = parsed.lines
                    var effectiveSyncMode = parsed.syncMode
                    if parsed.format == .ttml && parsed.syncMode == .lineSynced,
                       let fused = attemptCrossProviderTTMLWordFusion(ttmlLines: parsed.lines, excludingOptionID: optionID) {
                        effectiveLines = fused
                        effectiveSyncMode = .wordSynced
                    }

                    let preview = effectiveLines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
                    let hasTrans = effectiveLines.contains(where: { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) })
                    let opt = LyricTrackOption(
                        id: optionID,
                        label: sourceLabel,
                        formatRaw: parsed.format.rawValue,
                        url: nil,
                        inlineText: rawText,
                        isEmbedded: false,
                        providerName: sourceLabel,
                        isWordSynced: effectiveSyncMode == .wordSynced,
                        hasTranslation: hasTrans,
                        previewLine: preview
                    )
                    LyricOptionSyncModeCache.shared.store(effectiveSyncMode, for: opt)
                    if let existingIdx = availableLyricOptions.firstIndex(where: { $0.id == opt.id }) {
                        availableLyricOptions[existingIdx] = opt
                    } else {
                        availableLyricOptions.append(opt)
                    }
                    sortLyricOptions(&availableLyricOptions)
                    return applyCandidateSelectionIfEligible(
                        option: opt,
                        lines: effectiveLines,
                        format: parsed.format,
                        syncMode: effectiveSyncMode
                    )
                }

                if track.lyricsURL == nil,
                   let upstreams = app.source(byID: sid)?.activeUpstreams(includeNSFW: true) {
                    for up in upstreams {
                        let cfg = DynamicAPIConfig.parse(from: up.config)
                        guard let tpl = cfg.lyricsURL, !tpl.isEmpty,
                              let url = DynamicAPIMapper.expandURLTemplate(
                                  tpl,
                                  id: track.id,
                                  slug: track.id,
                                  title: resolvedTitle,
                                  artist: resolvedArtist,
                                  album: track.album,
                                  duration: trackDuration.map { Int($0.rounded()) }
                              ) else { continue }
                        if let rawData = await Self.fetchLyricData(from: url, sourceIDKey: sid.rawValue),
                           let unwrapped = LyricsAPIResolver.extractLyrics(from: rawData, lyricsPath: cfg.lyricsPath) {
                            guard !Task.isCancelled, current.id == trackID else { return }
                            let gotWordSync = registerAPILyrics(
                                unwrapped,
                                idPrefix: "api-lyrics:\(up.id)",
                                sourceLabel: (up.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? up.name! : "Lyrics API"
                            )
                            if gotWordSync { break }
                        }
                    }
                }

                if parsedLines.isEmpty || lyricSyncMode != .wordSynced {
                    let installedMusic = app.allInstalledMusicUpstreams(includeDisabled: true)
                    let musicSchemeRef = MeineMusicUpstreamEngine.isTrackScheme(track.streamURL) ? track.streamURL
                        : (MeineMusicUpstreamEngine.isTrackScheme(track.detailURL) ? track.detailURL : nil)
                    let candidates = await MeineMusicUpstreamEngine.resolveTrackLyrics(
                        title: resolvedTitle,
                        artist: resolvedArtist,
                        album: track.album,
                        duration: trackDuration,
                        trackURL: musicSchemeRef,
                        installedUpstreams: installedMusic
                    )
                    guard !Task.isCancelled, current.id == trackID, !candidates.isEmpty else { return }

                    // Parse & validate all lyric candidates off `@MainActor`, then batch-insert & sort ONCE!
                    let parsedBatch: [ParsedLyricBatchCandidate] = await Task.detached(priority: .userInitiated) {
                        var batch: [ParsedLyricBatchCandidate] = []
                        batch.reserveCapacity(candidates.count)
                        for cand in candidates {
                            let hint = LyricFormat(rawValue: cand.formatRaw.lowercased())
                            let parsed = LyricParser.parseWithMode(cand.text, formatHint: hint)
                            guard !parsed.lines.isEmpty,
                                  LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: trackDuration) else {
                                continue
                            }
                            let preview = parsed.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
                            let hasTrans = parsed.lines.contains(where: { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) })
                            let opt = LyricTrackOption(
                                id: "\(cand.id):\(trackID)",
                                label: cand.label,
                                formatRaw: parsed.format.rawValue,
                                url: nil,
                                inlineText: cand.text,
                                isEmbedded: false,
                                providerName: cand.label,
                                isWordSynced: parsed.syncMode == .wordSynced,
                                hasTranslation: hasTrans,
                                previewLine: preview,
                                matchScore: cand.matchScore,
                                durationDiff: cand.durationDiff
                            )
                            LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: opt)
                            batch.append(ParsedLyricBatchCandidate(option: opt, lines: parsed.lines, format: parsed.format, syncMode: parsed.syncMode))
                        }
                        return batch
                    }.value
                    guard !Task.isCancelled, current.id == trackID, !parsedBatch.isEmpty else { return }

                    // Batch-insert all candidates deduplicating by both ID and normalized raw-text SHA-256!
                    var existingHashes = Set(availableLyricOptions.compactMap { opt -> String? in
                        guard let raw = opt.inlineText?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
                        return StableHash.sha256Hex(of: raw)
                    })
                    for entry in parsedBatch {
                        if let existingIdx = availableLyricOptions.firstIndex(where: { $0.id == entry.option.id }) {
                            availableLyricOptions[existingIdx] = entry.option
                        } else if let raw = entry.option.inlineText?.trimmingCharacters(in: .whitespacesAndNewlines),
                                  !raw.isEmpty,
                                  !existingHashes.insert(StableHash.sha256Hex(of: raw)).inserted {
                            continue
                        } else {
                            availableLyricOptions.append(entry.option)
                        }
                    }

                    var finalBatch = parsedBatch
                    for i in finalBatch.indices {
                        if finalBatch[i].format == .ttml && finalBatch[i].syncMode == .lineSynced,
                           let fused = attemptCrossProviderTTMLWordFusion(ttmlLines: finalBatch[i].lines, excludingOptionID: finalBatch[i].option.id) {
                            finalBatch[i].lines = fused
                            finalBatch[i].syncMode = .wordSynced
                            finalBatch[i].option.isWordSynced = true
                            LyricOptionSyncModeCache.shared.store(.wordSynced, for: finalBatch[i].option)
                            if let idx = availableLyricOptions.firstIndex(where: { $0.id == finalBatch[i].option.id }) {
                                availableLyricOptions[idx] = finalBatch[i].option
                            }
                        }
                    }

                    sortLyricOptions(&availableLyricOptions)

                    if let winner = finalBatch.max(by: { optionSyncRank($0.option) < optionSyncRank($1.option) }) {
                        _ = applyCandidateSelectionIfEligible(
                            option: winner.option,
                            lines: winner.lines,
                            format: winner.format,
                            syncMode: winner.syncMode
                        )
                    }
                }
            }
        }
    }

    private static func fetchCustomUpstreamLyricsTemplates(
        upstreams: [UpstreamDescriptor],
        sourceIDKey: String,
        trackID: String,
        title: String,
        artist: String?,
        album: String?,
        duration: Double?
    ) async -> [MeineResolvedLyricCandidate] {
        guard !upstreams.isEmpty else { return [] }
        return await withTaskGroup(of: MeineResolvedLyricCandidate?.self) { group in
            for up in upstreams {
                let cfg = DynamicAPIConfig.parse(from: up.config)
                guard let tpl = cfg.lyricsURL, !tpl.isEmpty,
                      let url = DynamicAPIMapper.expandURLTemplate(
                          tpl,
                          id: trackID,
                          slug: trackID,
                          title: title,
                          artist: artist,
                          album: album,
                          duration: duration.map { Int($0.rounded()) }
                      ) else { continue }
                let upID = up.id
                let upLabel = (up.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? up.name! : "Lyrics API"
                let lyricsPath = cfg.lyricsPath
                group.addTask {
                    guard let rawData = await Self.fetchLyricData(from: url, sourceIDKey: sourceIDKey),
                          let unwrapped = LyricsAPIResolver.extractLyrics(from: rawData, lyricsPath: lyricsPath) else {
                        return nil
                    }
                    let parsed = LyricParser.parseWithMode(unwrapped)
                    guard !parsed.lines.isEmpty,
                          LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
                          MeineNativeMusicEngine.isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: nil) else { return nil }
                    let wordSynced = parsed.syncMode == .wordSynced
                    return MeineResolvedLyricCandidate(
                        id: "api-lyrics:\(upID)",
                        provider: upLabel,
                        label: upLabel,
                        formatRaw: parsed.format.rawValue,
                        text: unwrapped,
                        isWordSynced: wordSynced,
                        hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
                        priority: wordSynced ? 95 : (parsed.isSynced ? 68 : 24),
                        matchScore: 88.0
                    )
                }
            }
            var out: [MeineResolvedLyricCandidate] = []
            for await c in group {
                if let c { out.append(c) }
            }
            return out
        }
    }

    /// Queries ALL Stage 1 & Stage 2 Lyrics APIs in parallel plus upstream `lyricsURL` templates.
    /// IMPORTANT: Relaxed `searchLyricsByCustomQuery` ONLY runs when the user explicitly enters a manual custom query —
    /// automatic scans strictly enforce title + artist + duration + language verification so wrong songs NEVER get auto-selected!
    private func searchAllLyricsAPIsForCurrentTrack(customQuery: String? = nil, silent: Bool = false) {
        guard !isSearchingAllLyricsAPIs else { return }
        if !silent {
            MeineNativeMusicEngine.LyricsEndpointCircuitBreaker.shared.resetAll()
        }
        let track = current
        let trackID = track.id
        let sid = currentSourceID
        let activeSourceUpstreams = app.source(byID: sid)?.activeUpstreams(includeNSFW: true) ?? []
        let resolvedTitle = embeddedTitle ?? track.title
        let resolvedArtist = embeddedArtist ?? track.artist
        let trackDuration: Double? = (track.duration ?? 0) > 10
            ? track.duration
            : ((engine.loadedItemID == track.id && engine.duration > 10) ? engine.duration : nil)
        let installedMusic = app.allInstalledMusicUpstreams(includeDisabled: true)
        let musicSchemeRef = MeineMusicUpstreamEngine.isTrackScheme(track.streamURL) ? track.streamURL
            : (MeineMusicUpstreamEngine.isTrackScheme(track.detailURL) ? track.detailURL : nil)
        let trimmedCustom = (customQuery ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let isExplicitCustomQuery = !trimmedCustom.isEmpty

        isSearchingAllLyricsAPIs = true
        lastAutoSearchedLyricsTrackID = trackID
        Task { @MainActor in
            defer { isSearchingAllLyricsAPIs = false }
            let cleanTitle = MeineNativeMusicEngine.stripTrackNoise(resolvedTitle)
            let cleanArtist = MeineNativeMusicEngine.cleanArtistForLyrics(resolvedArtist)
            let queryTitle: String
            let queryArtist: String?
            let customSearchString: String
            let effectiveSchemeRef: String?
            if isExplicitCustomQuery {
                let parts = trimmedCustom.components(separatedBy: " - ")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                queryTitle = parts.first ?? trimmedCustom
                queryArtist = parts.count >= 2 ? parts.dropFirst().joined(separator: " ") : nil
                customSearchString = trimmedCustom
                effectiveSchemeRef = nil
            } else {
                queryTitle = resolvedTitle
                queryArtist = cleanArtist.isEmpty ? nil : cleanArtist
                let baseT = cleanTitle.isEmpty ? resolvedTitle : cleanTitle
                customSearchString = cleanArtist.isEmpty ? baseT : "\(baseT) - \(cleanArtist)"
                effectiveSchemeRef = musicSchemeRef
            }

            async let strictTask = MeineMusicUpstreamEngine.resolveTrackLyrics(
                title: queryTitle,
                artist: queryArtist,
                album: isExplicitCustomQuery ? nil : track.album,
                duration: trackDuration,
                trackURL: effectiveSchemeRef,
                installedUpstreams: installedMusic,
                includeAllStages: true
            )
            async let templateTask = Self.fetchCustomUpstreamLyricsTemplates(
                upstreams: activeSourceUpstreams,
                sourceIDKey: sid.rawValue,
                trackID: trackID,
                title: queryTitle,
                artist: queryArtist,
                album: isExplicitCustomQuery ? nil : track.album,
                duration: trackDuration
            )
            async let customTask: [MeineResolvedLyricCandidate] = isExplicitCustomQuery
                ? MeineMusicUpstreamEngine.searchLyricsByCustomQuery(
                    query: customSearchString,
                    installedUpstreams: installedMusic,
                    trackDuration: trackDuration
                )
                : []

            let combined = (await strictTask) + (await templateTask) + (await customTask)
            guard current.id == trackID else { return }

            let parsedSearchBatch: [ParsedLyricBatchCandidate] = await Task.detached(priority: .userInitiated) {
                var out: [ParsedLyricBatchCandidate] = []
                out.reserveCapacity(combined.count)
                var seenIDs: Set<String> = []
                var seenHashes: Set<String> = []
                for cand in combined {
                    let trimmed = cand.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { continue }
                    let optID = "\(cand.id):\(trackID)"
                    let textHash = StableHash.sha256Hex(of: trimmed)
                    guard !seenIDs.contains(optID), seenHashes.insert(textHash).inserted else { continue }
                    seenIDs.insert(optID)
                    let hint = LyricFormat(rawValue: cand.formatRaw.lowercased())
                    let parsed = LyricParser.parseWithMode(trimmed, formatHint: hint)
                    guard !parsed.lines.isEmpty else { continue }
                    if !isExplicitCustomQuery {
                        guard LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: trackDuration) else {
                            continue
                        }
                    }
                    let preview = parsed.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
                    let hasTrans = parsed.lines.contains(where: { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) })
                    let opt = LyricTrackOption(
                        id: optID,
                        label: cand.label,
                        formatRaw: parsed.format.rawValue,
                        url: nil,
                        inlineText: cand.text,
                        isEmbedded: false,
                        providerName: cand.label,
                        isWordSynced: parsed.syncMode == .wordSynced,
                        hasTranslation: hasTrans,
                        previewLine: preview,
                        matchScore: cand.matchScore,
                        durationDiff: cand.durationDiff
                    )
                    LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: opt)
                    out.append(ParsedLyricBatchCandidate(option: opt, lines: parsed.lines, format: parsed.format, syncMode: parsed.syncMode))
                }
                return out
            }.value
            guard current.id == trackID else { return }

            var existingHashes = Set(availableLyricOptions.compactMap { opt -> String? in
                guard let raw = opt.inlineText?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
                return StableHash.sha256Hex(of: raw)
            })
            var added = 0
            for item in parsedSearchBatch {
                if let existingIdx = availableLyricOptions.firstIndex(where: { $0.id == item.option.id }) {
                    availableLyricOptions[existingIdx] = item.option
                } else if let raw = item.option.inlineText?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !raw.isEmpty,
                          !existingHashes.insert(StableHash.sha256Hex(of: raw)).inserted {
                    continue
                } else {
                    availableLyricOptions.append(item.option)
                    added += 1
                }
            }
            for item in parsedSearchBatch where item.format == .ttml && item.syncMode == .lineSynced {
                if let _ = attemptCrossProviderTTMLWordFusion(ttmlLines: item.lines, excludingOptionID: item.option.id),
                   let idx = availableLyricOptions.firstIndex(where: { $0.id == item.option.id }) {
                    var upgraded = availableLyricOptions[idx]
                    upgraded.isWordSynced = true
                    LyricOptionSyncModeCache.shared.store(.wordSynced, for: upgraded)
                    availableLyricOptions[idx] = upgraded
                }
            }
            sortLyricOptions(&availableLyricOptions)
            let isImportPinned = selectedLyricOptionID?.hasPrefix("import:") ?? false
            if parsedLines.isEmpty, let first = availableLyricOptions.first {
                selectLyricOption(first)
            } else if !isExplicitCustomQuery && !userPinnedLyricOptionForTrack && !isImportPinned && lyricSyncMode == .lineSynced,
                      let currentSelected = availableLyricOptions.first(where: { $0.id == selectedLyricOptionID }),
                      let bestWordOpt = availableLyricOptions.first(where: { $0.isWordSynced && optionSyncRank($0) > optionSyncRank(currentSelected) }),
                      let rawInline = bestWordOpt.inlineText {
                let bestFmt = LyricFormat(rawValue: bestWordOpt.formatRaw.lowercased()) ?? .lrc
                let bestParsed = LyricParser.parseWithMode(rawInline, formatHint: bestFmt)
                if lyricFormat == .ttml,
                   let activeID = selectedLyricOptionID,
                   let fused = LyricParser.fuseWordTimingsIntoLineTTML(ttmlLines: parsedLines, wordLines: bestParsed.lines) {
                    markOptionHydratedSyncState(optionID: activeID, format: .ttml, isWordSynced: true, syncMode: .wordSynced)
                    performLiveHotUpgrade(
                        optionID: activeID,
                        upgradedLines: fused,
                        upgradedFormat: .ttml,
                        upgradedSyncMode: .wordSynced
                    )
                } else if bestParsed.syncMode == .wordSynced {
                    performLiveHotUpgrade(
                        optionID: bestWordOpt.id,
                        upgradedLines: bestParsed.lines,
                        upgradedFormat: bestParsed.format,
                        upgradedSyncMode: .wordSynced
                    )
                }
            }
            if !silent {
                if combined.isEmpty {
                    let searchedLabel = trimmedCustom.isEmpty ? MeineNativeMusicEngine.stripTrackNoise(resolvedTitle) : trimmedCustom
                    app.showHUD("Không tìm thấy lời cho \"\(searchedLabel)\"")
                } else {
                    app.showHUD("Đã tìm thấy \(availableLyricOptions.count) bản lời (\(added) mới)")
                }
            }
        }
    }

    private static func fetchLyricData(from url: URL, sourceIDKey: String? = nil) async -> Data? {
        if url.isFileURL {
            _ = await LocalFileAccessHelper.ensureLocalReady(url, timeoutSeconds: 8)
            return await Task.detached(priority: .userInitiated) {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                return try? Data(contentsOf: url)
            }.value
        }
        let cacheKey = "lyrics_\(StableHash.sha256Hex(of: url.absoluteString))"
        if let cached = await LRUDiskCache.shared.get(key: cacheKey), !cached.isEmpty {
            return cached
        }

        var primaryURL = url
        if CloudDriveResolver.isDeferredCloudURL(primaryURL) {
            let d = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(primaryURL, sourceIDKey: sourceIDKey)
            guard d.errorMessage == nil else { return nil }
            primaryURL = d.url
        }

        var candidates: [URL] = [primaryURL]
        if let fileID = DrivePublicResolver.extractFileID(from: primaryURL) {
            if let fast = DrivePublicResolver.directDownload(fileID: fileID), !candidates.contains(fast) {
                candidates.append(fast)
            }
            if let legacy = DrivePublicResolver.legacyFallbackDownload(fileID: fileID), !candidates.contains(legacy) {
                candidates.append(legacy)
            }
        }
        for candidate in candidates {
            var req = URLRequest(url: candidate)
            req.timeoutInterval = 14
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            let useSignedInDrive = await DrivePublicResolver.shouldUseSignedInSession(for: candidate)
            let fetched: (Data, URLResponse)? = useSignedInDrive
                ? (try? await GoogleDriveAuthSession.shared.dataSession.data(for: req))
                : (try? await MeineNetwork.fetchLyricsData(for: req))
            if let (data, resp) = fetched,
               let http = resp as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               !data.isEmpty,
               !(http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/html") ?? false) {
                if useSignedInDrive {
                    GoogleDriveAuthSession.shared.persistCurrentCookiesDebounced()
                }
                if KRCBinaryDecoder.isBinaryKRC(data) {
                    try? await LRUDiskCache.shared.put(key: cacheKey, data: data)
                    return data
                }
                if let preview = TextEncodingDecoder.decode(Data(data.prefix(240))) {
                    let lower = preview.lowercased()
                    if !lower.contains("<!doctype html") && !lower.contains("<html") {
                        try? await LRUDiskCache.shared.put(key: cacheKey, data: data)
                        return data
                    }
                }
            }
        }
        return nil
    }

    private struct EmbeddedTrackMetadata: Sendable {
        var lyrics: String?
        var artwork: UIImage?
        var artist: String?
        var title: String?
    }

    nonisolated private static func downsampleEmbeddedArtwork(_ data: Data, maxPixelSize: Int = 1024) -> UIImage? {
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if let src = CGImageSourceCreateWithData(data as CFData, sourceOpts as CFDictionary) {
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize)
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
                let ui = UIImage(cgImage: cg)
                return ui.preparingForDisplay() ?? ui
            }
        }
        guard let fallback = UIImage(data: data) else { return nil }
        return fallback.preparingForDisplay() ?? fallback
    }

    private static func extractEmbeddedMetadata(from asset: AVURLAsset) async -> EmbeddedTrackMetadata {
        var lyrics: String? = (try? await asset.load(.lyrics))
        if let l = lyrics, l.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lyrics = nil
        }

        var artwork: UIImage?
        var artist: String?
        var title: String?

        if let common = try? await asset.load(.commonMetadata) {
            for item in common {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyArtwork:
                    if artwork == nil, let data = try? await item.load(.dataValue), !data.isEmpty {
                        artwork = await Task.detached(priority: .userInitiated) {
                            Self.downsampleEmbeddedArtwork(data, maxPixelSize: 1024)
                        }.value
                    }
                case .commonKeyArtist:
                    if artist == nil { artist = try? await item.load(.stringValue) }
                case .commonKeyTitle:
                    if title == nil { title = try? await item.load(.stringValue) }
                default:
                    break
                }
            }
        }

        if lyrics == nil, let formats = try? await asset.load(.availableMetadataFormats) {
            outer: for format in formats {
                guard let items = try? await asset.loadMetadata(for: format) else { continue }
                for item in items {
                    let idRaw = (item.identifier?.rawValue ?? "").lowercased()
                    let keyRaw = (item.key as? String)?.lowercased() ?? ""
                    if idRaw.contains("lyr") || idRaw.contains("uslt") || idRaw.contains("sylt") || keyRaw.contains("lyr") || keyRaw.contains("uslt") {
                        if let text = try? await item.load(.stringValue),
                           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            lyrics = text
                            break outer
                        }
                    }
                }
            }
        }
        return EmbeddedTrackMetadata(lyrics: lyrics, artwork: artwork, artist: artist, title: title)
    }

    private func playCurrent(seek: Double) {
        playTask?.cancel()
        metadataTask?.cancel()
        prefetchTask?.cancel()
        prefetchTask = nil
        app.backgroundPrefetchTask?.cancel()
        app.backgroundPrefetchTask = nil
        lyricLoopRange = nil
        scrubState.setPreview(nil)
        dspCacheTask?.cancel()
        dspCacheTask = nil
        app.activeAudioDSPCacheTask?.cancel()
        app.activeAudioDSPCacheTask = nil
        automixPrepTask?.cancel()
        automixPrepTask = nil
        automixArmedTrackID = nil
        lyricOptionLoadTask?.cancel()
        lyricOptionLoadTask = nil
        lyricTranslationTask?.cancel()
        lyricTranslationTask = nil
        aiDemucsTask?.cancel()
        aiDemucsTask = nil
        aiDemucsSeparating = false
        aiDemucsProgress = 0
        aiDemucsActiveTrackID = nil
        aiDemucsErrorMessage = nil
        engine.isPlayingAIInstrumentalStem = false
        activeTranslationToken = UUID()
        translatingLyrics = false
        aiTranslatedLines = [:]
        lyricTranslationError = nil
        userPinnedLyricOptionForTrack = false
        app.activeAutomixNextIndex = nil
        app.invalidatePeekedShuffleIndex()
        engine.cancelAutomix()
        let appModel = app
        engine.installedMusicUpstreamsProvider = { [weak appModel] in
            appModel?.allInstalledMusicUpstreams() ?? []
        }

        let track = current
        let trackID = track.id
        let sid = currentSourceID
        app.activeAudioSourceID = sid
        app.activeAudioItem = track
        app.activeAudioQueueEntries = queueEntries
        app.activeAudioQueue = queue
        app.activeAudioQueueIndex = queueIndex
        pinCurrentNeighbors()
        app.syncHomeScreenWidgets(forceImmediate: true)

        resolvedMusicQuality = nil
        resolvedMusicIsPreview = false
        resolvedMusicProvider = nil

        // Register per-track headers BEFORE loading artwork so protected covers load cleanly!
        if let hdrs = track.httpHeaders, !hdrs.isEmpty {
            if let coverRaw = track.coverURL, let cURL = MediaLocator.url(for: coverRaw), let h = cURL.host {
                CloudHTTPAuthRegistry.shared.register(host: h, headers: hdrs, allowHTTP: cURL.scheme?.lowercased() == "http", sourceID: sid.rawValue)
            }
            if let streamRaw = track.streamURL, let sURL = MediaLocator.url(for: streamRaw), let h = sURL.host {
                CloudHTTPAuthRegistry.shared.register(host: h, headers: hdrs, allowHTTP: sURL.scheme?.lowercased() == "http", sourceID: sid.rawValue)
            }
        }

        // Start artwork immediately (separate image cache/session).
        // For `meine-music://` tracks, start `loadLyricsAndMetadata` CONCURRENTLY with `resolveTrackStream`
        // (Phase 3/4 skip AVURLAsset probing for plugin tracks) so lyrics appear the instant audio begins!
        // For cloud/local tracks, run lyrics right AFTER `engine.play` so Phase 4 reuses the active streaming `AVURLAsset`.
        loadArtworkAndColors(for: track)
        let musicSchemeRawEarly: String? = MeineMusicUpstreamEngine.isTrackScheme(track.streamURL)
            ? track.streamURL
            : (MeineMusicUpstreamEngine.isTrackScheme(track.detailURL) ? track.detailURL : nil)
        if musicSchemeRawEarly != nil {
            loadLyricsAndMetadata(for: track)
        }

        playTask = Task {
            let offlineHLS = app.downloads.localHLSPlaylistURL(sourceID: sid, itemID: trackID)
            let offlineLocal = app.downloads.localMediaURL(sourceID: sid, itemID: trackID)
            let preferredQ = app.preferredMusicQuality
            let cachedLocal: URL?
            if let offlineHLS, let loopback = await LocalMediaHeaderProxy.shared.offlineHLSURL(forLocalPlaylist: offlineHLS) {
                cachedLocal = loopback
            } else if let offlineLocal {
                cachedLocal = offlineLocal
            } else {
                cachedLocal = await AudioStreamCache.shared.cachedURL(for: track, qualityTag: preferredQ.rawValue)
            }
            guard !Task.isCancelled, current.id == trackID else { return }
            var playableItem = track
            var rawDeferredOrigin: URL? = nil
            let musicSchemeRaw = musicSchemeRawEarly
            let installedMusicSnapshot = app.allInstalledMusicUpstreams()

            if let cachedLocal {
                playableItem.streamURL = cachedLocal.absoluteString
            } else if let musicSchemeRaw {
                rawDeferredOrigin = URL(string: musicSchemeRaw)
                let installedMusic = app.allInstalledMusicUpstreams()
                guard let resolvedMusic = await MeineMusicUpstreamEngine.resolveTrackStream(
                    trackURL: musicSchemeRaw,
                    preferredQuality: preferredQ,
                    installedUpstreams: installedMusic,
                    forceRefresh: false
                ), let resolvedURL = MediaLocator.url(for: resolvedMusic.streamURL) else {
                    let msg = "Không lấy được luồng nhạc."
                    engine.lastPlaybackErrorMessage = msg
                    app.showHUD(msg)
                    return
                }
                guard !Task.isCancelled, current.id == trackID else { return }
                resolvedMusicQuality = resolvedMusic.actualQuality
                resolvedMusicIsPreview = resolvedMusic.isPreview
                resolvedMusicProvider = resolvedMusic.providerName
                if !resolvedMusic.headers.isEmpty {
                    let allowHTTP = resolvedURL.scheme?.lowercased() == "http"
                    if let hostName = resolvedURL.host {
                        CloudHTTPAuthRegistry.shared.register(
                            host: hostName,
                            headers: resolvedMusic.headers,
                            allowHTTP: allowHTTP,
                            sourceID: sid.rawValue
                        )
                    }
                    CloudHTTPAuthRegistry.shared.register(
                        urlPrefix: resolvedMusic.streamURL,
                        headers: resolvedMusic.headers,
                        sourceID: sid.rawValue
                    )
                    if HLSAdCleaner.isHLSURL(resolvedURL) {
                        let parentPrefix = resolvedURL.deletingLastPathComponent().absoluteString
                        CloudHTTPAuthRegistry.shared.register(
                            urlPrefix: parentPrefix,
                            headers: resolvedMusic.headers,
                            sourceID: sid.rawValue
                        )
                    }
                }
                playableItem.streamURL = resolvedMusic.streamURL
                if resolvedMusic.isPreview {
                    playableItem.badge = "Preview 30s"
                } else {
                    playableItem.badge = resolvedMusic.actualQuality.badge
                }
                if let inlineLrc = resolvedMusic.lyrics, !inlineLrc.isEmpty {
                    if playableItem.lyrics?.isEmpty ?? true {
                        playableItem.lyrics = inlineLrc
                    }
                    let parsed = LyricParser.parseWithMode(inlineLrc)
                    if !parsed.lines.isEmpty,
                       !availableLyricOptions.contains(where: { $0.inlineText == inlineLrc }) {
                        let hasTrans = parsed.lines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) }
                        let preview = parsed.lines.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text
                        let opt = LyricTrackOption(
                            id: "stream-match:\(trackID)",
                            label: "\(resolvedMusic.providerName ?? "Nguồn phát") · Khớp luồng (\(parsed.format.badge))",
                            formatRaw: parsed.format.rawValue,
                            url: nil,
                            inlineText: inlineLrc,
                            isEmbedded: false,
                            providerName: resolvedMusic.providerName ?? "Nguồn phát",
                            isWordSynced: parsed.syncMode == .wordSynced,
                            hasTranslation: hasTrans,
                            previewLine: preview,
                            matchScore: 118.0,
                            durationDiff: 0.0
                        )
                        LyricOptionSyncModeCache.shared.store(parsed.syncMode, for: opt)
                        availableLyricOptions.append(opt)
                        sortLyricOptions(&availableLyricOptions)
                        let isImportPinned = selectedLyricOptionID?.hasPrefix("import:") ?? false
                        if !userPinnedLyricOptionForTrack && !isImportPinned {
                            let curSel = availableLyricOptions.first(where: { $0.id == selectedLyricOptionID })
                            if parsedLines.isEmpty || curSel == nil || optionSyncRank(opt) > optionSyncRank(curSel!) {
                                selectLyricOption(opt)
                            }
                        }
                    }
                }
            } else if let linkedDeferred = app.downloads.linkedPlaybackDeferredURL(sourceID: sid, itemID: trackID) {
                playableItem.streamURL = linkedDeferred.absoluteString
            } else if LazyZIPArchiveEngine.isLazyZIPURL(playableItem.streamURL),
                      let rawZip = playableItem.streamURL {
                if let resolvedZipFile = try? await LazyZIPArchiveEngine.resolveEntryIfNeeded(urlString: rawZip) {
                    playableItem.streamURL = resolvedZipFile.absoluteString
                } else {
                    let msg = "Không giải nén được tệp nhạc từ kho lưu trữ."
                    engine.lastPlaybackErrorMessage = msg
                    app.showHUD(msg)
                    return
                }
            } else if (playableItem.streamURL?.isEmpty ?? true),
                      let detail = playableItem.detailURL,
                      detail.hasPrefix("vbook://detail|") {
                let tempWork = CatalogWorkGrouper.buildWork(from: [playableItem], sourceID: sid)
                if let src = app.source(byID: sid),
                   let hydrated = await VBookUpstreamEngine.fetchWorkDetail(work: tempWork, detailSchemeURL: detail, source: src),
                   let firstEp = hydrated.episodes.first {
                    app.registerHydratedEpisodes(hydrated.episodes, sourceID: sid, workID: hydrated.id)
                    if let direct = firstEp.streamURL, !direct.isEmpty {
                        playableItem.streamURL = direct
                    } else if let epDetail = firstEp.detailURL,
                              epDetail.hasPrefix("vbook://chap|") || VBookUpstreamEngine.isTrackScheme(epDetail),
                              let resolved = await VBookUpstreamEngine.resolvePlayableTrack(detailSchemeURL: epDetail) {
                        if !resolved.headers.isEmpty {
                            playableItem.httpHeaders = resolved.headers
                            if let resolvedURL = MediaLocator.url(for: resolved.streamURL), let h = resolvedURL.host {
                                CloudHTTPAuthRegistry.shared.register(host: h, headers: resolved.headers, allowHTTP: resolvedURL.scheme?.lowercased() == "http", sourceID: sid.rawValue)
                            }
                            CloudHTTPAuthRegistry.shared.register(
                                urlPrefix: resolved.streamURL,
                                headers: resolved.headers,
                                sourceID: sid.rawValue
                            )
                        }
                        if !resolved.mirrors.isEmpty {
                            playableItem.mirrors = resolved.mirrors
                        }
                        playableItem.streamURL = resolved.streamURL
                    }
                }
                if playableItem.streamURL?.isEmpty ?? true {
                    let msg = "Không lấy được luồng phát từ nguồn vBook."
                    engine.lastPlaybackErrorMessage = msg
                    app.showHUD(msg)
                    return
                }
            } else if (playableItem.streamURL?.isEmpty ?? true),
                      let detail = playableItem.detailURL,
                      detail.hasPrefix("vbook://chap|") || VBookUpstreamEngine.isTrackScheme(detail) {
                if let resolved = await VBookUpstreamEngine.resolvePlayableTrack(detailSchemeURL: detail) {
                    if !resolved.headers.isEmpty {
                        playableItem.httpHeaders = resolved.headers
                        if let resolvedURL = MediaLocator.url(for: resolved.streamURL), let h = resolvedURL.host {
                            CloudHTTPAuthRegistry.shared.register(host: h, headers: resolved.headers, allowHTTP: resolvedURL.scheme?.lowercased() == "http", sourceID: sid.rawValue)
                        }
                        CloudHTTPAuthRegistry.shared.register(
                            urlPrefix: resolved.streamURL,
                            headers: resolved.headers,
                            sourceID: sid.rawValue
                        )
                    }
                    if !resolved.mirrors.isEmpty {
                        playableItem.mirrors = resolved.mirrors
                    }
                    playableItem.streamURL = resolved.streamURL
                } else {
                    let msg = "Không lấy được luồng phát từ nguồn vBook."
                    engine.lastPlaybackErrorMessage = msg
                    app.showHUD(msg)
                    return
                }
            } else if (playableItem.streamURL?.isEmpty ?? true),
                      let detail = playableItem.detailURL,
                      detail.hasPrefix("hentaipark://detail|") {
                let tempWork = CatalogWorkGrouper.buildWork(from: [playableItem], sourceID: sid)
                if let src = app.source(byID: sid),
                   let hydrated = await HentaiParkUpstreamEngine.fetchWorkDetail(work: tempWork, detailSchemeURL: detail, source: src),
                   let firstEp = hydrated.episodes.first {
                    app.registerHydratedEpisodes(hydrated.episodes, sourceID: sid, workID: hydrated.id)
                    if let direct = firstEp.streamURL, !direct.isEmpty {
                        playableItem.streamURL = direct
                    } else if let epDetail = firstEp.detailURL,
                              epDetail.hasPrefix("hentaipark://audio|"),
                              let resolved = await HentaiParkUpstreamEngine.resolveAudioStream(audioSchemeURL: epDetail) {
                        if !resolved.headers.isEmpty {
                            CloudHTTPAuthRegistry.shared.register(
                                urlPrefix: resolved.streamURL,
                                headers: resolved.headers,
                                sourceID: sid.rawValue
                            )
                        }
                        playableItem.streamURL = resolved.streamURL
                    }
                }
                if playableItem.streamURL?.isEmpty ?? true {
                    let msg = "Không lấy được luồng âm thanh từ nguồn."
                    engine.lastPlaybackErrorMessage = msg
                    app.showHUD(msg)
                    return
                }
            } else if (playableItem.streamURL?.isEmpty ?? true),
                      let detail = playableItem.detailURL,
                      detail.hasPrefix("hentaipark://audio|") {
                if let resolved = await HentaiParkUpstreamEngine.resolveAudioStream(audioSchemeURL: detail) {
                    if !resolved.headers.isEmpty {
                        CloudHTTPAuthRegistry.shared.register(
                            urlPrefix: resolved.streamURL,
                            headers: resolved.headers,
                            sourceID: sid.rawValue
                        )
                    }
                    playableItem.streamURL = resolved.streamURL
                } else {
                    let msg = "Không lấy được luồng âm thanh từ nguồn."
                    engine.lastPlaybackErrorMessage = msg
                    app.showHUD(msg)
                    return
                }
            }
            var gateAcquired = false
            defer {
                if gateAcquired {
                    PlaybackBandwidthGate.setActive(false)
                }
            }
            if !Task.isCancelled,
               let raw = playableItem.streamURL,
               var url = MediaLocator.url(for: raw),
               !url.isFileURL {
                // Stop previous playback immediately before probing/priming so active cloud stream gets 100% bandwidth
                // and prior stop() can never cancel the freshly primed stream!
                engine.stop()
                PlaybackBandwidthGate.setActive(true)
                gateAcquired = true
                if CloudDriveResolver.isDeferredCloudURL(url) {
                    rawDeferredOrigin = url
                    let deferredRes = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(url, sourceIDKey: sid.rawValue)
                    guard !Task.isCancelled, current.id == trackID else { return }
                    if let err = deferredRes.errorMessage {
                        engine.lastPlaybackErrorMessage = err
                        app.showHUD(err)
                        return
                    }
                    url = deferredRes.url
                    playableItem.streamURL = url.absoluteString
                }
                if DrivePublicResolver.isGoogleDriveDownloadURL(url) {
                    let driveRes = await DrivePublicResolver.resolveDirectPlayableURL(
                        for: url,
                        filenameHint: playableItem.title,
                        badgeHint: playableItem.badge,
                        playIntent: true,
                        profile: .audio
                    )
                    guard !Task.isCancelled, current.id == trackID else { return }
                    if let err = driveRes.errorMessage {
                        engine.lastPlaybackErrorMessage = err
                        app.showHUD(err)
                        return
                    }
                    playableItem.streamURL = driveRes.url.absoluteString
                }
            }
            guard !Task.isCancelled, current.id == trackID else { return }
            gateAcquired = false
            engine.lastPlaybackErrorMessage = nil
            let spoken = app.resolvedAudioExperience(for: playableItem, in: sid).isSpokenWord
            MediaRemoteCoordinator.shared.refreshCommands()
            if spoken {
                engine.cancelAutomix()
                engine.apply(bands: Array(repeating: 0, count: 10), bass: 0)
                engine.applyAudioMode(
                    spatial: .normal,
                    speed: .normal,
                    vibe: .none,
                    ambientLayer: .none,
                    ambientLevel: 0
                )
                engine.applySpokenWordProfile(
                    enabled: true,
                    rate: app.spokenWordPlaybackRate,
                    presetRaw: app.spokenWordPresetRaw,
                    smartVoiceBoost: app.spokenWordSmartVoiceBoost,
                    trimSilence: app.spokenWordTrimSilence
                )
            } else {
                engine.applySpokenWordProfile(
                    enabled: false,
                    rate: 1.0,
                    presetRaw: "off",
                    smartVoiceBoost: false,
                    trimSilence: false
                )
                engine.apply(bands: bands, bass: bassBoost)
                engine.applyAudioMode(
                    spatial: spatialMode,
                    speed: speedPreset,
                    vibe: vibeMode,
                    ambientLayer: ambientLayer,
                    ambientLevel: ambientLevel
                )
            }
            engine.play(
                item: playableItem,
                seek: seek,
                bands: spoken ? Array(repeating: 0, count: 10) : bands,
                bass: spoken ? 0 : bassBoost,
                replayGain: spoken ? false : replayGainEnabled,
                sourceIDKey: sid.rawValue,
                alreadyResolved: true,
                deferredOriginURL: rawDeferredOrigin,
                installedMusicUpstreams: installedMusicSnapshot
            ) { msg in
                app.showHUD(msg)
            }
            updateNowPlaying()
            // `meine-music://` tracks already started `loadLyricsAndMetadata(for: track)` concurrently with `resolveTrackStream`!
            if musicSchemeRaw == nil {
                loadLyricsAndMetadata(for: playableItem)
            }
            scheduleBackgroundCacheAndPrefetch(
                currentTrack: playableItem,
                sourceIDKey: sid.rawValue,
                cacheKeyItem: track,
                resolvedDirectURL: playableItem.streamURL.flatMap(MediaLocator.url),
                qualityTag: preferredQ.rawValue
            )
        }
    }

    private func seekTrack(to target: Double) {
        automixPrepTask?.cancel()
        automixPrepTask = nil
        automixArmedTrackID = nil
        app.activeAutomixNextIndex = nil
        if engine.isAutomixing {
            engine.cancelAutomix()
        }
        engine.seek(to: target)
        syncTrackedActiveLine(at: target)
        if isSpokenWordStage {
            syncTrackedActiveChapter(at: target)
        }
        updateNowPlaying()
    }

    private func pinCurrentNeighbors() {
        let prevItem = peekNextIndex(forward: false).flatMap { $0 != queueIndex && queue.indices.contains($0) ? queue[$0] : nil }
        let nextItem = peekNextIndex(forward: true).flatMap { $0 != queueIndex && queue.indices.contains($0) ? queue[$0] : nil }
        app.pinAudioCacheNeighbors(prev: prevItem, current: current, next: nextItem)
    }

    private func completePromotedAutomixAdvance(to nextIdx: Int) {
        guard queueEntries.indices.contains(nextIdx) else { return }
        persist()
        playTask?.cancel()
        metadataTask?.cancel()
        lyricLoopRange = nil
        scrubState.setPreview(nil)
        automixPrepTask?.cancel()
        automixPrepTask = nil
        automixArmedTrackID = nil
        lyricOptionLoadTask?.cancel()
        lyricOptionLoadTask = nil
        lyricTranslationTask?.cancel()
        lyricTranslationTask = nil
        activeTranslationToken = UUID()
        translatingLyrics = false
        aiTranslatedLines = [:]
        lyricTranslationError = nil
        userPinnedLyricOptionForTrack = false
        app.activeAutomixNextIndex = nil
        app.invalidatePeekedShuffleIndex()

        queueIndex = nextIdx
        let track = current
        let sid = currentSourceID
        app.activeAudioSourceID = sid
        app.activeAudioItem = track
        app.activeAudioQueueEntries = queueEntries
        app.activeAudioQueue = queue
        app.activeAudioQueueIndex = queueIndex
        resolvedMusicQuality = nil
        resolvedMusicIsPreview = false
        resolvedMusicProvider = nil

        loadArtworkAndColors(for: track)
        loadLyricsAndMetadata(for: track)
        updateNowPlaying()
        pinCurrentNeighbors()
        scheduleBackgroundCacheAndPrefetch(
            currentTrack: track,
            sourceIDKey: sid.rawValue,
            cacheKeyItem: track,
            resolvedDirectURL: engine.resolvedLocalEngineURL ?? engine.resolvedActiveStreamURL,
            qualityTag: app.preferredMusicQuality.rawValue
        )
    }

    private func scheduleBackgroundCacheAndPrefetch(
        currentTrack: CatalogItem,
        sourceIDKey: String,
        cacheKeyItem: CatalogItem? = nil,
        resolvedDirectURL: URL? = nil,
        qualityTag: String? = nil
    ) {
        prefetchTask?.cancel()
        prefetchTask = nil
        app.backgroundPrefetchTask?.cancel()
        app.backgroundPrefetchTask = nil
        if audioExperience == .liveRadio { return }
        let trackID = currentTrack.id
        let cacheItem = cacheKeyItem ?? currentTrack
        let effectiveDirectURL = resolvedDirectURL ?? engine.resolvedActiveStreamURL ?? currentTrack.streamURL.flatMap(MediaLocator.url)
        let effectiveQualityTag = qualityTag ?? app.preferredMusicQuality.rawValue
        let alreadyLocal = engine.isUsingLocalDSPEngine || (effectiveDirectURL?.isFileURL == true)
        let spoken = isSpokenWordStage
        let automixOn = !spoken && app.audioAutomixEnabled
        let nextIdx = peekNextIndex(forward: true)
        let nextTrack: CatalogItem? = nextIdx.flatMap { queue.indices.contains($0) ? queue[$0] : nil }
        let nextSourceIDKey: String = nextIdx.flatMap { queueEntries.indices.contains($0) ? queueEntries[$0].sourceID.rawValue : nil } ?? sourceIDKey
        let prevTrack: CatalogItem? = peekNextIndex(forward: false).flatMap { $0 != queueIndex && queue.indices.contains($0) ? queue[$0] : nil }
        app.pinAudioCacheNeighbors(prev: prevTrack, current: cacheItem, next: nextTrack)

        let isGoogleDriveTrack = effectiveDirectURL.map {
            !$0.isFileURL && (DrivePublicResolver.isGoogleDriveDownloadURL($0) || CloudMediaTypeSniffer.isGoogleHTTPSHost($0))
        } ?? false
        let isCloudTrack = effectiveDirectURL.map {
            !$0.isFileURL && (CloudDriveResolver.isDeferredCloudURL($0) || DrivePublicResolver.isGoogleDriveDownloadURL($0) || CloudMediaTypeSniffer.isCloudHost($0))
        } ?? false
        let nextIsGoogleDrive = nextTrack?.streamURL.flatMap(MediaLocator.url).map {
            !$0.isFileURL && (DrivePublicResolver.isGoogleDriveDownloadURL($0) || CloudMediaTypeSniffer.isGoogleHTTPSHost($0))
        } ?? false

        // Store active cache+prefetch task on AppModel so minimizing AudioPlayerView to mini-player does not cancel it.
        let appModel = app
        app.backgroundPrefetchTask = Task(priority: .utility) { [weak appModel] in
            try? await Task.compatSleep(milliseconds: 1200)
            guard !Task.isCancelled, let appModel, appModel.activeAudioItem?.id == trackID else { return }
            let playbackEngine = appModel.audioEngine
            let needsLocalFile = isGoogleDriveTrack
                ? playbackEngine.requiresLocalEngineFallback
                : (playbackEngine.requiresLocalEngineFallback || automixOn || (spoken && appModel.spokenWordTrimSilence))
            if !alreadyLocal && !playbackEngine.isUsingLocalDSPEngine && (needsLocalFile || !isCloudTrack) {
                let saved = await AudioStreamCache.shared.cacheInBackground(
                    item: cacheItem,
                    sourceIDKey: sourceIDKey,
                    resolvedDirectURL: (effectiveDirectURL?.isFileURL == true) ? nil : effectiveDirectURL,
                    qualityTag: effectiveQualityTag
                )
                guard !Task.isCancelled, appModel.activeAudioItem?.id == trackID else { return }
                if let saved, (playbackEngine.requiresLocalEngineFallback || automixOn || (spoken && appModel.spokenWordTrimSilence)) {
                    if playbackEngine.requiresLocalEngineFallback {
                        await playbackEngine.upgradeToLocalDSPIfNeeded(localURL: saved, originalItem: currentTrack)
                    } else if automixOn || (spoken && appModel.spokenWordTrimSilence) {
                        await playbackEngine.ensureLocalStudioEngine(localURL: saved, originalItem: currentTrack)
                    }
                    appModel.publishBackgroundNowPlaying()
                } else {
                    playbackEngine.preparingLocalDSP = false
                }
            }
            guard !Task.isCancelled,
                  appModel.activeAudioItem?.id == trackID,
                  !spoken,
                  let nextTrack,
                  nextTrack.id != currentTrack.id,
                  !(isGoogleDriveTrack && nextIsGoogleDrive) else { return }

            var nextResolvedURL: URL? = nil
            if AudioStreamCache.isVirtualTrackScheme(nextTrack.streamURL) || AudioStreamCache.isVirtualTrackScheme(nextTrack.detailURL) {
                let alreadyCached = await AudioStreamCache.shared.cachedURL(for: nextTrack, qualityTag: effectiveQualityTag) != nil
                if !alreadyCached {
                    nextResolvedURL = await appModel.resolveDirectStreamURLIfNeeded(for: nextTrack, sourceIDKey: nextSourceIDKey)
                }
            }
            guard !Task.isCancelled else { return }
            await AudioStreamCache.shared.prefetchNext(
                item: nextTrack,
                sourceIDKey: nextSourceIDKey,
                resolvedDirectURL: nextResolvedURL,
                qualityTag: effectiveQualityTag
            )
        }
    }

    private func configureRemoteCommands() {
        app.installGlobalMusicRemoteCommands()
    }

    private func syncActiveLyricsToApp() {
        let track = current
        app.activeLyrics.update(
            trackID: track.id,
            title: embeddedTitle ?? track.title,
            artist: embeddedArtist ?? track.artist ?? track.subtitle,
            lines: parsedLines,
            syncMode: lyricSyncMode,
            format: lyricFormat,
            aiTranslations: aiTranslatedLines,
            showAITranslation: showAITranslation,
            timeOffset: effectiveLyricTimeOffset
        )
        app.activeLyrics.updateVisuals(
            trackID: track.id,
            palette: meshColors,
            luminance: backdropLuminance
        )
        app.activeLyrics.updateStreamMetadata(
            trackID: track.id,
            quality: resolvedMusicQuality,
            provider: resolvedMusicProvider,
            isPreview: resolvedMusicIsPreview
        )
        app.syncHomeScreenWidgets()
    }

    private func updateNowPlaying() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: embeddedTitle ?? current.title,
            MPMediaItemPropertyArtist: embeddedArtist ?? current.artist ?? current.subtitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: engine.effectiveAudioSeconds,
            MPMediaItemPropertyPlaybackDuration: engine.duration,
            MPNowPlayingInfoPropertyPlaybackRate: engine.playing ? Double(engine.effectiveVarispeedRate) : 0.0
        ]
        if let cover = displayedArtwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: cover.size) { _ in cover }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        app.syncHomeScreenWidgets()
    }

    private func rebuildOrder() {
        order = Array(queue.indices)
        if shuffle {
            order.shuffle()
            if let here = order.firstIndex(of: queueIndex), here != 0 {
                order.swapAt(0, here)
            }
            app.audioShuffleOrder = order
        } else {
            app.audioShuffleOrder = []
        }
        app.invalidatePeekedShuffleIndex()
    }

    private func advance(automatic: Bool) {
        if repeatMode == .one && automatic {
            playCurrent(seek: 0)
            return
        }
        if app.sleepTimer.endOfTrack && automatic {
            engine.pause()
            app.sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
            persist()
            return
        }
        guard let next = nextIndex(forward: true) else {
            engine.pause()
            persist()
            return
        }
        queueIndex = next
        playCurrent(seek: 0)
    }

    private func skip(_ delta: Int) {
        if delta < 0 && engine.effectiveAudioSeconds > 3 {
            seekTrack(to: 0)
            return
        }
        guard let next = nextIndex(forward: delta > 0) else { return }
        queueIndex = next
        playCurrent(seek: 0)
    }

    private func peekNextIndex(forward: Bool) -> Int? {
        guard !queue.isEmpty else { return nil }
        if shuffle {
            guard let pos = order.firstIndex(of: queueIndex) else { return queueIndex }
            let step = forward ? pos + 1 : pos - 1
            if order.indices.contains(step) { return order[step] }
            if repeatMode == .all {
                if order.count > 1 {
                    let candidate = forward ? order.first : order.last
                    if candidate == queueIndex {
                        return forward ? order[1] : order[order.count - 2]
                    }
                    return candidate
                }
                return order.first
            }
            return nil
        }
        let step = queueIndex + (forward ? 1 : -1)
        if queue.indices.contains(step) { return step }
        if repeatMode == .all { return forward ? 0 : queue.count - 1 }
        return nil
    }

    private func nextIndex(forward: Bool) -> Int? {
        guard !queue.isEmpty else { return nil }
        if shuffle {
            guard let pos = order.firstIndex(of: queueIndex) else { return queueIndex }
            let step = forward ? pos + 1 : pos - 1
            if order.indices.contains(step) { return order[step] }
            if repeatMode == .all {
                rebuildOrder()
                if order.count > 1 && order.first == queueIndex {
                    return order[1]
                }
                return order.first
            }
            return nil
        }
        let step = queueIndex + (forward ? 1 : -1)
        if queue.indices.contains(step) { return step }
        if repeatMode == .all { return forward ? 0 : queue.count - 1 }
        return nil
    }

    private func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
        app.activeAudioRepeatMode = repeatMode
        if repeatMode == .one {
            automixPrepTask?.cancel()
            automixPrepTask = nil
            automixArmedTrackID = nil
            app.activeAutomixNextIndex = nil
            engine.cancelAutomix()
        }
    }

    private var repeatSymbol: String {
        repeatMode == .one ? "repeat.1" : "repeat"
    }

    private var repeatTip: String {
        switch repeatMode {
        case .off: return "Lặp tắt"
        case .all: return "Lặp danh sách"
        case .one: return "Lặp một bài"
        }
    }

    private func applySleep(now: Date) {
        var timer = app.sleepTimer
        let spoken = isSpokenWordStage
        if let deadline = timer.deadline {
            let remaining = deadline.timeIntervalSince(now)
            if remaining <= 0 {
                engine.pause()
                if spoken && audioExperience != .liveRadio {
                    let rewound = max(0, engine.effectiveAudioSeconds - 10.0)
                    engine.seek(to: rewound)
                }
                timer.deadline = nil
                timer.fadeStarted = nil
                app.sleepTimer = timer
                engine.setSleepGain(1.0)
                persist()
                return
            }
            let fadeWindow: Double = spoken ? 8.0 : 60.0
            if remaining <= fadeWindow, timer.fadeStarted == nil {
                timer.fadeStarted = now
                app.sleepTimer = timer
            }
            if spoken, let fadeStart = timer.fadeStarted {
                let elapsed = max(0, now.timeIntervalSince(fadeStart))
                let gain = Float(max(0, 1.0 - elapsed / 8.0))
                engine.setSleepGain(gain)
                if gain <= 0 {
                    engine.pause()
                    if audioExperience != .liveRadio {
                        engine.seek(to: max(0, engine.effectiveAudioSeconds - 10.0))
                    }
                    persist()
                }
                return
            }
        }
        let gain = SleepFade.gain(now: now, fadeStarted: app.sleepTimer.fadeStarted)
        engine.setSleepGain(gain)
        if gain <= 0 { engine.pause() }
    }

    private func computeSleepLeft(now: Date) -> String? {
        guard let deadline = app.sleepTimer.deadline else {
            if app.sleepTimer.endOfTrack {
                return isSpokenWordStage ? "Hết tập" : "Hết bài"
            }
            return nil
        }
        return TimeCodes.format(max(0, deadline.timeIntervalSince(now)))
    }

    private func persist() {
        guard audioExperience != .liveRadio else { return }
        let dur: Double? = engine.duration > 1.0 ? engine.duration : current.duration
        app.saveProgress(
            ProgressSnapshot(
                ref: app.mediaRef(sourceID: currentSourceID, item: current),
                updatedAt: Date(),
                payload: .music(
                    seconds: engine.effectiveAudioSeconds,
                    trackID: current.id,
                    repeatMode: repeatMode,
                    shuffle: shuffle,
                    duration: dur
                )
            )
        )
    }

    private func hzLabel(_ hz: Float) -> String {
        hz >= 1000 ? "\(Int(hz / 1000))k" : "\(Int(hz))"
    }

    // MARK: - Simple, Elegant Spoken-Word Audio Player Stage (Audiobook · Podcast · ASMR · Live Radio)

    private func switchPlayerExperienceMode(to targetOverride: AudioExperienceOverride) {
        app.setAudioExperienceOverride(targetOverride, forTrackID: current.id)
        let nowSpoken = app.resolvedAudioExperience(for: current, in: currentSourceID).isSpokenWord
        MediaRemoteCoordinator.shared.refreshCommands()
        if nowSpoken {
            lyricsFull = false
            isImmersiveFullScreen = false
            engine.cancelAutomix()
            engine.apply(bands: Array(repeating: 0, count: 10), bass: 0)
            engine.applyAudioMode(
                spatial: .normal,
                speed: .normal,
                vibe: .none,
                ambientLayer: .none,
                ambientLevel: 0
            )
            engine.applySpokenWordProfile(
                enabled: true,
                rate: app.spokenWordPlaybackRate,
                presetRaw: app.spokenWordPresetRaw,
                smartVoiceBoost: app.spokenWordSmartVoiceBoost,
                trimSilence: app.spokenWordTrimSilence
            )
            loadLyricsAndMetadata(for: current)
            app.showHUD("Đã chuyển sang Giao diện Sách nói · Audio")
        } else {
            engine.applySpokenWordProfile(
                enabled: false,
                rate: 1.0,
                presetRaw: "off",
                smartVoiceBoost: false,
                trimSilence: false
            )
            engine.apply(bands: bands, bass: bassBoost)
            engine.applyAudioMode(
                spatial: spatialMode,
                speed: speedPreset,
                vibe: vibeMode,
                ambientLayer: ambientLayer,
                ambientLevel: ambientLevel
            )
            loadLyricsAndMetadata(for: current)
            app.showHUD("Đã chuyển sang Giao diện Nhạc & Lyrics")
        }
        updateNowPlaying()
    }

    private func applyLiveSpokenProfileChanges() {
        engine.applySpokenWordProfile(
            enabled: true,
            rate: app.spokenWordPlaybackRate,
            presetRaw: app.spokenWordPresetRaw,
            smartVoiceBoost: app.spokenWordSmartVoiceBoost,
            trimSilence: app.spokenWordTrimSilence
        )
        updateNowPlaying()
    }

    private func loadEmbeddedSpokenChapters(for track: CatalogItem) async -> [SpokenAudioChapter]? {
        let asset: AVAsset? = {
            if let active = engine.activeURLAsset { return active }
            if let raw = track.streamURL, let u = MediaLocator.url(for: raw) {
                return AVURLAsset(url: u)
            }
            return nil
        }()
        guard let asset else { return nil }
        guard let locales = try? await asset.load(.availableChapterLocales), !locales.isEmpty else {
            return nil
        }
        let groups = (try? await asset.loadChapterMetadataGroups(
            withTitleLocale: locales[0],
            containingItemsWithCommonKeys: [.commonKeyTitle]
        )) ?? []
        guard !groups.isEmpty else { return nil }
        var out: [SpokenAudioChapter] = []
        out.reserveCapacity(groups.count)
        for (idx, grp) in groups.enumerated() {
            let start = grp.timeRange.start.seconds
            let dur = grp.timeRange.duration.seconds
            guard start.isFinite, dur.isFinite, dur > 0 else { continue }
            var title = ""
            for item in grp.items {
                if let s = try? await item.load(.stringValue), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    title = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    break
                }
            }
            if title.isEmpty { title = "Chương \(idx + 1)" }
            out.append(SpokenAudioChapter(
                id: idx,
                title: title,
                startSeconds: max(0, start),
                endSeconds: max(start + 0.5, start + dur)
            ))
        }
        return out.isEmpty ? nil : out
    }

    private var activeEmbeddedChapter: SpokenAudioChapter? {
        guard !embeddedChapters.isEmpty else { return nil }
        let pos = engine.effectiveAudioSeconds
        return embeddedChapters.last(where: { pos >= $0.startSeconds - 0.15 }) ?? embeddedChapters.first
    }

    private var trackedActiveChapter: SpokenAudioChapter? {
        guard !embeddedChapters.isEmpty else { return nil }
        if let id = trackedActiveChapterID,
           let matched = embeddedChapters.first(where: { $0.id == id }) {
            return matched
        }
        return embeddedChapters.first
    }

    private func syncTrackedActiveChapter(at pos: Double? = nil) {
        guard !embeddedChapters.isEmpty else {
            if trackedActiveChapterID != nil { trackedActiveChapterID = nil }
            return
        }
        let p = pos ?? scrubState.previewSeconds ?? engine.effectiveAudioSeconds
        let nextID = (embeddedChapters.last(where: { p >= $0.startSeconds - 0.15 }) ?? embeddedChapters.first)?.id
        if trackedActiveChapterID != nextID {
            trackedActiveChapterID = nextID
        }
    }

    private func formatSpokenRemainingSummary(elapsed: Double, total: Double, rate: Float) -> String {
        guard total.isFinite, total > 1 else { return "" }
        let rawRemain = max(0, total - max(0, elapsed))
        let safeRate = Double(max(0.5, rate))
        let adjustedSeconds = Int((rawRemain / safeRate).rounded())
        let hrs = adjustedSeconds / 3600
        let mins = (adjustedSeconds % 3600) / 60
        let secs = adjustedSeconds % 60
        let timeLabel: String
        if hrs > 0 {
            timeLabel = "\(hrs)g \(mins)p"
        } else if mins > 0 {
            timeLabel = "\(mins) phút"
        } else {
            timeLabel = "\(secs) giây"
        }
        if abs(rate - 1.0) >= 0.04 {
            return "Còn \(timeLabel) ở \(String(format: "%.2g×", rate))"
        }
        return "Còn \(timeLabel)"
    }

    @ViewBuilder
    private func spokenWordStageContainer(size: CGSize, safe: EdgeInsets, isLandscape: Bool) -> some View {
        let horizontalPad = max(max(safe.leading, safe.trailing) + 22, 22)
        let activePresetObj = SpokenWordDSPPreset(rawValue: app.spokenWordPresetRaw) ?? .off
        let isLiveRadio = (audioExperience == .liveRadio)
        let sourceName = app.source(byID: currentSourceID)?.name ?? audioExperience.badgeTitle

        VStack(spacing: 0) {
            // 1. Minimal Editorial Top Bar
            HStack(spacing: 10) {
                Button {
                    HapticTap.light()
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(stageInk)
                        .frame(width: 40, height: 40)
                        .meinePlayerGlassCircle(tone: .pill, tint: isLightStageBackdrop ? .white : nil)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Thu gọn trình phát")

                Spacer(minLength: 4)

                Menu {
                    Button {
                        HapticTap.selection()
                        switchPlayerExperienceMode(to: .music)
                    } label: {
                        Label("Chuyển giao diện Nhạc & Lyrics", systemImage: "music.note.list")
                    }
                    if app.audioExperienceOverride(for: current, in: currentSourceID) != .auto {
                        Button {
                            HapticTap.selection()
                            switchPlayerExperienceMode(to: .auto)
                        } label: {
                            Label("Đặt lại Tự động nhận diện", systemImage: "sparkles")
                        }
                    }
                    Divider()
                    Button {
                        activeModal = .addToPlaylist
                    } label: {
                        Label("Thêm vào danh sách phát", systemImage: "text.badge.plus")
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: audioExperience == .liveRadio ? "dot.radiowaves.left.and.right" : (audioExperience == .podcast ? "mic.fill" : "headphones"))
                            .font(.caption.weight(.semibold))
                        Text(sourceName)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .opacity(0.7)
                    }
                    .foregroundStyle(stageInk.opacity(0.92))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .meinePlayerGlassCapsule(tone: .pill, tint: isLightStageBackdrop ? .white : nil)
                }

                Spacer(minLength: 4)

                Button {
                    HapticTap.light()
                    let added = SpokenAudioBookmarkStore.add(
                        seconds: engine.effectiveAudioSeconds,
                        note: activeEmbeddedChapter?.title ?? "Mốc \(TimeCodes.format(engine.effectiveAudioSeconds))",
                        for: spokenBookmarkMediaKey
                    )
                    spokenBookmarks = added
                    app.showHUD("Đã lưu dấu trang tại \(TimeCodes.format(engine.effectiveAudioSeconds))")
                } label: {
                    Image(systemName: spokenBookmarks.isEmpty ? "bookmark" : "bookmark.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(spokenBookmarks.isEmpty ? stageInk : lyricHighlightAccent)
                        .frame(width: 40, height: 40)
                        .meinePlayerGlassCircle(tone: .pill, tint: isLightStageBackdrop ? .white : nil)
                }
                .buttonStyle(.plain)
                .disabled(isLiveRadio)
                .opacity(isLiveRadio ? 0.35 : 1)
                .accessibilityLabel("Đánh dấu mốc thời gian")
            }

            if isLandscape {
                HStack(spacing: 28) {
                    spokenWordArtworkCard(maxSide: min(size.height - safe.top - safe.bottom - 88, 220), isLiveRadio: isLiveRadio)
                    VStack(alignment: .leading, spacing: 14) {
                        spokenWordEditorialMetadata(alignment: .leading)
                        spokenWordTimelineSection(isLiveRadio: isLiveRadio)
                        spokenWordTransportRow(isLiveRadio: isLiveRadio)
                        spokenWordBottomDock(activePreset: activePresetObj, isLiveRadio: isLiveRadio)
                    }
                    .frame(maxWidth: 460)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer(minLength: 14)

                spokenWordArtworkCard(
                    maxSide: min(size.width - horizontalPad * 2 - 20, max(180, size.height * 0.33)),
                    isLiveRadio: isLiveRadio
                )

                Spacer(minLength: 16)

                spokenWordEditorialMetadata(alignment: .center)
                    .padding(.bottom, 16)

                spokenWordTimelineSection(isLiveRadio: isLiveRadio)
                    .padding(.bottom, 18)

                spokenWordTransportRow(isLiveRadio: isLiveRadio)
                    .padding(.bottom, 22)

                spokenWordBottomDock(activePreset: activePresetObj, isLiveRadio: isLiveRadio)
            }
        }
        .padding(.horizontal, horizontalPad)
        .padding(.top, max(safe.top, 12) + 6)
        .padding(.bottom, max(safe.bottom, 12))
    }

    @ViewBuilder
    private func spokenWordArtworkCard(maxSide: CGFloat, isLiveRadio: Bool) -> some View {
        let side = max(148, maxSide)
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let art = displayedArtwork {
                    Image(uiImage: art)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [
                                (meshColors.first ?? app.theme.filledAccentColor).opacity(0.42),
                                (meshColors.dropFirst().first ?? Color.black).opacity(0.75)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: isLiveRadio ? "dot.radiowaves.left.and.right" : "book.pages.fill")
                            .font(.system(size: side * 0.28, weight: .light))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(stageInk.opacity(0.14), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(isLightStageBackdrop ? 0.16 : 0.36), radius: 22, x: 0, y: 12)

            if isLiveRadio {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 7, height: 7)
                    Text("TRỰC TIẾP")
                        .font(.system(size: 10, weight: .bold))
                        .compatTracking(0.5)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.black.opacity(0.72), in: Capsule())
                .padding(12)
            }
        }
    }

    @ViewBuilder
    private func spokenWordEditorialMetadata(alignment: HorizontalAlignment) -> some View {
        let rawSub = CatalogWorkGrouper.stripInternalNoiseTokens(from: embeddedArtist ?? current.artist ?? current.subtitle)
        let cleanSubtitle = rawSub.isEmpty ? audioExperience.badgeTitle : rawSub
        let textAlign: TextAlignment = alignment == .leading ? .leading : .center

        VStack(alignment: alignment, spacing: 6) {
            Text(embeddedTitle ?? current.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(stageInk)
                .multilineTextAlignment(textAlign)
                .lineLimit(2)

            Text(cleanSubtitle)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(stageSecondaryInk)
                .multilineTextAlignment(textAlign)
                .lineLimit(1)

            if let chap = trackedActiveChapter {
                Button {
                    HapticTap.selection()
                    spokenDrawerTab = 1
                    activeModal = .spokenChaptersBookmarks
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "list.bullet.indent")
                            .font(.caption2.weight(.semibold))
                        Text(chap.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(lyricHighlightAccent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .meinePlayerGlassCapsule(tone: .pill, tint: isLightStageBackdrop ? .white : nil)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            } else if queue.count > 1 {
                Text("Tập \(queueIndex + 1) / \(queue.count)")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(stageSecondaryInk.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .center)
    }

    @ViewBuilder
    private func spokenWordTimelineSection(isLiveRadio: Bool) -> some View {
        if isLiveRadio {
            HStack(spacing: 8) {
                Image(systemName: engine.isBuffering ? "antenna.radiowaves.left.and.right.slash" : "waveform")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(lyricHighlightAccent)
                Text(engine.isBuffering ? "Đang kết nối sóng phát thanh…" : "Đang phát sóng trực tiếp · \(engine.currentOutputDeviceName)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(stageSecondaryInk)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .meinePlayerGlassCapsule(tone: .pill, tint: isLightStageBackdrop ? .white : nil)
        } else {
            VStack(spacing: 6) {
                AudioTimelineBarView(
                    engine: engine,
                    trackID: current.id,
                    tint: lyricHighlightAccent,
                    stageInk: stageInk,
                    secondaryInk: stageSecondaryInk,
                    reduceMotion: reduceMotion,
                    onPreviewChange: { preview in
                        scrubState.previewSeconds = preview
                        scrubState.isScrubbing = (preview != nil)
                    },
                    onCommitSeek: { target in
                        scrubState.previewSeconds = nil
                        scrubState.isScrubbing = false
                        seekTrack(to: target)
                    }
                )

                AudioLiveObserverLeaf {
                    let pos = scrubState.previewSeconds ?? engine.effectiveAudioSeconds
                    let dur = max(engine.duration, 1)
                    HStack {
                        Text(TimeCodes.format(pos))
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(stageSecondaryInk)

                        Spacer()

                        Text(formatSpokenRemainingSummary(elapsed: pos, total: dur, rate: engine.effectiveVarispeedRate))
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(stageInk.opacity(0.88))

                        Spacer()

                        Text(TimeCodes.format(dur))
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(stageSecondaryInk)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func spokenWordTransportRow(isLiveRadio: Bool) -> some View {
        HStack(spacing: 22) {
            Button {
                HapticTap.light()
                if let chap = activeEmbeddedChapter,
                   let idx = embeddedChapters.firstIndex(of: chap) {
                    if engine.effectiveAudioSeconds - chap.startSeconds > 4.0 {
                        seekTrack(to: chap.startSeconds)
                    } else if idx > 0 {
                        seekTrack(to: embeddedChapters[idx - 1].startSeconds)
                    } else {
                        skip(-1)
                    }
                } else {
                    skip(-1)
                }
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(stageInk.opacity(queue.count > 1 || !embeddedChapters.isEmpty ? 0.88 : 0.35))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tập hoặc chương trước")

            Button {
                HapticTap.light()
                seekTrack(to: max(0, engine.effectiveAudioSeconds - 15))
            } label: {
                Image(systemName: "gobackward.15")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(isLiveRadio ? stageInk.opacity(0.32) : stageInk)
                    .frame(width: 50, height: 50)
            }
            .buttonStyle(.plain)
            .disabled(isLiveRadio)
            .accessibilityLabel("Lùi 15 giây")

            Button {
                HapticTap.medium()
                if engine.playing {
                    engine.pause()
                    persist()
                } else {
                    engine.resume()
                }
                updateNowPlaying()
            } label: {
                ZStack {
                    if engine.isBuffering {
                        ProgressView()
                            .tint(stageInk)
                    } else {
                        Image(systemName: engine.playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(stageInk)
                            .offset(x: engine.playing ? 0 : 1.5)
                    }
                }
                .frame(width: 68, height: 68)
                .meinePlayerGlassCircle(tone: .pill, tint: isLightStageBackdrop ? .white : nil)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(engine.playing ? "Tạm dừng" : "Phát")

            Button {
                HapticTap.light()
                let maxDur = engine.duration > 1 ? max(0, engine.duration - 0.5) : (engine.effectiveAudioSeconds + 30)
                seekTrack(to: min(maxDur, engine.effectiveAudioSeconds + 30))
            } label: {
                Image(systemName: "goforward.30")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(isLiveRadio ? stageInk.opacity(0.32) : stageInk)
                    .frame(width: 50, height: 50)
            }
            .buttonStyle(.plain)
            .disabled(isLiveRadio)
            .accessibilityLabel("Tiến 30 giây")

            Button {
                HapticTap.light()
                if let chap = activeEmbeddedChapter,
                   let idx = embeddedChapters.firstIndex(of: chap),
                   idx + 1 < embeddedChapters.count {
                    seekTrack(to: embeddedChapters[idx + 1].startSeconds)
                } else {
                    skip(1)
                }
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(stageInk.opacity(queue.count > 1 || !embeddedChapters.isEmpty ? 0.88 : 0.35))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tập hoặc chương tiếp")
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func spokenWordBottomDock(activePreset: SpokenWordDSPPreset, isLiveRadio: Bool) -> some View {
        let ampActive = app.audioVolumeBoost > 1.02 || abs(app.audioPreampDB) > 0.1
        let hasVoiceFX = activePreset != .off || app.spokenWordSmartVoiceBoost || app.spokenWordTrimSilence || ampActive
        let rateLabel = String(format: "%.2g×", app.spokenWordPlaybackRate)
        let audioDockTitle: String = {
            if app.audioVolumeBoost > 1.02 {
                return "\(Int((app.audioVolumeBoost * 100).rounded()))%"
            }
            if abs(app.audioPreampDB) > 0.1 {
                return String(format: "%+.0f dB", app.audioPreampDB)
            }
            return activePreset == .off ? (app.spokenWordSmartVoiceBoost ? "Tăng giọng" : "Giọng gốc") : activePreset.shortLabel
        }()

        HStack(spacing: 8) {
            spokenDockButton(
                title: isLiveRadio ? "1×" : rateLabel,
                subtitle: "Tốc độ",
                symbol: "gauge.with.dots.needle.67percent",
                isActive: !isLiveRadio && abs(app.spokenWordPlaybackRate - 1.0) >= 0.04,
                disabled: isLiveRadio
            ) {
                activeModal = .spokenSpeed
            }

            spokenDockButton(
                title: audioDockTitle,
                subtitle: ampActive ? "Khuếch đại" : "Âm thanh",
                symbol: ampActive ? "speaker.wave.3.fill" : "waveform.badge.magnifyingglass",
                isActive: hasVoiceFX,
                disabled: false
            ) {
                activeModal = .spokenVoiceFX
            }

            spokenDockButton(
                title: sleepLeftText ?? "Tắt",
                subtitle: "Hẹn giờ",
                symbol: "moon.zzz.fill",
                isActive: sleepLeftText != nil,
                disabled: false
            ) {
                activeModal = .sleep
            }

            spokenDockButton(
                title: !embeddedChapters.isEmpty ? "\(embeddedChapters.count) ch." : "\(max(1, queue.count)) tập",
                subtitle: spokenBookmarks.isEmpty ? "Mục lục" : "\(spokenBookmarks.count) mốc",
                symbol: "list.bullet.rectangle.portrait",
                isActive: !spokenBookmarks.isEmpty,
                disabled: false
            ) {
                spokenDrawerTab = !embeddedChapters.isEmpty ? 1 : 0
                activeModal = .spokenChaptersBookmarks
            }
        }
    }

    private func spokenDockButton(
        title: String,
        subtitle: String,
        symbol: String,
        isActive: Bool,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            HapticTap.selection()
            action()
        } label: {
            VStack(spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                    Text(title)
                        .font(.caption.monospacedDigit().weight(.bold))
                        .lineLimit(1)
                }
                .foregroundStyle(isActive ? lyricHighlightAccent : stageInk)

                Text(subtitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(stageSecondaryInk)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 6)
            .meinePlayerGlassCapsule(tone: .pill, tint: isLightStageBackdrop ? .white : nil)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.42 : 1)
    }

    // MARK: - Spoken-Word Half-Sheet Drawers (Speed · Voice FX · Chapters & Bookmarks)

    private var spokenSpeedSheet: some View {
        let quickRates: [Float] = [0.75, 1.0, 1.15, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]
        return CompatNavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Tốc độ đọc")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(String(format: "%.2f×", app.spokenWordPlaybackRate))
                        .font(.headline.monospacedDigit().weight(.bold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }

                Slider(
                    value: Binding(
                        get: { Double(app.spokenWordPlaybackRate) },
                        set: { newVal in
                            let snapped = Float((newVal * 20.0).rounded() / 20.0)
                            app.spokenWordPlaybackRate = min(max(snapped, 0.75), 3.0)
                            applyLiveSpokenProfileChanges()
                        }
                    ),
                    in: 0.75...3.0,
                    step: 0.05
                )
                .tint(app.theme.filledAccentColor)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 10)], spacing: 10) {
                    ForEach(quickRates, id: \.self) { r in
                        let picked = abs(app.spokenWordPlaybackRate - r) < 0.02
                        Button {
                            HapticTap.selection()
                            app.spokenWordPlaybackRate = r
                            applyLiveSpokenProfileChanges()
                        } label: {
                            Text(String(format: "%.2g×", r))
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(picked ? app.theme.filledAccentInkColor : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    picked ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle("Tốc độ nghe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đặt lại 1×") {
                        HapticTap.light()
                        app.spokenWordPlaybackRate = 1.0
                        applyLiveSpokenProfileChanges()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { activeModal = nil }
                        .compatFontWeight(.semibold)
                }
            }
        }
        .compatPresentationDetents([.height(340), .medium])
        .compatPresentationDragIndicator(.visible)
        .meineSheetPresentation()
    }

    private var spokenVoiceFXSheet: some View {
        CompatNavigationStack {
            List {
                Section("Khuếch đại âm thanh") {
                    MeineAudioAmplifierCard(
                        preampDB: Binding(
                            get: { app.audioPreampDB },
                            set: { app.audioPreampDB = min(max($0, -12.0), 12.0) }
                        ),
                        volumeBoost: Binding(
                            get: { app.audioVolumeBoost },
                            set: { app.audioVolumeBoost = min(max($0, 1.0), 3.0) }
                        ),
                        accent: app.theme.filledAccentColor,
                        onChanged: {
                            engine.applyAmplifier(preampDB: Float(app.audioPreampDB), volumeBoost: Float(app.audioVolumeBoost))
                            if !engine.isCurrentStreamHLS && engine.needsAutoFallbackUpgrade {
                                triggerLocalDSPFallbackUpgrade()
                            }
                        },
                        onCommit: {
                            app.persistSoon()
                            if engine.hotSwapToVLCForHLSAmplifierIfNeeded() {
                                app.showHUD("Đã bật khuếch đại âm thanh (VLC DSP)")
                            }
                        }
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    .listRowBackground(Color.clear)
                }

                Section("Hiệu ứng giọng đọc") {
                    ForEach(SpokenWordDSPPreset.allCases) { preset in
                        let selected = app.spokenWordPresetRaw == preset.rawValue
                        Button {
                            HapticTap.selection()
                            app.spokenWordPresetRaw = preset.rawValue
                            applyLiveSpokenProfileChanges()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: preset.symbol)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(selected ? app.theme.filledAccentColor : .secondary)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(preset.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                Section("Giọng nói") {
                    Toggle(isOn: Binding(
                        get: { app.spokenWordSmartVoiceBoost },
                        set: { next in
                            app.spokenWordSmartVoiceBoost = next
                            applyLiveSpokenProfileChanges()
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Tăng giọng nói")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .tint(app.theme.filledAccentColor)

                    if audioExperience != .liveRadio {
                        Toggle(isOn: Binding(
                            get: { app.spokenWordTrimSilence },
                            set: { next in
                                app.spokenWordTrimSilence = next
                                applyLiveSpokenProfileChanges()
                                if next && !engine.isUsingLocalDSPEngine {
                                    scheduleBackgroundCacheAndPrefetch(currentTrack: current, sourceIDKey: currentSourceID.rawValue)
                                }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Rút gọn khoảng lặng dài")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                        .tint(app.theme.filledAccentColor)
                    }
                }
            }
            .navigationTitle("Hiệu ứng Audio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { activeModal = nil }
                        .compatFontWeight(.semibold)
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
        .compatPresentationDragIndicator(.visible)
        .meineSheetPresentation()
    }

    private var spokenChaptersBookmarksSheet: some View {
        let activeRowID: String? = {
            if spokenDrawerTab == 0 {
                return queue.indices.contains(queueIndex) ? "ep-\(queueIndex)" : nil
            } else if spokenDrawerTab == 1 {
                return trackedActiveChapter.map { "chap-\($0.id)" }
            } else {
                let nowSec = spokenBookmarksAnchorSeconds
                return spokenBookmarks
                    .min(by: { abs($0.seconds - nowSec) < abs($1.seconds - nowSec) })
                    .map { "bm-\($0.id)" }
            }
        }()
        let activeTabCount: Int = {
            if spokenDrawerTab == 0 { return queue.count }
            if spokenDrawerTab == 1 { return embeddedChapters.count }
            return spokenBookmarks.count
        }()
        return CompatNavigationStack {
            VStack(spacing: 0) {
                Picker("Mục lục", selection: $spokenDrawerTab) {
                    Text("Danh sách tập (\(queue.count))").tag(0)
                    if !embeddedChapters.isEmpty {
                        Text("Chương (\(embeddedChapters.count))").tag(1)
                    }
                    Text("Dấu trang (\(spokenBookmarks.count))").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                ScrollViewReader { proxy in
                    List {
                        if spokenDrawerTab == 0 {
                            ForEach(Array(queue.enumerated()), id: \.offset) { idx, ep in
                                let isCur = idx == queueIndex
                                Button {
                                    HapticTap.selection()
                                    queueIndex = idx
                                    playCurrent(seek: 0)
                                    activeModal = nil
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: isCur ? "waveform.circle.fill" : "play.circle")
                                            .foregroundStyle(isCur ? app.theme.filledAccentColor : .secondary)
                                        Text(ep.title)
                                            .font(.subheadline.weight(isCur ? .bold : .regular))
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                        Spacer()
                                    }
                                    .frame(minHeight: 44)
                                }
                                .buttonStyle(.plain)
                                .id("ep-\(idx)")
                            }
                        } else if spokenDrawerTab == 1 {
                            ForEach(embeddedChapters) { chap in
                                let isCur = trackedActiveChapter?.id == chap.id
                                Button {
                                    HapticTap.selection()
                                    seekTrack(to: chap.startSeconds)
                                    activeModal = nil
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(chap.title)
                                                .font(.subheadline.weight(isCur ? .bold : .regular))
                                                .foregroundStyle(isCur ? app.theme.filledAccentColor : .primary)
                                            Text("\(TimeCodes.format(chap.startSeconds)) → \(TimeCodes.format(chap.endSeconds))")
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if isCur {
                                            Image(systemName: "speaker.wave.2.fill")
                                                .foregroundStyle(app.theme.filledAccentColor)
                                        }
                                    }
                                    .frame(minHeight: 44)
                                }
                                .buttonStyle(.plain)
                                .id("chap-\(chap.id)")
                            }
                        } else {
                            if audioExperience != .liveRadio {
                                Button {
                                    HapticTap.light()
                                    let nowSec = engine.effectiveAudioSeconds
                                    spokenBookmarks = SpokenAudioBookmarkStore.add(
                                        seconds: nowSec,
                                        note: activeEmbeddedChapter?.title ?? "Mốc tại \(TimeCodes.format(nowSec))",
                                        for: spokenBookmarkMediaKey
                                    )
                                } label: {
                                    AudioLiveObserverLeaf {
                                        Label("Lưu dấu trang tại \(TimeCodes.format(engine.effectiveAudioSeconds))", systemImage: "plus.circle.fill")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(app.theme.filledAccentColor)
                                    }
                                }
                            }

                            if spokenBookmarks.isEmpty {
                                Text("Chưa có dấu trang nào cho tập này.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(spokenBookmarks) { bm in
                                    Button {
                                        HapticTap.selection()
                                        seekTrack(to: bm.seconds)
                                        activeModal = nil
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(bm.note)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                Text(TimeCodes.format(bm.seconds))
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(app.theme.filledAccentColor)
                                            }
                                            Spacer()
                                            Image(systemName: "arrow.uturn.forward.circle")
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(minHeight: 44)
                                    }
                                    .buttonStyle(.plain)
                                    .id("bm-\(bm.id)")
                                    .swipeActions {
                                        Button(role: .destructive) {
                                            spokenBookmarks = SpokenAudioBookmarkStore.remove(id: bm.id, for: spokenBookmarkMediaKey)
                                        } label: {
                                            Label("Xoá", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .meineCenterActiveItem(
                        proxy: proxy,
                        id: activeRowID,
                        totalCount: activeTabCount,
                        trigger: "\(spokenDrawerTab)-\(activeRowID ?? "")",
                        reduceMotion: reduceMotion
                    )
                }
            }
            .navigationTitle("Tập & Dấu trang")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") { activeModal = nil }
                }
            }
            .onAppear {
                spokenBookmarksAnchorSeconds = engine.effectiveAudioSeconds
                syncTrackedActiveChapter()
            }
        }
        .compatPresentationDetents([.medium, .large])
        .compatPresentationDragIndicator(.visible)
        .meineSheetPresentation()
    }
}

// MARK: - Isolated 25Hz Scrubber Subview (Keeps AudioPlayerView.body Free of High-Frequency Progress Redraws!)

private struct AudioTimelineBarView: View {
    var engine: AudioPlaybackEngine
    var trackID: String
    var tint: Color
    var stageInk: Color
    var secondaryInk: Color
    var reduceMotion: Bool
    var onPreviewChange: (Double?) -> Void
    var onCommitSeek: (Double) -> Void

    var body: some View {
        AudioTimelineScrubber(
            currentSeconds: engine.effectiveAudioSeconds,
            duration: max(engine.duration, 1),
            trackID: trackID,
            tint: tint,
            stageInk: stageInk,
            secondaryInk: secondaryInk,
            reduceMotion: reduceMotion,
            onPreviewChange: onPreviewChange,
            onCommitSeek: onCommitSeek
        )
    }
}

// MARK: - Clean Vertical EQ Slider Bar (Apple HIG 44pt Touch Width)

private struct VerticalEQBar: View {
    var label: String
    @Binding var gain: Float
    var accent: Color

    var body: some View {
        VStack(spacing: 6) {
            Text(String(format: "%+.0f", gain))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            GeometryReader { geo in
                let h = max(geo.size.height, 1)
                let normalized = CGFloat((gain + 12) / 24)
                let fillH = h * min(max(normalized, 0), 1)
                ZStack(alignment: .bottom) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule()
                        .fill(accent)
                        .frame(height: max(6, fillH))
                }
                .frame(width: 12)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let ratio = 1 - min(max(value.location.y / h, 0), 1)
                            gain = Float((ratio * 24) - 12).rounded()
                        }
                )
            }

            Text(label)
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(minWidth: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Dải tần \(label) Hz")
        .accessibilityValue("\(Int(gain)) dB")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: gain = min(12, gain + 1)
            case .decrement: gain = max(-12, gain - 1)
            default: break
            }
        }
    }
}

// MARK: - Lyric Share Card Studio (4 Exact Ratios · 6 Templates · Custom Backdrop · Bilingual)

private struct AudioShareCard: View {
    var title: String
    var artist: String
    var lines: [LyricShareLine]
    var coverArtwork: UIImage?
    var backdropImage: UIImage?
    var backdropSource: LyricShareBackdropSource
    var colorPreset: LyricShareColorPreset
    var customColor: Color?
    var blurBackdropPhoto: Bool
    var template: LyricShareTemplate
    var aspect: LyricCardAspect
    var palette: [Color]

    private var isWide: Bool { aspect == .wide16x9 }
    private var hasAnyTranslation: Bool {
        lines.contains { !($0.translation ?? "").isEmpty }
    }
    private var isDenseCanvas: Bool {
        (aspect == .feed1x1 || aspect == .wide16x9) && (lines.count >= 4 || (lines.count >= 3 && hasAnyTranslation))
    }
    private var isLightBackdrop: Bool {
        guard backdropSource == .solidColor else { return false }
        if let customColor {
            let ui = UIColor(customColor)
            var r: CGFloat = 0; var g: CGFloat = 0; var b: CGFloat = 0; var a: CGFloat = 1
            if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
                let cr = min(max(Double(r), 0), 1)
                let cg = min(max(Double(g), 0), 1)
                let cb = min(max(Double(b), 0), 1)
                return RelativeLuminance.value(r: cr, g: cg, b: cb) > 0.52
            }
            var w: CGFloat = 0
            if ui.getWhite(&w, alpha: &a) {
                let cw = min(max(Double(w), 0), 1)
                return RelativeLuminance.value(r: cw, g: cw, b: cw) > 0.52
            }
            return false
        }
        return colorPreset.isLightSurface
    }
    private var primaryInk: Color { isLightBackdrop ? Color(hex: "#14161D") : .white }
    private var secondaryInk: Color { isLightBackdrop ? Color(hex: "#14161D").opacity(0.68) : Color.white.opacity(0.76) }
    private var accentColor: Color {
        if let c1 = palette.indices.contains(1) ? palette[1] : nil {
            return isLightBackdrop ? Color(hex: "#5A67D8") : c1
        }
        return Color(hex: "#64D2FF")
    }
    private var lyricFontSize: CGFloat {
        let count = max(1, lines.count)
        let base: CGFloat = isWide ? 20 : (aspect == .story9x16 ? 22 : 20)
        let compactPenalty: CGFloat = isDenseCanvas ? 2.5 : 0
        let penalty: CGFloat = CGFloat(max(0, count - 2)) * (hasAnyTranslation ? 2.5 : 1.8) + compactPenalty
        return max(12.5, base - penalty)
    }

    var body: some View {
        ZStack {
            cardBackgroundLayer
            Group {
                switch template {
                case .glassLyrics:
                    glassLyricsLayout
                case .vinylSleeve:
                    vinylSleeveLayout
                case .polaroidFilm:
                    polaroidFilmLayout
                case .editorialPoster:
                    editorialPosterLayout
                case .neonLyricsVideo:
                    neonLyricsVideoLayout
                case .minimalistCard:
                    minimalistCardLayout
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: aspect.renderSize.width, height: aspect.renderSize.height)
        .clipped()
    }

    @ViewBuilder
    private var cardBackgroundLayer: some View {
        let c0 = palette.indices.contains(0) ? palette[0] : Color(hex: "#16324F")
        let c1 = palette.indices.contains(1) ? palette[1] : Color(hex: "#219EBC")
        let c2 = palette.indices.contains(2) ? palette[2] : Color(hex: "#0D1B2A")

        ZStack {
            if backdropSource == .solidColor {
                if let customColor {
                    LinearGradient(
                        colors: [customColor, customColor.opacity(0.82)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                } else {
                    LinearGradient(
                        colors: colorPreset.gradientHexes.map { Color(hex: $0) },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            } else {
                LinearGradient(colors: [c0, c1.opacity(0.80), c2], startPoint: .topLeading, endPoint: .bottomTrailing)
                if let bg = backdropImage {
                    Color.clear
                        .overlay {
                            Image(uiImage: bg)
                                .resizable()
                                .scaledToFill()
                                .scaleEffect(blurBackdropPhoto ? 1.12 : 1.0)
                                .blur(radius: blurBackdropPhoto ? 22 : 0)
                                .opacity(blurBackdropPhoto ? 0.62 : 0.92)
                        }
                        .clipped()
                }
                LinearGradient(
                    colors: [
                        Color.black.opacity(blurBackdropPhoto ? 0.28 : 0.34),
                        Color.black.opacity(blurBackdropPhoto ? 0.52 : 0.58)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .frame(width: aspect.renderSize.width, height: aspect.renderSize.height)
        .clipped()
    }

    @ViewBuilder
    private func coverThumb(size: CGFloat, cornerRadius: CGFloat) -> some View {
        if let art = coverArtwork {
            Color.clear
                .overlay {
                    Image(uiImage: art)
                        .resizable()
                        .scaledToFill()
                }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            Image("MeineLogo")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    @ViewBuilder
    private func bilingualLinesBlock(
        alignment: HorizontalAlignment = .leading,
        textAlignment: TextAlignment = .leading,
        design: Font.Design = .default,
        primaryColor: Color? = nil,
        translationColor: Color? = nil
    ) -> some View {
        let pColor = primaryColor ?? primaryInk
        let tColor = translationColor ?? secondaryInk
        let size = lyricFontSize
        let rowSpacing: CGFloat = isDenseCanvas ? 5 : (isWide ? 7 : 9)

        VStack(alignment: alignment, spacing: rowSpacing) {
            ForEach(lines) { pair in
                VStack(alignment: alignment, spacing: isDenseCanvas ? 1.5 : 3) {
                    Text(pair.original)
                        .font(.system(size: size, weight: .bold, design: design))
                        .foregroundStyle(pColor)
                        .multilineTextAlignment(textAlignment)
                        .lineLimit(isDenseCanvas ? 2 : 4)
                        .minimumScaleFactor(0.74)
                        .fixedSize(horizontal: false, vertical: true)
                    if let trans = pair.translation, !trans.isEmpty {
                        Text(trans)
                            .font(.system(size: max(10.5, size * 0.72), weight: .medium, design: design).italic())
                            .foregroundStyle(tColor)
                            .multilineTextAlignment(textAlignment)
                            .lineLimit(isDenseCanvas ? 1 : 3)
                            .minimumScaleFactor(0.76)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func waveformFooter(ink: Color) -> some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(0..<16, id: \.self) { i in
                let barH = CGFloat(6 + ((i * 7) % 13))
                Capsule()
                    .fill(ink.opacity(0.62))
                    .frame(width: 2.5, height: barH)
            }
            Spacer()
            Text("Meine")
                .font(.caption.weight(.bold))
                .foregroundStyle(ink.opacity(0.76))
        }
    }

    // Template 1: Modern Frosted Glass Card
    private var glassLyricsLayout: some View {
        VStack(alignment: .leading, spacing: isDenseCanvas ? 10 : 14) {
            HStack(spacing: 10) {
                coverThumb(size: isDenseCanvas ? 38 : 46, cornerRadius: 10)
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.bold)).foregroundStyle(primaryInk).lineLimit(1)
                    Text(artist).font(.caption).foregroundStyle(secondaryInk).lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 4)
            bilingualLinesBlock()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(isDenseCanvas ? 14 : 18)
                .background(
                    (isLightBackdrop ? Color.white.opacity(0.55) : Color.white.opacity(0.12)),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(primaryInk.opacity(0.18), lineWidth: 1)
                )
            Spacer(minLength: 4)

            waveformFooter(ink: primaryInk)
        }
        .padding(isDenseCanvas ? 20 : (isWide ? 22 : 26))
    }

    // Template 2: Vintage Vinyl Record Sleeve
    private var vinylSleeveLayout: some View {
        let sleeveSize: CGFloat = isDenseCanvas ? 74 : (isWide ? 102 : (aspect == .story9x16 ? 124 : 96))
        return VStack(alignment: .leading, spacing: isDenseCanvas ? 8 : 12) {
            HStack(spacing: 14) {
                ZStack(alignment: .leading) {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(hex: "#2D303A"), Color(hex: "#101218")],
                                center: .center,
                                startRadius: sleeveSize * 0.14,
                                endRadius: sleeveSize * 0.48
                            )
                        )
                        .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                        .overlay(Circle().fill(accentColor.opacity(0.85)).frame(width: sleeveSize * 0.28, height: sleeveSize * 0.28))
                        .overlay(Circle().fill(.black).frame(width: sleeveSize * 0.08, height: sleeveSize * 0.08))
                        .frame(width: sleeveSize * 0.92, height: sleeveSize * 0.92)
                        .offset(x: sleeveSize * 0.40)

                    coverThumb(size: sleeveSize, cornerRadius: 10)
                        .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
                }
                .frame(width: sleeveSize * 1.34, height: sleeveSize, alignment: .leading)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: isDenseCanvas ? 14 : 16, weight: .bold, design: .serif))
                        .foregroundStyle(primaryInk)
                        .lineLimit(2)
                    Text(artist)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 2)
            bilingualLinesBlock(design: .serif)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 2)

            HStack {
                Text("VINYL SESSION · 33 RPM")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(secondaryInk)
                Spacer()
                Text("Meine")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(primaryInk.opacity(0.75))
            }
        }
        .padding(isDenseCanvas ? 18 : (isWide ? 22 : 26))
    }

    // Template 3: Gallery Polaroid Film Frame
    private var polaroidFilmLayout: some View {
        let darkInk = Color(hex: "#181A22")
        let mutedInk = Color(hex: "#181A22").opacity(0.62)
        let photoSide: CGFloat = isWide
            ? (isDenseCanvas ? 124 : 148)
            : (aspect == .story9x16 ? (hasAnyTranslation && lines.count >= 4 ? 148 : 190) : (isDenseCanvas ? 92 : 132))

        return Group {
            if isWide {
                HStack(spacing: 16) {
                    coverThumb(size: photoSide, cornerRadius: 8)
                    VStack(alignment: .leading, spacing: 8) {
                        Spacer(minLength: 0)
                        bilingualLinesBlock(design: .serif, primaryColor: darkInk, translationColor: mutedInk)
                        Spacer(minLength: 0)
                        HStack {
                            Text("\(title) · \(artist)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(mutedInk)
                                .lineLimit(1)
                            Spacer()
                            Text("Meine")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(darkInk.opacity(0.75))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(isDenseCanvas ? 14 : 18)
                .background(Color(hex: "#FAF6EE"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.32), radius: 14, y: 6)
                .padding(isDenseCanvas ? 16 : 20)
            } else {
                VStack(spacing: isDenseCanvas ? 8 : 12) {
                    coverThumb(size: photoSide, cornerRadius: 8)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)

                    bilingualLinesBlock(alignment: .center, textAlignment: .center, design: .serif, primaryColor: darkInk, translationColor: mutedInk)
                        .frame(maxWidth: .infinity)

                    Spacer(minLength: 0)

                    HStack {
                        Text("\(title) — \(artist)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(mutedInk)
                            .lineLimit(1)
                        Spacer()
                        Text("Meine")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(darkInk.opacity(0.72))
                    }
                }
                .padding(isDenseCanvas ? 14 : 18)
                .background(Color(hex: "#FAF6EE"), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.32), radius: 14, y: 6)
                .padding(isDenseCanvas ? 16 : 22)
            }
        }
    }

    // Template 4: Editorial Typography Poster
    private var editorialPosterLayout: some View {
        VStack(alignment: .leading, spacing: isDenseCanvas ? 8 : 12) {
            HStack {
                Text("“")
                    .font(.system(size: isWide ? 40 : 52, weight: .black, design: .serif))
                    .foregroundStyle(accentColor)
                    .frame(height: isWide ? 26 : 34)
                Spacer()
                coverThumb(size: 36, cornerRadius: 8)
            }

            Spacer(minLength: 4)
            HStack(alignment: .top, spacing: 12) {
                Capsule()
                    .fill(accentColor)
                    .frame(width: 3)
                bilingualLinesBlock(design: .serif)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 4)

            Rectangle()
                .fill(primaryInk.opacity(0.22))
                .frame(height: 0.8)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption.weight(.bold)).foregroundStyle(primaryInk).lineLimit(1)
                    Text(artist).font(.caption2).foregroundStyle(secondaryInk).lineLimit(1)
                }
                Spacer()
                Text("MEINE EDITORIAL")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(secondaryInk)
            }
        }
        .padding(isDenseCanvas ? 20 : (isWide ? 22 : 28))
    }

    // Template 5: MV Neon Lyrics Video Frame
    private var neonLyricsVideoLayout: some View {
        let barHeight: CGFloat = isWide ? 24 : 36
        let neonAccent: Color = (isLightBackdrop ? Color(hex: "#7DD3FC") : accentColor)
        return ZStack {
            // Cinema contrast scrim guarantees crisp neon legibility even over light solid color presets
            Color.black.opacity(isLightBackdrop ? 0.68 : 0.24)

            VStack(spacing: 0) {
                // Top cinema letterbox bar
                HStack {
                    HStack(spacing: 6) {
                        Circle().fill(neonAccent).frame(width: 6, height: 6)
                        Text(title.uppercased())
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(artist)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }
                .padding(.horizontal, 18)
                .frame(height: barHeight)
                .background(Color.black.opacity(0.86))

                Spacer(minLength: 6)

                bilingualLinesBlock(
                    alignment: .center,
                    textAlignment: .center,
                    design: .rounded,
                    primaryColor: .white,
                    translationColor: neonAccent
                )
                .shadow(color: neonAccent.opacity(0.55), radius: 12, y: 0)
                .padding(.horizontal, 22)

                Spacer(minLength: 6)

                // Bottom cinema letterbox bar
                HStack {
                    coverThumb(size: 20, cornerRadius: 5)
                    Text("OFFICIAL LYRICS")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.74))
                    Spacer()
                    Text("Meine")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(neonAccent)
                }
                .padding(.horizontal, 18)
                .frame(height: barHeight)
                .background(Color.black.opacity(0.86))
            }
        }
    }

    // Template 6: Minimalist Apple Music Style Card
    private var minimalistCardLayout: some View {
        VStack(alignment: .leading, spacing: isDenseCanvas ? 10 : 14) {
            Spacer(minLength: 4)
            bilingualLinesBlock(design: .rounded)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 4)

            HStack(spacing: 12) {
                coverThumb(size: isDenseCanvas ? 38 : 44, cornerRadius: 10)
                    .shadow(color: .black.opacity(0.22), radius: 6, y: 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.bold)).foregroundStyle(primaryInk).lineLimit(1)
                    Text(artist).font(.caption).foregroundStyle(secondaryInk).lineLimit(1)
                }
                Spacer()
                Image(systemName: "music.note")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(secondaryInk)
            }
        }
        .padding(isDenseCanvas ? 20 : (isWide ? 24 : 30))
    }
}

private struct ShareImageItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

@MainActor
private final class PhotoAlbumSaveBridge: NSObject {
    private static var inFlight: Set<PhotoAlbumSaveBridge> = []
    private let completion: (Error?) -> Void

    private init(completion: @escaping (Error?) -> Void) {
        self.completion = completion
        super.init()
    }

    static func save(_ image: UIImage, completion: @escaping (Error?) -> Void) {
        let bridge = PhotoAlbumSaveBridge(completion: completion)
        inFlight.insert(bridge)
        UIImageWriteToSavedPhotosAlbum(
            image,
            bridge,
            #selector(PhotoAlbumSaveBridge.didFinishSaving(_:didFinishSavingWithError:contextInfo:)),
            nil
        )
    }

    @objc private func didFinishSaving(_ image: UIImage, didFinishSavingWithError error: NSError?, contextInfo: UnsafeMutableRawPointer?) {
        let cb = completion
        Self.inFlight.remove(self)
        cb(error)
    }
}

// MARK: - Unified Studio-Grade 64-Bit CoreAudio DSP Engine (Lookahead Limiter, DJ Automix, Zero Audio-Thread Deinit!)

struct PlaybackSpeedSnapshot: Sendable {
    let speedPreset: AudioSpeedPreset
    let customVarispeedRate: Float?
    let spokenWordRate: Float
}

@MainActor
final class AudioPlaybackEngine: ObservableObject {
    @Published var playing = false
    /// Remains true while a track is actively loaded/paused in the engine (avoids observing high-frequency `seconds` in the MiniBar).
    @Published var hasActiveSession = false
    @Published var isBuffering = false
    @Published var preparingLocalDSP = false
    @Published var seconds: Double = 0
    /// Hardware-latency-compensated audio timestamp actually reaching the user's ears (locks scrubber & lyrics to audio!).
    @Published var effectiveAudioSeconds: Double = 0
    @Published var duration: Double = 12
    @Published var shouldAdvance = false
    @Published var usingVLC = false
    @Published var streamingTapActive = false
    @Published var activeURLAsset: AVURLAsset? = nil
    @Published var isAutomixing = false
    @Published var automixNextTitle: String? = nil
    @Published var lastPlaybackErrorMessage: String? = nil
    @Published private(set) var loadedItemID: String? = nil

    @Published var spatialMode: SpatialAudioMode = .normal
    @Published var speedPreset: AudioSpeedPreset = .normal
    @Published var vibeMode: AudioVibeMode = .none
    @Published var ambientLayer: AmbientBeatLayer = .none
    @Published var ambientLevel: Float = 0.35
    @Published var vocalRemovalEnabled: Bool = false
    @Published var vocalRemovalStrength: Float = 0.85
    @Published var vocalRemovalPreserveBass: Bool = true
    @Published var isPlayingAIInstrumentalStem: Bool = false
    @Published var isVisualizerActive: Bool = false {
        didSet {
            if isVisualizerActive && !oldValue {
                attachStreamingTapIfNeeded()
            }
        }
    }
    @Published var preservePitchForMusic: Bool = false
    @Published var musicPitchCents: Float = 0

    @Published private(set) var isSpokenWordMode: Bool = false
    @Published private(set) var spokenWordRate: Float = 1.0
    @Published private(set) var spokenPreset: SpokenWordDSPPreset = .off
    @Published private(set) var spokenSmartVoiceBoost: Bool = false
    @Published private(set) var spokenTrimSilence: Bool = false

    @Published private(set) var activeDeckBURL: URL? = nil
    @Published private(set) var activeDeckBTitle: String? = nil

    var isUsingLocalDSPEngine: Bool { usingEngine }
    var isLiveDSPActive: Bool { usingEngine || streamingTapActive }
    var resolvedActiveStreamURL: URL? { activeStreamURL }
    var resolvedOriginalStreamURL: URL? { originalStreamURL }
    var resolvedLocalEngineURL: URL? { currentLocalEngineURL }
    var isCurrentStreamHLS: Bool {
        if let u = activeStreamURL, HLSAdCleaner.isHLSURL(u) { return true }
        if let u = activeURLAsset?.url, HLSAdCleaner.isHLSURL(u) { return true }
        return false
    }
    var isMonoTrackDetected: Bool { activeDSPProcessor.snapshotMonoDetected() }

    var effectiveVarispeedRate: Float {
        if isSpokenWordMode {
            return min(max(spokenWordRate, 0.75), 3.0)
        }
        return customVarispeedRate ?? speedPreset.varispeedRate
    }

    var activeTimePitchAlgorithm: AVAudioTimePitchAlgorithm {
        (isSpokenWordMode || preservePitchForMusic) ? .timeDomain : .varispeed
    }

    var effectiveReverbMix: Float {
        if isSpokenWordMode { return 0 }
        return customReverbMix ?? min(0.74, (spatialMode.reverbWetDryMix + speedPreset.extraReverbWetDry) / 100.0)
    }

    var isAnyEffectRequested: Bool {
        let ampActive = abs(userPreampDB) > 0.05 || userVolumeBoost > 1.01
        if isSpokenWordMode {
            return isVisualizerActive || spokenPreset != .off || spokenSmartVoiceBoost || spokenTrimSilence || ampActive
        }
        return isVisualizerActive
            || ampActive
            || preservePitchForMusic
            || abs(musicPitchCents) > 1
            || spatialMode != .normal
            || speedPreset.requiresLocalEngineDSP
            || vibeMode != .none
            || ambientLayer != .none
            || lastBass > 0.1
            || lastBands.contains { abs($0) > 0.1 }
            || (customReverbMix ?? 0) > 0.01
            || (vocalRemovalEnabled && vocalRemovalStrength > 0.01)
    }

    /// True when streaming via AVPlayer, DSP is requested, and MTAudioProcessingTap has NOT verified live execution.
    var requiresLocalEngineFallback: Bool {
        guard !usingEngine, !usingVLC, player != nil else { return false }
        if !isSpokenWordMode && abs(musicPitchCents) > 1 { return true }
        guard !streamingTapActive else { return false }
        return isAnyEffectRequested
    }

    /// True once AVPlayer has been playing for >= 0.8s after attaching the streaming tap without live frames flowing (at most once per stream generation).
    var needsAutoFallbackUpgrade: Bool {
        guard requiresLocalEngineFallback, playing, !isBuffering else { return false }
        guard fallbackAttemptedStreamGen != streamGeneration else { return false }
        guard let started = tapAttachStartedAt ?? streamPlaybackStartedAt else { return false }
        return Date().timeIntervalSince(started) >= 0.8
    }

    func markFallbackAttempted() {
        fallbackAttemptedStreamGen = streamGeneration
    }

    var onTrackDidFinish: (() -> Void)?
    var onHUDMessage: ((String) -> Void)?
    var onRefreshExpiredCloudItem: ((_ sourceIDKey: String, _ itemID: String, _ titleHint: String?) async -> CatalogItem?)?
    var installedMusicUpstreamsProvider: (() -> [UpstreamDescriptor])?
    private var lastInstalledMusicUpstreams: [UpstreamDescriptor] = []
    private var activeDSPProcessor = MeineAudioDSPProcessor()

    private var player: AVPlayer?
    private var crossfadePlayer: AVPlayer?
    private var crossfadeAsset: AVURLAsset?
    private nonisolated(unsafe) var crossfadeTimer: DispatchSourceTimer?
    private var crossfadeURL: URL?
    private var crossfadeUsesResourceLoader: Bool = false
    private var crossfadeItemID: String?
    private var crossfadeTitle: String?
    private var crossfadeBadge: String?
    private var crossfadeSourceIDKey: String?
    private var crossfadeStartedAt: CFAbsoluteTime = 0
    private var crossfadeWaitBeganAt: CFAbsoluteTime = 0
    private var crossfadeDuration: Double = 0
    private var crossfadeStartOffset: Double = 0
    private var crossfadeTargetGainB: Float = 1.0
    private var crossfadeActive: Bool = false
    private var crossfadePrepared: Bool = false
    private var crossfadeCompletedFlag: Bool = false
    private var crossfadeCompletedElapsed: Double = 0
    private var pendingAutomixURL: URL?
    private var pendingAutomixItemID: String?
    private var pendingAutomixTitle: String?
    private var pendingAutomixBadge: String?
    private var pendingAutomixSourceIDKey: String?
    private var pendingAutomixRMS: Float = 0.24
    private var pendingAutomixPeak: Float = 0.92
    private var pendingAutomixReplayGain: Float = 1.0
    private var tapHandle: StreamingAudioTapBridge.TapHandle?
    private var streamPlaybackStartedAt: Date?
    private var tapAttachStartedAt: Date?
    private var fallbackAttemptedStreamGen: UInt64?
    private nonisolated(unsafe) var endObserver: NSObjectProtocol?
    private nonisolated(unsafe) var stalledObserver: NSObjectProtocol?
    private nonisolated(unsafe) var failedEndObserver: NSObjectProtocol?
    private nonisolated(unsafe) var policyObserver: NSObjectProtocol?
    private nonisolated(unsafe) var interruptionObserver: NSObjectProtocol?
    private nonisolated(unsafe) var routeChangeObserver: NSObjectProtocol?
    private nonisolated(unsafe) var configChangeObserver: NSObjectProtocol?
    private nonisolated(unsafe) var vlcStateObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var loadedTimeRangesObservation: NSKeyValueObservation?
    private var tapAttachTask: Task<Void, Never>?
    private var stallRecoveryTask: Task<Void, Never>?
    private var localEngineStartTask: Task<Void, Never>?
    private var deferredResolveTask: Task<Void, Never>?
    private var activeStreamURL: URL?
    private var audioDemandPaused: Bool = false

    private var remainingMirrors: [URL] = []
    private var originalStreamURL: URL?
    private var deferredSourceURL: URL?
    private var didAttemptDeferredRefresh = false
    private var didAttemptSourceRefresh = false
    private var didAttemptDriveAltEndpoint = false
    private var currentLocalEngineURL: URL?
    private var streamGeneration: UInt64 = 0
    private var engineGeneration: UInt64 = 0
    private var pendingSeekTarget: Double?
    private var pendingSeekDeadline: Date?
    private var seekRequestID: UInt64 = 0
    @Published var currentOutputDeviceKey: String = "builtin::speaker"
    @Published var currentOutputDeviceName: String = "Loa iPhone"
    @Published var currentOutputDeviceSymbol: String = "iphone.radiowaves.left.and.right"
    private var cachedOutputLatencySeconds: Double = 0.02
    private var lastDeckBGainA: Float = 1.0
    private var lastDeckBGainB: Float = 0.0
    private var lastDeckBOffset: Double = 0

    private var lastBands: [Float] = Array(repeating: 0, count: 10)
    private var lastBass: Float = 0
    private var userPreampDB: Float = 0
    private var userVolumeBoost: Float = 1.0
    private var lastReplayGain = true
    private var lastBadge: String?
    private var lastTitle: String?
    private var lastSourceIDKey: String?
    private var lastSeek: Double = 0
    private var lastAppliedVolume: Float = -1

    private var customVarispeedRate: Float?
    private var customReverbMix: Float?

    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var timePitch: AVAudioUnitTimePitch?
    private var varispeed: AVAudioUnitVarispeed?
    private var ringCore: AudioRingBufferCore?
    private var sampleRate: Double = 44_100
    private var usingEngine = false
    private var wasPlayingBeforeInterruption = false

    private var duck: Float = 1
    private var sleepGain: Float = 1
    private var userVolume: Float = 1
    private var replayGainLinear: Float = 1
    private var measuredRMS: Float = 0.24
    private var measuredPeak: Float = 0.92
    private var fading = false
    private var diagnosticEntries: [AudioDiagnosticEntry] = []
    private var vlcAnchorMediaSeconds: Double = 0
    private var vlcAnchorWallTime: CFAbsoluteTime = 0
    private var vlcLastReportedRawMs: Double = -1
    private var vlcLastInterpolatedSeconds: Double = 0

    #if canImport(VLCKitSPM)
    /// Single persistent VLCMediaPlayer created lazily once and NEVER deallocated on stop/track switch
    /// (prevents VLCKit 4 `libvlc_media_player_stop_async` use-after-free dealloc crashes!).
    private var vlcPlayer: VLCMediaPlayer?
    private var vlcHasSeenOpening = false
    private var vlcHasEverPlayed = false
    private var vlcLoadStartedAt: Date?
    #endif

    init() {
        log("INIT", "AudioPlaybackEngine v2.6 initialized")
        policyObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("meine.audio.policy"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let policy = note.userInfo?["policy"] as? String
            Task { @MainActor [weak self] in
                self?.handleAudioPolicy(policy)
            }
        }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor [weak self] in
                self?.handleAudioSessionInterruption(typeRaw: typeRaw, optionsRaw: optionsRaw)
            }
        }
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshOutputLatencyCache()
            }
        }
        refreshOutputLatencyCache()
        syncDSPParameters()
    }

    deinit {
        crossfadeTimer?.cancel()
        if let policyObserver { NotificationCenter.default.removeObserver(policyObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let stalledObserver { NotificationCenter.default.removeObserver(stalledObserver) }
        if let failedEndObserver { NotificationCenter.default.removeObserver(failedEndObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let routeChangeObserver { NotificationCenter.default.removeObserver(routeChangeObserver) }
        if let configChangeObserver { NotificationCenter.default.removeObserver(configChangeObserver) }
        if let vlcStateObserver { NotificationCenter.default.removeObserver(vlcStateObserver) }
    }

    private func log(_ category: String, _ message: String) {
        diagnosticEntries.append(AudioDiagnosticEntry(timestamp: Date(), category: category, message: message))
        if diagnosticEntries.count > 160 {
            diagnosticEntries.removeFirst(diagnosticEntries.count - 160)
        }
    }

    func spectrumBars() -> [Float] {
        activeDSPProcessor.snapshotSpectrumBars()
    }

    func fftSpectrum32() -> [Float] {
        activeDSPProcessor.snapshotFFTSpectrum32()
    }

    func stereoWaveformAndVU() -> (left: [Float], right: [Float], vuLeft: Float, vuRight: Float, isLiveTap: Bool) {
        activeDSPProcessor.snapshotStereoWaveformAndVU()
    }

    func liveVocalEnergy() -> (energy: Float, isLiveTap: Bool) {
        guard playing else { return (0, false) }
        return activeDSPProcessor.snapshotVocalEnergy()
    }

    /// Gates CloudMediaChunkBuffer strictly to Cloud/Drive progressive streams (never third-party music plugin MP3/M4A!).
    nonisolated static func shouldUseChunkBuffer(for url: URL) -> Bool {
        guard !url.isFileURL, !HLSAdCleaner.isHLSURL(url) else { return false }
        return CloudDriveResolver.isDeferredCloudURL(url)
            || DrivePublicResolver.isGoogleDriveDownloadURL(url)
            || CloudMediaTypeSniffer.isCloudHost(url)
    }

    /// Reads hardware DAC / AirPods latency & active output device from AVAudioSession ONLY on lifecycle & route events (zero hot-path XPC!).
    private func refreshOutputLatencyCache() {
        let session = AVAudioSession.sharedInstance()
        cachedOutputLatencySeconds = max(0, session.outputLatency) + max(0, session.ioBufferDuration) + 0.005

        if let out = session.currentRoute.outputs.first {
            let rawName = out.portName.trimmingCharacters(in: .whitespacesAndNewlines)
            let pType = out.portType
            let displayName: String
            let symbol: String
            switch pType {
            case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
                displayName = rawName.isEmpty ? "Tai nghe Bluetooth" : rawName
                symbol = rawName.lowercased().contains("airpods") ? "airpodspro" : "headphones"
            case .headphones, .usbAudio:
                displayName = rawName.isEmpty ? "Tai nghe có dây" : rawName
                symbol = "headphones"
            case .airPlay:
                displayName = rawName.isEmpty ? "AirPlay" : rawName
                symbol = "airplayaudio"
            case .carAudio:
                displayName = rawName.isEmpty ? "CarPlay" : rawName
                symbol = "car.fill"
            case .builtInSpeaker, .builtInReceiver:
                displayName = "Loa iPhone"
                symbol = "iphone.radiowaves.left.and.right"
            default:
                displayName = rawName.isEmpty ? "Thiết bị âm thanh" : rawName
                symbol = "hifispeaker.fill"
            }
            let key = "\(pType.rawValue)::\(displayName.lowercased())"
            if currentOutputDeviceKey != key { currentOutputDeviceKey = key }
            if currentOutputDeviceName != displayName { currentOutputDeviceName = displayName }
            if currentOutputDeviceSymbol != symbol { currentOutputDeviceSymbol = symbol }
        } else {
            if currentOutputDeviceKey != "builtin::speaker" { currentOutputDeviceKey = "builtin::speaker" }
            if currentOutputDeviceName != "Loa iPhone" { currentOutputDeviceName = "Loa iPhone" }
            if currentOutputDeviceSymbol != "iphone.radiowaves.left.and.right" { currentOutputDeviceSymbol = "iphone.radiowaves.left.and.right" }
        }
    }

    private func currentEngineOutputLatencySeconds() -> Double {
        guard playing else { return 0 }
        return min(0.45, cachedOutputLatencySeconds * Double(effectiveVarispeedRate))
    }

    func exportDiagnosticLog(track: CatalogItem?) -> String {
        let df = ISO8601DateFormatter()
        df.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let session = AVAudioSession.sharedInstance()
        let outputs = session.currentRoute.outputs.map { "\($0.portType.rawValue) (\($0.portName))" }.joined(separator: ", ")
        let backend: String
        if usingVLC { backend = "VLCKit" }
        else if usingEngine { backend = "AVAudioEngine (RingBuffer + Custom DSP)" }
        else if player != nil { backend = streamingTapActive ? "AVPlayer + Verified MTAudioProcessingTap" : "AVPlayer (Streaming)" }
        else { backend = "Idle" }

        var lines: [String] = [
            "=== MEINE v2.6 AUDIO DIAGNOSTIC LOG ===",
            "Generated: \(df.string(from: Date()))",
            "Track: \(track?.title ?? "None") | Artist: \(track?.artist ?? "-") | Badge: \(track?.badge ?? "-")",
            "Backend: \(backend) | LiveDSP: \(isLiveDSPActive) | TapVerified: \(streamingTapActive) | Playing: \(playing)",
            "Position: \(String(format: "%.2f", effectiveAudioSeconds))s (raw \(String(format: "%.2f", seconds))s) / \(String(format: "%.2f", duration))s | SampleRate: \(Int(sampleRate)) Hz",
            "LatencyComp: \(Int((currentEngineOutputLatencySeconds() * 1000).rounded()))ms | Spatial: \(spatialMode.title) | Vibe: \(vibeMode.title)",
            "Speed: \(speedPreset.title) (\(String(format: "%.2fx", effectiveVarispeedRate))) | Reverb: \(Int(effectiveReverbMix * 100))%",
            "AudioRoute: \(outputs.isEmpty ? "Unknown" : outputs) | OutputVolume: \(String(format: "%.2f", session.outputVolume))",
            "EQ Bass: +\(Int(lastBass)) dB | Bands: \(lastBands.map { Int($0) }) | ReplayGain: \(lastReplayGain)",
            "--- Recent Engine Events (\(diagnosticEntries.count)) ---"
        ]
        for entry in diagnosticEntries {
            lines.append("[\(df.string(from: entry.timestamp))] [\(entry.category)] \(entry.message)")
        }
        return lines.joined(separator: "\n")
    }

    func currentLiveSeconds(at date: Date) -> Double {
        if let target = pendingSeekTarget, let deadline = pendingSeekDeadline, date < deadline {
            return target
        }
        guard playing else { return effectiveAudioSeconds }
        if usingVLC {
            if isBuffering || vlcAnchorWallTime <= 0 {
                return max(0, max(effectiveAudioSeconds, vlcLastInterpolatedSeconds))
            }
            let targetWall = CFAbsoluteTimeGetCurrent() + date.timeIntervalSinceNow
            let elapsed = min(max(0, targetWall - vlcAnchorWallTime), 0.65)
            let extrapolated = vlcAnchorMediaSeconds + elapsed * Double(effectiveVarispeedRate)
            let bounded = duration > 0 ? min(duration, extrapolated) : extrapolated
            let monotonic = max(vlcLastInterpolatedSeconds, bounded)
            vlcLastInterpolatedSeconds = monotonic
            return max(0, monotonic)
        }
        if usingEngine, let core = ringCore {
            return core.currentSeconds(latencyCompensationSeconds: currentEngineOutputLatencySeconds())
        }
        if let item = player?.currentItem {
            let t = item.currentTime().seconds
            if t.isFinite { return max(0, t) }
        }
        return effectiveAudioSeconds
    }

    private func currentLinearVolume() -> Float {
        min(1.5, max(0, userVolume * duck * sleepGain * replayGainLinear))
    }

    private func resolvedStereoWidth() -> Float {
        switch vibeMode {
        case .cinemaDolby: return 1.42
        case .vinahouse: return 1.32
        case .remix: return 1.28
        case .vintageRadio: return 0.55
        default: break
        }
        if spatialMode == .stadiumLive { return 1.34 }
        return 1.0
    }

    private func currentDSPParameters(forEngine: Bool? = nil) -> AudioDSPParameters {
        let onEngine = (forEngine ?? usingEngine)
        let engineGain = onEngine ? currentLinearVolume() : 1.0
        // -2.8 dB (0.724) headroom pre-attenuation prevents WSOLA overlap-add clipping in AVAudioUnitTimePitch at 1.1x-3.0x!
        let tpHeadroom: Float = (onEngine && (isSpokenWordMode || preservePitchForMusic) && effectiveVarispeedRate > 1.05) ? 0.724 : 1.0
        return AudioDSPParameters(
            eqGains: isSpokenWordMode ? Array(repeating: 0, count: 10) : (lastBands.count == 10 ? lastBands : Array(repeating: 0, count: 10)),
            bassBoostDB: isSpokenWordMode ? 0 : lastBass,
            spatialMode: isSpokenWordMode ? .normal : spatialMode,
            vibeMode: isSpokenWordMode ? .none : vibeMode,
            spokenPreset: isSpokenWordMode ? spokenPreset : .off,
            smartVoiceBoost: isSpokenWordMode ? spokenSmartVoiceBoost : false,
            timePitchHeadroom: tpHeadroom,
            reverbMix: effectiveReverbMix,
            outputGain: engineGain,
            ambientLayer: isSpokenWordMode ? .none : ambientLayer,
            ambientLevel: isSpokenWordMode ? 0 : ambientLevel,
            stereoWidth: isSpokenWordMode ? 1.0 : resolvedStereoWidth(),
            vocalRemovalStrength: (isSpokenWordMode || !vocalRemovalEnabled || isPlayingAIInstrumentalStem) ? 0 : vocalRemovalStrength,
            vocalRemovalPreserveBass: vocalRemovalPreserveBass,
            userPreampDB: userPreampDB,
            volumeBoost: userVolumeBoost
        )
    }

    func applyAmplifier(preampDB: Float, volumeBoost: Float) {
        let clampedPreamp = min(max(preampDB, -12), 12)
        let clampedBoost = min(max(volumeBoost, 1.0), 3.0)
        guard abs(userPreampDB - clampedPreamp) > 0.01 || abs(userVolumeBoost - clampedBoost) > 0.005 else {
            return
        }
        userPreampDB = clampedPreamp
        userVolumeBoost = clampedBoost
        syncDSPParameters()
        attachStreamingTapIfNeeded()
        applyVolume(force: true)
        #if canImport(VLCKitSPM)
        if usingVLC, let vp = vlcPlayer {
            applyVLCEQ(to: vp, bands: lastBands, bass: lastBass)
        }
        #endif
    }

    /// Seamlessly transitions an active HLS audio/radio AVPlayer stream to VLCKit when positive Audio Amplifier boost is enabled,
    /// bypassing CoreMedia's MTAudioProcessingTap HLS lockout so audio amplification actually works on HLS streams too.
    @discardableResult
    func hotSwapToVLCForHLSAmplifierIfNeeded() -> Bool {
        #if canImport(VLCKitSPM)
        guard !usingEngine, !usingVLC,
              isCurrentStreamHLS,
              (userVolumeBoost > 1.02 || userPreampDB > 0.25),
              let targetURL = originalStreamURL ?? activeStreamURL,
              !targetURL.isFileURL else {
            return false
        }
        let resumeSec = (duration > 0 && seconds > 1.0) ? seconds : 0
        clearStreamPlayerAndObservers()
        startVLC(url: targetURL, seek: resumeSec, bands: lastBands, bass: lastBass)
        return true
        #else
        return false
        #endif
    }

    func applyVocalRemoval(enabled: Bool, strength: Float? = nil, preserveBass: Bool? = nil) {
        vocalRemovalEnabled = enabled
        if let strength { vocalRemovalStrength = min(max(strength, 0), 1) }
        if let preserveBass { vocalRemovalPreserveBass = preserveBass }
        syncDSPParameters()
        attachStreamingTapIfNeeded()
    }

    func applyMusicPitchSettings(preservePitch: Bool, pitchCents: Float) {
        let clampedCents = min(max(pitchCents, -1200), 1200)
        preservePitchForMusic = preservePitch
        musicPitchCents = clampedCents
        syncDSPParameters()
        attachStreamingTapIfNeeded()
        syncActiveSpeedUnits()
    }

    /// Allocates an isolated `MeineAudioDSPProcessor` per audio session (seeded with live parameters)
    /// so two real-time audio threads (`MTAudioProcessingTap` vs `AVAudioEngine`) can NEVER race on raw ring pointers!
    private func makeFreshDSPProcessor(forEngine: Bool) -> MeineAudioDSPProcessor {
        let proc = MeineAudioDSPProcessor()
        proc.updateParameters(currentDSPParameters(forEngine: forEngine))
        return proc
    }

    private func syncDSPParameters() {
        activeDSPProcessor.updateParameters(currentDSPParameters())
    }

    /// Lazily attaches real-time `MTAudioProcessingTap` ONLY when DSP effects are actually requested
    /// (zero extra AVAsset track probes or CoreAudio tap overhead when playback is flat!).
    private func attachStreamingTapIfNeeded() {
        guard !usingEngine, !usingVLC, isAnyEffectRequested,
              tapHandle == nil, tapAttachTask == nil,
              let asset = activeURLAsset,
              let playerItem = player?.currentItem else { return }
        // CoreMedia rejects/ignores MTAudioProcessingTap on HLS `.m3u8` AVURLAssets.
        if HLSAdCleaner.isHLSURL(asset.url) || isCurrentStreamHLS {
            tapAttachStartedAt = Date().addingTimeInterval(-1.0)
            log("TAP", "Skipping MTAudioProcessingTap on HLS stream — local DSP fallback armed immediately")
            return
        }
        let gen = streamGeneration
        let proc = makeFreshDSPProcessor(forEngine: false)
        tapAttachStartedAt = Date()
        tapAttachTask = Task { [weak self] in
            let preparedTap = await StreamingAudioTapBridge.prepareAudioMix(for: asset, processor: proc)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.streamGeneration == gen, self.player?.currentItem === playerItem else { return }
                self.tapAttachTask = nil
                if let preparedTap {
                    self.activeDSPProcessor = proc
                    self.syncDSPParameters()
                    playerItem.audioMix = preparedTap.mix
                    self.tapHandle = preparedTap.handle
                    self.tapAttachStartedAt = Date()
                    self.log("TAP", "MTAudioProcessingTap lazily attached; awaiting live Float32 frames")
                } else {
                    self.log("TAP", "MTAudioProcessingTap unsupported for stream; local hot-swap armed")
                }
            }
        }
    }

    private func syncActiveSpeedUnits() {
        let r = effectiveVarispeedRate
        if usingEngine {
            if isSpokenWordMode {
                varispeed?.rate = 1.0
                varispeed?.bypass = true
                timePitch?.pitch = 0
                timePitch?.rate = r
                timePitch?.bypass = abs(r - 1.0) < 0.005
            } else if preservePitchForMusic || abs(musicPitchCents) > 1 {
                let clampedCents = min(max(musicPitchCents, -1200), 1200)
                varispeed?.rate = 1.0
                varispeed?.bypass = true
                timePitch?.rate = r
                timePitch?.pitch = clampedCents
                timePitch?.bypass = abs(r - 1.0) < 0.005 && abs(clampedCents) <= 1
            } else {
                timePitch?.rate = 1.0
                timePitch?.pitch = 0
                timePitch?.bypass = true
                varispeed?.rate = r
                varispeed?.bypass = abs(r - 1.0) < 0.005
            }
            preparingLocalDSP = false
        } else if let player {
            player.currentItem?.audioTimePitchAlgorithm = activeTimePitchAlgorithm
            if playing {
                player.rate = r
            }
        }
        #if canImport(VLCKitSPM)
        if usingVLC, let vp = vlcPlayer {
            vp.rate = r
        }
        #endif
    }

    /// Configures pitch-preserved `0.75x–3.0x` playback + Speech EQ + Noise-Gated Smart Voice Boost + Silence Trimming
    /// for spoken-word audiobooks, podcasts, ASMR, and live radio, completely isolated from Music Varispeed/8D/Automix!
    func applySpokenWordProfile(
        enabled: Bool,
        rate: Float,
        presetRaw: String,
        smartVoiceBoost: Bool,
        trimSilence: Bool
    ) {
        self.isSpokenWordMode = enabled
        self.spokenWordRate = min(max(rate, 0.75), 3.0)
        self.spokenPreset = enabled ? (SpokenWordDSPPreset(rawValue: presetRaw) ?? .off) : .off
        self.spokenSmartVoiceBoost = enabled && smartVoiceBoost
        self.spokenTrimSilence = enabled && trimSilence
        ringCore?.setTrimSilence(self.spokenTrimSilence)

        syncDSPParameters()
        attachStreamingTapIfNeeded()
        syncActiveSpeedUnits()
    }

    func applyAudioMode(
        spatial: SpatialAudioMode,
        speed: AudioSpeedPreset,
        vibe: AudioVibeMode? = nil,
        ambientLayer: AmbientBeatLayer? = nil,
        ambientLevel: Float? = nil
    ) {
        let changed = (spatial != spatialMode || speed != speedPreset || (vibe != nil && vibe != vibeMode))
        self.spatialMode = spatial
        self.speedPreset = speed
        if let vibe { self.vibeMode = vibe }
        if let ambientLayer { self.ambientLayer = ambientLayer }
        if let ambientLevel { self.ambientLevel = ambientLevel }

        if changed {
            log("DSP", "Mode -> spatial=\(spatial.rawValue), vibe=\(self.vibeMode.rawValue), speed=\(String(format: "%.2fx", effectiveVarispeedRate)), reverb=\(Int(effectiveReverbMix * 100))%")
        }

        syncDSPParameters()
        attachStreamingTapIfNeeded()
        syncActiveSpeedUnits()
    }

    func setCustomVarispeedRate(_ rate: Float) {
        customVarispeedRate = min(max(rate, 0.60), 1.55)
        syncActiveSpeedUnits()
    }

    func clearCustomVarispeedOverride() {
        customVarispeedRate = nil
        syncActiveSpeedUnits()
    }

    func snapshotPlaybackSpeed() -> PlaybackSpeedSnapshot {
        PlaybackSpeedSnapshot(
            speedPreset: speedPreset,
            customVarispeedRate: customVarispeedRate,
            spokenWordRate: spokenWordRate
        )
    }

    func forceOriginalPlaybackSpeed() {
        guard speedPreset != .normal
            || customVarispeedRate != nil
            || abs(spokenWordRate - 1.0) >= 0.005
            || abs(effectiveVarispeedRate - 1.0) >= 0.005 else { return }
        speedPreset = .normal
        customVarispeedRate = nil
        spokenWordRate = 1.0
        syncDSPParameters()
        syncActiveSpeedUnits()
    }

    func restorePlaybackSpeed(_ snapshot: PlaybackSpeedSnapshot) {
        speedPreset = snapshot.speedPreset
        customVarispeedRate = snapshot.customVarispeedRate
        spokenWordRate = min(max(snapshot.spokenWordRate, 0.75), 3.0)
        syncDSPParameters()
        syncActiveSpeedUnits()
    }

    func setCustomReverbMix(_ mix: Float) {
        customReverbMix = min(max(mix, 0), 0.78)
        syncDSPParameters()
        attachStreamingTapIfNeeded()
    }

    func clearCustomReverbOverride() {
        customReverbMix = nil
        syncDSPParameters()
    }

    func setLoopRegion(start: Double, end: Double, enabled: Bool) {
        ringCore?.setLoopRegion(start: start, end: end, enabled: enabled)
    }

    func configureDeckB(url: URL?, title: String?, gainA: Float, gainB: Float, offsetSeconds: Double) {
        activeDeckBURL = url
        activeDeckBTitle = title
        lastDeckBGainA = gainA
        lastDeckBGainB = gainB
        lastDeckBOffset = offsetSeconds
        ringCore?.configureDeckB(url: url, gainA: gainA, gainB: gainB, offsetSeconds: offsetSeconds)
    }

    func updateDeckMixGains(gainA: Float, gainB: Float) {
        lastDeckBGainA = gainA
        lastDeckBGainB = gainB
        ringCore?.updateDeckMixGains(gainA: gainA, gainB: gainB)
    }

    private func clearPendingAutomixMetadata() {
        pendingAutomixURL = nil
        pendingAutomixItemID = nil
        pendingAutomixTitle = nil
        pendingAutomixBadge = nil
        pendingAutomixSourceIDKey = nil
        pendingAutomixRMS = 0.24
        pendingAutomixPeak = 0.92
        pendingAutomixReplayGain = 1.0
    }

    func startAutomix(
        nextURL: URL,
        nextTitle: String,
        duration: Double,
        deckBOffsetSeconds: Double = 0,
        nextItemID: String? = nil,
        nextRMS: Float = 0.24,
        nextPeak: Float = 0.92,
        nextReplayGain: Float = 1.0,
        nextBadge: String? = nil,
        nextSourceIDKey: String? = nil,
        showBanner: Bool = true
    ) {
        let clampedTargetRG = min(max(nextReplayGain, 0.35), 2.2)
        if usingEngine, let core = ringCore, nextURL.isFileURL {
            cancelCrossfadePlayer()
            let currentRG = lastReplayGain ? max(replayGainLinear, 0.25) : 1.0
            let relGainB: Float = lastReplayGain ? min(max(clampedTargetRG / currentRG, 0.35), 2.2) : 1.0
            pendingAutomixURL = nextURL
            pendingAutomixItemID = nextItemID
            pendingAutomixTitle = nextTitle
            pendingAutomixBadge = nextBadge
            pendingAutomixSourceIDKey = nextSourceIDKey
            pendingAutomixRMS = nextRMS
            pendingAutomixPeak = nextPeak
            pendingAutomixReplayGain = clampedTargetRG
            isAutomixing = true
            automixNextTitle = showBanner ? nextTitle : nil
            core.beginAutomix(
                nextURL: nextURL,
                durationSeconds: duration,
                deckBOffsetSeconds: deckBOffsetSeconds,
                deckBGain: relGainB
            )
            log("AUTOMIX", "S-curve equal-power + 160Hz bass-swap into '\(nextTitle)' over \(String(format: "%.2f", duration))s (offset=\(String(format: "%.2f", deckBOffsetSeconds))s gainB=\(String(format: "%.2f", relGainB)))")
        } else if !usingEngine, !usingVLC, player != nil {
            let currentRG = lastReplayGain ? max(replayGainLinear, 0.25) : 1.0
            let relGainB: Float = lastReplayGain ? min(max(clampedTargetRG / currentRG, 0.35), 2.2) : 1.0
            pendingAutomixRMS = nextRMS
            pendingAutomixPeak = nextPeak
            pendingAutomixReplayGain = clampedTargetRG
            startAVPlayerCrossfade(
                url: nextURL,
                itemID: nextItemID,
                title: nextTitle,
                badge: nextBadge,
                sourceIDKey: nextSourceIDKey,
                duration: duration,
                startOffset: deckBOffsetSeconds,
                targetGainB: relGainB,
                showBanner: showBanner
            )
        }
    }

    func prepareCrossfadeNext(
        url: URL,
        itemID: String?,
        title: String,
        badge: String?,
        sourceIDKey: String?,
        startOffset: Double = 0
    ) {
        guard !usingEngine, !usingVLC, player != nil, !crossfadeActive else { return }
        if crossfadePrepared && crossfadeURL == url && crossfadeItemID == itemID {
            return
        }
        cancelCrossfadePlayer()
        let built = makeStreamingAsset(for: url, badge: badge, titleHint: title)
        let playerItem = AVPlayerItem(asset: built.asset)
        playerItem.preferredForwardBufferDuration = url.isFileURL ? 2.0 : 4.0
        playerItem.audioTimePitchAlgorithm = activeTimePitchAlgorithm
        let cf = AVPlayer(playerItem: playerItem)
        cf.volume = 0
        cf.automaticallyWaitsToMinimizeStalling = false
        let safeOffset = max(0, startOffset)
        if safeOffset > 0.05 {
            let tol = url.isFileURL ? CMTime.zero : CMTime(seconds: 0.25, preferredTimescale: 600)
            cf.seek(to: CMTime(seconds: safeOffset, preferredTimescale: 600), toleranceBefore: tol, toleranceAfter: tol)
        }
        crossfadePlayer = cf
        crossfadeAsset = built.asset
        crossfadeURL = url
        crossfadeUsesResourceLoader = built.useResourceLoader
        crossfadeItemID = itemID
        crossfadeTitle = title
        crossfadeBadge = badge
        crossfadeSourceIDKey = sourceIDKey
        crossfadeStartOffset = safeOffset
        crossfadePrepared = true
    }

    func startAVPlayerCrossfade(
        url: URL,
        itemID: String?,
        title: String,
        badge: String?,
        sourceIDKey: String?,
        duration: Double,
        startOffset: Double = 0,
        targetGainB: Float = 1.0,
        showBanner: Bool = true
    ) {
        guard !usingEngine, !usingVLC, player != nil else { return }
        if !(crossfadePrepared && crossfadeURL == url && crossfadeItemID == itemID) {
            prepareCrossfadeNext(
                url: url,
                itemID: itemID,
                title: title,
                badge: badge,
                sourceIDKey: sourceIDKey,
                startOffset: startOffset
            )
        }
        guard let cfPlayer = crossfadePlayer else { return }
        crossfadeTimer?.cancel()
        crossfadeTimer = nil
        let now = CFAbsoluteTimeGetCurrent()
        crossfadeDuration = max(0.05, duration)
        crossfadeStartedAt = now
        crossfadeWaitBeganAt = now
        crossfadeTargetGainB = min(max(targetGainB, 0.25), 1.5)
        crossfadeActive = true
        crossfadeCompletedFlag = false
        crossfadeCompletedElapsed = 0
        isAutomixing = true
        automixNextTitle = showBanner ? title : nil
        cfPlayer.volume = 0
        cfPlayer.rate = effectiveVarispeedRate

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(33), leeway: .milliseconds(8))
        timer.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.stepAVPlayerCrossfade()
            }
        }
        crossfadeTimer = timer
        timer.resume()
        log("AUTOMIX", "Dual-AVPlayer equal-power crossfade into '\(title)' over \(String(format: "%.2f", crossfadeDuration))s")
    }

    private func stepAVPlayerCrossfade() {
        guard crossfadeActive, let mainP = player, let cfP = crossfadePlayer else { return }
        if cfP.currentItem?.status == .failed {
            log("AUTOMIX", "Dual-AVPlayer incoming item failed; cancelling crossfade")
            cancelAutomix()
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        let isReady = cfP.currentItem?.status == .readyToPlay || cfP.timeControlStatus == .playing
        if !isReady && (now - crossfadeWaitBeganAt) < 0.8 {
            crossfadeStartedAt = now
            return
        }
        let elapsed = max(0.0, now - crossfadeStartedAt)
        let p = min(1.0, elapsed / max(0.05, crossfadeDuration))
        let curve = AudioRingBufferCore.automixCurve(progress: p)
        let baseVol = min(1.0, currentLinearVolume())
        mainP.volume = min(1.0, baseVol * curve.fadeA)
        cfP.volume = min(1.0, baseVol * curve.fadeB * crossfadeTargetGainB)
        if p >= 1.0 {
            promoteCrossfadePlayer()
        }
    }

    private func promoteCrossfadePlayer() {
        guard let cfP = crossfadePlayer else { return }
        let cfAsset = crossfadeAsset
        let cfURL = crossfadeURL
        let cfUsesLoader = crossfadeUsesResourceLoader
        let cfID = crossfadeItemID
        let cfTitle = crossfadeTitle
        let cfBadge = crossfadeBadge
        let cfSrc = crossfadeSourceIDKey
        let cfOffset = crossfadeStartOffset
        let cfDur = crossfadeDuration

        crossfadeTimer?.cancel()
        crossfadeTimer = nil
        crossfadePlayer = nil
        crossfadeAsset = nil
        crossfadeURL = nil
        crossfadeUsesResourceLoader = false
        crossfadeItemID = nil
        crossfadeTitle = nil
        crossfadeBadge = nil
        crossfadeSourceIDKey = nil
        crossfadeActive = false
        crossfadePrepared = false

        clearStreamPlayerAndObservers()
        streamGeneration &+= 1
        let gen = streamGeneration

        self.player = cfP
        self.activeURLAsset = cfAsset
        self.activeStreamURL = cfURL
        self.originalStreamURL = cfURL
        self.deferredSourceURL = nil
        self.remainingMirrors = []
        self.didAttemptDeferredRefresh = false
        self.didAttemptSourceRefresh = false
        self.didAttemptDriveAltEndpoint = false
        if let cfID { self.loadedItemID = cfID }
        if let cfTitle { self.lastTitle = cfTitle }
        self.lastBadge = cfBadge
        if let cfSrc { self.lastSourceIDKey = cfSrc }
        self.usingEngine = false
        self.usingVLC = false
        self.userVolume = 1.0
        self.fading = false
        self.measuredRMS = pendingAutomixRMS
        self.measuredPeak = pendingAutomixPeak
        self.replayGainLinear = lastReplayGain ? pendingAutomixReplayGain : 1.0
        self.lastAppliedVolume = -1

        let curT = cfP.currentTime().seconds
        let elapsedSec = (curT.isFinite && curT >= 0) ? curT : (cfOffset + cfDur)
        self.seconds = elapsedSec
        self.effectiveAudioSeconds = elapsedSec
        self.playing = true
        self.isBuffering = false
        self.hasActiveSession = true
        if let d = cfP.currentItem?.duration.seconds, d.isFinite, d > 0 {
            self.duration = d
        }
        cfP.automaticallyWaitsToMinimizeStalling = !(cfURL?.isFileURL == true)
        if let cfURL, let cfItem = cfP.currentItem {
            observeEnd(cfP, streamURL: cfURL, generation: gen)
            attachPlayerObservers(to: cfP, item: cfItem, url: cfURL, generation: gen, useResourceLoader: cfUsesLoader, seek: 0)
        }
        if isAnyEffectRequested {
            attachStreamingTapIfNeeded()
        }
        Task { await loadDuration(cfP, generation: gen) }
        applyVolume(force: true)
        crossfadeCompletedElapsed = elapsedSec
        crossfadeCompletedFlag = true
        log("AUTOMIX", "Promoted dual-AVPlayer seamlessly at \(String(format: "%.2f", elapsedSec))s")
    }

    private func cancelCrossfadePlayer() {
        crossfadeTimer?.cancel()
        crossfadeTimer = nil
        crossfadePlayer?.pause()
        crossfadePlayer?.replaceCurrentItem(with: nil)
        crossfadePlayer = nil
        crossfadeAsset?.cancelLoading()
        crossfadeAsset = nil
        crossfadeURL = nil
        crossfadeUsesResourceLoader = false
        crossfadeItemID = nil
        crossfadeTitle = nil
        crossfadeBadge = nil
        crossfadeSourceIDKey = nil
        let wasActive = crossfadeActive
        crossfadeActive = false
        crossfadePrepared = false
        crossfadeCompletedFlag = false
        crossfadeCompletedElapsed = 0
        if wasActive && !usingEngine, let player {
            player.volume = min(1.0, currentLinearVolume())
        }
    }

    func cancelAutomix() {
        isAutomixing = false
        automixNextTitle = nil
        clearPendingAutomixMetadata()
        ringCore?.cancelAutomix()
        cancelCrossfadePlayer()
    }

    /// Reconciles UI Automix banner state if Deck B failed to decode or aborted on the worker queue.
    func syncAutomixState() {
        guard isAutomixing else { return }
        if usingEngine {
            if !(ringCore?.hasActiveAutomix() ?? false) {
                isAutomixing = false
                automixNextTitle = nil
                clearPendingAutomixMetadata()
            }
        } else if !crossfadeActive && !crossfadeCompletedFlag {
            isAutomixing = false
            automixNextTitle = nil
        }
    }

    func consumeAutomixCompleted() -> (completed: Bool, elapsedSeconds: Double, promoted: Bool) {
        if crossfadeCompletedFlag {
            let elapsed = crossfadeCompletedElapsed
            crossfadeCompletedFlag = false
            crossfadeCompletedElapsed = 0
            isAutomixing = false
            automixNextTitle = nil
            clearPendingAutomixMetadata()
            return (true, elapsed, true)
        }
        guard usingEngine, let core = ringCore else { return (false, 0, false) }
        let res = core.consumeAutomixCompleted()
        if res.completed {
            isAutomixing = false
            automixNextTitle = nil
            if res.promoted {
                if let nextURL = pendingAutomixURL { currentLocalEngineURL = nextURL }
                if let nextID = pendingAutomixItemID { loadedItemID = nextID }
                if let nextTitle = pendingAutomixTitle { lastTitle = nextTitle }
                lastBadge = pendingAutomixBadge
                if let nextSrc = pendingAutomixSourceIDKey { lastSourceIDKey = nextSrc }
                measuredRMS = pendingAutomixRMS
                measuredPeak = pendingAutomixPeak
                replayGainLinear = lastReplayGain ? pendingAutomixReplayGain : 1.0
                duration = core.effectiveDuration()
                seconds = res.elapsedSeconds
                effectiveAudioSeconds = res.elapsedSeconds
                playing = true
                isBuffering = false
                userVolume = 1.0
                fading = false
                lastAppliedVolume = -1
                syncDSPParameters()
                applyVolume(force: true)
                log("AUTOMIX", "Promoted Deck B in-place (elapsed \(String(format: "%.2f", res.elapsedSeconds))s dur=\(String(format: "%.1f", duration))s)")
            } else {
                log("AUTOMIX", "Completed seamless transition without in-place promote (elapsed \(String(format: "%.2f", res.elapsedSeconds))s)")
            }
            clearPendingAutomixMetadata()
        }
        return res
    }

    /// Ensures local RingBuffer engine is active for Studio Loop / Deck B features (prefills off MainActor).
    func ensureLocalStudioEngine(localURL: URL, originalItem: CatalogItem) async {
        guard !usingEngine else { return }
        await hotSwapToLocalRingEngineAsync(localURL: localURL)
    }

    /// Seamlessly hot-swaps a remote AVPlayer stream into local RingBuffer AVAudioEngine ONLY when tap didn't fire.
    func upgradeToLocalDSPIfNeeded(localURL: URL, originalItem: CatalogItem) async {
        guard requiresLocalEngineFallback else {
            preparingLocalDSP = false
            return
        }
        await hotSwapToLocalRingEngineAsync(localURL: localURL)
    }

    private func hotSwapToLocalRingEngineAsync(localURL: URL) async {
        guard !usingEngine, !usingVLC else {
            preparingLocalDSP = false
            return
        }
        let gen = streamGeneration
        fallbackAttemptedStreamGen = gen
        let livePos = currentLiveSeconds(at: Date())
        let rgEnabled = lastReplayGain
        let proc = makeFreshDSPProcessor(forEngine: true)
        let rate = effectiveVarispeedRate

        do {
            // Prepare & prefill AVAudioFile + RingBuffer completely OFF MainActor (engine.start() deferred until commit!).
            // Omit AVAudioSession.setPreferredSampleRate during hot-swap while AVPlayer is actively playing to avoid audible glitches.
            let prepared = try await prepareRingEngineAsync(
                url: localURL,
                seek: livePos,
                replayGain: rgEnabled,
                processor: proc,
                rate: rate,
                updatePreferredSampleRate: false
            )
            guard !Task.isCancelled, self.streamGeneration == gen, !self.usingEngine else {
                prepared.core.close()
                return
            }
            var seekPos = currentLiveSeconds(at: Date())
            if abs(seekPos - livePos) > 0.18 {
                prepared.core.seek(to: seekPos)
                for _ in 0..<8 {
                    if prepared.core.hasBufferedFrames(2048) { break }
                    try? await Task.compatSleep(milliseconds: 10)
                }
                guard !Task.isCancelled, self.streamGeneration == gen, !self.usingEngine else {
                    prepared.core.close()
                    return
                }
            } else {
                seekPos = livePos
            }
            let stillPlaying = playing
            log("HOTSWAP", "Upgraded to local RingBuffer AVAudioEngine at \(String(format: "%.2f", seekPos))s (playing=\(stillPlaying))")
            let fallbackURL = activeStreamURL ?? originalStreamURL
            streamGeneration &+= 1
            cancelCrossfadePlayer()
            clearStreamPlayerAndObservers()
            do {
                try commitPreparedRingEngine(prepared, url: localURL, seek: seekPos, autoPlay: stillPlaying)
            } catch {
                prepared.core.close()
                preparingLocalDSP = false
                log("HOTSWAP_ERR", "RingEngine start failed during hot-swap: \(error.localizedDescription)")
                if let fallbackURL {
                    startFastStreaming(url: fallbackURL, badge: lastBadge, seek: seekPos)
                }
            }
        } catch {
            preparingLocalDSP = false
            log("HOTSWAP_ERR", "Local ring engine hot-swap failed (keeping AVPlayer): \(error.localizedDescription)")
        }
    }

    private func handleAudioPolicy(_ policy: String?) {
        log("POLICY", "AudioSession policy -> \(policy ?? "nil")")
        switch policy {
        case "videoExclusive", "ttsSolo":
            pause()
        case "ttsDuckedMusic":
            setDuck(0.2)
        case "music":
            setDuck(1.0)
        default:
            break
        }
    }

    private func handleAudioSessionInterruption(typeRaw: UInt?, optionsRaw: UInt) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        switch type {
        case .began:
            log("INTERRUPTION", "Began (wasPlaying=\(playing))")
            wasPlayingBeforeInterruption = playing
            if playing { pause() }
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            let shouldResume = options.contains(.shouldResume) && wasPlayingBeforeInterruption
            log("INTERRUPTION", "Ended (shouldResume=\(shouldResume))")
            wasPlayingBeforeInterruption = false
            if shouldResume { resume() }
        @unknown default:
            break
        }
    }

    private func observeEngineConfigurationChange(_ audioEngine: AVAudioEngine, generation gen: UInt64) {
        if let configChangeObserver { NotificationCenter.default.removeObserver(configChangeObserver) }
        configChangeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.engineGeneration == gen else { return }
                self.handleEngineConfigurationChange()
            }
        }
    }

    private func handleEngineConfigurationChange() {
        refreshOutputLatencyCache()
        guard usingEngine, engine != nil else { return }
        let shouldResume = playing
        let livePos = currentLiveSeconds(at: Date())
        log("ROUTE", "AVAudioEngineConfigurationChange at \(String(format: "%.2f", livePos))s (wasPlaying=\(shouldResume))")
        if shouldResume {
            if ensureEngineRunning() {
                ringCore?.setPlaying(true)
            } else if let url = currentLocalEngineURL {
                // Hardware route change invalidated node connections; cleanly rebuild graph at livePos!
                rebuildRingEngineAfterRouteChange(url: url, seek: livePos, autoPlay: true)
            } else {
                ringCore?.setPlaying(false)
                playing = false
            }
        }
    }

    private func rebuildRingEngineAfterRouteChange(url: URL, seek: Double, autoPlay: Bool) {
        let gen = engineGeneration
        let rgEnabled = lastReplayGain
        let proc = makeFreshDSPProcessor(forEngine: true)
        let rate = effectiveVarispeedRate
        localEngineStartTask?.cancel()
        localEngineStartTask = Task { [weak self] in
            guard let self else { return }
            do {
                let prepared = try await prepareRingEngineAsync(
                    url: url,
                    seek: seek,
                    replayGain: rgEnabled,
                    processor: proc,
                    rate: rate
                )
                guard !Task.isCancelled, self.engineGeneration == gen else {
                    prepared.core.close()
                    return
                }
                try self.commitPreparedRingEngine(prepared, url: url, seek: seek, autoPlay: autoPlay)
                if let bURL = self.activeDeckBURL {
                    self.ringCore?.configureDeckB(
                        url: bURL,
                        gainA: self.lastDeckBGainA,
                        gainB: self.lastDeckBGainB,
                        offsetSeconds: self.lastDeckBOffset
                    )
                }
            } catch {
                self.log("ROUTE_ERR", "Engine rebuild after route change failed: \(error.localizedDescription)")
                self.playing = false
            }
        }
    }

    private func ensureEngineRunning() -> Bool {
        guard let engine else { return false }
        if engine.isRunning { return true }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            refreshOutputLatencyCache()
            engine.prepare()
            try engine.start()
            log("ENGINE", "AVAudioEngine restarted cleanly")
            return true
        } catch {
            log("ENGINE_ERR", "AVAudioEngine restart failed: \(error.localizedDescription)")
            return false
        }
    }

    /// Seamlessly replaces active playback with an offline AI-separated stem (e.g. HT-Demucs instrumental WAV)
    /// while preserving playback position, queue identity, and active EQ/Spatial/Speed DSP.
    func swapToSeparatedLocalStem(url: URL) async throws {
        let gen = streamGeneration
        let engGen = engineGeneration
        let livePos = currentLiveSeconds(at: Date())
        let rgEnabled = lastReplayGain
        let proc = makeFreshDSPProcessor(forEngine: true)
        let rate = effectiveVarispeedRate
        let prepared = try await prepareRingEngineAsync(
            url: url,
            seek: livePos,
            replayGain: rgEnabled,
            processor: proc,
            rate: rate,
            updatePreferredSampleRate: false
        )
        guard !Task.isCancelled, self.streamGeneration == gen, self.engineGeneration == engGen else {
            prepared.core.close()
            throw CancellationError()
        }
        let seekPos = currentLiveSeconds(at: Date())
        if abs(seekPos - livePos) > 0.18 {
            prepared.core.seek(to: seekPos)
        }
        let wasPlaying = playing
        streamGeneration &+= 1
        cancelCrossfadePlayer()
        clearStreamPlayerAndObservers()
        try commitPreparedRingEngine(prepared, url: url, seek: seekPos, autoPlay: wasPlaying)
        log("AI_STEM", "Swapped to AI separated stem \(url.lastPathComponent) at \(String(format: "%.2f", seekPos))s")
    }

    func play(
        item: CatalogItem,
        seek: Double,
        bands: [Float],
        bass: Float,
        replayGain: Bool,
        sourceIDKey: String? = nil,
        alreadyResolved: Bool = false,
        deferredOriginURL: URL? = nil,
        installedMusicUpstreams: [UpstreamDescriptor]? = nil,
        hud: (String) -> Void
    ) {
        let preserveKey: String? = alreadyResolved
            ? item.streamURL.flatMap(MediaLocator.url).map { CloudMediaChunkBuffer.canonicalKey(for: $0) }
            : nil
        stop(preservingStreamKey: preserveKey)
        if let installedMusicUpstreams {
            self.lastInstalledMusicUpstreams = installedMusicUpstreams
        }
        self.lastPlaybackErrorMessage = nil
        self.isPlayingAIInstrumentalStem = false
        self.didAttemptDeferredRefresh = false
        self.didAttemptSourceRefresh = false
        self.didAttemptDriveAltEndpoint = false
        self.loadedItemID = item.id
        self.hasActiveSession = true
        self.duck = 1.0
        self.sleepGain = 1.0
        self.userVolume = 1.0
        self.fading = false
        self.seconds = seek
        self.effectiveAudioSeconds = seek
        if let knownDur = item.duration, knownDur.isFinite, knownDur > 0.5 {
            self.duration = knownDur
        }
        self.lastBands = bands.count == 10 ? bands : Array(repeating: 0, count: 10)
        self.lastBass = bass
        self.lastReplayGain = replayGain
        self.lastBadge = item.badge
        self.lastTitle = item.title
        self.lastSourceIDKey = sourceIDKey
        self.lastSeek = seek
        self.lastAppliedVolume = -1
        self.remainingMirrors = item.mirrors.compactMap(MediaLocator.url)
        self.measuredRMS = 0.24
        self.measuredPeak = 0.92
        self.replayGainLinear = replayGain ? ReplayGainDSP.linearGain(rms: measuredRMS, peak: measuredPeak) : 1.0
        self.activeDSPProcessor = makeFreshDSPProcessor(forEngine: false)

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        refreshOutputLatencyCache()

        let url = item.streamURL.flatMap(MediaLocator.url)
        self.originalStreamURL = url
        self.deferredSourceURL = deferredOriginURL ?? url.flatMap { CloudDriveResolver.isDeferredCloudURL($0) ? $0 : nil }
        log("PLAY", "Start '\(item.title)' seek=\(String(format: "%.1f", seek))s scheme=\(url?.scheme ?? "none")")

        if let url,
           !url.isFileURL,
           (CloudDriveResolver.isDeferredCloudURL(url) || (!alreadyResolved && DrivePublicResolver.isGoogleDriveDownloadURL(url))) {
            let gen = streamGeneration
            let targetItemID = item.id
            let targetTitle = item.title
            let targetBadge = item.badge
            let srcKey = sourceIDKey
            let bandsCopy = self.lastBands
            let bassCopy = self.lastBass
            self.isBuffering = true
            self.playing = true
            PlaybackBandwidthGate.setActive(true)
            deferredResolveTask = Task { @MainActor [weak self] in
                guard let self else { return }
                var resolvedURL = url
                if CloudDriveResolver.isDeferredCloudURL(resolvedURL) {
                    let res = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(resolvedURL, sourceIDKey: srcKey)
                    guard !Task.isCancelled, self.streamGeneration == gen, self.loadedItemID == targetItemID else { return }
                    if let err = res.errorMessage {
                        PlaybackBandwidthGate.setActive(false)
                        self.isBuffering = false
                        self.playing = false
                        self.lastPlaybackErrorMessage = err
                        self.log("STREAM_ERR", err)
                        self.onHUDMessage?(err)
                        return
                    }
                    resolvedURL = res.url
                }
                if DrivePublicResolver.isGoogleDriveDownloadURL(resolvedURL) {
                    let driveRes = await DrivePublicResolver.resolveDirectPlayableURL(
                        for: resolvedURL,
                        filenameHint: targetTitle,
                        badgeHint: targetBadge,
                        playIntent: true,
                        profile: .audio
                    )
                    guard !Task.isCancelled, self.streamGeneration == gen, self.loadedItemID == targetItemID else { return }
                    if let err = driveRes.errorMessage {
                        PlaybackBandwidthGate.setActive(false)
                        self.isBuffering = false
                        self.playing = false
                        self.lastPlaybackErrorMessage = err
                        self.log("STREAM_ERR", err)
                        self.onHUDMessage?(err)
                        return
                    }
                    resolvedURL = driveRes.url
                }
                self.originalStreamURL = resolvedURL
                #if canImport(VLCKitSPM)
                let hlsNeedsVLCAmp = HLSAdCleaner.isHLSURL(resolvedURL)
                    && (self.userVolumeBoost > 1.02 || self.userPreampDB > 0.25)
                if AudioFormatSupport.requiresExtendedDecoder(badge: targetBadge, url: resolvedURL) || hlsNeedsVLCAmp {
                    var vlcURL = resolvedURL
                    let hdrs = CloudHTTPAuthRegistry.shared.headers(for: vlcURL)
                    if LocalMediaHeaderProxy.needsRelay(for: vlcURL, headers: hdrs)
                        || CloudMediaTypeSniffer.isCloudHost(vlcURL) {
                        vlcURL = await LocalMediaHeaderProxy.shared.relayedURL(
                            for: vlcURL,
                            filenameHint: targetTitle,
                            badgeHint: targetBadge,
                            isAudio: true,
                            useChunkBuffer: Self.shouldUseChunkBuffer(for: vlcURL)
                        )
                        guard !Task.isCancelled, self.streamGeneration == gen, self.loadedItemID == targetItemID else { return }
                    }
                    self.startVLC(url: vlcURL, seek: seek, bands: bandsCopy, bass: bassCopy)
                    return
                }
                #endif
                self.startFastStreaming(url: resolvedURL, badge: targetBadge, seek: seek)
            }
            return
        }

        #if canImport(VLCKitSPM)
        let directHLSNeedsVLCAmp = (url.map { HLSAdCleaner.isHLSURL($0) } ?? false)
            && (userVolumeBoost > 1.02 || userPreampDB > 0.25)
        if let url, AudioFormatSupport.requiresExtendedDecoder(badge: item.badge, url: url) || directHLSNeedsVLCAmp {
            let hdrs = CloudHTTPAuthRegistry.shared.headers(for: url)
            if !url.isFileURL && (LocalMediaHeaderProxy.needsRelay(for: url, headers: hdrs) || CloudMediaTypeSniffer.isCloudHost(url)) {
                let gen = streamGeneration
                let targetItemID = item.id
                let targetTitle = item.title
                let targetBadge = item.badge
                let bandsCopy = self.lastBands
                let bassCopy = self.lastBass
                self.isBuffering = true
                self.playing = true
                PlaybackBandwidthGate.setActive(true)
                deferredResolveTask = Task { @MainActor [weak self] in
                    let relayed = await LocalMediaHeaderProxy.shared.relayedURL(
                        for: url,
                        filenameHint: targetTitle,
                        badgeHint: targetBadge,
                        isAudio: true,
                        useChunkBuffer: Self.shouldUseChunkBuffer(for: url)
                    )
                    guard let self, !Task.isCancelled, self.streamGeneration == gen, self.loadedItemID == targetItemID else { return }
                    self.startVLC(url: relayed, seek: seek, bands: bandsCopy, bass: bassCopy)
                }
                return
            }
            startVLC(url: url, seek: seek, bands: bands, bass: bass)
            return
        }
        #endif

        if let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            startFastStreaming(url: url, badge: item.badge, seek: seek)
            return
        }

        let isSampleDemo = item.id.hasPrefix("sample.") || item.id.hasPrefix("demo.")
        guard (url?.isFileURL == true) || isSampleDemo else {
            isBuffering = false
            playing = false
            PlaybackBandwidthGate.setActive(false)
            let msg = "Không có liên kết âm thanh hợp lệ để phát bài hát này."
            lastPlaybackErrorMessage = msg
            log("ENGINE_ERR", "No playable audio URL for item=\(item.id) raw=\(item.streamURL ?? "nil")")
            hud(msg)
            return
        }

        let gen = engineGeneration
        let proc = makeFreshDSPProcessor(forEngine: true)
        let rate = effectiveVarispeedRate
        isBuffering = true
        localEngineStartTask = Task { [weak self] in
            guard let self else { return }
            do {
                let localURL = try await self.resolveLocalOrPreviewURL(for: item)
                guard !Task.isCancelled, self.engineGeneration == gen else { return }
                if localURL.isFileURL {
                    _ = await LocalFileAccessHelper.ensureLocalReady(localURL, timeoutSeconds: 15)
                    guard !Task.isCancelled, self.engineGeneration == gen else { return }
                }
                let prepared = try await prepareRingEngineAsync(
                    url: localURL,
                    seek: seek,
                    replayGain: replayGain,
                    processor: proc,
                    rate: rate
                )
                guard !Task.isCancelled, self.engineGeneration == gen else {
                    prepared.core.close()
                    return
                }
                try self.commitPreparedRingEngine(prepared, url: localURL, seek: seek, autoPlay: true)
            } catch {
                guard !Task.isCancelled, self.engineGeneration == gen else { return }
                self.isBuffering = false
                self.log("ENGINE_ERR", "RingEngine open failed: \(error.localizedDescription)")
                #if canImport(VLCKitSPM)
                if let url {
                    self.startVLC(url: url, seek: seek, bands: bands, bass: bass)
                    return
                }
                #endif
                self.playing = false
                let msg = "Không phát được tệp âm thanh: \(error.localizedDescription)"
                self.lastPlaybackErrorMessage = msg
                self.onHUDMessage?(msg)
            }
        }
    }

    private func updateAudioDemandGate(item: AVPlayerItem, streamURL: URL) {
        guard !streamURL.isFileURL,
              activeStreamURL == streamURL,
              !usingEngine,
              !usingVLC else { return }
        let ranges = item.loadedTimeRanges
        let nowSec = item.currentTime().seconds
        guard !ranges.isEmpty, nowSec.isFinite else {
            if audioDemandPaused {
                audioDemandPaused = false
                CloudStreamResourceLoader.shared.setDemandPaused(for: streamURL, paused: false)
            }
            return
        }
        var aheadSeconds: Double = 0
        for value in ranges {
            let tr = value.timeRangeValue
            let start = tr.start.seconds
            let dur = tr.duration.seconds
            guard start.isFinite, dur.isFinite, dur > 0 else { continue }
            let end = start + dur
            if nowSec >= start - 1.0 && nowSec <= end {
                aheadSeconds = max(aheadSeconds, end - nowSec)
            }
        }
        let nextPaused: Bool
        if playing {
            if aheadSeconds >= 20.0 {
                nextPaused = true
            } else if aheadSeconds < 12.0 {
                nextPaused = false
            } else {
                nextPaused = audioDemandPaused
            }
        } else {
            if aheadSeconds >= 6.0 {
                nextPaused = true
            } else if aheadSeconds < 3.0 {
                nextPaused = false
            } else {
                nextPaused = audioDemandPaused
            }
        }
        if nextPaused != audioDemandPaused {
            audioDemandPaused = nextPaused
            CloudStreamResourceLoader.shared.setDemandPaused(for: streamURL, paused: nextPaused)
        }
    }

    private func startFastStreaming(url: URL, badge: String?, seek: Double) {
        streamGeneration &+= 1
        let gen = streamGeneration
        cancelCrossfadePlayer()
        clearStreamPlayerAndObservers()

        usingEngine = false
        usingVLC = false
        streamingTapActive = false
        tapHandle = nil
        tapAttachStartedAt = nil
        streamPlaybackStartedAt = nil
        activeStreamURL = url
        audioDemandPaused = false
        isBuffering = true
        if !url.isFileURL {
            PlaybackBandwidthGate.setActive(true)
        }
        if seek > 0 {
            pendingSeekTarget = seek
            pendingSeekDeadline = Date().addingTimeInterval(4.0)
            seconds = seek
            effectiveAudioSeconds = seek
        }
        syncDSPParameters()

        let built = makeStreamingAsset(for: url, badge: badge, titleHint: lastTitle)
        let asset = built.asset
        let useResourceLoader = built.useResourceLoader
        self.activeURLAsset = asset
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.preferredForwardBufferDuration = url.isFileURL ? 2.0 : 3.0
        playerItem.audioTimePitchAlgorithm = activeTimePitchAlgorithm

        let player = AVPlayer(playerItem: playerItem)
        // CRITICAL: Keep stall minimization ON for remote Drive/Cloud streams so AVPlayer automatically re-buffers
        // and resumes on transient jitter instead of freezing silently forever!
        player.automaticallyWaitsToMinimizeStalling = !url.isFileURL
        self.player = player
        playing = true
        applyVolume(force: true)
        observeEnd(player, streamURL: url, generation: gen)

        // Lazily attach MTAudioProcessingTap ONLY if user actually has EQ/Spatial/Vibe DSP effects active!
        if isAnyEffectRequested {
            attachStreamingTapIfNeeded()
        }

        attachPlayerObservers(to: player, item: playerItem, url: url, generation: gen, useResourceLoader: useResourceLoader, seek: seek)

        if seek <= 0 {
            // Use `rate = ...` (NOT `playImmediately`) so `automaticallyWaitsToMinimizeStalling = true` is honored!
            player.rate = effectiveVarispeedRate
        }
        Task { await loadDuration(player, generation: gen) }
    }

    private func makeStreamingAsset(for url: URL, badge: String?, titleHint: String?) -> (asset: AVURLAsset, useResourceLoader: Bool) {
        let useResourceLoader = CloudStreamResourceLoader.shouldUseResourceLoader(
            for: url,
            isLive: false,
            isHLS: HLSAdCleaner.isHLSURL(url)
        )
        if useResourceLoader {
            // Audio ALWAYS uses `meine-stream://` (`isAudio: true`, 4 MB single-lane HTTP/3 stride, NVMe cache)
            // so Lock Screen pause -> hours later -> resume NEVER breaks from a suspended loopback `NWListener`!
            let loaderURL = CloudStreamResourceLoader.resourceLoaderURL(
                for: url,
                filenameHint: titleHint,
                badgeHint: badge,
                isAudio: true
            )
            let asset = AVURLAsset(url: loaderURL, options: nil)
            asset.resourceLoader.setDelegate(
                CloudStreamResourceLoader.shared,
                queue: CloudStreamResourceLoader.shared.loaderQueue
            )
            return (asset, true)
        }
        var baseOptions: [String: Any] = [
            "AVURLAssetHTTPUserAgentKey": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        ]
        if let mime = AudioFormatSupport.mimeType(forBadge: badge, url: url) {
            baseOptions["AVURLAssetOverrideMIMETypeKey"] = mime
        }
        var collectedCookies: [HTTPCookie] = HTTPCookieStorage.shared.cookies(for: url) ?? []
        let lowerHost = (url.host ?? "").lowercased()
        if !CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(url)
            && (lowerHost.contains("google") || lowerHost.contains("googleusercontent")) {
            let driveStore = GoogleDriveAuthSession.shared.cookieStorage
            for extraStr in [url.absoluteString, "https://drive.google.com", "https://drive.usercontent.google.com"] {
                if let extraURL = URL(string: extraStr) {
                    for store in [driveStore, HTTPCookieStorage.shared] {
                        if let extraCookies = store.cookies(for: extraURL) {
                            for c in extraCookies where !collectedCookies.contains(where: {
                                $0.name == c.name && $0.domain == c.domain && $0.path == c.path
                            }) {
                                collectedCookies.append(c)
                            }
                        }
                    }
                }
            }
        }
        if !collectedCookies.isEmpty {
            baseOptions[AVURLAssetHTTPCookiesKey] = collectedCookies
        }
        let options = CloudHTTPAuthRegistry.shared.avAssetOptions(for: url, base: baseOptions)
        return (AVURLAsset(url: url, options: options), false)
    }

    private func attachPlayerObservers(
        to player: AVPlayer,
        item playerItem: AVPlayerItem,
        url: URL,
        generation gen: UInt64,
        useResourceLoader: Bool,
        seek: Double
    ) {
        if useResourceLoader && !url.isFileURL {
            loadedTimeRangesObservation = playerItem.observe(\.loadedTimeRanges, options: [.new]) { [weak self] item, _ in
                Task { @MainActor [weak self] in
                    guard let self, self.streamGeneration == gen else { return }
                    self.updateAudioDemandGate(item: item, streamURL: url)
                }
            }
        }

        statusObservation = playerItem.observe(\.status, options: [.new]) { [weak self] item, _ in
            let st = item.status
            let errDesc = item.error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, self.streamGeneration == gen else { return }
                switch st {
                case .readyToPlay:
                    self.isBuffering = false
                    self.lastPlaybackErrorMessage = nil
                    if self.streamPlaybackStartedAt == nil { self.streamPlaybackStartedAt = Date() }
                    self.log("STREAM", "AVPlayer readyToPlay")
                    let initialSeek = self.pendingSeekTarget ?? (seek > 0 ? seek : nil)
                    if let initialSeek, initialSeek > 0 {
                        self.seekRequestID &+= 1
                        let reqID = self.seekRequestID
                        self.pendingSeekTarget = initialSeek
                        self.pendingSeekDeadline = Date().addingTimeInterval(1.5)
                        self.seconds = initialSeek
                        self.effectiveAudioSeconds = initialSeek
                        let tol = url.isFileURL ? CMTime.zero : CMTime(seconds: 0.5, preferredTimescale: 600)
                        self.player?.seek(
                            to: CMTime(seconds: initialSeek, preferredTimescale: 600),
                            toleranceBefore: tol,
                            toleranceAfter: tol
                        ) { [weak self] _ in
                            Task { @MainActor [weak self] in
                                guard let self, self.streamGeneration == gen, self.seekRequestID == reqID else { return }
                                self.pendingSeekTarget = nil
                                self.pendingSeekDeadline = nil
                                if self.playing {
                                    self.player?.rate = self.effectiveVarispeedRate
                                }
                            }
                        }
                    } else if self.playing {
                        self.player?.rate = self.effectiveVarispeedRate
                    }
                case .failed:
                    self.log("STREAM_ERR", "AVPlayer failed: \(errDesc ?? "unknown")")
                    self.handleStreamFailure(failedURL: url, error: item.error, generation: gen)
                default:
                    break
                }
            }
        }
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] pl, _ in
            let st = pl.timeControlStatus
            let itemStatus = pl.currentItem?.status
            Task { @MainActor [weak self] in
                guard let self, self.streamGeneration == gen else { return }
                if !self.playing {
                    self.isBuffering = false
                    PlaybackBandwidthGate.setActive(false)
                } else if st == .playing {
                    self.isBuffering = false
                    self.lastPlaybackErrorMessage = nil
                    self.stallRecoveryTask?.cancel()
                    self.stallRecoveryTask = nil
                    PlaybackBandwidthGate.setActive(false)
                    if self.streamPlaybackStartedAt == nil { self.streamPlaybackStartedAt = Date() }
                    if !url.isFileURL, let curItem = pl.currentItem, curItem.preferredForwardBufferDuration < 11.5 {
                        curItem.preferredForwardBufferDuration = 12.0
                    }
                } else {
                    self.isBuffering = (st == .waitingToPlayAtSpecifiedRate || itemStatus == .unknown)
                }
            }
        }
    }

    private func clearStreamPlayerAndObservers() {
        tapAttachTask?.cancel()
        tapAttachTask = nil
        tapHandle = nil
        tapAttachStartedAt = nil
        stallRecoveryTask?.cancel()
        stallRecoveryTask = nil
        streamingTapActive = false
        streamPlaybackStartedAt = nil
        fallbackAttemptedStreamGen = nil
        if let active = activeStreamURL, !active.isFileURL {
            CloudStreamResourceLoader.shared.setDemandPaused(for: active, paused: false)
        }
        audioDemandPaused = false
        activeStreamURL = nil
        statusObservation?.invalidate()
        statusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        loadedTimeRangesObservation?.invalidate()
        loadedTimeRangesObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        if let stalledObserver { NotificationCenter.default.removeObserver(stalledObserver) }
        stalledObserver = nil
        if let failedEndObserver { NotificationCenter.default.removeObserver(failedEndObserver) }
        failedEndObserver = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        activeURLAsset?.cancelLoading()
        activeURLAsset = nil
    }

    private func handleStreamFailure(failedURL: URL, error: Error? = nil, generation: UInt64) {
        guard streamGeneration == generation else { return }
        // Preserve mid-track playback position BEFORE tearing down AVPlayer / VLC state
        let seekSec = self.seconds > 2 ? self.seconds : self.lastSeek
        clearStreamPlayerAndObservers()
        #if canImport(VLCKitSPM)
        if usingVLC {
            usingVLC = false
            vlcPlayer?.stop()
            vlcPlayer?.media = nil
            vlcHasSeenOpening = false
            vlcHasEverPlayed = false
            vlcLoadStartedAt = nil
        }
        #endif

        let rawOrig = CloudStreamResourceLoader.decodeOriginalURL(from: failedURL)
            ?? LocalMediaHeaderProxy.decodeUpstreamURL(from: failedURL)
            ?? failedURL
        // Extract structured cloudstream error if present
        var httpStatus: Int?
        var errorMessage: String?
        if let nsErr = error as NSError? {
            var cur: NSError? = nsErr
            var depth = 0
            while let e = cur, depth < 8 {
                depth += 1
                if e.domain == "app.meine.cloudstream" {
                    httpStatus = (e.userInfo["httpStatus"] as? Int) ?? e.code
                    errorMessage = e.localizedDescription
                    break
                }
                if httpStatus == nil, let st = e.userInfo["httpStatus"] as? Int {
                    httpStatus = st
                }
                cur = e.userInfo[NSUnderlyingErrorKey] as? NSError
            }
        }
        if httpStatus == nil, let rec = CloudMediaChunkBuffer.shared.lastTerminalError(for: rawOrig) {
            httpStatus = rec.httpStatus
            errorMessage = rec.message
        }

        // Preserve already-downloaded NVMe segments on codec/format fallback (non-HTTP error), invalidate only on HTTP/auth errors!
        if httpStatus != nil {
            CloudMediaChunkBuffer.shared.invalidate(for: rawOrig)
        } else {
            CloudMediaChunkBuffer.shared.resetSessionPreservingDisk(for: rawOrig)
        }
        LocalMediaHeaderProxy.shared.evictDriveCaches(for: rawOrig)

        let failedKey = CloudMediaChunkBuffer.canonicalKey(for: rawOrig)
        let failedHost = (rawOrig.host ?? "").lowercased()
        let failedIsOAuth = failedHost.contains("googleapis.com")
        let capturedStatus = httpStatus
        let capturedMessage = errorMessage
        let targetURL = originalStreamURL ?? rawOrig
        let bandsCopy = lastBands
        let bassCopy = lastBass
        let titleHint = lastTitle
        let badgeHint = lastBadge
        let srcKey = lastSourceIDKey
        let itemID = loadedItemID

        deferredResolveTask?.cancel()
        deferredResolveTask = Task { @MainActor [weak self] in
            guard let self else { return }

            @MainActor
            func restartStream(with resolvedURL: URL, badge: String?) async {
                self.originalStreamURL = resolvedURL
                #if canImport(VLCKitSPM)
                if AudioFormatSupport.requiresExtendedDecoder(badge: badge, url: resolvedURL) {
                    var vlcURL = resolvedURL
                    let hdrs = CloudHTTPAuthRegistry.shared.headers(for: vlcURL)
                    if LocalMediaHeaderProxy.needsRelay(for: vlcURL, headers: hdrs)
                        || CloudMediaTypeSniffer.isCloudHost(vlcURL) {
                        vlcURL = await LocalMediaHeaderProxy.shared.relayedURL(
                            for: vlcURL,
                            filenameHint: titleHint,
                            badgeHint: badge,
                            isAudio: true,
                            useChunkBuffer: Self.shouldUseChunkBuffer(for: vlcURL)
                        )
                        guard !Task.isCancelled, self.streamGeneration == generation else { return }
                    }
                    self.startVLC(url: vlcURL, seek: seekSec, bands: bandsCopy, bass: bassCopy)
                    return
                }
                #endif
                self.startFastStreaming(url: resolvedURL, badge: badge, seek: seekSec)
            }

            let isGoogleDrive = DrivePublicResolver.isGoogleDriveDownloadURL(rawOrig)
                || CloudMediaTypeSniffer.isGoogleHTTPSHost(rawOrig)
            if isGoogleDrive {
                CloudMediaChunkBuffer.shared.resetPublicDriveCookies()
            }
            if let fid = DrivePublicResolver.extractFileID(from: rawOrig) {
                await DrivePublicResolver.invalidateCachedDirectURL(for: rawOrig.absoluteString)
                await DrivePublicResolver.invalidateCachedDirectURL(for: "gdrive:\(fid)")
                guard !Task.isCancelled, self.streamGeneration == generation else { return }
            }

            // Try remaining mirrors BEFORE aborting on terminal status — skip exact same host + canonicalKey duplicates
            // while allowing host fallback (e.g. OAuth -> public Drive or uc <-> usercontent).
            var chosenMirror: URL?
            while !self.remainingMirrors.isEmpty {
                let candidate = self.remainingMirrors.removeFirst()
                let candKey = CloudMediaChunkBuffer.canonicalKey(for: candidate)
                let candHost = (candidate.host ?? "").lowercased()
                if candKey == failedKey && candHost == failedHost {
                    continue
                }
                chosenMirror = candidate
                break
            }

            if let nextMirror = chosenMirror {
                self.log("FAILOVER", "Switching to mirror \(nextMirror.host ?? "url")")
                var resolvedMirror = nextMirror
                if CloudDriveResolver.isDeferredCloudURL(resolvedMirror) {
                    let res = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(resolvedMirror, sourceIDKey: srcKey)
                    guard !Task.isCancelled, self.streamGeneration == generation else { return }
                    if res.errorMessage == nil {
                        resolvedMirror = res.url
                    }
                }
                if DrivePublicResolver.isGoogleDriveDownloadURL(resolvedMirror) {
                    let res = await DrivePublicResolver.resolveDirectPlayableURL(
                        for: resolvedMirror,
                        filenameHint: titleHint,
                        badgeHint: badgeHint,
                        playIntent: true,
                        profile: .audio
                    )
                    guard !Task.isCancelled, self.streamGeneration == generation else { return }
                    if res.errorMessage == nil {
                        resolvedMirror = res.url
                    }
                }
                await restartStream(with: resolvedMirror, badge: badgeHint)
                return
            }

            // 1-shot expired plugin music link refresh (`meine-music://track?...`)
            if !self.didAttemptDeferredRefresh,
               let deferredURL = self.deferredSourceURL,
               MeineMusicUpstreamEngine.isTrackScheme(deferredURL.absoluteString) {
                self.didAttemptDeferredRefresh = true
                self.log("FAILOVER", "Refreshing expired meine-music:// track stream")
                let preferredQ = MeineMusicQuality(rawValue: UserDefaults.standard.string(forKey: "meine.audio.preferredQuality.v1") ?? "") ?? .high320
                let installedMusic = self.installedMusicUpstreamsProvider?() ?? self.lastInstalledMusicUpstreams
                if let refreshed = await MeineMusicUpstreamEngine.resolveTrackStream(
                    trackURL: deferredURL.absoluteString,
                    preferredQuality: preferredQ,
                    installedUpstreams: installedMusic,
                    forceRefresh: true
                ), let freshURL = MediaLocator.url(for: refreshed.streamURL) {
                    guard !Task.isCancelled, self.streamGeneration == generation else { return }
                    if !refreshed.headers.isEmpty {
                        let allowHTTP = freshURL.scheme?.lowercased() == "http"
                        if let h = freshURL.host {
                            CloudHTTPAuthRegistry.shared.register(host: h, headers: refreshed.headers, allowHTTP: allowHTTP, sourceID: srcKey)
                        }
                        CloudHTTPAuthRegistry.shared.register(urlPrefix: refreshed.streamURL, headers: refreshed.headers, sourceID: srcKey)
                    }
                    await restartStream(with: freshURL, badge: refreshed.actualQuality.badge)
                    return
                }
            }

            // 1-shot deferred cloud link refresh (OneDrive/SharePoint/Dropbox/pCloud/MediaFire/Gofile/Yandex/Alist)
            if (capturedStatus == 401 || capturedStatus == 403 || capturedStatus == 410),
               !self.didAttemptDeferredRefresh,
               let deferredURL = self.deferredSourceURL ?? (CloudDriveResolver.isDeferredCloudURL(targetURL) ? targetURL : nil) {
                self.didAttemptDeferredRefresh = true
                self.log("FAILOVER", "Refreshing expired deferred cloud URL (\(deferredURL.host ?? "cloud"))")
                await CloudDriveResolver.invalidateDeferredURL(deferredURL)
                let refreshed = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(
                    deferredURL,
                    sourceIDKey: srcKey,
                    forceRefresh: true
                )
                guard !Task.isCancelled, self.streamGeneration == generation else { return }
                if refreshed.errorMessage == nil {
                    await restartStream(with: refreshed.url, badge: badgeHint)
                    return
                }
            }

            // 1-shot transparent source re-hydration for legacy pre-v5.23 expired OneDrive/SharePoint/Gofile/Yandex/Alist items
            if (capturedStatus == 401 || capturedStatus == 403 || capturedStatus == 410),
               !self.didAttemptSourceRefresh,
               !isGoogleDrive,
               let srcKey, !srcKey.isEmpty,
               let itemID,
               let refresher = self.onRefreshExpiredCloudItem {
                self.didAttemptSourceRefresh = true
                self.log("FAILOVER", "Auto-refreshing expired cloud source '\(srcKey)' for item '\(itemID)'")
                if let freshItem = await refresher(srcKey, itemID, titleHint) {
                    guard !Task.isCancelled, self.streamGeneration == generation else { return }
                    if let rawFresh = freshItem.streamURL, let freshURL = MediaLocator.url(for: rawFresh) {
                        var playableFresh = freshURL
                        if CloudDriveResolver.isDeferredCloudURL(freshURL) {
                            self.deferredSourceURL = freshURL
                            let resolved = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(
                                freshURL,
                                sourceIDKey: srcKey,
                                forceRefresh: true
                            )
                            guard !Task.isCancelled, self.streamGeneration == generation else { return }
                            if resolved.errorMessage == nil {
                                playableFresh = resolved.url
                            } else {
                                let err = resolved.errorMessage!
                                PlaybackBandwidthGate.setActive(false)
                                self.isBuffering = false
                                self.preparingLocalDSP = false
                                self.playing = false
                                self.lastPlaybackErrorMessage = err
                                self.onHUDMessage?(err)
                                return
                            }
                        }
                        if playableFresh.absoluteString != rawOrig.absoluteString {
                            await restartStream(with: playableFresh, badge: freshItem.badge ?? badgeHint)
                            return
                        }
                    }
                }
            }

            // 1-shot Google Drive alternate endpoint / signed-in session fallback
            if (capturedStatus == 401 || capturedStatus == 403 || capturedStatus == 410 || capturedStatus == 429),
               !failedIsOAuth,
               !self.didAttemptDriveAltEndpoint,
               isGoogleDrive {
                self.didAttemptDriveAltEndpoint = true
                self.log("FAILOVER", "Retrying Google Drive via alternate endpoint / signed-in session")
                let retried = await DrivePublicResolver.resolveDirectPlayableURL(
                    for: rawOrig,
                    filenameHint: titleHint,
                    badgeHint: badgeHint,
                    playIntent: true,
                    profile: .audio,
                    alternateFromURL: rawOrig
                )
                guard !Task.isCancelled, self.streamGeneration == generation else { return }
                if retried.errorMessage == nil {
                    await restartStream(with: retried.url, badge: badgeHint)
                    return
                }
            }

            if let status = capturedStatus, [401, 403, 404, 410, 429].contains(status) {
                let msg = capturedMessage ?? "Không thể tải nhạc từ nguồn đám mây (HTTP \(status))."
                self.log("FAILOVER_STOP", "HTTP \(status) terminal cloud error — skipping VLC fallback: \(msg)")
                PlaybackBandwidthGate.setActive(false)
                self.isBuffering = false
                self.preparingLocalDSP = false
                self.playing = false
                self.lastPlaybackErrorMessage = msg
                self.onHUDMessage?(msg)
                return
            }

            #if canImport(VLCKitSPM)
            self.log("FAILOVER", "Falling back to VLCKit decoder")
            var finalURL = targetURL
            if CloudDriveResolver.isDeferredCloudURL(finalURL) {
                let deferredRes = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(finalURL, sourceIDKey: srcKey)
                guard !Task.isCancelled, self.streamGeneration == generation else { return }
                if let err = deferredRes.errorMessage {
                    PlaybackBandwidthGate.setActive(false)
                    self.isBuffering = false
                    self.playing = false
                    self.lastPlaybackErrorMessage = err
                    self.onHUDMessage?(err)
                    return
                }
                finalURL = deferredRes.url
            }
            if DrivePublicResolver.isGoogleDriveDownloadURL(finalURL) {
                await DrivePublicResolver.invalidateCachedDirectURL(for: finalURL.absoluteString)
                if let fid = DrivePublicResolver.extractFileID(from: finalURL) {
                    await DrivePublicResolver.invalidateCachedDirectURL(for: "gdrive:\(fid)")
                }
                let resolved = await DrivePublicResolver.resolveDirectPlayableURL(
                    for: finalURL,
                    filenameHint: titleHint,
                    badgeHint: badgeHint,
                    playIntent: true,
                    profile: .audio
                )
                guard !Task.isCancelled, self.streamGeneration == generation else { return }
                if let err = resolved.errorMessage {
                    PlaybackBandwidthGate.setActive(false)
                    self.isBuffering = false
                    self.playing = false
                    self.lastPlaybackErrorMessage = err
                    self.onHUDMessage?(err)
                    return
                }
                finalURL = resolved.url
            }
            let hdrs = CloudHTTPAuthRegistry.shared.headers(for: finalURL)
            if LocalMediaHeaderProxy.needsRelay(for: finalURL, headers: hdrs)
                || CloudMediaTypeSniffer.isCloudHost(finalURL) {
                finalURL = await LocalMediaHeaderProxy.shared.relayedURL(
                    for: finalURL,
                    filenameHint: titleHint,
                    badgeHint: badgeHint,
                    isAudio: true,
                    useChunkBuffer: Self.shouldUseChunkBuffer(for: finalURL)
                )
                guard !Task.isCancelled, self.streamGeneration == generation else { return }
            }
            self.startVLC(url: finalURL, seek: seekSec, bands: bandsCopy, bass: bassCopy)
            #else
            let fallbackMsg = capturedMessage ?? "Không thể phát bài hát này từ nguồn đám mây."
            PlaybackBandwidthGate.setActive(false)
            self.isBuffering = false
            self.preparingLocalDSP = false
            self.playing = false
            self.lastPlaybackErrorMessage = fallbackMsg
            self.onHUDMessage?(fallbackMsg)
            #endif
        }
    }

    #if canImport(VLCKitSPM)
    private func installVLCStateObserver(for vp: VLCMediaPlayer) {
        if let vlcStateObserver { NotificationCenter.default.removeObserver(vlcStateObserver) }
        vlcStateObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("VLCMediaPlayerStateChanged"),
            object: vp,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleVLCStateChanged()
            }
        }
    }

    private func handleVLCStateChanged() {
        guard usingVLC, let vp = vlcPlayer else { return }
        let st = vp.state
        switch st {
        case .opening:
            vlcHasSeenOpening = true
        case .playing:
            vlcHasEverPlayed = true
            isBuffering = false
            lastPlaybackErrorMessage = nil
            PlaybackBandwidthGate.setActive(false)
        case .error:
            log("VLC_ERR", "VLCKit entered error state")
            if let rawOrig = originalStreamURL,
               let rec = CloudMediaChunkBuffer.shared.lastTerminalError(for: rawOrig) {
                let isGoogleDrive = DrivePublicResolver.isGoogleDriveDownloadURL(rawOrig)
                    || CloudMediaTypeSniffer.isGoogleHTTPSHost(rawOrig)
                let canRetryDeferred = (rec.httpStatus == 401 || rec.httpStatus == 403 || rec.httpStatus == 410)
                    && !didAttemptDeferredRefresh
                    && (deferredSourceURL != nil || CloudDriveResolver.isDeferredCloudURL(rawOrig))
                let canRetrySource = (rec.httpStatus == 401 || rec.httpStatus == 403 || rec.httpStatus == 410)
                    && !didAttemptSourceRefresh
                    && !isGoogleDrive
                    && lastSourceIDKey != nil
                    && loadedItemID != nil
                    && onRefreshExpiredCloudItem != nil
                let canRetryDriveAlt = (rec.httpStatus == 401 || rec.httpStatus == 403 || rec.httpStatus == 410 || rec.httpStatus == 429)
                    && !didAttemptDriveAltEndpoint
                    && isGoogleDrive
                if canRetryDeferred || canRetrySource || canRetryDriveAlt {
                    let err = NSError(
                        domain: "app.meine.cloudstream",
                        code: rec.httpStatus,
                        userInfo: [
                            NSLocalizedDescriptionKey: rec.message,
                            "httpStatus": rec.httpStatus
                        ]
                    )
                    handleStreamFailure(failedURL: rawOrig, error: err, generation: streamGeneration)
                    return
                }
                isBuffering = false
                playing = false
                PlaybackBandwidthGate.setActive(false)
                lastPlaybackErrorMessage = rec.message
                onHUDMessage?(rec.message)
                return
            }
            isBuffering = false
            playing = false
            PlaybackBandwidthGate.setActive(false)
            let msg = "Không thể giải mã bài hát này từ nguồn đám mây."
            lastPlaybackErrorMessage = msg
            onHUDMessage?(msg)
        case .stopping, .stopped:
            if playing {
                let elapsed = vlcLoadStartedAt.map { Date().timeIntervalSince($0) } ?? 99
                let allowStop = vlcHasEverPlayed || (vlcHasSeenOpening && elapsed > 2.5) || elapsed > 6.0
                if allowStop {
                    isBuffering = false
                    playing = false
                    PlaybackBandwidthGate.setActive(false)
                    if seconds > 1 {
                        shouldAdvance = true
                        onTrackDidFinish?()
                    }
                }
            }
        default:
            break
        }
    }

    private func startVLC(url: URL, seek: Double, bands: [Float], bass: Float) {
        // Reuse ONE persistent VLCMediaPlayer across the app lifetime — NEVER nil/dealloc on track switch!
        let vp: VLCMediaPlayer
        if let existing = vlcPlayer {
            existing.stop()
            existing.media = nil
            vp = existing
        } else {
            let created = VLCMediaPlayer()
            self.vlcPlayer = created
            installVLCStateObserver(for: created)
            vp = created
        }
        vlcHasSeenOpening = false
        vlcHasEverPlayed = false
        vlcLoadStartedAt = Date()
        let startPos = max(0, seek)
        vlcAnchorMediaSeconds = startPos
        vlcAnchorWallTime = CFAbsoluteTimeGetCurrent()
        vlcLastReportedRawMs = -1
        vlcLastInterpolatedSeconds = startPos

        let vlcResolved = CloudHTTPAuthRegistry.shared.vlcMediaURLAndOptions(for: url)
        let media = VLCMedia(url: vlcResolved.url)
        for opt in vlcResolved.options { media?.addOption(opt) }
        let isChunkBufferedLocal = (vlcResolved.url.host == "127.0.0.1" && (vlcResolved.url.query?.contains("cb=1") ?? false))
        media?.addOption(isChunkBufferedLocal ? ":network-caching=1500" : ":network-caching=1200")
        media?.addOption(":file-caching=600")
        media?.addOption(":http-reconnect")
        vp.media = media
        applyVLCEQ(to: vp, bands: bands, bass: bass)
        self.usingVLC = true
        self.usingEngine = false
        self.streamingTapActive = false
        self.isBuffering = true
        self.preparingLocalDSP = false
        self.playing = true
        if seek > 0 {
            self.pendingSeekTarget = seek
            self.pendingSeekDeadline = Date().addingTimeInterval(6.0)
        }
        vp.play()
        applyVolume(force: true)
        log("VLC", "Started VLCKit playback rate=\(effectiveVarispeedRate)x")
    }

    private func applyVLCEQ(to vp: VLCMediaPlayer, bands: [Float], bass: Float) {
        let extraBoostDB: Float = userVolumeBoost > 2.0 ? Float(20.0 * log10(Double(userVolumeBoost) / 2.0)) : 0.0
        let totalPreamp = min(20, max(-20, bass * 0.5 + userPreampDB + extraBoostDB))
        let isFlat = abs(bass) < 0.05 && abs(totalPreamp) < 0.05 && bands.allSatisfy { abs($0) < 0.05 }
        if isFlat {
            if vp.equalizer != nil { vp.equalizer = nil }
            return
        }
        let vlcEQ = VLCAudioEqualizer()
        vlcEQ.preAmplification = totalPreamp
        for (i, band) in vlcEQ.bands.enumerated() where bands.indices.contains(i) {
            band.amplification = bands[i]
        }
        vp.equalizer = vlcEQ
    }
    #endif

    func toggle() {
        if playing { pause() } else { resume() }
    }

    func pause() {
        #if canImport(VLCKitSPM)
        if usingVLC {
            let frozen = currentLiveSeconds(at: Date())
            vlcAnchorMediaSeconds = frozen
            vlcAnchorWallTime = CFAbsoluteTimeGetCurrent()
            vlcLastInterpolatedSeconds = frozen
            seconds = frozen
            effectiveAudioSeconds = frozen
            vlcPlayer?.pause()
            playing = false
            return
        }
        #endif
        if usingEngine {
            let latency = currentEngineOutputLatencySeconds()
            if let core = ringCore {
                let heard = core.currentSeconds(latencyCompensationSeconds: latency)
                seconds = core.currentSeconds()
                effectiveAudioSeconds = heard
            }
            ringCore?.setPlaying(false)
        } else {
            if crossfadeActive {
                cancelAutomix()
            }
            player?.pause()
        }
        isBuffering = false
        playing = false
        if !usingEngine, let active = activeStreamURL, !active.isFileURL, let item = player?.currentItem {
            updateAudioDemandGate(item: item, streamURL: active)
        }
    }

    func resume() {
        AudioSessionCoordinator.shared.applySynchronously(.music, owner: .music)
        MediaRemoteCoordinator.shared.activate(.music)
        refreshOutputLatencyCache()
        #if canImport(VLCKitSPM)
        if usingVLC {
            let resumeAnchor = max(0, max(effectiveAudioSeconds, vlcLastInterpolatedSeconds))
            vlcAnchorMediaSeconds = resumeAnchor
            vlcAnchorWallTime = CFAbsoluteTimeGetCurrent()
            vlcLastInterpolatedSeconds = resumeAnchor
            vlcPlayer?.play()
            vlcPlayer?.rate = effectiveVarispeedRate
            playing = true
            applyVolume(force: true)
            return
        }
        #endif
        if usingEngine {
            guard ensureEngineRunning() else {
                if let url = currentLocalEngineURL {
                    rebuildRingEngineAfterRouteChange(url: url, seek: effectiveAudioSeconds, autoPlay: true)
                } else {
                    playing = false
                }
                return
            }
            if effectiveAudioSeconds > 0.05 {
                pendingSeekTarget = effectiveAudioSeconds
                pendingSeekDeadline = Date().addingTimeInterval(0.40)
            }
            ringCore?.setPlaying(true)
            playing = true
            applyVolume(force: true)
            return
        } else {
            if let active = activeStreamURL, !active.isFileURL {
                audioDemandPaused = false
                CloudStreamResourceLoader.shared.setDemandPaused(for: active, paused: false)
            }
            player?.currentItem?.audioTimePitchAlgorithm = activeTimePitchAlgorithm
            if player?.currentItem?.status == .readyToPlay || pendingSeekTarget == nil {
                player?.rate = effectiveVarispeedRate
            }
        }
        playing = true
        applyVolume(force: true)
    }

    func stop(preservingStreamKey: String? = nil) {
        streamGeneration &+= 1
        engineGeneration &+= 1
        seekRequestID &+= 1
        pendingSeekTarget = nil
        pendingSeekDeadline = nil
        wasPlayingBeforeInterruption = false
        localEngineStartTask?.cancel()
        localEngineStartTask = nil
        deferredResolveTask?.cancel()
        deferredResolveTask = nil
        if let orig = originalStreamURL, !orig.isFileURL,
           preservingStreamKey != CloudMediaChunkBuffer.canonicalKey(for: orig) {
            CloudMediaChunkBuffer.shared.cancelStream(for: orig)
            LocalMediaHeaderProxy.shared.cancelRelays(for: orig)
        }
        if let active = activeStreamURL, !active.isFileURL, active != originalStreamURL,
           preservingStreamKey != CloudMediaChunkBuffer.canonicalKey(for: active) {
            CloudMediaChunkBuffer.shared.cancelStream(for: active)
            LocalMediaHeaderProxy.shared.cancelRelays(for: active)
        }
        PlaybackBandwidthGate.setActive(false)
        lastTitle = nil
        cancelCrossfadePlayer()
        clearPendingAutomixMetadata()
        clearStreamPlayerAndObservers()
        if let configChangeObserver { NotificationCenter.default.removeObserver(configChangeObserver) }
        configChangeObserver = nil
        #if canImport(VLCKitSPM)
        // NEVER nil/deallocate `vlcPlayer` — keep persistent singleton instance alive across stops!
        vlcPlayer?.stop()
        vlcPlayer?.media = nil
        vlcHasSeenOpening = false
        vlcHasEverPlayed = false
        vlcLoadStartedAt = nil
        #endif
        vlcAnchorMediaSeconds = 0
        vlcAnchorWallTime = 0
        vlcLastReportedRawMs = -1
        vlcLastInterpolatedSeconds = 0
        // CRITICAL (P0-4): Stop & detach AVAudioEngine/sourceNode BEFORE releasing ringCore
        // so AudioRingBufferCore.deinit NEVER executes on the real-time CoreAudio render thread!
        engine?.stop()
        engine = nil
        sourceNode = nil
        timePitch = nil
        varispeed = nil
        ringCore?.close()
        ringCore = nil
        currentLocalEngineURL = nil
        activeDeckBURL = nil
        activeDeckBTitle = nil
        lastDeckBGainA = 1.0
        lastDeckBGainB = 0.0
        lastDeckBOffset = 0
        originalStreamURL = nil
        deferredSourceURL = nil
        didAttemptDeferredRefresh = false
        didAttemptSourceRefresh = false
        didAttemptDriveAltEndpoint = false
        lastPlaybackErrorMessage = nil
        loadedItemID = nil
        hasActiveSession = false
        isAutomixing = false
        automixNextTitle = nil
        userVolume = 1.0
        fading = false
        lastAppliedVolume = -1
        seconds = 0
        effectiveAudioSeconds = 0
        playing = false
        isBuffering = false
        preparingLocalDSP = false
        shouldAdvance = false
        usingEngine = false
        usingVLC = false
    }

    func seek(to value: Double) {
        let maxDur = usingEngine ? max(duration, ringCore?.effectiveDuration() ?? duration) : duration
        let target = min(max(0, value), max(maxDur - 0.05, 0))
        seekRequestID &+= 1
        let reqID = seekRequestID
        pendingSeekTarget = target
        seconds = target
        effectiveAudioSeconds = target
        lastSeek = target
        if isAutomixing || crossfadeActive {
            cancelAutomix()
        }
        #if canImport(VLCKitSPM)
        if usingVLC {
            if let orig = originalStreamURL, !orig.isFileURL {
                CloudMediaChunkBuffer.shared.notifySeekInitiated(for: orig)
            }
            vlcAnchorMediaSeconds = target
            vlcAnchorWallTime = CFAbsoluteTimeGetCurrent()
            vlcLastReportedRawMs = -1
            vlcLastInterpolatedSeconds = target
            pendingSeekDeadline = Date().addingTimeInterval(0.45)
            let ms = Int32(min(max(0, target * 1000.0), Double(Int32.max)))
            vlcPlayer?.time = VLCTime(int: ms)
            return
        }
        #endif
        if usingEngine {
            pendingSeekDeadline = Date().addingTimeInterval(0.40)
            ringCore?.seek(to: target)
        } else {
            if let active = activeStreamURL, !active.isFileURL {
                audioDemandPaused = false
                CloudStreamResourceLoader.shared.setDemandPaused(for: active, paused: false)
                CloudMediaChunkBuffer.shared.notifySeekInitiated(for: active)
            }
            if let player, player.currentItem?.status == .readyToPlay {
                pendingSeekDeadline = Date().addingTimeInterval(1.2)
                let isLocal = activeStreamURL?.isFileURL == true
                let tol: CMTime = isLocal ? .zero : CMTime(seconds: 0.5, preferredTimescale: 600)
                player.seek(
                    to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: tol,
                    toleranceAfter: tol
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.seekRequestID == reqID else { return }
                        self.pendingSeekTarget = nil
                        self.pendingSeekDeadline = nil
                    }
                }
            } else {
                // Engine or AVPlayerItem is still loading (.unknown); commitPreparedRingEngine / readyToPlay will honor pendingSeekTarget!
                pendingSeekDeadline = Date().addingTimeInterval(4.0)
            }
        }
    }

    func apply(bands: [Float], bass: Float) {
        self.lastBands = bands.count == 10 ? bands : Array(repeating: 0, count: 10)
        self.lastBass = bass
        syncDSPParameters()
        attachStreamingTapIfNeeded()
        #if canImport(VLCKitSPM)
        if usingVLC, let vp = vlcPlayer {
            applyVLCEQ(to: vp, bands: self.lastBands, bass: bass)
        }
        #endif
    }

    func setDuck(_ value: Float) {
        duck = value
        applyVolume()
    }

    func setSleepGain(_ value: Float) {
        sleepGain = value
        applyVolume()
    }

    private func setPlaybackTime(raw: Double, effective: Double, force: Bool = false) {
        let minDelta: Double = ThermalGovernor.currentTier >= .throttled ? 0.50 : 0.25
        if force || abs(raw - seconds) >= minDelta {
            seconds = raw
        }
        if force || abs(effective - effectiveAudioSeconds) >= minDelta {
            effectiveAudioSeconds = effective
        }
    }

    func tick(date: Date, crossfade: Double, replayGain: Bool) {
        self.lastReplayGain = replayGain
        self.replayGainLinear = replayGain ? ReplayGainDSP.linearGain(rms: measuredRMS, peak: measuredPeak) : 1.0

        var activePendingSeek: Double?
        if let target = pendingSeekTarget, let deadline = pendingSeekDeadline {
            if date >= deadline {
                pendingSeekTarget = nil
                pendingSeekDeadline = nil
            } else {
                activePendingSeek = target
            }
        }

        #if canImport(VLCKitSPM)
        if usingVLC, let vp = vlcPlayer {
            let st = vp.state
            if st == .opening {
                vlcHasSeenOpening = true
                if !vlcHasEverPlayed && !isBuffering { isBuffering = true }
            }
            if st == .error {
                isBuffering = false
                playing = false
                PlaybackBandwidthGate.setActive(false)
                log("VLC_ERR", "VLCKit entered error state")
                return
            }
            if st == .playing {
                vlcHasEverPlayed = true
                if isBuffering {
                    isBuffering = false
                    vlcAnchorWallTime = CFAbsoluteTimeGetCurrent()
                }
                PlaybackBandwidthGate.setActive(false)
                if abs(vp.rate - effectiveVarispeedRate) > 0.02 {
                    vp.rate = effectiveVarispeedRate
                }
                if let target = activePendingSeek, target > 0.5, vp.isSeekable {
                    let curSec = Double(vp.time.intValue) / 1000.0
                    if curSec < 0 || abs(curSec - target) > 0.8 {
                        if let up = originalStreamURL, !up.isFileURL {
                            CloudMediaChunkBuffer.shared.notifySeekInitiated(for: up)
                        }
                        let clampedMs = Int32(min(max(0, target * 1000.0), Double(Int32.max)))
                        vp.time = VLCTime(int: clampedMs)
                    }
                }
            }
            let ms = Double(vp.time.intValue)
            if let lenMs = vp.media?.length.intValue, lenMs > 0 {
                let nextDur = Double(lenMs) / 1000.0
                if abs(nextDur - duration) >= 0.2 { duration = nextDur }
            }
            if let target = activePendingSeek {
                if ms >= 0 && abs((ms / 1000.0) - target) <= 0.35 {
                    pendingSeekTarget = nil
                    pendingSeekDeadline = nil
                    let sec = ms / 1000.0
                    vlcLastReportedRawMs = ms
                    vlcAnchorMediaSeconds = sec
                    vlcAnchorWallTime = CFAbsoluteTimeGetCurrent()
                    vlcLastInterpolatedSeconds = sec
                    setPlaybackTime(raw: sec, effective: sec, force: true)
                } else {
                    setPlaybackTime(raw: target, effective: target)
                }
            } else if ms >= 0 {
                let sec = ms / 1000.0
                if abs(ms - vlcLastReportedRawMs) >= 0.5 {
                    vlcLastReportedRawMs = ms
                    vlcAnchorMediaSeconds = sec
                    vlcAnchorWallTime = CFAbsoluteTimeGetCurrent()
                    if sec < vlcLastInterpolatedSeconds - 0.45 {
                        vlcLastInterpolatedSeconds = sec
                    } else {
                        vlcLastInterpolatedSeconds = max(vlcLastInterpolatedSeconds, sec)
                    }
                }
                let liveEffective = (playing && !isBuffering) ? currentLiveSeconds(at: date) : sec
                setPlaybackTime(raw: sec, effective: liveEffective)
            }
            if (st == .stopped || st == .stopping) && playing {
                let elapsed = vlcLoadStartedAt.map { date.timeIntervalSince($0) } ?? 99
                let allowStop = vlcHasEverPlayed || (vlcHasSeenOpening && elapsed > 2.5) || elapsed > 6.0
                if allowStop {
                    isBuffering = false
                    playing = false
                    PlaybackBandwidthGate.setActive(false)
                    if seconds > 1 {
                        shouldAdvance = true
                        onTrackDidFinish?()
                    }
                }
            }
            applyVolume()
            return
        }
        #endif

        if usingEngine, let core = ringCore {
            let effDur = core.effectiveDuration()
            if effDur > duration {
                duration = effDur
            }
            if playing {
                let rawSec = core.currentSeconds()
                let heardSec = core.currentSeconds(latencyCompensationSeconds: currentEngineOutputLatencySeconds())
                if let target = activePendingSeek {
                    if heardSec >= target - 0.02 {
                        pendingSeekTarget = nil
                        pendingSeekDeadline = nil
                        setPlaybackTime(raw: rawSec, effective: heardSec, force: true)
                    } else {
                        setPlaybackTime(raw: target, effective: target)
                    }
                } else {
                    setPlaybackTime(raw: rawSec, effective: heardSec)
                }
            } else if let target = activePendingSeek {
                pendingSeekTarget = nil
                pendingSeekDeadline = nil
                setPlaybackTime(raw: target, effective: target, force: true)
            }
            let remaining = duration - seconds
            if playing, crossfade > 0.1, !isAutomixing, !crossfadeActive, remaining < crossfade, remaining > 0 {
                userVolume = max(0.08, Float(remaining / max(crossfade, 0.5)))
                fading = true
            } else if fading {
                userVolume = 1
                fading = false
            }
            applyVolume()
            if core.consumeDidFinish() {
                shouldAdvance = true
                playing = false
                onTrackDidFinish?()
            }
        } else if let item = player?.currentItem {
            // Confirm verified live tap execution from real Float32 render callback!
            if !streamingTapActive, let h = tapHandle, h.hasProcessedAudio {
                streamingTapActive = true
                preparingLocalDSP = false
                log("TAP", "Verified live Float32 audio frames flowing through MTAudioProcessingTap!")
            }
            let length = item.duration.seconds
            if length.isFinite, length > 0, abs(length - duration) >= 0.2 { duration = length }
            if let target = activePendingSeek {
                setPlaybackTime(raw: target, effective: target)
            } else {
                let current = item.currentTime().seconds
                if current.isFinite {
                    let clamped = max(0, current)
                    setPlaybackTime(raw: clamped, effective: clamped)
                }
            }
            let remaining = duration - seconds
            if playing, crossfade > 0.1, !isAutomixing, !crossfadeActive, remaining < crossfade, remaining > 0 {
                userVolume = max(0.05, Float(remaining / max(crossfade, 0.5)))
                fading = true
            } else if fading, (isAutomixing || crossfadeActive || crossfade <= 0.1 || remaining >= crossfade) {
                userVolume = 1
                fading = false
            }
            applyVolume()
        }
    }

    // MARK: - Off-MainActor Ring-Buffer AVAudioSourceNode Graph Builder

    private struct PreparedRingEngine: @unchecked Sendable {
        let core: AudioRingBufferCore
        let processor: MeineAudioDSPProcessor
        let engine: AVAudioEngine
        let sourceNode: AVAudioSourceNode
        let timePitch: AVAudioUnitTimePitch
        let varispeed: AVAudioUnitVarispeed
        let rms: Float
        let peak: Float
        let replayGainLinear: Float
    }

    /// Prepares `AVAudioFile` + RingBuffer + `AVAudioEngine` graph off-MainActor WITHOUT starting CoreAudio yet;
    /// `commitPreparedRingEngine` calls `engine.start()` strictly AFTER tearing down any outgoing player/engine!
    private nonisolated func prepareRingEngineAsync(
        url: URL,
        seek: Double,
        replayGain: Bool,
        processor: MeineAudioDSPProcessor,
        rate: Float,
        updatePreferredSampleRate: Bool = true
    ) async throws -> PreparedRingEngine {
        let (spokenMode, trimSilence, keepMusicPitch, pitchCents) = await MainActor.run {
            (
                self.isSpokenWordMode,
                self.isSpokenWordMode && self.spokenTrimSilence,
                self.preservePitchForMusic,
                min(max(self.musicPitchCents, -1200), 1200)
            )
        }
        let exactAssetDur: Double? = await {
            let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            guard let cm = try? await asset.load(.duration) else { return nil }
            let sec = cm.seconds
            return (sec.isFinite && sec > 0.5) ? sec : nil
        }()
        return try await Task.detached(priority: .userInitiated) {
            let loudness = Self.measureLoudness(at: url)
            let rgLinear = replayGain ? ReplayGainDSP.linearGain(rms: loudness.rms, peak: loudness.peak) : 1.0
            let core = try AudioRingBufferCore(
                url: url,
                processor: processor,
                exactDuration: exactAssetDur,
                trimSilence: trimSilence
            )
            core.startDecodeWorker(initialSeconds: seek)

            guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: core.sampleRate, channels: 2) else {
                core.close()
                throw NSError(domain: "MeineAudio", code: -2, userInfo: [NSLocalizedDescriptionKey: "Không tạo được định dạng stereo"])
            }

            if updatePreferredSampleRate {
                let session = AVAudioSession.sharedInstance()
                if abs(session.sampleRate - core.sampleRate) > 1.0 {
                    try? session.setPreferredSampleRate(core.sampleRate)
                }
            }

            let audioEngine = AVAudioEngine()
            let srcNode = AVAudioSourceNode(format: stereoFormat) { [weak core] _, _, frameCount, audioBufferList -> OSStatus in
                guard let core else { return noErr }
                core.render(frameCount: Int(frameCount), audioBufferList: audioBufferList)
                return noErr
            }
            let pitchUnit = AVAudioUnitTimePitch()
            let speedUnit = AVAudioUnitVarispeed()
            // CRITICAL: 3.0x rate pulls up to 3x input frames per render slice -> raise maximumFramesToRender to 4096!
            srcNode.auAudioUnit.maximumFramesToRender = 4096
            pitchUnit.auAudioUnit.maximumFramesToRender = 4096
            speedUnit.auAudioUnit.maximumFramesToRender = 4096

            if spokenMode {
                pitchUnit.pitch = 0
                pitchUnit.rate = rate
                pitchUnit.bypass = abs(rate - 1.0) < 0.005
                speedUnit.rate = 1.0
                speedUnit.bypass = true
            } else if keepMusicPitch || abs(pitchCents) > 1 {
                pitchUnit.rate = rate
                pitchUnit.pitch = pitchCents
                pitchUnit.bypass = abs(rate - 1.0) < 0.005 && abs(pitchCents) <= 1
                speedUnit.rate = 1.0
                speedUnit.bypass = true
            } else {
                pitchUnit.rate = 1.0
                pitchUnit.pitch = 0
                pitchUnit.bypass = true
                speedUnit.rate = rate
                speedUnit.bypass = abs(rate - 1.0) < 0.005
            }

            audioEngine.attach(srcNode)
            audioEngine.attach(pitchUnit)
            audioEngine.attach(speedUnit)
            audioEngine.connect(srcNode, to: pitchUnit, format: stereoFormat)
            audioEngine.connect(pitchUnit, to: speedUnit, format: stereoFormat)
            audioEngine.connect(speedUnit, to: audioEngine.mainMixerNode, format: stereoFormat)
            audioEngine.prepare()

            return PreparedRingEngine(
                core: core,
                processor: processor,
                engine: audioEngine,
                sourceNode: srcNode,
                timePitch: pitchUnit,
                varispeed: speedUnit,
                rms: loudness.rms,
                peak: loudness.peak,
                replayGainLinear: rgLinear
            )
        }.value
    }

    private func commitPreparedRingEngine(_ prepared: PreparedRingEngine, url: URL, seek: Double, autoPlay: Bool) throws {
        engineGeneration &+= 1
        let gen = engineGeneration
        engine?.stop()
        engine = nil
        sourceNode = nil
        timePitch = nil
        varispeed = nil
        ringCore?.close()
        ringCore = nil

        do {
            try prepared.engine.start()
        } catch {
            prepared.core.close()
            throw error
        }

        let effDur = prepared.core.effectiveDuration()
        let effectiveSeek: Double
        if let pending = pendingSeekTarget {
            effectiveSeek = min(max(0, pending), max(effDur - 0.05, 0))
            if abs(effectiveSeek - seek) > 0.15 {
                prepared.core.seek(to: effectiveSeek)
            }
            pendingSeekTarget = autoPlay && effectiveSeek > 0.05 ? effectiveSeek : nil
            pendingSeekDeadline = autoPlay && effectiveSeek > 0.05 ? Date().addingTimeInterval(0.40) : nil
        } else {
            effectiveSeek = min(max(0, seek), max(effDur - 0.05, 0))
            if autoPlay && effectiveSeek > 0.05 {
                pendingSeekTarget = effectiveSeek
                pendingSeekDeadline = Date().addingTimeInterval(0.40)
            }
        }
        refreshOutputLatencyCache()

        self.activeDSPProcessor = prepared.processor
        self.currentLocalEngineURL = url
        self.measuredRMS = prepared.rms
        self.measuredPeak = prepared.peak
        self.replayGainLinear = prepared.replayGainLinear
        self.ringCore = prepared.core
        self.engine = prepared.engine
        self.sourceNode = prepared.sourceNode
        self.timePitch = prepared.timePitch
        self.varispeed = prepared.varispeed
        self.sampleRate = prepared.core.sampleRate
        self.duration = effDur
        self.seconds = effectiveSeek
        self.effectiveAudioSeconds = effectiveSeek
        self.usingEngine = true
        self.usingVLC = false
        self.streamingTapActive = false
        self.isBuffering = false
        self.preparingLocalDSP = false
        self.lastAppliedVolume = -1

        observeEngineConfigurationChange(prepared.engine, generation: gen)
        ringCore?.setTrimSilence(isSpokenWordMode && spokenTrimSilence)
        syncDSPParameters()
        syncActiveSpeedUnits()
        applyVolume(force: true)
        prepared.core.setPlaying(autoPlay)
        playing = autoPlay
        log("ENGINE", "RingBuffer AVAudioEngine live sr=\(Int(sampleRate))Hz dur=\(String(format: "%.1f", duration))s rate=\(String(format: "%.2fx", effectiveVarispeedRate)) spoken=\(isSpokenWordMode)")
    }

    private nonisolated static func measureLoudness(at url: URL) -> (rms: Float, peak: Float) {
        measureGatedLoudness(at: url)
    }

    private func resolveLocalOrPreviewURL(for item: CatalogItem) async throws -> URL {
        if let string = item.streamURL, let url = MediaLocator.url(for: string), url.isFileURL {
            return url
        }
        let itemID = item.id
        return try await Task.detached(priority: .userInitiated) {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let url = caches.appendingPathComponent("meine-tone-v2-\(itemID).wav")
            if !FileManager.default.fileExists(atPath: url.path) {
                try ToneSynth.writePreviewWAV(to: url)
            }
            return url
        }.value
    }

    private func fallbackPlayer(seek: Double) {
        streamGeneration &+= 1
        let gen = streamGeneration
        clearStreamPlayerAndObservers()
        usingEngine = false
        let player = AVPlayer()
        self.player = player
        player.play()
        playing = true
        duration = 30
        seconds = seek
        effectiveAudioSeconds = seek
        observeEnd(player, streamURL: nil, generation: gen)
    }

    private func observeEnd(_ player: AVPlayer, streamURL: URL?, generation gen: UInt64) {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let stalledObserver { NotificationCenter.default.removeObserver(stalledObserver) }
        if let failedEndObserver { NotificationCenter.default.removeObserver(failedEndObserver) }
        endObserver = nil
        stalledObserver = nil
        failedEndObserver = nil

        guard let item = player.currentItem else { return }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.streamGeneration == gen else { return }
                if self.crossfadeActive, self.crossfadePlayer != nil {
                    self.promoteCrossfadePlayer()
                    return
                }
                self.shouldAdvance = true
                self.playing = false
                self.onTrackDidFinish?()
            }
        }
        stalledObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.streamGeneration == gen, self.playing else { return }
                self.isBuffering = true
                self.log("STALL", "AVPlayer playback stalled — arming auto-resume & 15s recovery")
                self.stallRecoveryTask?.cancel()
                self.stallRecoveryTask = Task { @MainActor [weak self] in
                    for _ in 0..<15 {
                        try? await Task.compatSleep(seconds: 1)
                        guard let self, !Task.isCancelled, self.streamGeneration == gen else { return }
                        if !self.playing { return }
                        if self.player?.timeControlStatus == .playing {
                            self.isBuffering = false
                            return
                        }
                        if self.player?.currentItem?.isPlaybackLikelyToKeepUp == true {
                            self.player?.rate = self.effectiveVarispeedRate
                            return
                        }
                    }
                    guard let self, !Task.isCancelled, self.streamGeneration == gen, self.playing else { return }
                    if self.player?.timeControlStatus != .playing, let failURL = streamURL ?? self.originalStreamURL {
                        self.log("STALL_TIMEOUT", "Audio stalled >15s — triggering stream recovery")
                        self.lastSeek = max(self.lastSeek, self.seconds)
                        self.handleStreamFailure(failedURL: failURL, error: self.player?.currentItem?.error, generation: gen)
                    }
                }
            }
        }
        failedEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] note in
            let err = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            Task { @MainActor [weak self] in
                guard let self, self.streamGeneration == gen else { return }
                if let failURL = streamURL ?? self.originalStreamURL {
                    self.log("STREAM_ERR", "AVPlayerItemFailedToPlayToEndTime: \(err?.localizedDescription ?? "unknown")")
                    self.lastSeek = max(self.lastSeek, self.seconds)
                    self.handleStreamFailure(failedURL: failURL, error: err ?? self.player?.currentItem?.error, generation: gen)
                }
            }
        }
    }

    private func loadDuration(_ player: AVPlayer, generation gen: UInt64) async {
        guard let item = player.currentItem else { return }
        let time = try? await item.asset.load(.duration)
        let value = time?.seconds ?? 0
        if self.streamGeneration == gen, value.isFinite, value > 0 { duration = value }
    }

    private func applyVolume(force: Bool = false) {
        let value = currentLinearVolume()
        if !force && abs(value - lastAppliedVolume) < 0.002 {
            return
        }
        lastAppliedVolume = value
        #if canImport(VLCKitSPM)
        if usingVLC {
            let vlcGain = min(2.0, userVolumeBoost)
            vlcPlayer?.audio?.volume = Int32(min(200, max(0, Int((value * 100.0 * vlcGain).rounded()))))
            return
        }
        #endif
        if usingEngine {
            engine?.mainMixerNode.outputVolume = 1.0
            syncDSPParameters()
        } else if !crossfadeActive {
            let avGain: Float = (!streamingTapActive && userPreampDB < -0.1)
                ? Float(pow(10.0, Double(userPreampDB) / 20.0))
                : 1.0
            player?.volume = min(1.0, max(0.0, value * avGain))
        }
    }
}

private struct ActiveLyricGlassCardModifier: ViewModifier {
    var active: Bool
    var accent: Color

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            content.liquidGlassCard(cornerRadius: 20, border: accent.opacity(0.45))
        } else {
            content
        }
    }
}

private final class AudioBlurredBackdropCache: @unchecked Sendable {
    nonisolated static let shared = AudioBlurredBackdropCache()

    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 18
        c.totalCostLimit = 28 * 1024 * 1024
        return c
    }()

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private init() {}

    nonisolated func cached(for key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    nonisolated func blur(_ image: UIImage, radius: CGFloat, key: String) -> UIImage? {
        if let hit = cache.object(forKey: key as NSString) {
            return hit
        }
        let maxSide: CGFloat = 240
        let srcSize = image.size
        guard srcSize.width > 1, srcSize.height > 1 else { return nil }
        let scale = min(1.0, maxSide / max(srcSize.width, srcSize.height))
        let targetSize = CGSize(
            width: max(8, (srcSize.width * scale).rounded()),
            height: max(8, (srcSize.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        format.opaque = true
        let downsampled = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        guard let inputCI = CIImage(image: downsampled) else { return downsampled }
        let ciRadius = max(0.5, min(28.0, Double(radius) * 0.45))
        let clamped = inputCI.clampedToExtent()
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return downsampled }
        filter.setValue(clamped, forKey: kCIInputImageKey)
        filter.setValue(ciRadius, forKey: kCIInputRadiusKey)
        guard let outputCI = filter.outputImage?.cropped(to: inputCI.extent),
              let cg = ciContext.createCGImage(outputCI, from: inputCI.extent) else {
            return downsampled
        }
        let result = UIImage(cgImage: cg)
        let cost = Int(targetSize.width * targetSize.height * 4)
        cache.setObject(result, forKey: key as NSString, cost: cost)
        return result
    }
}

private struct AudioLiveObserverLeaf<Content: View>: View {
    let render: () -> Content

    init(@ViewBuilder render: @escaping () -> Content) {
        self.render = render
    }

    var body: some View {
        render()
    }
}

@MainActor
private final class AudioScrubState: ObservableObject {
    @Published var isScrubbing: Bool = false
    @Published var previewSeconds: Double? = nil

    func setPreview(_ value: Double?) {
        previewSeconds = value
        let active = (value != nil)
        if isScrubbing != active {
            isScrubbing = active
        }
    }
}

private final class AudioPollClockBox {
    var lastSleepTick: Date = .distantPast
    var lastSaved: Date = .distantPast
}

private struct AudioLandscapeProgressHairline: View {
    var engine: AudioPlaybackEngine
    var scrubState: AudioScrubState
    var accent: Color
    var stageInk: Color
    var sideInset: CGFloat
    var bottomPadding: CGFloat

    var body: some View {
        VStack {
            Spacer()
            GeometryReader { g in
                let dur = max(engine.duration, 1)
                let frac = min(max((scrubState.previewSeconds ?? engine.effectiveAudioSeconds) / dur, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(stageInk.opacity(0.14)).frame(height: 2.5)
                    Capsule()
                        .fill(accent)
                        .frame(width: max(4, g.size.width * CGFloat(frac)), height: 2.5)
                }
            }
            .frame(height: 3)
            .padding(.horizontal, sideInset + 8)
            .padding(.bottom, bottomPadding)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

private struct AudioLiveShaderBackdropView: View {
    enum Kind {
        case bokehOrbs
        case nebulaMist
        case prismWave
        case hollowGradient
        case auroraHalo
        case fluidMesh

        /// Five ultra-soft ambient gradient/bokeh shaders look identical at 0.5× offscreen scale (4× fewer GPU fragments),
        /// while `.auroraHalo` retains full resolution in `.nominal` and steps down to 0.5× when thermally elevated.
        func usesHalfResolutionOffscreen(tier: ThermalGovernor.Tier) -> Bool {
            self != .auroraHalo || tier >= .moderate
        }
    }

    @Environment(\.scenePhase) private var scenePhase
    var kind: Kind
    var c0: Color
    var c1: Color
    var c2: Color
    var c3: Color
    var paused: Bool

    @State private var startDate = Date()

    var body: some View {
        let tier = ThermalGovernor.shared.tier
        let shaderInterval = ThermalGovernor.shared.backdropShaderInterval
        let effectivePaused = paused || scenePhase != .active || shaderInterval == nil
        TimelineView(.animation(minimumInterval: shaderInterval ?? 1.0, paused: effectivePaused)) { ctx in
            let elapsed: Float = effectivePaused
                ? 2.4
                : Float(ctx.date.timeIntervalSince(startDate).truncatingRemainder(dividingBy: 3600.0) + 2.4)
            if kind.usesHalfResolutionOffscreen(tier: tier) {
                GeometryReader { proxy in
                    let halfW = max(proxy.size.width * 0.5, 1)
                    let halfH = max(proxy.size.height * 0.5, 1)
                    shaderSurface(elapsed: elapsed)
                        .frame(width: halfW, height: halfH)
                        .drawingGroup(opaque: true)
                        .scaleEffect(2.0, anchor: .topLeading)
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                }
            } else {
                shaderSurface(elapsed: elapsed)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func shaderSurface(elapsed: Float) -> some View {
        if #available(iOS 17.0, *) {
            Rectangle()
                .fill(Color(hex: "#05070E"))
                .visualEffect { content, proxy in
                    let w = Float(max(proxy.size.width, 1))
                    let h = Float(max(proxy.size.height, 1))
                    let shader: Shader
                    switch kind {
                    case .bokehOrbs:
                        shader = ShaderLibrary.meineBokehOrbs(.float2(w, h), .float(elapsed), .color(c0), .color(c1), .color(c2))
                    case .nebulaMist:
                        shader = ShaderLibrary.meineNebulaMist(.float2(w, h), .float(elapsed), .color(c0), .color(c1), .color(c2))
                    case .prismWave:
                        shader = ShaderLibrary.meinePrismWave(.float2(w, h), .float(elapsed), .color(c0), .color(c1), .color(c2))
                    case .hollowGradient:
                        shader = ShaderLibrary.meineHollowGradient(.float2(w, h), .float(elapsed), .color(c0), .color(c1), .color(c2))
                    case .auroraHalo:
                        shader = ShaderLibrary.meineAuroraHalo(.float2(w, h), .float(elapsed), .color(c0), .color(c1), .color(c2))
                    case .fluidMesh:
                        shader = ShaderLibrary.meineFluidMesh(.float2(w, h), .float(elapsed), .color(c0), .color(c1), .color(c2), .color(c3))
                    }
                    return content.colorEffect(shader)
                }
        } else {
            LinearGradient(
                colors: [c0.opacity(0.65), c1.opacity(0.55), c2.opacity(0.65), Color(hex: "#05070E")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

// MARK: - IMG_5168 Decomposed Lyrics Control & API Candidate Picker Subviews

private struct LyricsQuickControlTopBar: View {
    var alignment: LyricTextAlignment
    var isSearching: Bool
    var accent: Color
    var ink: Color
    var selectedInk: Color
    var chipFill: Color
    var borderColor: Color
    var onSelectAlignment: (LyricTextAlignment) -> Void
    var onSearchAllAPIs: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(LyricTextAlignment.allCases) { align in
                    let selected = alignment == align
                    Button {
                        HapticTap.selection()
                        onSelectAlignment(align)
                    } label: {
                        Image(systemName: align.symbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(selected ? selectedInk : ink)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                            .background(selected ? accent : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Căn lời \(align.title)")
                }
            }
            .padding(4)
            .background(chipFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(borderColor, lineWidth: 0.65))

            Button {
                HapticTap.light()
                onSearchAllAPIs()
            } label: {
                HStack(spacing: 6) {
                    if isSearching {
                        ProgressView().controlSize(.small).tint(selectedInk)
                    } else {
                        Image(systemName: "magnifyingglass")
                            .font(.subheadline.weight(.bold))
                    }
                    Text(isSearching ? "Đang tìm…" : "Tìm lời")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(selectedInk)
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                .background(accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isSearching)
            .accessibilityLabel("Tìm tất cả nguồn lời từ các API")
        }
    }
}

private struct LyricsSizePresetRow: View {
    var fontScale: Double
    var accent: Color
    var ink: Color
    var selectedInk: Color
    var chipFill: Color
    var borderColor: Color
    var onSelectScale: (Double) -> Void

    private static let presets: [(label: String, scale: Double)] = [
        ("Nhỏ", 0.88),
        ("Vừa", 1.00),
        ("Lớn", 1.16),
        ("Rất lớn", 1.32)
    ]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.presets, id: \.label) { preset in
                let selected = abs(fontScale - preset.scale) <= 0.06
                Button {
                    HapticTap.selection()
                    onSelectScale(preset.scale)
                } label: {
                    Text(preset.label)
                        .font(.caption.weight(selected ? .bold : .medium))
                        .foregroundStyle(selected ? selectedInk : ink)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(selected ? accent : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(chipFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(borderColor, lineWidth: 0.65))
    }
}

private struct LyricsDelayAndDeviceCard: View {
    var globalDelay: Double
    var deviceName: String
    var deviceSymbol: String
    var deviceDelay: Double
    var accent: Color
    var ink: Color
    var chipFill: Color
    var borderColor: Color
    var onStepGlobal: (Double) -> Void
    var onResetGlobal: () -> Void
    var onStepDevice: (Double) -> Void
    var onResetDevice: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            delayRow(
                icon: "clock.arrow.circlepath",
                label: "Độ trễ lời",
                value: globalDelay,
                onMinus: { onStepGlobal(-0.1) },
                onReset: onResetGlobal,
                onPlus: { onStepGlobal(0.1) }
            )
            Divider().opacity(0.4)
            delayRow(
                icon: deviceSymbol,
                label: deviceName,
                value: deviceDelay,
                onMinus: { onStepDevice(-0.1) },
                onReset: onResetDevice,
                onPlus: { onStepDevice(0.1) }
            )
        }
        .padding(12)
        .background(chipFill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(borderColor, lineWidth: 0.65))
    }

    private func delayRow(
        icon: String,
        label: String,
        value: Double,
        onMinus: @escaping () -> Void,
        onReset: @escaping () -> Void,
        onPlus: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(accent)
                .frame(width: 20)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                HapticTap.selection()
                onMinus()
            } label: {
                Image(systemName: "minus")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ink)
                    .frame(width: 32, height: 32)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)

            Button {
                HapticTap.selection()
                onReset()
            } label: {
                Text(String(format: "%+.1f s", value))
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(abs(value) >= 0.05 ? accent : ink)
                    .frame(minWidth: 52)
            }
            .buttonStyle(.plain)

            Button {
                HapticTap.selection()
                onPlus()
            } label: {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ink)
                    .frame(width: 32, height: 32)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct LyricsAPICandidatePickerCard: View {
    var options: [LyricTrackOption]
    var selectedID: String?
    var isDisabledForTrack: Bool
    var accent: Color
    var ink: Color
    var chipFill: Color
    var borderColor: Color
    var onSelectOption: (LyricTrackOption) -> Void
    var onToggleDisableForTrack: (Bool) -> Void
    var onImportFile: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Nguồn lời từ API (\(options.count))", systemImage: "text.quote")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ink)
                Spacer()
                Button {
                    HapticTap.light()
                    onImportFile()
                } label: {
                    Label("Nhập tệp", systemImage: "doc.badge.plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }

            if options.isEmpty {
                Text("Chưa có lời bài hát.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(options.enumerated()), id: \.element.id) { idx, opt in
                        let picked = opt.id == selectedID && !isDisabledForTrack
                        let optFormat = LyricFormat(rawValue: opt.formatRaw.lowercased()) ?? .lrc
                        let optSyncMode: LyricSyncMode = opt.isWordSynced
                            ? .wordSynced
                            : (LyricOptionSyncModeCache.shared.syncMode(for: opt) ?? (optFormat == .plain ? .unsynced : .lineSynced))
                        Button {
                            HapticTap.selection()
                            onSelectOption(opt)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(opt.providerName ?? opt.label)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(ink)
                                            .lineLimit(1)
                                        Text(optFormat.precisionBadge(syncMode: optSyncMode))
                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(opt.isWordSynced ? accent : .secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(accent.opacity(opt.isWordSynced ? 0.16 : 0.08), in: Capsule())
                                        if opt.hasTranslation {
                                            Text("Dịch")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(.green)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2)
                                                .background(Color.green.opacity(0.14), in: Capsule())
                                        }
                                    }
                                    if let preview = opt.previewLine, !preview.isEmpty {
                                        Text(preview)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                                if picked {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(accent)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx + 1 < options.count {
                            Divider().padding(.leading, 12).opacity(0.45)
                        }
                    }
                }
                .background(chipFill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(borderColor, lineWidth: 0.65))
            }

            Toggle(isOn: Binding(
                get: { isDisabledForTrack },
                set: { onToggleDisableForTrack($0) }
            )) {
                Text("Tắt lời cho bài hát này")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ink)
            }
            .tint(accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(chipFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(borderColor, lineWidth: 0.65))
        }
    }
}




