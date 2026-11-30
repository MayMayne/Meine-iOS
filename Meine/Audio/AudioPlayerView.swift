import AVFoundation
import MediaPlayer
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
    case sleep
    case share
    case mixStudio
    case lyricImport
    case addToPlaylist

    var id: String { rawValue }
}

private enum StyleDrawerSubSheet: String, Identifiable {
    case fontPicker
    case lyricPicker

    var id: String { rawValue }
}

struct AudioPlayerView: View {
    var sourceID: SourceID
    var item: CatalogItem

    @Environment(AppModel.self) private var app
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
    @State private var metadataTask: Task<Void, Never>?
    @State private var prefetchTask: Task<Void, Never>?
    @State private var playTask: Task<Void, Never>?
    @State private var artworkTask: Task<Void, Never>?
    @State private var dspCacheTask: Task<Void, Never>?
    @State private var automixPrepTask: Task<Void, Never>?
    @State private var automixArmedTrackID: String?
    @State private var scrubPreview: Double?
    @State private var sleepLeftText: String?

    // Player Template, Lyric & Backdrop display
    @State private var playerTemplate: AudioPlayerTemplate = .appleMusic
    @State private var lyricsFull = false
    @State private var showHalfLyrics = false
    @State private var lyricFontScale: Double = 1.0
    @State private var backdropMode: AudioBackdropMode = .blurredArtwork
    @State private var customPhotoItem: PhotosPickerItem?
    @State private var customPhotoImage: UIImage?
    @State private var artworkImage: UIImage?
    @State private var meshColors: [Color] = ArtworkColorExtractor.deterministicPalette(for: "meine")
    @State private var showQueue = false
    @State private var showPlayTip = false
    @State private var suppressPlayTap = false
    @State private var vinylClock = VinylRotationClock()

    // Single Unified Modal Router (guarantees ZERO sibling .sheet collisions on iOS!)
    @State private var activeModal: AudioPlayerModal?
    @State private var pendingModal: AudioPlayerModal?
    @State private var activeStyleSubSheet: StyleDrawerSubSheet?
    @State private var showDiagnosticShare = false
    @State private var diagnosticLogText = ""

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

    // Lyric Share Card state
    @State private var sharePicks: Set<Int> = []
    @State private var shareAspect: LyricCardAspect = .story9x16
    @State private var shareImage: UIImage?
    @State private var showSystemShare = false

    @State private var restored = false
    @State private var lastSaved = Date.distantPast
    @State private var startTime = Date()

    private var engine: AudioPlaybackEngine { app.audioEngine }
    private var lyricsAreSynced: Bool { lyricSyncMode != .unsynced }
    private var queue: [CatalogItem] { queueEntries.map(\.item) }
    private var currentSourceID: SourceID {
        guard queueEntries.indices.contains(queueIndex) else { return sourceID }
        return queueEntries[queueIndex].sourceID
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let contentWidth = max(geo.size.width - 44, 240)

            VStack(spacing: 0) {
                if lyricsFull {
                    lyricsPinnedHeaderBar
                        .padding(.bottom, 6)

                    if let lyricTranslationError {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(lyricTranslationError)
                                .font(.caption)
                                .foregroundStyle(stageInk)
                                .lineLimit(2)
                            Spacer()
                            Button {
                                self.lyricTranslationError = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(stageSecondaryInk)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.bottom, 6)
                    }

                    dynamicLyricsList(centered: false)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    lyricsPinnedBottomBar
                        .padding(.top, 8)
                } else {
                    topChrome

                    if isLandscape {
                        HStack(spacing: 22) {
                            VStack(spacing: 12) {
                                VinylTurntableStageView(
                                    title: embeddedTitle ?? current.title,
                                    subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                                    statusText: playbackStatusText,
                                    artwork: artworkImage,
                                    palette: meshColors,
                                    discSize: 136,
                                    isPlaying: engine.playing,
                                    speedRate: engine.effectiveVarispeedRate,
                                    rotationClock: vinylClock,
                                    stageInk: stageInk,
                                    secondaryInk: stageSecondaryInk,
                                    accent: app.theme.primaryColor,
                                    reduceMotion: reduceMotion
                                ) {
                                    openFullLyrics()
                                }
                                timeline
                                transport
                            }
                            .frame(maxWidth: .infinity)

                            Group {
                                if showQueue {
                                    queuePanel
                                } else {
                                    dynamicLyricsList(centered: false)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, 4)
                    } else {
                        stageView(availableWidth: contentWidth)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    VStack(spacing: 10) {
                        if !isLandscape {
                            timeline
                            transport
                        }
                        bottomChrome
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .frame(width: geo.size.width, height: geo.size.height)
            .background {
                backdropView(size: geo.size)
            }
        }
        .preferredColorScheme(
            (backdropMode == .solidHSB || backdropMode == .metallicSilk)
                ? (app.theme.ink == .light ? .dark : .light)
                : .dark
        )
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .enableInteractivePopBack()
        .onAppear {
            app.isAudioPlayerVisible = true
            boot()
        }
        .task { await playbackPollLoop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive { persist() }
        }
        .onChange(of: engine.playing) { _, nowPlaying in
            if !nowPlaying { vinylClock.pause() }
        }
        .onChange(of: customPhotoItem) { _, picked in
            Task {
                if let data = try? await picked?.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    customPhotoImage = img
                    backdropMode = .personalPhoto
                    app.audioBackdropMode = .personalPhoto
                    app.persistSoon()
                }
            }
        }
        .onDisappear {
            playTask?.cancel()
            artworkTask?.cancel()
            metadataTask?.cancel()
            lyricOptionLoadTask?.cancel()
            prefetchTask?.cancel()
            dspCacheTask?.cancel()
            dspCacheTask = nil
            automixPrepTask?.cancel()
            lyricTranslationTask?.cancel()
            translatingLyrics = false
            engine.preparingLocalDSP = false
            app.isAudioPlayerVisible = false
            persist()
        }
        .sheet(item: $activeModal, onDismiss: flushPendingModal) { modal in
            switch modal {
            case .audioMode:
                DrawerChrome { audioModeDrawer }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                    .presentationBackground(.ultraThinMaterial)
            case .eq:
                DrawerChrome { eqDrawer }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                    .presentationBackground(.ultraThinMaterial)
            case .style:
                DrawerChrome { styleDrawer }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                    .presentationBackground(.ultraThinMaterial)
            case .sleep:
                DrawerChrome { sleepDrawer }
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                    .presentationBackground(.ultraThinMaterial)
            case .share:
                shareCardSheet
            case .mixStudio:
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
            case .lyricImport:
                MultiDocumentPicker(contentTypes: [.plainText, .xml, .data, .item]) { urls in
                    importUserLyricFiles(urls)
                }
            case .addToPlaylist:
                AddToPlaylistSheet(sourceID: currentSourceID, item: current)
            }
        }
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

    private func playbackPollLoop() async {
        while !Task.isCancelled {
            let now = Date()
            let effectiveCrossfade = app.audioAutomixEnabled ? 0 : crossfade
            engine.tick(date: now, crossfade: effectiveCrossfade, replayGain: replayGainEnabled)
            engine.syncAutomixState()
            applySleep(now: now)
            let nextSleep = computeSleepLeft(now: now)
            if nextSleep != sleepLeftText {
                sleepLeftText = nextSleep
            }
            if engine.needsAutoFallbackUpgrade && dspCacheTask == nil {
                triggerLocalDSPFallbackUpgrade()
            }

            // DJ Automix orchestration: handle completion unconditionally, and arm crossfade + bass-swap before EOF!
            let automixDone = engine.consumeAutomixCompleted()
            if automixDone.completed {
                let plannedIdx = app.activeAutomixNextIndex
                app.activeAutomixNextIndex = nil
                automixArmedTrackID = nil
                if app.audioAutomixEnabled && repeatMode != .one && !app.sleepTimer.endOfTrack,
                   let nextIdx = plannedIdx ?? nextIndex(forward: true),
                   queueEntries.indices.contains(nextIdx) {
                    queueIndex = nextIdx
                    playCurrent(seek: max(0, automixDone.elapsedSeconds))
                } else {
                    engine.cancelAutomix()
                }
            } else if app.audioAutomixEnabled && repeatMode != .one && !app.sleepTimer.endOfTrack && engine.playing && !engine.isAutomixing {
                let remaining = engine.duration - engine.seconds
                let mixDur = min(max(3.5, app.audioAutomixDuration), max(3.5, engine.duration * 0.25))
                if engine.duration > 18 && remaining <= mixDur && remaining > 1.2 && automixArmedTrackID != current.id {
                    triggerAutomixIntoNextTrack(duration: min(mixDur, max(2.0, remaining - 0.3)))
                }
            }

            if engine.shouldAdvance {
                engine.shouldAdvance = false
                advance(automatic: true)
            }
            if now.timeIntervalSince(lastSaved) >= ResumePolicy.autosaveInterval {
                persist()
                lastSaved = now
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    // MARK: - Derived Properties

    private var current: CatalogItem {
        guard queueEntries.indices.contains(queueIndex) else { return item }
        return queueEntries[queueIndex].item
    }

    private var lines: [LyricLine] { parsedLines }

    private var activeLine: Int {
        let t = scrubPreview ?? engine.seconds
        var idx = 0
        for (offset, line) in lines.enumerated() where line.time <= t {
            idx = offset
        }
        return idx
    }

    private var currentLyricText: String? {
        guard lines.indices.contains(activeLine) else { return nil }
        return lines[activeLine].text
    }

    private var nextLyricText: String? {
        let nxt = activeLine + 1
        guard lines.indices.contains(nxt) else { return nil }
        return lines[nxt].text
    }

    private var stageInk: Color {
        if backdropMode == .solidHSB || backdropMode == .metallicSilk {
            return app.theme.inkColor
        }
        return Color(hex: "#F5F5F7")
    }

    private var stageSecondaryInk: Color {
        stageInk.opacity(0.76)
    }

    /// Optimal contrasting ink rendered ON TOP of `stageInk` filled surfaces (Play/Pause button, active lyric chips, active vibe pills).
    private var stageInverseInk: Color {
        if backdropMode == .solidHSB || backdropMode == .metallicSilk {
            return app.theme.isDarkCanvas ? Color(hex: "#0D131A") : Color(hex: "#F5F5F7")
        }
        return Color(hex: "#0D131A")
    }

    private var playbackStatusText: String? {
        if engine.isAutomixing, let nxt = engine.automixNextTitle {
            return "Automix → \(nxt)"
        }
        if engine.isBuffering { return "Đang đệm luồng âm thanh…" }
        if engine.preparingLocalDSP { return "Đang đồng bộ DSP cục bộ…" }
        return nil
    }

    private var activeDSPBadgeText: String? {
        var parts: [String] = []
        if app.audioAutomixEnabled { parts.append("AUTOMIX") }
        if spatialMode == .eightD { parts.append("8D") }
        else if spatialMode == .concertHall { parts.append("HALL") }
        if vibeMode != .none { parts.append(vibeMode.shortLabel) }
        if speedPreset != .normal {
            parts.append(String(format: "%.2gx", speedPreset.varispeedRate))
        }
        if bassBoost > 0.5 || bands.contains(where: { abs($0) > 0.5 }) {
            parts.append("EQ")
        }
        return parts.isEmpty ? nil : parts.prefix(3).joined(separator: " · ")
    }

    private var lmpTechBadges: [String] {
        var list: [String] = []
        if let b = current.badge, !b.isEmpty { list.append(b.uppercased()) }
        if engine.isLiveDSPActive { list.append("DSP 64-BIT") }
        if app.audioAutomixEnabled { list.append("AUTOMIX") }
        else if !lines.isEmpty { list.append("\(lyricFormat.badge) · \(lyricSyncMode.label.uppercased())") }
        return Array(list.prefix(3))
    }

    private func openFullLyrics() {
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
            lyricsFull = true
        }
    }

    private func closeFullLyrics() {
        HapticTap.light()
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
            lyricsFull = false
        }
    }

    // MARK: - 5 Strictly-Bounded Backdrops (Zero Layout Overflow on Any Aspect Ratio!)

    @ViewBuilder
    private func backdropView(size: CGSize) -> some View {
        switch backdropMode {
        case .blurredArtwork:
            let c0 = meshColors.indices.contains(0) ? meshColors[0] : Color(hex: "#16324F")
            let c1 = meshColors.indices.contains(1) ? meshColors[1] : Color(hex: "#219EBC")
            let c2 = meshColors.indices.contains(2) ? meshColors[2] : Color(hex: "#0D1B2A")
            ZStack {
                LinearGradient(colors: [c0, c1.opacity(0.65), c2], startPoint: .topLeading, endPoint: .bottomTrailing)

                if let artworkImage {
                    Color.clear
                        .overlay {
                            Image(uiImage: artworkImage)
                                .resizable()
                                .scaledToFill()
                                .scaleEffect(1.14)
                                .blur(radius: lyricsFull ? 18 : 26, opaque: false)
                                .saturation(1.16)
                                .animation(.easeInOut(duration: 0.45), value: current.id)
                        }
                        .clipped()
                }

                LinearGradient(
                    colors: [
                        Color.black.opacity(lyricsFull ? 0.46 : 0.32),
                        Color.black.opacity(lyricsFull ? 0.56 : 0.42),
                        Color.black.opacity(lyricsFull ? 0.68 : 0.60)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .allowsHitTesting(false)

        case .metallicSilk:
            let chosenFinish = app.theme.metallicFinish == .none ? .pearlOpal : app.theme.metallicFinish
            ZStack {
                MetallicSilkBackdropView(
                    finish: chosenFinish,
                    dark: app.theme.isDarkCanvas,
                    animated: engine.playing
                )
                (app.theme.isDarkCanvas ? Color.black.opacity(0.24) : Color.white.opacity(0.20))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .allowsHitTesting(false)

        case .fluidMesh:
            let c0 = meshColors.indices.contains(0) ? meshColors[0] : Color(hex: "#16324F")
            let c1 = meshColors.indices.contains(1) ? meshColors[1] : Color(hex: "#219EBC")
            let c2 = meshColors.indices.contains(2) ? meshColors[2] : Color(hex: "#0D1B2A")
            let c3 = meshColors.indices.contains(3) ? meshColors[3] : Color(hex: "#3A5A78")
            if reduceMotion {
                LinearGradient(colors: [c0, c1, c2], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
            } else {
                TimelineView(.animation(paused: !engine.playing)) { context in
                    let elapsed = Float(context.date.timeIntervalSince(startTime))
                    Rectangle()
                        .fill(.black)
                        .colorEffect(
                            ShaderLibrary.meineFluidMesh(
                                .float2(Float(max(size.width, 1)), Float(max(size.height, 1))),
                                .float(elapsed),
                                .color(c0),
                                .color(c1),
                                .color(c2),
                                .color(c3)
                            )
                        )
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }

        case .solidHSB:
            app.theme.backgroundColor.ignoresSafeArea()

        case .personalPhoto:
            ZStack {
                if let customPhotoImage {
                    Color.clear
                        .overlay {
                            Image(uiImage: customPhotoImage)
                                .resizable()
                                .scaledToFill()
                                .blur(radius: 5)
                        }
                        .clipped()
                    Color.black.opacity(0.46)
                } else {
                    LinearGradient(
                        colors: [Color(hex: "#1A2634"), Color(hex: "#0D131A")],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

    // MARK: - Pinned Full-Screen Lyrics Header & Bottom Controls (Effortless Exit + Format Switcher!)

    private var lyricsPinnedHeaderBar: some View {
        HStack(spacing: 12) {
            Button {
                closeFullLyrics()
            } label: {
                HStack(spacing: 10) {
                    PlayerCoverArtView(
                        artwork: artworkImage,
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

            Menu {
                if !availableLyricOptions.isEmpty {
                    Section("Nguồn lời cho bài này (\(availableLyricOptions.count))") {
                        ForEach(availableLyricOptions) { opt in
                            Button {
                                HapticTap.selection()
                                selectLyricOption(opt)
                            } label: {
                                if opt.id == selectedLyricOptionID {
                                    Label(opt.label, systemImage: "checkmark")
                                } else {
                                    Text(opt.label)
                                }
                            }
                        }
                    }
                }
                Section("AI Dịch lời bài hát") {
                    ForEach(LyricTranslationLanguage.allCases) { lang in
                        Button {
                            HapticTap.selection()
                            app.lyricTranslationLanguage = lang
                            app.persistSoon()
                            translateCurrentLyricsWithAI(force: true)
                        } label: {
                            if app.lyricTranslationLanguage == lang && !aiTranslatedLines.isEmpty {
                                Label("Dịch sang \(lang.title)", systemImage: "checkmark")
                            } else {
                                Label("Dịch sang \(lang.title)", systemImage: "sparkles")
                            }
                        }
                    }
                    if !aiTranslatedLines.isEmpty {
                        Button {
                            showAITranslation.toggle()
                        } label: {
                            Label(showAITranslation ? "Ẩn bản dịch song ngữ" : "Hiện bản dịch song ngữ", systemImage: showAITranslation ? "eye.slash" : "eye")
                        }
                    }
                }
                Section {
                    Button {
                        HapticTap.light()
                        activeModal = .lyricImport
                    } label: {
                        Label("Nhập thêm file lời (.lrc/.yrc/.krc/.ttml…)", systemImage: "doc.badge.plus")
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(lyricSyncMode == .wordSynced ? Color.green : (lyricSyncMode == .lineSynced ? app.theme.primaryColor : stageSecondaryInk))
                        .frame(width: 6, height: 6)
                    Text(availableLyricOptions.count > 1 ? "\(lyricFormat.badge) (\(availableLyricOptions.count)) ▾" : lyricFormat.badge)
                        .font(.system(.caption2, design: .monospaced).weight(.bold))
                }
                .foregroundStyle(stageInk)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(.ultraThinMaterial, in: Capsule())
            }
            .accessibilityLabel("Chọn định dạng lời & dịch AI")

            Button {
                closeFullLyrics()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(stageInk)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thoát xem lời, về trình phát")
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

    private var lyricsPinnedBottomBar: some View {
        VStack(spacing: 8) {
            timeline

            HStack(spacing: 8) {
                Button {
                    closeFullLyrics()
                } label: {
                    Label("Trình phát", systemImage: "music.note")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(stageInk)
                        .padding(.horizontal, 13)
                        .frame(minHeight: 44)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)

                // 1-Tap AI Lyric Translation Toggle
                Button {
                    HapticTap.light()
                    if !aiTranslatedLines.isEmpty {
                        withAnimation(MeineMotion.quickState) {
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
                        }
                        Text(translatingLyrics ? "Đang dịch…" : (!aiTranslatedLines.isEmpty && showAITranslation ? "Song ngữ \(app.lyricTranslationLanguage.shortBadge)" : "Dịch AI"))
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(!aiTranslatedLines.isEmpty && showAITranslation ? app.theme.filledAccentInkColor : stageInk)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(
                        (!aiTranslatedLines.isEmpty && showAITranslation)
                            ? AnyShapeStyle(app.theme.filledAccentColor)
                            : AnyShapeStyle(.ultraThinMaterial),
                        in: Capsule()
                    )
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
                    Image(systemName: engine.playing ? "pause.fill" : "play.fill")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(stageInverseInk)
                        .frame(width: 46, height: 46)
                        .background(stageInk, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(engine.playing ? "Tạm dừng" : "Phát")

                IconButton(systemName: "text.quote", tooltip: "Thiệp trích dẫn lời nhạc") {
                    sharePicks = lines.isEmpty ? [] : [activeLine]
                    activeModal = .share
                }
            }
            .foregroundStyle(stageInk)
        }
    }

    // MARK: - Ergonomic Apple-HIG Top & Bottom Player Chrome

    private var topChrome: some View {
        HStack(spacing: 6) {
            IconButton(systemName: "chevron.down", tooltip: "Thu gọn trình phát") {
                persist()
                dismiss()
            }

            Spacer(minLength: 4)

            if let dspText = activeDSPBadgeText {
                Button {
                    HapticTap.light()
                    activeModal = .audioMode
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(engine.isLiveDSPActive || app.audioAutomixEnabled ? Color.green : Color.orange)
                            .frame(width: 6, height: 6)
                        Text(dspText)
                            .font(.system(.caption2, design: .monospaced).weight(.bold))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 11)
                    .frame(minHeight: 38)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chế độ âm thanh đang bật: \(dspText)")
            }

            Spacer(minLength: 4)

            IconButton(systemName: "text.badge.plus", tooltip: "Thêm vào Playlist") {
                activeModal = .addToPlaylist
            }

            Menu {
                Section("Âm thanh & Phòng thu") {
                    Button {
                        activeModal = .audioMode
                    } label: {
                        Label("8D · Hoà nhạc · Lo-Fi · Remix · Drill", systemImage: "headphones")
                    }
                    Button {
                        activeModal = .eq
                    } label: {
                        Label("10-Band EQ & Bass Boost", systemImage: "slider.vertical.3")
                    }
                    Button {
                        activeModal = .mixStudio
                    } label: {
                        Label("Phòng thu Cắt, Ghép & Tự Mix (DJ)", systemImage: "scissors")
                    }
                }
                Section("Giao diện & Lời bài hát") {
                    Button {
                        activeModal = .style
                    } label: {
                        Label("Mẫu phát nhạc, Nền Ánh Kim & Font lời", systemImage: "paintbrush.pointed")
                    }
                    Button {
                        sharePicks = lines.isEmpty ? [] : [activeLine]
                        activeModal = .share
                    } label: {
                        Label("Tạo thiệp trích dẫn lời nhạc", systemImage: "text.quote")
                    }
                    Button {
                        activeModal = .lyricImport
                    } label: {
                        Label("Nhập tệp lời bài hát", systemImage: "doc.badge.plus")
                    }
                }
                Section("Tiện ích") {
                    Button {
                        app.toggleVault(sourceID: currentSourceID, item: current)
                    } label: {
                        Label(
                            app.inVault(sourceID: currentSourceID, item: current) ? "Bỏ lưu khỏi Thư viện" : "Lưu vào Thư viện riêng",
                            systemImage: app.inVault(sourceID: currentSourceID, item: current) ? "bookmark.fill" : "bookmark"
                        )
                    }
                    Button {
                        activeModal = .sleep
                    } label: {
                        Label("Hẹn giờ tắt thông minh", systemImage: "moon.zzz")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(stageInk)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Tuỳ chọn trình phát nhạc")
        }
        .foregroundStyle(stageInk)
    }

    private var bottomChrome: some View {
        HStack(spacing: 8) {
            bottomDockButton(
                symbol: "quote.bubble.fill",
                label: lines.isEmpty ? "Lời" : "Lời · \(lyricFormat.badge)",
                active: !lines.isEmpty
            ) {
                openFullLyrics()
            }

            bottomDockButton(
                symbol: "waveform.circle.fill",
                label: "Âm thanh",
                active: spatialMode != .normal || vibeMode != .none || bassBoost > 0.5 || bands.contains(where: { abs($0) > 0.5 })
            ) {
                activeModal = .audioMode
            }

            bottomDockButton(
                symbol: "infinity",
                label: "Automix",
                active: app.audioAutomixEnabled
            ) {
                toggleAutomix()
            }

            bottomDockButton(
                symbol: "list.bullet",
                label: "Hàng đợi",
                active: showQueue
            ) {
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                    showQueue.toggle()
                }
            }
        }
        .foregroundStyle(stageInk)
    }

    private func bottomDockButton(
        symbol: String,
        label: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            HapticTap.light()
            action()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                Text(label)
                    .font(.caption2.weight(active ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(active ? app.theme.filledAccentInkColor : stageInk.opacity(0.88))
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 6)
            .background(
                active ? app.theme.filledAccentColor.opacity(0.92) : stageInk.opacity(0.11),
                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Multi-Template Stage View

    @ViewBuilder
    private func stageView(availableWidth: CGFloat) -> some View {
        if showQueue {
            queuePanel
                .padding(.vertical, 8)
        } else {
            switch playerTemplate {
            case .appleMusic:
                AppleMusicStageView(
                    title: embeddedTitle ?? current.title,
                    subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                    statusText: playbackStatusText,
                    artwork: artworkImage,
                    fallbackSymbol: current.symbol,
                    palette: meshColors,
                    isPlaying: engine.playing,
                    isBookmarked: app.inVault(sourceID: currentSourceID, item: current),
                    stageInk: stageInk,
                    secondaryInk: stageSecondaryInk,
                    accent: app.theme.primaryColor,
                    reduceMotion: reduceMotion,
                    availableWidth: availableWidth,
                    onTapArtwork: { openFullLyrics() },
                    onToggleBookmark: { app.toggleVault(sourceID: currentSourceID, item: current) },
                    onOpenAudioMode: { activeModal = .audioMode }
                )

            case .spotify:
                SpotifyStageView(
                    title: embeddedTitle ?? current.title,
                    subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                    statusText: playbackStatusText,
                    artwork: artworkImage,
                    fallbackSymbol: current.symbol,
                    palette: meshColors,
                    isBookmarked: app.inVault(sourceID: currentSourceID, item: current),
                    currentLyric: currentLyricText,
                    nextLyric: nextLyricText,
                    lyricBadge: lines.isEmpty ? nil : lyricFormat.badge,
                    stageInk: stageInk,
                    secondaryInk: stageSecondaryInk,
                    accent: app.theme.primaryColor,
                    availableWidth: availableWidth,
                    onToggleBookmark: { app.toggleVault(sourceID: currentSourceID, item: current) },
                    onOpenFullLyrics: { openFullLyrics() }
                )

            case .vinyl:
                VStack(spacing: 14) {
                    if showHalfLyrics && !lines.isEmpty {
                        dynamicLyricsList(centered: true)
                            .frame(maxHeight: 220)
                    }
                    VinylTurntableStageView(
                        title: embeddedTitle ?? current.title,
                        subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                        statusText: playbackStatusText,
                        artwork: artworkImage,
                        palette: meshColors,
                        discSize: (showHalfLyrics && !lines.isEmpty) ? 168 : min(availableWidth - 36, 252),
                        isPlaying: engine.playing,
                        speedRate: engine.effectiveVarispeedRate,
                        rotationClock: vinylClock,
                        stageInk: stageInk,
                        secondaryInk: stageSecondaryInk,
                        accent: app.theme.primaryColor,
                        reduceMotion: reduceMotion
                    ) {
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
                            showHalfLyrics.toggle()
                        }
                    }
                }
                .padding(.vertical, 8)

            case .lmp:
                LMPMinimalStageView(
                    title: embeddedTitle ?? current.title,
                    subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                    statusText: playbackStatusText,
                    techBadges: lmpTechBadges,
                    currentLyric: currentLyricText,
                    artwork: artworkImage,
                    fallbackSymbol: current.symbol,
                    palette: meshColors,
                    stageInk: stageInk,
                    secondaryInk: stageSecondaryInk,
                    accent: app.theme.primaryColor,
                    availableWidth: availableWidth,
                    onOpenFullLyrics: { openFullLyrics() }
                )

            case .everPlay:
                EverPlayStudioStageView(
                    title: embeddedTitle ?? current.title,
                    subtitle: embeddedArtist ?? current.artist ?? current.subtitle,
                    statusText: playbackStatusText,
                    artwork: artworkImage,
                    fallbackSymbol: current.symbol,
                    palette: meshColors,
                    isPlaying: engine.playing,
                    engine: engine,
                    spatialMode: spatialMode,
                    vibeMode: vibeMode,
                    stageInk: stageInk,
                    secondaryInk: stageSecondaryInk,
                    stageInverseInk: stageInverseInk,
                    accent: app.theme.primaryColor,
                    reduceMotion: reduceMotion,
                    availableWidth: availableWidth,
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
    }

    // MARK: - Queue Panel

    private var queuePanel: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Text("Hàng đợi (\(queueEntries.count) bài)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(stageSecondaryInk)
                    Spacer()
                    Button {
                        HapticTap.light()
                        activeModal = .addToPlaylist
                    } label: {
                        Label("Lưu vào Playlist", systemImage: "text.badge.plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(stageInk)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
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
                                .foregroundStyle(isPlayingTrack ? app.theme.primaryColor : stageSecondaryInk)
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
                                    .foregroundStyle(app.theme.primaryColor)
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
                }
            }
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

    // MARK: - Multi-Format Sync-Granularity Lyrics List

    private func dynamicLyricsList(centered: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: centered ? .center : .leading, spacing: lyricsFull ? 22 : 14) {
                    if loadingLyrics && lines.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().tint(stageInk)
                            Text("Đang tìm lời cục bộ & lời nhúng…")
                                .font(.subheadline)
                                .foregroundStyle(stageSecondaryInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 56)
                    } else if lines.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "quote.bubble")
                                .font(.title2)
                                .foregroundStyle(stageSecondaryInk.opacity(0.75))
                            Text("Chưa có lời cho bài hát này")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(stageSecondaryInk)
                            Text("Đặt file .lrc / .yrc / .krc / .qrc / .ttml cùng thư mục & cùng tên, hoặc nhập trực tiếp từ Tệp.")
                                .font(.caption)
                                .foregroundStyle(stageSecondaryInk.opacity(0.8))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                            Button {
                                HapticTap.light()
                                activeModal = .lyricImport
                            } label: {
                                Label("Nhập file lời bài hát", systemImage: "doc.badge.plus")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(stageInk)
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 44)
                                    .background(stageInk.opacity(0.16), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                    } else {
                        Color.clear.frame(height: lyricsFull ? 10 : 6)

                        if lyricsFull && availableLyricOptions.count > 1 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(availableLyricOptions) { opt in
                                        let isPicked = opt.id == selectedLyricOptionID
                                        Button {
                                            HapticTap.selection()
                                            selectLyricOption(opt)
                                        } label: {
                                            Text(opt.label)
                                                .font(.caption2.weight(isPicked ? .bold : .medium))
                                                .foregroundStyle(isPicked ? stageInverseInk : stageInk)
                                                .padding(.horizontal, 14)
                                                .frame(minHeight: 44)
                                                .background(isPicked ? stageInk : stageInk.opacity(0.12), in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        } else {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(lyricSyncMode == .wordSynced ? Color.green : (lyricSyncMode == .lineSynced ? app.theme.primaryColor : stageSecondaryInk.opacity(0.5)))
                                    .frame(width: 6, height: 6)
                                Text("\(lyricFormat.badge) · \(lyricSyncMode.label.uppercased())")
                                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                                    .tracking(0.5)
                            }
                            .foregroundStyle(stageSecondaryInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(stageInk.opacity(0.10), in: Capsule())
                            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                        }

                        ForEach(lines) { line in
                            let isActive = lyricsAreSynced ? (line.id == activeLine) : true
                            let distance = lyricsAreSynced ? abs(line.id - activeLine) : 0
                            let blurRadius: CGFloat = (!lyricsAreSynced || isActive) ? 0 : min(CGFloat(distance) * 1.0, 2.8)
                            let lineOpacity: Double = !lyricsAreSynced ? 0.92 : (isActive ? 1.0 : max(0.26, 0.58 - Double(distance) * 0.12))

                            lyricRowView(line: line, isActive: isActive && lyricsAreSynced, centered: centered)
                                .blur(radius: reduceMotion ? 0 : blurRadius)
                                .opacity(lineOpacity)
                                .scaleEffect((lyricsAreSynced && isActive) ? 1.03 : 0.98, anchor: centered ? .center : .leading)
                                .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                                .id(line.id)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    guard lyricsAreSynced else { return }
                                    HapticTap.light()
                                    seekTrack(to: line.time)
                                }
                                .animation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.42, dampingFraction: 0.78), value: activeLine)
                        }
                        Color.clear.frame(height: lyricsFull ? 70 : 18)
                    }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: activeLine) { _, id in
                guard lyricsAreSynced else { return }
                withAnimation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.45, dampingFraction: 0.85)) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func lyricRowView(line: LyricLine, isActive: Bool, centered: Bool) -> some View {
        let baseSize: Double = lyricsFull ? (isActive ? 28 : 21) : (isActive ? 20 : 15)
        let scaledSize = baseSize * lyricFontScale
        let font = CustomFontManager.resolvedFont(choice: app.theme.lyricFontName, size: scaledSize, fallbackDesign: .default)

        VStack(alignment: centered ? .center : .leading, spacing: 5) {
            if lyricSyncMode == .wordSynced && isActive && !line.words.isEmpty {
                TimelineView(.animation(paused: !engine.playing || scrubPreview != nil)) { ctx in
                    let liveNow = scrubPreview ?? engine.currentLiveSeconds(at: ctx.date)
                    wordSyncedText(words: line.words, now: liveNow, font: font)
                }
            } else {
                Text(line.text)
                    .font(font.weight(isActive ? .bold : .medium))
                    .foregroundColor(stageInk)
            }

            let effectiveTranslation: String? = {
                if showAITranslation, let ai = aiTranslatedLines[line.id], !ai.isEmpty {
                    return ai
                }
                return line.translation
            }()
            if let trans = effectiveTranslation, !trans.isEmpty {
                let subFont = CustomFontManager.resolvedFont(
                    choice: app.theme.lyricFontName,
                    size: max(12, scaledSize * 0.68),
                    fallbackDesign: .default
                )
                Text(trans)
                    .font(subFont.weight(isActive ? .medium : .regular))
                    .foregroundStyle(isActive ? stageInk.opacity(0.86) : stageSecondaryInk.opacity(0.74))
            }
        }
        .multilineTextAlignment(centered ? .center : .leading)
    }

    private func wordSyncedText(words: [LyricWord], now: Double, font: Font) -> Text {
        var combined = Text("")
        for (idx, word) in words.enumerated() {
            let end = max(word.time + 0.06, word.endTime ?? (word.time + 0.30))
            let progress = min(max((now - word.time) / (end - word.time), 0), 1)
            let isLit = progress > 0.02
            let opacity: Double
            if progress >= 0.85 {
                opacity = 1.0
            } else if progress > 0 {
                opacity = 0.56 + 0.44 * progress
            } else {
                opacity = 0.36
            }
            let spacer = (idx + 1 < words.count && word.trailingSpace) ? " " : ""
            let segment = Text(word.text + spacer)
                .font(font.weight(isLit ? .bold : .medium))
                .foregroundColor(stageInk.opacity(opacity))
            combined = combined + segment
        }
        return combined
    }

    // MARK: - Timeline & Transport

    private var timeline: some View {
        let shownSeconds = scrubPreview ?? min(engine.seconds, max(engine.duration, 1))
        return VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { shownSeconds },
                    set: { scrubPreview = $0 }
                ),
                in: 0...max(engine.duration, 1),
                onEditingChanged: { editing in
                    if !editing, let target = scrubPreview {
                        seekTrack(to: target)
                        scrubPreview = nil
                        updateNowPlaying()
                    }
                }
            )
            .tint(playerTemplate == .spotify ? Color.green : app.theme.primaryColor)
            .accessibilityLabel("Tiến trình bài hát")

            HStack {
                Text(TimeCodes.format(shownSeconds)).font(.caption2.monospacedDigit())
                Spacer()
                Text("-\(TimeCodes.format(max(engine.duration - shownSeconds, 0)))").font(.caption2.monospacedDigit())
            }
            .foregroundStyle(stageSecondaryInk)
        }
    }

    private var transport: some View {
        HStack(spacing: 22) {
            IconButton(systemName: repeatSymbol, tooltip: repeatTip, isActive: repeatMode != .off) {
                cycleRepeat()
            }
            IconButton(systemName: "backward.fill", tooltip: "Bài trước") {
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
                Image(systemName: engine.playing ? "pause.fill" : "play.fill")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(stageInverseInk)
                    .frame(width: 64, height: 64)
                    .background(stageInk, in: Circle())
            }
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
                    .presentationCompactAdaptation(.popover)
                    .presentationBackground(.ultraThinMaterial)
            }
            IconButton(systemName: "forward.fill", tooltip: "Bài sau") {
                advance(automatic: false)
            }
            IconButton(systemName: "shuffle", tooltip: shuffle ? "Tắt phát ngẫu nhiên" : "Bật phát ngẫu nhiên", isActive: shuffle) {
                shuffle.toggle()
                app.activeAudioShuffle = shuffle
                rebuildOrder()
            }
        }
        .foregroundStyle(stageInk)
        .overlay(alignment: .top) {
            if let left = sleepLeftText {
                Text("Hẹn tắt · \(left)")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(app.theme.primaryColor)
                    .offset(y: -20)
            }
        }
    }

    // MARK: - Drawer 1: 10-Band Real-Time Audiophile EQ & Low-Shelf Bass Boost

    private var eqDrawer: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("10-Band Audiophile Equalizer")
                    .font(.headline)
                Spacer()
                if engine.isLiveDSPActive {
                    HStack(spacing: 5) {
                        Circle().fill(.green).frame(width: 6, height: 6)
                        Text("DSP LIVE")
                            .font(.system(.caption2, design: .monospaced).weight(.bold))
                    }
                    .foregroundStyle(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.green.opacity(0.14), in: Capsule())
                }
            }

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
                                .font(.caption.weight(selected ? .semibold : .regular))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .frame(minHeight: 44)
                                .background(
                                    selected ? app.theme.primaryColor.opacity(0.30) : app.theme.elevatedSurfaceColor.opacity(0.55),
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

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Bass Boost (110Hz Low-Shelf)")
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
                    Text("Crossfade chuyển bài")
                    Spacer()
                    Text("\(Int(crossfade))s").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { crossfade },
                        set: { crossfade = $0; app.audioCrossfade = $0 }
                    ),
                    in: 1...12,
                    step: 1
                )
                .tint(app.theme.filledAccentColor)
            }

            Toggle("Cân bằng âm lượng EBU R128 (ReplayGain)", isOn: Binding(
                get: { replayGainEnabled },
                set: { replayGainEnabled = $0; app.audioReplayGainEnabled = $0 }
            ))
            .tint(app.theme.filledAccentColor)

            Toggle("Phát không khoảng lặng (Gapless)", isOn: Binding(
                get: { gaplessEnabled },
                set: { gaplessEnabled = $0; app.audioGaplessEnabled = $0 }
            ))
            .tint(app.theme.filledAccentColor)
        }
    }

    // MARK: - Drawer 2: 5 Player Templates, Backdrop (Default Blurred Art), Multi-Format Lyrics & Custom Fonts

    private var styleDrawer: some View {
        @Bindable var theme = app.theme
        return VStack(alignment: .leading, spacing: 18) {
            Text("Mẫu giao diện phát nhạc")
                .font(.headline)

            VStack(spacing: 8) {
                ForEach(AudioPlayerTemplate.allCases) { tpl in
                    let selected = playerTemplate == tpl
                    Button {
                        HapticTap.selection()
                        playerTemplate = tpl
                        app.audioPlayerTemplate = tpl
                        app.persistSoon()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: tpl.symbol)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(selected ? app.theme.filledAccentColor : .secondary)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tpl.title)
                                    .font(.subheadline.weight(selected ? .semibold : .medium))
                                    .foregroundStyle(.primary)
                                Text(tpl.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(minHeight: 52)
                        .background(
                            selected ? app.theme.primaryColor.opacity(0.22) : app.theme.elevatedSurfaceColor.opacity(0.60),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(selected ? app.theme.filledAccentColor.opacity(0.65) : app.theme.hairlineBorderColor, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                Text("Nền trình phát & Lời bài hát")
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
                                    .font(.caption.weight(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : .primary)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(
                                        selected ? app.theme.filledAccentColor : app.theme.elevatedSurfaceColor.opacity(0.65),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if backdropMode == .metallicSilk {
                    MetallicFinishPickerView(selection: $theme.metallicFinish) {
                        app.persistSoon()
                    }
                } else if backdropMode == .solidHSB {
                    HSBColorMatrixView(color: $theme.background) {
                        app.persistSoon()
                    }
                } else if backdropMode == .personalPhoto {
                    PhotosPicker(selection: $customPhotoItem, matching: .images) {
                        Label("Chọn ảnh cá nhân từ Thư viện Ảnh", systemImage: "photo.badge.plus")
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(app.theme.filledAccentColor)
                } else if backdropMode == .blurredArtwork {
                    Text("Mặc định dùng chính bìa bài hát được làm mờ nhẹ, giữ sắc màu album hài hoà khi xem lời.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Metal Shader trích xuất 4 gam màu từ bìa album và chuyển động mượt ở 120Hz.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Nguồn lời bài hát (\(availableLyricOptions.count))")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        HapticTap.light()
                        activeStyleSubSheet = .lyricPicker
                    } label: {
                        Label("Nhập nhiều định dạng", systemImage: "doc.badge.plus")
                            .font(.caption.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(app.theme.filledAccentColor)
                }

                if availableLyricOptions.isEmpty {
                    Text("Hỗ trợ tự nhận file lời cùng thư mục/cùng tên hoặc nhập tay nhiều định dạng (.lrc, .elrc, .yrc, .krc, .qrc, .ttml, .ass, .srt).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(availableLyricOptions) { opt in
                                let picked = opt.id == selectedLyricOptionID
                                Button {
                                    HapticTap.selection()
                                    selectLyricOption(opt)
                                } label: {
                                    Text(opt.label)
                                        .font(.caption.weight(picked ? .semibold : .regular))
                                        .foregroundStyle(picked ? app.theme.filledAccentInkColor : .primary)
                                        .padding(.horizontal, 14)
                                        .frame(minHeight: 44)
                                        .background(
                                            picked ? app.theme.filledAccentColor : app.theme.elevatedSurfaceColor.opacity(0.65),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Font chữ lời bài hát")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        HapticTap.light()
                        activeStyleSubSheet = .fontPicker
                    } label: {
                        Label("Thêm .ttf/.otf", systemImage: "plus.circle")
                            .font(.caption.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(app.theme.filledAccentColor)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        lyricFontChip("system-sans", "SF Pro", vnOK: true)
                        lyricFontChip("system-rounded", "SF Rounded", vnOK: true)
                        lyricFontChip("system-serif", "Serif", vnOK: true)
                        ForEach(app.customFonts) { rec in
                            lyricFontChip(rec.postScriptName, rec.displayName, vnOK: rec.supportsVietnamese)
                        }
                    }
                }

                HStack {
                    Text("Cỡ chữ lời bài hát")
                        .font(.subheadline)
                    Spacer()
                    Text("\(Int((lyricFontScale * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $lyricFontScale, in: 0.85...1.35, step: 0.05)
                    .tint(app.theme.filledAccentColor)
            }
        }
        .sheet(item: $activeStyleSubSheet) { sub in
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

    private func lyricFontChip(_ id: String, _ title: String, vnOK: Bool) -> some View {
        let selected = app.theme.lyricFontName == id
        return Button {
            HapticTap.selection()
            app.theme.lyricFontName = id
            app.persistSoon()
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.caption.weight(selected ? .semibold : .regular))
                if !id.hasPrefix("system-") {
                    Image(systemName: vnOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(vnOK ? app.theme.filledAccentColor : .orange)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(
                selected ? app.theme.primaryColor.opacity(0.30) : app.theme.elevatedSurfaceColor.opacity(0.55),
                in: Capsule()
            )
            .overlay(Capsule().strokeBorder(selected ? app.theme.filledAccentColor : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Drawer 3: Chế độ âm thanh (Real 8D / Concert Hall / Lo-Fi / Remix / Drill / Varispeed / Studio / Log)

    private var audioModeDrawer: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "headphones")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(width: 40, height: 40)
                    .background(app.theme.primaryColor.opacity(0.22), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text("Chế độ âm thanh & Phối FX")
                        .font(.headline)
                    Text("Bộ xử lý DSP thời gian thực hoạt động trực tiếp ngay lập tức trên cả nhạc online và cục bộ (khuyên dùng tai nghe cho 8D & Phòng hoà nhạc).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if engine.isLiveDSPActive {
                HStack(spacing: 8) {
                    Circle().fill(Color.green).frame(width: 7, height: 7)
                    Text(engine.isUsingLocalDSPEngine
                         ? "CoreAudio DSP cục bộ đang chạy trực tiếp (0ms)"
                         : "Audio Tap DSP đang xử lý trực tiếp trên luồng phát (0ms)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.green.opacity(0.12), in: Capsule())
            } else if engine.preparingLocalDSP {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Đang đồng bộ bộ đệm cục bộ để kích hoạt đầy đủ DSP…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(app.theme.primaryColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Không gian âm thanh")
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
                                .foregroundStyle(.primary)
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
                            selected ? app.theme.primaryColor.opacity(0.24) : app.theme.elevatedSurfaceColor.opacity(0.65),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(selected ? app.theme.filledAccentColor.opacity(0.65) : app.theme.hairlineBorderColor, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Phong cách phối (Lo-Fi · Remix · Drill)")
                    .font(.subheadline.weight(.semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                    ForEach(AudioVibeMode.allCases) { mode in
                        let selected = vibeMode == mode
                        Button {
                            HapticTap.selection()
                            vibeMode = mode
                            applyAllDSPAndUpgradeIfNeeded()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: mode.symbol).font(.caption)
                                Text(mode.title).font(.caption.weight(selected ? .semibold : .medium))
                            }
                            .foregroundStyle(selected ? app.theme.filledAccentInkColor : .primary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.horizontal, 8)
                            .background(
                                selected ? app.theme.filledAccentColor : app.theme.elevatedSurfaceColor.opacity(0.70),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(vibeMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Tốc độ (đổi cả cao độ)")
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
                                .foregroundStyle(selected ? app.theme.filledAccentInkColor : .primary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .padding(.horizontal, 10)
                                .background(
                                    selected ? app.theme.filledAccentColor : app.theme.elevatedSurfaceColor.opacity(0.70),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "infinity")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(app.audioAutomixEnabled ? app.theme.filledAccentColor : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("DJ Automix (Tự nối bài không ngắt nhịp)")
                            .font(.subheadline.weight(.semibold))
                        Text("Chuyển tiếp bằng thuật toán equal-power crossfade + cắt bass 240Hz để 2 nhịp kick không bị dội nhau.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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
                        Text("Thời lượng nối bài")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(app.audioAutomixDuration.rounded())) giây")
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
                app.audioAutomixEnabled ? app.theme.primaryColor.opacity(0.16) : app.theme.elevatedSurfaceColor.opacity(0.65),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(app.audioAutomixEnabled ? app.theme.filledAccentColor.opacity(0.45) : app.theme.hairlineBorderColor, lineWidth: 1)
            )

            Button {
                HapticTap.light()
                transitionModal(to: .eq)
            } label: {
                Label("Mở 10-Band EQ & Bass Boost (64-bit Clean)", systemImage: "slider.vertical.3")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .buttonStyle(.bordered)
            .tint(app.theme.filledAccentColor)

            Button {
                HapticTap.medium()
                transitionModal(to: .mixStudio)
            } label: {
                Label("Mở Phòng thu Cắt, Ghép & Tự Mix (DJ)", systemImage: "scissors")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentInkColor)
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .buttonStyle(.borderedProminent)
            .tint(app.theme.filledAccentColor)

            Button {
                HapticTap.light()
                diagnosticLogText = engine.exportDiagnosticLog(track: current)
                showDiagnosticShare = true
            } label: {
                Label("Gửi nhật ký âm thanh (dò lỗi)", systemImage: "ladybug")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .tint(app.theme.filledAccentColor)
        }
        .sheet(isPresented: $showDiagnosticShare) {
            ShareSheet(items: [diagnosticLogText])
        }
    }

    // MARK: - Drawer 4: Smart Sleep Timer

    private var sleepDrawer: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Hẹn giờ tắt thông minh (Fade-out 60s)")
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
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: 44)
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
                    .foregroundStyle(app.theme.filledAccentInkColor)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(app.theme.filledAccentColor)

            if app.sleepTimer.deadline != nil || app.sleepTimer.endOfTrack {
                Button("Tắt hẹn giờ", role: .destructive) {
                    app.sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
                    engine.setSleepGain(1.0)
                    activeModal = nil
                }
                .frame(minHeight: 44)
            }
        }
    }

    // MARK: - Lyric Share Card Sheet

    private var shareCardSheet: some View {
        NavigationStack {
            VStack(spacing: 14) {
                SheetFeedbackBanner()
                Picker("Tỉ lệ thiệp", selection: $shareAspect) {
                    ForEach(LyricCardAspect.allCases) { ratio in
                        Text(ratio.title).tag(ratio)
                    }
                }
                .pickerStyle(.segmented)

                cardPreview
                    .frame(
                        width: shareAspect == .story9x16 ? 168 : 220,
                        height: shareAspect == .story9x16 ? 298 : 220
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.22), radius: 14, y: 6)

                ScrollView {
                    VStack(spacing: 8) {
                        if lines.isEmpty {
                            Text("Bài hát chưa có dòng lời để chọn.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(lines) { line in
                            let chosen = sharePicks.contains(line.id)
                            Button {
                                HapticTap.selection()
                                togglePick(line.id)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(chosen ? app.theme.filledAccentColor : .secondary)
                                    Text(line.text)
                                        .font(.subheadline)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                }
                                .padding(.vertical, 6)
                                .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        renderCard()
                        if let shareImage {
                            UIImageWriteToSavedPhotosAlbum(shareImage, nil, nil, nil)
                            app.showHUD("Đã lưu thiệp vào Ảnh")
                        }
                    } label: {
                        Label("Lưu Ảnh", systemImage: "square.and.arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.bordered)
                    .tint(app.theme.filledAccentColor)

                    Button {
                        renderCard()
                        showSystemShare = shareImage != nil
                    } label: {
                        Label("Chia sẻ", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(app.theme.filledAccentColor)
                }
            }
            .padding(20)
            .navigationTitle("Thiệp trích dẫn lời nhạc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { activeModal = nil }
                        .tint(app.theme.filledAccentColor)
                }
            }
            .sheet(isPresented: $showSystemShare) {
                if let shareImage { ShareSheet(items: [shareImage]) }
            }
        }
        .tint(app.theme.filledAccentColor)
        .presentationDetents([.large])
        .onAppear { renderCard() }
        .onChange(of: sharePicks) { _, _ in renderCard() }
        .onChange(of: shareAspect) { _, _ in renderCard() }
    }

    private var cardPreview: some View {
        AudioShareCard(
            title: embeddedTitle ?? current.title,
            artist: embeddedArtist ?? current.artist ?? current.subtitle,
            lines: pickedLines,
            artwork: artworkImage,
            palette: meshColors
        )
    }

    private var pickedLines: [String] {
        let chosen = lines.filter { sharePicks.contains($0.id) }.prefix(5).map(\.text)
        return chosen.isEmpty ? [current.title] : chosen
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

    private func renderCard() {
        let size = shareAspect.renderSize
        let renderer = ImageRenderer(content: cardPreview.frame(width: size.width, height: size.height))
        renderer.scale = 3
        shareImage = renderer.uiImage
    }

    // MARK: - Playback Coordination, Real-Time DSP & Multi-Format Lyrics Loading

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
        backdropMode = app.audioBackdropMode

        engine.apply(bands: bands, bass: bassBoost)
        engine.applyAudioMode(
            spatial: spatialMode,
            speed: speedPreset,
            vibe: vibeMode,
            ambientLayer: ambientLayer,
            ambientLevel: ambientLevel
        )

        var consumedPendingPlaylist = false
        if let pending = app.pendingPlaylistEntries, !pending.isEmpty {
            queueEntries = pending
            app.pendingPlaylistEntries = nil
            consumedPendingPlaylist = true
        } else if !app.activeAudioQueueEntries.isEmpty,
                  engine.loadedItemID == item.id,
                  app.activeAudioQueueEntries.contains(where: { $0.sourceID == sourceID && $0.item.id == item.id }) {
            queueEntries = app.activeAudioQueueEntries
        } else if let series = item.seriesID {
            let found = app.itemsForSeries(series, sourceID: sourceID)
            let list = found.isEmpty ? [item] : found
            queueEntries = list.map { AudioQueueEntry(sourceID: sourceID, item: $0) }
        } else if let src = app.sources.first(where: { $0.id == sourceID }) {
            let allMusic = src.catalog.filter { $0.kind == .music }
            let list = allMusic.isEmpty ? [item] : allMusic
            queueEntries = list.map { AudioQueueEntry(sourceID: sourceID, item: $0) }
        } else {
            queueEntries = [AudioQueueEntry(sourceID: sourceID, item: item)]
        }

        if (consumedPendingPlaylist || engine.loadedItemID == item.id),
           queueEntries.indices.contains(app.activeAudioQueueIndex),
           queueEntries[app.activeAudioQueueIndex].item.id == item.id {
            queueIndex = app.activeAudioQueueIndex
        } else if let idx = queueEntries.firstIndex(where: { $0.sourceID == sourceID && $0.item.id == item.id }) {
            queueIndex = idx
        } else if let idx = queueEntries.firstIndex(where: { $0.item.id == item.id }) {
            queueIndex = idx
        } else {
            queueIndex = 0
        }
        rebuildOrder()
        configureRemoteCommands()

        let shouldForceResume = app.forceResumeOnPlayerOpen
        app.forceResumeOnPlayerOpen = false

        if engine.loadedItemID == current.id && (engine.playing || engine.seconds > 0.5) {
            restored = true
            engine.preparingLocalDSP = false
            app.activeAudioSourceID = currentSourceID
            app.activeAudioItem = current
            app.activeAudioQueueEntries = queueEntries
            app.activeAudioQueue = queue
            app.activeAudioQueueIndex = queueIndex
            Task { await AudioSessionCoordinator.shared.request(.music) }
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

        Task { await AudioSessionCoordinator.shared.request(.music) }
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

    private func triggerLocalDSPFallbackUpgrade() {
        let track = current
        let trackID = track.id
        engine.markFallbackAttempted()
        dspCacheTask?.cancel()
        engine.preparingLocalDSP = true
        dspCacheTask = Task {
            defer {
                if current.id == trackID { dspCacheTask = nil }
            }
            let cached = await AudioStreamCache.shared.cachedURL(for: track)
            let local: URL?
            if let cached {
                local = cached
            } else {
                local = await AudioStreamCache.shared.cacheInBackground(item: track)
            }
            guard !Task.isCancelled, current.id == trackID else { return }
            if let local {
                await engine.upgradeToLocalDSPIfNeeded(localURL: local, originalItem: track)
                updateNowPlaying()
            } else {
                engine.preparingLocalDSP = false
            }
        }
    }

    // MARK: - DJ Automix & AI Bilingual Lyric Translation

    private func toggleAutomix() {
        app.audioAutomixEnabled.toggle()
        app.persistSoon()
        if !app.audioAutomixEnabled {
            automixPrepTask?.cancel()
            automixPrepTask = nil
            automixArmedTrackID = nil
            app.activeAutomixNextIndex = nil
            engine.cancelAutomix()
            app.showHUD("Đã tắt DJ Automix")
        } else {
            app.showHUD("Đã bật DJ Automix (\(Int(app.audioAutomixDuration.rounded()))s equal-power + bass-swap)")
            scheduleBackgroundCacheAndPrefetch(currentTrack: current)
        }
    }

    private func triggerAutomixIntoNextTrack(duration mixDuration: Double) {
        guard let nextIdx = nextIndex(forward: true),
              queue.indices.contains(nextIdx) else { return }
        let track = current
        let trackID = track.id
        let nextTrack = queue[nextIdx]
        guard nextTrack.id != trackID else { return }

        automixArmedTrackID = trackID
        automixPrepTask?.cancel()
        automixPrepTask = Task {
            // Resolve local URL for the incoming next track (local file or cached download)
            let nextLocalURL: URL? = await {
                if let raw = nextTrack.streamURL, let url = MediaLocator.url(for: raw), url.isFileURL {
                    return url
                }
                if let cached = await AudioStreamCache.shared.cachedURL(for: nextTrack) {
                    return cached
                }
                return await AudioStreamCache.shared.cacheInBackground(item: nextTrack)
            }()
            guard !Task.isCancelled,
                  app.audioAutomixEnabled,
                  !app.sleepTimer.endOfTrack,
                  engine.playing,
                  current.id == trackID,
                  let nextLocalURL,
                  !AudioFormatSupport.requiresExtendedDecoder(badge: nextTrack.badge, url: nextLocalURL) else { return }

            // Ensure current track is on our zero-allocation RingBuffer engine so Deck A + Deck B blend cleanly!
            if !engine.isUsingLocalDSPEngine {
                let currentLocal: URL? = await {
                    if let raw = track.streamURL, let url = MediaLocator.url(for: raw), url.isFileURL {
                        return url
                    }
                    if let cached = await AudioStreamCache.shared.cachedURL(for: track) {
                        return cached
                    }
                    return await AudioStreamCache.shared.cacheInBackground(item: track)
                }()
                guard !Task.isCancelled, current.id == trackID, let currentLocal else { return }
                await engine.ensureLocalStudioEngine(localURL: currentLocal, originalItem: track)
            }

            guard !Task.isCancelled,
                  app.audioAutomixEnabled,
                  !app.sleepTimer.endOfTrack,
                  engine.playing,
                  current.id == trackID,
                  engine.isUsingLocalDSPEngine else { return }

            let liveRemaining = max(1.8, engine.duration - engine.seconds - 0.15)
            let safeMixDuration = min(mixDuration, liveRemaining)
            app.activeAutomixNextIndex = nextIdx
            engine.startAutomix(nextURL: nextLocalURL, nextTitle: nextTrack.title, duration: safeMixDuration)
            updateNowPlaying()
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
            } catch {
                guard !Task.isCancelled,
                      activeTranslationToken == token,
                      current.id == trackID else { return }
                lyricTranslationError = "Không thể dịch lời bài hát: \(error.localizedDescription)"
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
            let opt = LyricTrackOption(
                id: "import:\(url.lastPathComponent):\(UUID().uuidString.prefix(6))",
                label: "\(parsed.format.badge) · \(url.deletingPathExtension().lastPathComponent)",
                formatRaw: parsed.format.rawValue,
                url: nil,
                inlineText: decodedText,
                isEmbedded: false
            )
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
            selectLyricOption(first)
        }
        app.showHUD("Đã thêm \(added.count) định dạng lời · Có thể đổi định dạng bất cứ lúc nào")
    }

    private func selectLyricOption(_ opt: LyricTrackOption) {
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

        if let text = opt.inlineText, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = LyricParser.parseWithMode(text, formatHint: hint)
            parsedLines = parsed.lines
            lyricSyncMode = parsed.syncMode
            lyricFormat = parsed.format
            loadingLyrics = false
            restoreCachedAITranslationIfAvailable(
                for: trackID,
                optionKey: opt.id,
                expectedLyricToken: loadToken,
                lines: parsed.lines
            )
            return
        }
        if let rawURL = opt.url, let url = MediaLocator.url(for: rawURL) {
            loadingLyrics = true
            lyricOptionLoadTask = Task {
                if let rawData = await Self.fetchLyricData(from: url) {
                    let hintName = url.lastPathComponent.isEmpty ? rawURL : url.lastPathComponent
                    let parsed = await Task.detached(priority: .userInitiated) {
                        LyricParser.parseData(rawData, filenameHint: hintName, formatHint: hint)
                    }.value
                    if !Task.isCancelled, current.id == trackID, activeLyricLoadToken == loadToken {
                        parsedLines = parsed.lines
                        lyricSyncMode = parsed.syncMode
                        lyricFormat = parsed.format
                        restoreCachedAITranslationIfAvailable(
                            for: trackID,
                            optionKey: opt.id,
                            expectedLyricToken: loadToken,
                            lines: parsed.lines
                        )
                    }
                }
                if current.id == trackID && activeLyricLoadToken == loadToken {
                    loadingLyrics = false
                }
            }
        }
    }

    private func restoreProgress() -> Double {
        guard !restored else { return 0 }
        restored = true
        let ref = app.mediaRef(sourceID: currentSourceID, item: current)
        guard let snapshot = app.progress(for: ref),
              case .music(let sec, _, let mode, let shuf) = snapshot.payload else { return 0 }
        repeatMode = mode
        shuffle = shuf
        app.activeAudioRepeatMode = mode
        app.activeAudioShuffle = shuf
        if let toast = ResumePolicy.musicResumeToast(seconds: sec, duration: current.duration ?? 0) {
            app.showHUD(toast)
            return sec
        }
        return sec > ResumePolicy.minResumeSeconds ? sec : 0
    }

    private func loadArtworkAndColors(for track: CatalogItem) {
        artworkTask?.cancel()
        meshColors = ArtworkColorExtractor.deterministicPalette(for: track.title + (track.artist ?? ""))
        guard let rawCover = track.coverURL, let url = MediaLocator.url(for: rawCover) else {
            artworkImage = nil
            return
        }
        if url.isFileURL {
            let trackID = track.id
            artworkTask = Task {
                let img = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else { return nil }
                    return UIImage(data: data)
                }.value
                guard !Task.isCancelled, current.id == trackID, let img else { return }
                artworkImage = img
                meshColors = ArtworkColorExtractor.palette(from: img, fallbackSeed: track.title)
                updateNowPlaying()
            }
            return
        }
        let trackID = track.id
        artworkTask = Task {
            let key = "cover:\(url.absoluteString.hashValue)"
            if let cached = await LRUDiskCache.shared.get(key: key), let img = UIImage(data: cached) {
                guard !Task.isCancelled, current.id == trackID else { return }
                artworkImage = img
                meshColors = ArtworkColorExtractor.palette(from: img, fallbackSeed: track.title)
                updateNowPlaying()
                return
            }
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let img = UIImage(data: data) {
                try? await LRUDiskCache.shared.put(key: key, data: data)
                guard !Task.isCancelled, current.id == trackID else { return }
                artworkImage = img
                meshColors = ArtworkColorExtractor.palette(from: img, fallbackSeed: track.title)
                updateNowPlaying()
            }
        }
    }

    /// Sub-50ms Instant Local Sidecar + 1ms Binary Embedded Header Lyrics Discovery (Zero MainActor I/O!).
    private func loadLyricsAndMetadata(for track: CatalogItem) {
        metadataTask?.cancel()
        embeddedArtist = nil
        embeddedTitle = nil
        availableLyricOptions = []
        selectedLyricOptionID = nil
        parsedLines = []
        aiTranslatedLines = [:]
        lyricTranslationError = nil
        loadingLyrics = true
        let initialToken = UUID()
        activeLyricLoadToken = initialToken

        let trackID = track.id
        var collected: [LyricTrackOption] = []
        var seenKey = Set<String>()

        func addOption(_ opt: LyricTrackOption) {
            let dedupe = opt.url ?? opt.id
            guard seenKey.insert(dedupe).inserted else { return }
            collected.append(opt)
        }

        // Phase 0 (0ms): In-memory & manifest lyric sources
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

        if let inline = track.lyrics, !inline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = LyricParser.parseWithMode(inline, formatHint: tagFormatHint)
            addOption(LyricTrackOption(
                id: "inline:\(track.id)",
                label: "\(parsed.format.badge) · Có sẵn",
                formatRaw: parsed.format.rawValue,
                url: track.lyricsURL,
                inlineText: inline,
                isEmbedded: false
            ))
        } else if let rawURL = track.lyricsURL, !rawURL.isEmpty {
            let fmt = tagFormatHint ?? LyricParser.formatFromFilename(rawURL) ?? .lrc
            addOption(LyricTrackOption(
                id: "url:\(rawURL.hashValue)",
                label: "\(fmt.badge) · Đi kèm",
                formatRaw: fmt.rawValue,
                url: rawURL,
                inlineText: nil,
                isEmbedded: false
            ))
        }

        availableLyricOptions = collected
        if let first = collected.first {
            selectLyricOption(first)
        }

        let rawStreamURL = track.streamURL.flatMap(MediaLocator.url)
        let activeAsset = engine.activeURLAsset

        metadataTask = Task {
            defer {
                if current.id == trackID && activeLyricLoadToken == initialToken {
                    loadingLyrics = false
                }
            }

            func registerEmbeddedLyrics(_ rawText: String) {
                let parsed = LyricParser.parseWithMode(rawText)
                guard !parsed.lines.isEmpty, !Task.isCancelled, current.id == trackID else { return }
                let embOpt = LyricTrackOption(
                    id: "embedded:\(track.id)",
                    label: "\(parsed.format.badge) · Lời nhúng trong file",
                    formatRaw: parsed.format.rawValue,
                    url: nil,
                    inlineText: rawText,
                    isEmbedded: true
                )
                if !availableLyricOptions.contains(where: { $0.isEmbedded }) {
                    availableLyricOptions.append(embOpt)
                }
                if parsedLines.isEmpty && selectedLyricOptionID == nil {
                    selectLyricOption(embOpt)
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
                if selectedLyricOptionID == nil, let firstDisk = localSidecars.first {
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

            // Phase 3 (< 2ms local / < 300ms remote): Direct binary header/trailer embedded lyrics parser
            // (ID3v2 USLT/SYLT, MP4/M4A ©lyr, FLAC/OGG Vorbis LYRICS — skips slow AVURLAsset decoding!)
            let localOrCachedURL: URL? = await {
                if let fileURL = rawStreamURL, fileURL.isFileURL { return fileURL }
                return await AudioStreamCache.shared.cachedURL(for: track)
            }()

            if !foundEmbeddedLyrics {
                let fastLyrics: String?
                if let localURL = localOrCachedURL {
                    fastLyrics = await Task.detached(priority: .userInitiated) {
                        FastEmbeddedLyricReader.readLocal(url: localURL)
                    }.value
                } else if let remoteURL = rawStreamURL {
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

            // Stop spinner as soon as fast discovery finishes if lyrics were already resolved or no slow probe needed!
            if current.id == trackID && activeLyricLoadToken == initialToken && (!parsedLines.isEmpty || foundEmbeddedLyrics) {
                loadingLyrics = false
            }

            // Phase 4 (Background fallback): Only query AVURLAsset when we still need artwork, tags, or missed embedded lyrics
            let needsAssetProbe = !foundEmbeddedLyrics || artworkImage == nil || track.artist == nil
            guard needsAssetProbe else { return }

            let asset: AVURLAsset?
            if let activeAsset {
                asset = activeAsset
            } else if let localOrCachedURL {
                asset = AVURLAsset(url: localOrCachedURL)
            } else if let remoteURL = rawStreamURL {
                var opts: [String: Any] = [:]
                if let mime = AudioFormatSupport.mimeType(forBadge: track.badge, url: remoteURL) {
                    opts[AVURLAssetOverrideMIMETypeKey] = mime
                }
                asset = AVURLAsset(url: remoteURL, options: opts.isEmpty ? nil : opts)
            } else {
                asset = nil
            }
            guard let asset, !Task.isCancelled else { return }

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
                meshColors = ArtworkColorExtractor.palette(from: art, fallbackSeed: track.title)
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

    private static func fetchLyricData(from url: URL) async -> Data? {
        if url.isFileURL {
            return await Task.detached(priority: .userInitiated) {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                return try? Data(contentsOf: url)
            }.value
        }
        let cacheKey = "lyrics:\(url.absoluteString)"
        if let cached = await LRUDiskCache.shared.get(key: cacheKey), !cached.isEmpty {
            return cached
        }

        var candidates: [URL] = [url]
        if url.absoluteString.contains("drive.usercontent.google.com"),
           let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
           let fallback = DrivePublicResolver.legacyFallbackDownload(fileID: id) {
            candidates.append(fallback)
        }
        for candidate in candidates {
            var req = URLRequest(url: candidate)
            req.timeoutInterval = 12
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               !data.isEmpty,
               !(http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/html") ?? false) {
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
                    if artwork == nil, let data = try? await item.load(.dataValue), let img = UIImage(data: data) {
                        artwork = img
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
        dspCacheTask?.cancel()
        dspCacheTask = nil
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
        app.activeAutomixNextIndex = nil
        engine.cancelAutomix()

        let track = current
        let trackID = track.id
        app.activeAudioSourceID = currentSourceID
        app.activeAudioItem = track
        app.activeAudioQueueEntries = queueEntries
        app.activeAudioQueue = queue
        app.activeAudioQueueIndex = queueIndex

        // Start artwork AND instant sub-50ms local/embedded lyrics discovery IMMEDIATELY (parallel with playback!)
        loadArtworkAndColors(for: track)
        loadLyricsAndMetadata(for: track)

        playTask = Task {
            let cachedLocal = await AudioStreamCache.shared.cachedURL(for: track)
            guard !Task.isCancelled, current.id == trackID else { return }
            var playableItem = track
            if let cachedLocal {
                playableItem.streamURL = cachedLocal.absoluteString
            }
            engine.apply(bands: bands, bass: bassBoost)
            engine.applyAudioMode(
                spatial: spatialMode,
                speed: speedPreset,
                vibe: vibeMode,
                ambientLayer: ambientLayer,
                ambientLevel: ambientLevel
            )
            engine.play(item: playableItem, seek: seek, bands: bands, bass: bassBoost, replayGain: replayGainEnabled) { msg in
                app.showHUD(msg)
            }
            updateNowPlaying()
            scheduleBackgroundCacheAndPrefetch(currentTrack: track)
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
    }

    private func scheduleBackgroundCacheAndPrefetch(currentTrack: CatalogItem) {
        prefetchTask?.cancel()
        let trackID = currentTrack.id
        let alreadyLocal = engine.isUsingLocalDSPEngine
        let automixOn = app.audioAutomixEnabled
        let nextTrack: CatalogItem? = nextIndex(forward: true).flatMap { queue.indices.contains($0) ? queue[$0] : nil }
        prefetchTask = Task(priority: .utility) {
            if !alreadyLocal {
                let saved = await AudioStreamCache.shared.cacheInBackground(item: currentTrack)
                guard !Task.isCancelled else { return }
                if let saved, current.id == trackID, (engine.requiresLocalEngineFallback || automixOn) {
                    if engine.requiresLocalEngineFallback {
                        await engine.upgradeToLocalDSPIfNeeded(localURL: saved, originalItem: currentTrack)
                    } else if automixOn {
                        await engine.ensureLocalStudioEngine(localURL: saved, originalItem: currentTrack)
                    }
                    updateNowPlaying()
                } else if current.id == trackID {
                    engine.preparingLocalDSP = false
                }
            }
            if !Task.isCancelled, let nextTrack, nextTrack.id != currentTrack.id {
                await AudioStreamCache.shared.prefetchNext(item: nextTrack)
            }
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.nextTrackCommand.removeTarget(nil)
        center.previousTrackCommand.removeTarget(nil)

        center.playCommand.addTarget { _ in
            Task { @MainActor in engine.resume(); updateNowPlaying() }
            return .success
        }
        center.pauseCommand.addTarget { _ in
            Task { @MainActor in engine.pause(); updateNowPlaying() }
            return .success
        }
        center.nextTrackCommand.addTarget { _ in
            Task { @MainActor in advance(automatic: false) }
            return .success
        }
        center.previousTrackCommand.addTarget { _ in
            Task { @MainActor in skip(-1) }
            return .success
        }
    }

    private func updateNowPlaying() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: embeddedTitle ?? current.title,
            MPMediaItemPropertyArtist: embeddedArtist ?? current.artist ?? current.subtitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: engine.seconds,
            MPMediaItemPropertyPlaybackDuration: engine.duration,
            MPNowPlayingInfoPropertyPlaybackRate: engine.playing ? Double(engine.effectiveVarispeedRate) : 0.0
        ]
        if let artworkImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artworkImage.size) { _ in artworkImage }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func rebuildOrder() {
        order = Array(queue.indices)
        if shuffle {
            order.shuffle()
            if let here = order.firstIndex(of: queueIndex), here != 0 {
                order.swapAt(0, here)
            }
        }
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
        if delta < 0 && engine.seconds > 3 {
            seekTrack(to: 0)
            return
        }
        guard let next = nextIndex(forward: delta > 0) else { return }
        queueIndex = next
        playCurrent(seek: 0)
    }

    private func nextIndex(forward: Bool) -> Int? {
        guard !queue.isEmpty else { return nil }
        if shuffle {
            guard let pos = order.firstIndex(of: queueIndex) else { return queueIndex }
            let step = forward ? pos + 1 : pos - 1
            if order.indices.contains(step) { return order[step] }
            if repeatMode == .all {
                rebuildOrder()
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
        if let deadline = timer.deadline {
            let remaining = deadline.timeIntervalSince(now)
            if remaining <= 0 {
                engine.pause()
                timer.deadline = nil
                timer.fadeStarted = nil
                app.sleepTimer = timer
                engine.setSleepGain(1.0)
                return
            }
            if remaining <= 60, timer.fadeStarted == nil {
                timer.fadeStarted = now
                app.sleepTimer = timer
            }
        }
        let gain = SleepFade.gain(now: now, fadeStarted: app.sleepTimer.fadeStarted)
        engine.setSleepGain(gain)
        if gain <= 0 { engine.pause() }
    }

    private func computeSleepLeft(now: Date) -> String? {
        guard let deadline = app.sleepTimer.deadline else {
            return app.sleepTimer.endOfTrack ? "Hết bài" : nil
        }
        return TimeCodes.format(max(0, deadline.timeIntervalSince(now)))
    }

    private func persist() {
        app.saveProgress(
            ProgressSnapshot(
                ref: app.mediaRef(sourceID: currentSourceID, item: current),
                updatedAt: Date(),
                payload: .music(seconds: engine.seconds, trackID: current.id, repeatMode: repeatMode, shuffle: shuffle)
            )
        )
    }

    private func hzLabel(_ hz: Float) -> String {
        hz >= 1000 ? "\(Int(hz / 1000))k" : "\(Int(hz))"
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

// MARK: - Lyric Share Card (9:16 & 1:1)

private struct AudioShareCard: View {
    var title: String
    var artist: String
    var lines: [String]
    var artwork: UIImage?
    var palette: [Color]

    var body: some View {
        let c0 = palette.indices.contains(0) ? palette[0] : Color(hex: "#16324F")
        let c1 = palette.indices.contains(1) ? palette[1] : Color(hex: "#219EBC")
        let c2 = palette.indices.contains(2) ? palette[2] : Color(hex: "#0D1B2A")

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                if let artwork {
                    Color.clear
                        .overlay {
                            Image(uiImage: artwork)
                                .resizable()
                                .scaledToFill()
                        }
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Image("MeineLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                    Text(artist).font(.caption).foregroundStyle(.white.opacity(0.78)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 8)

            VStack(alignment: .leading, spacing: 8) {
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 8)

            HStack(alignment: .center, spacing: 4) {
                ForEach(0..<18, id: \.self) { i in
                    let barH = CGFloat(6 + ((i * 7) % 14))
                    Capsule()
                        .fill(.white.opacity(0.65))
                        .frame(width: 2.5, height: barH)
                }
                Spacer()
                Text("Meine")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            ZStack {
                LinearGradient(colors: [c0, c1.opacity(0.85), c2], startPoint: .topLeading, endPoint: .bottomTrailing)
                if let artwork {
                    Color.clear
                        .overlay {
                            Image(uiImage: artwork)
                                .resizable()
                                .scaledToFill()
                                .scaleEffect(1.12)
                                .blur(radius: 24)
                                .opacity(0.45)
                        }
                        .clipped()
                }
                LinearGradient(
                    colors: [Color.black.opacity(0.22), Color.black.opacity(0.42)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .clipped()
    }
}

// MARK: - Unified Studio-Grade 64-Bit CoreAudio DSP Engine (Lookahead Limiter, DJ Automix, Zero Audio-Thread Deinit!)

@MainActor
@Observable
final class AudioPlaybackEngine {
    var playing = false
    var isBuffering = false
    var preparingLocalDSP = false
    var seconds: Double = 0
    var duration: Double = 12
    var shouldAdvance = false
    var usingVLC = false
    var streamingTapActive = false
    var activeURLAsset: AVURLAsset?
    var isAutomixing = false
    var automixNextTitle: String?
    private(set) var loadedItemID: String?

    var spatialMode: SpatialAudioMode = .normal
    var speedPreset: AudioSpeedPreset = .normal
    var vibeMode: AudioVibeMode = .none
    var ambientLayer: AmbientBeatLayer = .none
    var ambientLevel: Float = 0.35

    private(set) var activeDeckBURL: URL?
    private(set) var activeDeckBTitle: String?

    var isUsingLocalDSPEngine: Bool { usingEngine }
    var isLiveDSPActive: Bool { usingEngine || streamingTapActive }

    var effectiveVarispeedRate: Float {
        customVarispeedRate ?? speedPreset.varispeedRate
    }

    var effectiveReverbMix: Float {
        customReverbMix ?? min(0.74, (spatialMode.reverbWetDryMix + speedPreset.extraReverbWetDry) / 100.0)
    }

    var isAnyEffectRequested: Bool {
        spatialMode != .normal
            || speedPreset.requiresLocalEngineDSP
            || vibeMode != .none
            || ambientLayer != .none
            || lastBass > 0.1
            || lastBands.contains { abs($0) > 0.1 }
            || (customReverbMix ?? 0) > 0.01
    }

    /// True when streaming via AVPlayer, DSP is requested, and MTAudioProcessingTap has NOT verified live execution.
    var requiresLocalEngineFallback: Bool {
        guard !usingEngine, !usingVLC, player != nil else { return false }
        guard !streamingTapActive else { return false }
        return isAnyEffectRequested
    }

    /// True once AVPlayer has been playing for >= 0.8s without the streaming tap firing while effects are active (at most once per stream generation).
    var needsAutoFallbackUpgrade: Bool {
        guard requiresLocalEngineFallback, playing, !isBuffering else { return false }
        guard fallbackAttemptedStreamGen != streamGeneration else { return false }
        guard let started = streamPlaybackStartedAt else { return false }
        return Date().timeIntervalSince(started) >= 0.8
    }

    func markFallbackAttempted() {
        fallbackAttemptedStreamGen = streamGeneration
    }

    let dspProcessor = MeineAudioDSPProcessor()

    private var player: AVPlayer?
    private var tapHandle: StreamingAudioTapBridge.TapHandle?
    private var streamPlaybackStartedAt: Date?
    private var fallbackAttemptedStreamGen: UInt64?
    private nonisolated(unsafe) var endObserver: NSObjectProtocol?
    private nonisolated(unsafe) var policyObserver: NSObjectProtocol?
    private nonisolated(unsafe) var interruptionObserver: NSObjectProtocol?
    private nonisolated(unsafe) var configChangeObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var tapAttachTask: Task<Void, Never>?
    private var localEngineStartTask: Task<Void, Never>?

    private var remainingMirrors: [URL] = []
    private var originalStreamURL: URL?
    private var currentLocalEngineURL: URL?
    private var streamGeneration: UInt64 = 0
    private var engineGeneration: UInt64 = 0
    private var lastDeckBGainA: Float = 1.0
    private var lastDeckBGainB: Float = 0.0
    private var lastDeckBOffset: Double = 0

    private var lastBands: [Float] = Array(repeating: 0, count: 10)
    private var lastBass: Float = 0
    private var lastReplayGain = true
    private var lastBadge: String?
    private var lastSeek: Double = 0
    private var lastAppliedVolume: Float = -1

    private var customVarispeedRate: Float?
    private var customReverbMix: Float?

    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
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

    #if canImport(VLCKitSPM)
    private var vlcPlayer: VLCMediaPlayer?
    #endif

    init() {
        log("INIT", "AudioPlaybackEngine v2.4 initialized")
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
        syncDSPParameters()
    }

    deinit {
        if let policyObserver { NotificationCenter.default.removeObserver(policyObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let configChangeObserver { NotificationCenter.default.removeObserver(configChangeObserver) }
    }

    private func log(_ category: String, _ message: String) {
        diagnosticEntries.append(AudioDiagnosticEntry(timestamp: Date(), category: category, message: message))
        if diagnosticEntries.count > 160 {
            diagnosticEntries.removeFirst(diagnosticEntries.count - 160)
        }
    }

    func spectrumBars() -> [Float] {
        dspProcessor.snapshotSpectrumBars()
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
            "=== MEINE v2.4 AUDIO DIAGNOSTIC LOG ===",
            "Generated: \(df.string(from: Date()))",
            "Track: \(track?.title ?? "None") | Artist: \(track?.artist ?? "-") | Badge: \(track?.badge ?? "-")",
            "Backend: \(backend) | LiveDSP: \(isLiveDSPActive) | TapVerified: \(streamingTapActive) | Playing: \(playing)",
            "Position: \(String(format: "%.2f", seconds))s / \(String(format: "%.2f", duration))s | SampleRate: \(Int(sampleRate)) Hz",
            "Spatial: \(spatialMode.title) | Vibe: \(vibeMode.title) | Ambient: \(ambientLayer.title) (\(Int(ambientLevel * 100))%)",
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
        if usingEngine, let core = ringCore {
            return core.currentSeconds()
        }
        if let item = player?.currentItem {
            let t = item.currentTime().seconds
            if t.isFinite { return max(0, t) }
        }
        return seconds
    }

    private func currentLinearVolume() -> Float {
        min(1.5, max(0, userVolume * duck * sleepGain * replayGainLinear))
    }

    private func syncDSPParameters() {
        let params = AudioDSPParameters(
            eqGains: lastBands.count == 10 ? lastBands : Array(repeating: 0, count: 10),
            bassBoostDB: lastBass,
            spatialMode: spatialMode,
            vibeMode: vibeMode,
            reverbMix: effectiveReverbMix,
            outputGain: usingEngine ? currentLinearVolume() : 1.0,
            ambientLayer: ambientLayer,
            ambientLevel: ambientLevel,
            stereoWidth: vibeMode == .remix ? 1.45 : 1.0
        )
        dspProcessor.updateParameters(params)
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

        if usingEngine {
            let r = effectiveVarispeedRate
            varispeed?.rate = r
            varispeed?.bypass = abs(r - 1.0) < 0.005
            preparingLocalDSP = false
        } else if let player {
            player.currentItem?.audioTimePitchAlgorithm = .varispeed
            if playing {
                player.rate = effectiveVarispeedRate
            }
        }
        #if canImport(VLCKitSPM)
        if usingVLC, let vp = vlcPlayer {
            vp.rate = effectiveVarispeedRate
        }
        #endif
    }

    func setCustomVarispeedRate(_ rate: Float) {
        customVarispeedRate = min(max(rate, 0.60), 1.55)
        let r = effectiveVarispeedRate
        if usingEngine {
            varispeed?.rate = r
            varispeed?.bypass = abs(r - 1.0) < 0.005
        } else if let player, playing {
            player.currentItem?.audioTimePitchAlgorithm = .varispeed
            player.rate = r
        }
    }

    func clearCustomVarispeedOverride() {
        customVarispeedRate = nil
        let r = effectiveVarispeedRate
        if usingEngine {
            varispeed?.rate = r
            varispeed?.bypass = abs(r - 1.0) < 0.005
        }
    }

    func setCustomReverbMix(_ mix: Float) {
        customReverbMix = min(max(mix, 0), 0.78)
        syncDSPParameters()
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

    func startAutomix(nextURL: URL, nextTitle: String, duration: Double) {
        guard usingEngine, let core = ringCore else { return }
        isAutomixing = true
        automixNextTitle = nextTitle
        core.beginAutomix(nextURL: nextURL, durationSeconds: duration)
        log("AUTOMIX", "Equal-power + 240Hz bass-swap into '\(nextTitle)' over \(String(format: "%.1f", duration))s")
    }

    func cancelAutomix() {
        isAutomixing = false
        automixNextTitle = nil
        ringCore?.cancelAutomix()
    }

    /// Reconciles UI Automix banner state if Deck B failed to decode or aborted on the worker queue.
    func syncAutomixState() {
        if isAutomixing && !(ringCore?.hasActiveAutomix() ?? false) {
            isAutomixing = false
            automixNextTitle = nil
        }
    }

    func consumeAutomixCompleted() -> (completed: Bool, elapsedSeconds: Double) {
        guard usingEngine, let core = ringCore else { return (false, 0) }
        let res = core.consumeAutomixCompleted()
        if res.completed {
            isAutomixing = false
            automixNextTitle = nil
            log("AUTOMIX", "Completed seamless transition (incoming elapsed \(String(format: "%.2f", res.elapsedSeconds))s)")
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
        let proc = dspProcessor
        let rate = effectiveVarispeedRate

        do {
            // Prepare & prefill AVAudioFile + RingBuffer completely OFF MainActor (zero UI hitch!)
            let prepared = try await prepareAndStartRingEngineAsync(
                url: localURL,
                seek: livePos,
                replayGain: rgEnabled,
                processor: proc,
                rate: rate
            )
            guard !Task.isCancelled, self.streamGeneration == gen, !self.usingEngine else {
                prepared.engine.stop()
                prepared.core.close()
                return
            }
            let freshPos = currentLiveSeconds(at: Date())
            let stillPlaying = playing
            if abs(freshPos - livePos) > 0.18 {
                prepared.core.seek(to: freshPos)
            }
            log("HOTSWAP", "Upgraded to local RingBuffer AVAudioEngine at \(String(format: "%.2f", freshPos))s (playing=\(stillPlaying))")
            streamGeneration &+= 1
            clearStreamPlayerAndObservers()
            commitPreparedRingEngine(prepared, url: localURL, seek: freshPos, autoPlay: stillPlaying)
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
        let proc = dspProcessor
        let rate = effectiveVarispeedRate
        localEngineStartTask?.cancel()
        localEngineStartTask = Task { [weak self] in
            guard let self else { return }
            do {
                let prepared = try await prepareAndStartRingEngineAsync(
                    url: url,
                    seek: seek,
                    replayGain: rgEnabled,
                    processor: proc,
                    rate: rate
                )
                guard !Task.isCancelled, self.engineGeneration == gen else {
                    prepared.engine.stop()
                    prepared.core.close()
                    return
                }
                self.commitPreparedRingEngine(prepared, url: url, seek: seek, autoPlay: autoPlay)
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
            engine.prepare()
            try engine.start()
            log("ENGINE", "AVAudioEngine restarted cleanly")
            return true
        } catch {
            log("ENGINE_ERR", "AVAudioEngine restart failed: \(error.localizedDescription)")
            return false
        }
    }

    func play(
        item: CatalogItem,
        seek: Double,
        bands: [Float],
        bass: Float,
        replayGain: Bool,
        hud: (String) -> Void
    ) {
        stop()
        self.loadedItemID = item.id
        self.duck = 1.0
        self.sleepGain = 1.0
        self.seconds = seek
        self.lastBands = bands.count == 10 ? bands : Array(repeating: 0, count: 10)
        self.lastBass = bass
        self.lastReplayGain = replayGain
        self.lastBadge = item.badge
        self.lastSeek = seek
        self.lastAppliedVolume = -1
        self.remainingMirrors = item.mirrors.compactMap(MediaLocator.url)
        self.measuredRMS = 0.24
        self.measuredPeak = 0.92
        self.replayGainLinear = replayGain ? ReplayGainDSP.linearGain(rms: measuredRMS, peak: measuredPeak) : 1.0
        dspProcessor.resetState()
        syncDSPParameters()

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        try? AVAudioSession.sharedInstance().setActive(true)

        let url = item.streamURL.flatMap(MediaLocator.url)
        self.originalStreamURL = url
        log("PLAY", "Start '\(item.title)' seek=\(String(format: "%.1f", seek))s scheme=\(url?.scheme ?? "none")")

        #if canImport(VLCKitSPM)
        if let url, AudioFormatSupport.requiresExtendedDecoder(badge: item.badge, url: url) {
            startVLC(url: url, seek: seek, bands: bands, bass: bass)
            return
        }
        #endif

        if let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            startFastStreaming(url: url, badge: item.badge, seek: seek)
            return
        }

        do {
            let localURL = try previewURL(for: item)
            let gen = engineGeneration
            let proc = dspProcessor
            let rate = effectiveVarispeedRate
            isBuffering = true
            localEngineStartTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let prepared = try await prepareAndStartRingEngineAsync(
                        url: localURL,
                        seek: seek,
                        replayGain: replayGain,
                        processor: proc,
                        rate: rate
                    )
                    guard !Task.isCancelled, self.engineGeneration == gen else {
                        prepared.engine.stop()
                        prepared.core.close()
                        return
                    }
                    self.commitPreparedRingEngine(prepared, url: localURL, seek: seek, autoPlay: true)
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
                    self.fallbackPlayer(seek: seek)
                }
            }
        } catch {
            log("ENGINE_ERR", "Preview URL failed: \(error.localizedDescription)")
            hud("Chuyển sang trình phát dự phòng")
            fallbackPlayer(seek: seek)
        }
    }

    private func startFastStreaming(url: URL, badge: String?, seek: Double) {
        streamGeneration &+= 1
        let gen = streamGeneration
        clearStreamPlayerAndObservers()

        usingEngine = false
        usingVLC = false
        streamingTapActive = false
        tapHandle = nil
        streamPlaybackStartedAt = nil
        isBuffering = true
        syncDSPParameters()

        var options: [String: Any] = [
            AVURLAssetHTTPUserAgentKey: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15"
        ]
        if let mime = AudioFormatSupport.mimeType(forBadge: badge, url: url) {
            options[AVURLAssetOverrideMIMETypeKey] = mime
        }
        let asset = AVURLAsset(url: url, options: options)
        self.activeURLAsset = asset
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.preferredForwardBufferDuration = 2.0
        playerItem.audioTimePitchAlgorithm = .varispeed

        let player = AVPlayer(playerItem: playerItem)
        player.automaticallyWaitsToMinimizeStalling = false
        self.player = player
        playing = true
        applyVolume(force: true)
        observeEnd(player, generation: gen)

        // Prepare real-time MTAudioProcessingTap and ONLY attach if streamGeneration still matches!
        let proc = self.dspProcessor
        tapAttachTask?.cancel()
        tapAttachTask = Task { [weak self] in
            let preparedTap = await StreamingAudioTapBridge.prepareAudioMix(for: asset, processor: proc)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.streamGeneration == gen, self.player?.currentItem === playerItem else { return }
                if let preparedTap {
                    playerItem.audioMix = preparedTap.mix
                    self.tapHandle = preparedTap.handle
                    self.log("TAP", "MTAudioProcessingTap attached; awaiting live Float32 frame verification")
                } else {
                    self.log("TAP", "MTAudioProcessingTap unsupported for stream; local hot-swap armed")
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
                    if self.streamPlaybackStartedAt == nil { self.streamPlaybackStartedAt = Date() }
                    self.log("STREAM", "AVPlayer readyToPlay")
                    if seek > 0 {
                        self.player?.seek(to: CMTime(seconds: seek, preferredTimescale: 600))
                    }
                    if self.playing {
                        self.player?.playImmediately(atRate: self.effectiveVarispeedRate)
                    }
                case .failed:
                    self.log("STREAM_ERR", "AVPlayer failed: \(errDesc ?? "unknown")")
                    self.handleStreamFailure(failedURL: url, generation: gen)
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
                } else if st == .playing {
                    self.isBuffering = false
                    if self.streamPlaybackStartedAt == nil { self.streamPlaybackStartedAt = Date() }
                } else {
                    self.isBuffering = (st == .waitingToPlayAtSpecifiedRate || itemStatus == .unknown)
                }
            }
        }

        player.playImmediately(atRate: effectiveVarispeedRate)
        Task { await loadDuration(player, generation: gen) }
    }

    private func clearStreamPlayerAndObservers() {
        tapAttachTask?.cancel()
        tapAttachTask = nil
        tapHandle = nil
        streamingTapActive = false
        streamPlaybackStartedAt = nil
        fallbackAttemptedStreamGen = nil
        statusObservation?.invalidate()
        statusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        player?.pause()
        player = nil
        activeURLAsset = nil
    }

    private func handleStreamFailure(failedURL: URL, generation: UInt64) {
        guard streamGeneration == generation else { return }
        clearStreamPlayerAndObservers()
        if let nextMirror = remainingMirrors.first {
            remainingMirrors.removeFirst()
            log("FAILOVER", "Switching to mirror \(nextMirror.host ?? "url")")
            startFastStreaming(url: nextMirror, badge: lastBadge, seek: lastSeek)
            return
        }
        #if canImport(VLCKitSPM)
        log("FAILOVER", "Falling back to VLCKit decoder")
        startVLC(url: originalStreamURL ?? failedURL, seek: lastSeek, bands: lastBands, bass: lastBass)
        #else
        isBuffering = false
        preparingLocalDSP = false
        playing = false
        #endif
    }

    #if canImport(VLCKitSPM)
    private func startVLC(url: URL, seek: Double, bands: [Float], bass: Float) {
        let vp = VLCMediaPlayer()
        vp.media = VLCMedia(url: url)
        applyVLCEQ(to: vp, bands: bands, bass: bass)
        vp.play()
        vp.rate = effectiveVarispeedRate
        if seek > 0 {
            vp.time = VLCTime(int: Int32(seek * 1000))
        }
        self.vlcPlayer = vp
        self.usingVLC = true
        self.usingEngine = false
        self.streamingTapActive = false
        self.isBuffering = false
        self.preparingLocalDSP = false
        self.playing = true
        applyVolume(force: true)
        log("VLC", "Started VLCKit playback rate=\(effectiveVarispeedRate)x")
    }

    private func applyVLCEQ(to vp: VLCMediaPlayer, bands: [Float], bass: Float) {
        let vlcEQ = VLCAudioEqualizer()
        vlcEQ.preAmplification = min(12, max(-12, bass * 0.5))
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
            vlcPlayer?.pause()
            playing = false
            return
        }
        #endif
        if usingEngine {
            ringCore?.setPlaying(false)
            if let core = ringCore { seconds = core.currentSeconds() }
        } else {
            player?.pause()
        }
        isBuffering = false
        playing = false
    }

    func resume() {
        #if canImport(VLCKitSPM)
        if usingVLC {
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
                    rebuildRingEngineAfterRouteChange(url: url, seek: seconds, autoPlay: true)
                } else {
                    playing = false
                }
                return
            }
            ringCore?.setPlaying(true)
            playing = true
            applyVolume(force: true)
            return
        } else {
            player?.currentItem?.audioTimePitchAlgorithm = .varispeed
            player?.playImmediately(atRate: effectiveVarispeedRate)
        }
        playing = true
        applyVolume(force: true)
    }

    func stop() {
        streamGeneration &+= 1
        engineGeneration &+= 1
        wasPlayingBeforeInterruption = false
        localEngineStartTask?.cancel()
        localEngineStartTask = nil
        clearStreamPlayerAndObservers()
        if let configChangeObserver { NotificationCenter.default.removeObserver(configChangeObserver) }
        configChangeObserver = nil
        #if canImport(VLCKitSPM)
        vlcPlayer?.stop()
        vlcPlayer = nil
        #endif
        // CRITICAL (P0-4): Stop & detach AVAudioEngine/sourceNode BEFORE releasing ringCore
        // so AudioRingBufferCore.deinit NEVER executes on the real-time CoreAudio render thread!
        engine?.stop()
        engine = nil
        sourceNode = nil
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
        loadedItemID = nil
        isAutomixing = false
        automixNextTitle = nil
        playing = false
        isBuffering = false
        preparingLocalDSP = false
        shouldAdvance = false
        usingEngine = false
        usingVLC = false
    }

    func seek(to value: Double) {
        let target = min(max(0, value), max(duration - 0.05, 0))
        seconds = target
        if isAutomixing {
            isAutomixing = false
            automixNextTitle = nil
        }
        #if canImport(VLCKitSPM)
        if usingVLC {
            vlcPlayer?.time = VLCTime(int: Int32(target * 1000))
            return
        }
        #endif
        if usingEngine {
            ringCore?.seek(to: target)
        } else {
            player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        }
    }

    func apply(bands: [Float], bass: Float) {
        self.lastBands = bands.count == 10 ? bands : Array(repeating: 0, count: 10)
        self.lastBass = bass
        syncDSPParameters()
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

    func tick(date: Date, crossfade: Double, replayGain: Bool) {
        self.lastReplayGain = replayGain
        self.replayGainLinear = replayGain ? ReplayGainDSP.linearGain(rms: measuredRMS, peak: measuredPeak) : 1.0

        #if canImport(VLCKitSPM)
        if usingVLC, let vp = vlcPlayer {
            let ms = Double(vp.time.intValue)
            if ms >= 0 { seconds = ms / 1000.0 }
            if let lenMs = vp.media?.length.intValue, lenMs > 0 {
                duration = Double(lenMs) / 1000.0
            }
            if vp.state == .stopped && playing && seconds > 1 {
                shouldAdvance = true
                playing = false
            }
            applyVolume()
            return
        }
        #endif

        if usingEngine, let core = ringCore {
            if playing {
                seconds = core.currentSeconds()
            }
            let remaining = duration - seconds
            if playing, remaining < crossfade, remaining > 0 {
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
            }
        } else if let item = player?.currentItem {
            // Confirm verified live tap execution from real Float32 render callback!
            if !streamingTapActive, let h = tapHandle, h.hasProcessedAudio {
                streamingTapActive = true
                preparingLocalDSP = false
                log("TAP", "Verified live Float32 audio frames flowing through MTAudioProcessingTap!")
            }
            let current = item.currentTime().seconds
            if current.isFinite { seconds = current }
            let length = item.duration.seconds
            if length.isFinite, length > 0 { duration = length }
            let remaining = duration - seconds
            if playing, remaining < crossfade, remaining > 0 {
                userVolume = max(0.05, Float(remaining / max(crossfade, 0.5)))
                fading = true
            } else if fading, remaining >= crossfade {
                userVolume = 1
                fading = false
            }
            applyVolume()
        }
    }

    // MARK: - Off-MainActor Ring-Buffer AVAudioSourceNode Graph Builder

    private struct PreparedRingEngine: @unchecked Sendable {
        let core: AudioRingBufferCore
        let engine: AVAudioEngine
        let sourceNode: AVAudioSourceNode
        let varispeed: AVAudioUnitVarispeed
        let rms: Float
        let peak: Float
        let replayGainLinear: Float
    }

    private nonisolated func prepareAndStartRingEngineAsync(
        url: URL,
        seek: Double,
        replayGain: Bool,
        processor: MeineAudioDSPProcessor,
        rate: Float
    ) async throws -> PreparedRingEngine {
        try await Task.detached(priority: .userInitiated) {
            let loudness = Self.measureLoudness(at: url)
            let rgLinear = replayGain ? ReplayGainDSP.linearGain(rms: loudness.rms, peak: loudness.peak) : 1.0
            let core = try AudioRingBufferCore(url: url, processor: processor)
            core.startDecodeWorker(initialSeconds: seek)

            guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: core.sampleRate, channels: 2) else {
                core.close()
                throw NSError(domain: "MeineAudio", code: -2, userInfo: [NSLocalizedDescriptionKey: "Không tạo được định dạng stereo"])
            }

            // Hint hardware DAC sample rate to match source audio (reduces unnecessary mixer resampling artifacts)
            try? AVAudioSession.sharedInstance().setPreferredSampleRate(core.sampleRate)

            let audioEngine = AVAudioEngine()
            let srcNode = AVAudioSourceNode(format: stereoFormat) { [weak core] _, _, frameCount, audioBufferList -> OSStatus in
                guard let core else { return noErr }
                core.render(frameCount: Int(frameCount), audioBufferList: audioBufferList)
                return noErr
            }
            let speedUnit = AVAudioUnitVarispeed()
            speedUnit.rate = rate
            speedUnit.bypass = abs(rate - 1.0) < 0.005

            audioEngine.attach(srcNode)
            audioEngine.attach(speedUnit)
            audioEngine.connect(srcNode, to: speedUnit, format: stereoFormat)
            audioEngine.connect(speedUnit, to: audioEngine.mainMixerNode, format: stereoFormat)

            audioEngine.prepare()
            do {
                try audioEngine.start()
            } catch {
                core.close()
                throw error
            }

            return PreparedRingEngine(
                core: core,
                engine: audioEngine,
                sourceNode: srcNode,
                varispeed: speedUnit,
                rms: loudness.rms,
                peak: loudness.peak,
                replayGainLinear: rgLinear
            )
        }.value
    }

    private func commitPreparedRingEngine(_ prepared: PreparedRingEngine, url: URL, seek: Double, autoPlay: Bool) {
        engineGeneration &+= 1
        let gen = engineGeneration
        // Stop outgoing engine BEFORE closing outgoing ringCore (P0-4 safety)
        engine?.stop()
        engine = nil
        sourceNode = nil
        varispeed = nil
        ringCore?.close()
        ringCore = nil

        self.currentLocalEngineURL = url
        self.measuredRMS = prepared.rms
        self.measuredPeak = prepared.peak
        self.replayGainLinear = prepared.replayGainLinear
        self.ringCore = prepared.core
        self.engine = prepared.engine
        self.sourceNode = prepared.sourceNode
        self.varispeed = prepared.varispeed
        self.sampleRate = prepared.core.sampleRate
        self.duration = prepared.core.duration
        self.seconds = seek
        self.usingEngine = true
        self.usingVLC = false
        self.streamingTapActive = false
        self.isBuffering = false
        self.preparingLocalDSP = false
        self.lastAppliedVolume = -1

        observeEngineConfigurationChange(prepared.engine, generation: gen)
        syncDSPParameters()
        applyVolume(force: true)
        prepared.core.setPlaying(autoPlay)
        playing = autoPlay
        log("ENGINE", "RingBuffer AVAudioEngine live sr=\(Int(sampleRate))Hz dur=\(String(format: "%.1f", duration))s rate=\(String(format: "%.2fx", effectiveVarispeedRate))")
    }

    private nonisolated static func measureLoudness(at url: URL) -> (rms: Float, peak: Float) {
        guard let file = try? AVAudioFile(forReading: url) else { return (0.24, 0.92) }
        let format = file.processingFormat
        let framesToRead = AVAudioFrameCount(min(file.length, 65_536))
        guard framesToRead > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: framesToRead) else {
            return (0.24, 0.92)
        }
        do {
            try file.read(into: buffer, frameCount: framesToRead)
        } catch {
            return (0.24, 0.92)
        }
        guard let channelData = buffer.floatChannelData, buffer.frameLength > 0 else {
            return (0.24, 0.92)
        }
        let chCount = Int(format.channelCount)
        let len = Int(buffer.frameLength)
        var sumSq: Double = 0
        var peak: Float = 0
        for c in 0..<chCount {
            let ptr = channelData[c]
            for i in 0..<len {
                let s = abs(ptr[i])
                if s > peak { peak = s }
                sumSq += Double(s * s)
            }
        }
        let total = Double(max(1, chCount * len))
        let rms = Float(sqrt(sumSq / total))
        return (max(rms, 0.001), max(peak, 0.001))
    }

    private func previewURL(for item: CatalogItem) throws -> URL {
        if let string = item.streamURL, let url = MediaLocator.url(for: string), url.isFileURL {
            return url
        }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let url = caches.appendingPathComponent("meine-tone-v2-\(item.id).wav")
        if !FileManager.default.fileExists(atPath: url.path) {
            try ToneSynth.writePreviewWAV(to: url)
        }
        return url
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
        observeEnd(player, generation: gen)
    }

    private func observeEnd(_ player: AVPlayer, generation gen: UInt64) {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player.currentItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.streamGeneration == gen else { return }
                self.shouldAdvance = true
                self.playing = false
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
            vlcPlayer?.audio?.volume = Int32(min(150, max(0, Int(value * 100))))
            return
        }
        #endif
        if usingEngine {
            engine?.mainMixerNode.outputVolume = 1.0
            syncDSPParameters()
        } else {
            player?.volume = min(1.0, value)
        }
    }
}
