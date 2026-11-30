import AVFoundation
import MediaPlayer
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
#if canImport(VLCKitSPM)
import VLCKitSPM
#endif

struct AudioPlayerView: View {
    var sourceID: SourceID
    var item: CatalogItem

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var queue: [CatalogItem] = []
    @State private var queueIndex = 0
    @State private var shuffle = false
    @State private var repeatMode: RepeatMode = .off
    @State private var order: [Int] = []
    @State private var parsedLines: [LyricLine] = []
    @State private var lyricSyncMode: LyricSyncMode = .lineSynced
    @State private var lyricFormat: LyricFormat = .lrc
    @State private var loadingLyrics = false
    @State private var embeddedArtist: String?
    @State private var embeddedTitle: String?
    @State private var metadataTask: Task<Void, Never>?
    @State private var prefetchTask: Task<Void, Never>?
    @State private var playTask: Task<Void, Never>?
    @State private var artworkTask: Task<Void, Never>?
    @State private var dspCacheTask: Task<Void, Never>?
    @State private var scrubPreview: Double?
    @State private var tickDate = Date()

    // Lyric & Backdrop display
    @State private var lyricsFull = false
    @State private var showHalfLyrics = true
    @State private var lyricFontScale: Double = 1.0
    @State private var backdropMode: AudioBackdropMode = .fluidMesh
    @State private var customPhotoItem: PhotosPickerItem?
    @State private var customPhotoImage: UIImage?
    @State private var artworkImage: UIImage?
    @State private var meshColors: [Color] = ArtworkColorExtractor.deterministicPalette(for: "meine")
    @State private var showFullChromeOverlay = false
    @State private var showQueue = false
    @State private var showPlayTip = false
    @State private var suppressPlayTap = false

    // Contextual drawers & sheets
    @State private var audioModeOpen = false
    @State private var eqOpen = false
    @State private var styleOpen = false
    @State private var sleepOpen = false
    @State private var shareOpen = false
    @State private var showLyricFontPicker = false
    @State private var showDiagnosticShare = false
    @State private var diagnosticLogText = ""

    // Audiophile DSP state (mirrored to AppModel for background continuity)
    @State private var bands: [Float] = Array(repeating: 0, count: 10)
    @State private var bassBoost: Float = 0
    @State private var crossfade: Double = 3
    @State private var replayGainEnabled = true
    @State private var gaplessEnabled = true
    @State private var activePreset: AudioEQPreset = .flat
    @State private var spatialMode: SpatialAudioMode = .normal
    @State private var speedPreset: AudioSpeedPreset = .normal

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

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let chromeShown = !lyricsFull || showFullChromeOverlay || lines.isEmpty
            ZStack {
                backdropView
                VStack(spacing: 0) {
                    if chromeShown {
                        topChrome
                            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    }

                    if isLandscape && !lyricsFull {
                        HStack(spacing: 22) {
                            VStack(spacing: 12) {
                                compactVinylDisc(compactSize: 132)
                                timeline
                                transport(now: tickDate)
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
                        stageView
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if chromeShown {
                        VStack(spacing: 10) {
                            if !isLandscape || lyricsFull {
                                timeline
                                transport(now: tickDate)
                            }
                            bottomChrome
                        }
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
            }
        }
        .preferredColorScheme(backdropMode == .solidHSB ? (app.theme.ink == .light ? .dark : .light) : .dark)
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
        .onChange(of: customPhotoItem) { _, picked in
            Task {
                if let data = try? await picked?.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    customPhotoImage = img
                    backdropMode = .personalPhoto
                }
            }
        }
        .onDisappear {
            // Keep shared audioEngine alive in background so Novel TTS 20% ducking and Now Playing mini-bar work!
            playTask?.cancel()
            artworkTask?.cancel()
            metadataTask?.cancel()
            prefetchTask?.cancel()
            dspCacheTask?.cancel()
            dspCacheTask = nil
            engine.preparingLocalDSP = false
            app.isAudioPlayerVisible = false
            persist()
        }
        .contextualDrawer(isPresented: $audioModeOpen) { audioModeDrawer }
        .contextualDrawer(isPresented: $eqOpen) { eqDrawer }
        .contextualDrawer(isPresented: $styleOpen) { styleDrawer }
        .contextualDrawer(isPresented: $sleepOpen) { sleepDrawer }
        .sheet(isPresented: $shareOpen) { shareCardSheet }
    }

    private func playbackPollLoop() async {
        while !Task.isCancelled {
            let now = Date()
            tickDate = now
            engine.tick(date: now, crossfade: crossfade, replayGain: replayGainEnabled)
            applySleep(now: now)
            if engine.shouldAdvance {
                engine.shouldAdvance = false
                advance(automatic: true)
            }
            if now.timeIntervalSince(lastSaved) >= ResumePolicy.autosaveInterval {
                persist()
                lastSaved = now
            }
            let sleepNS: UInt64 = (spatialMode == .eightD && engine.playing) ? 45_000_000 : 120_000_000
            try? await Task.sleep(nanoseconds: sleepNS)
        }
    }

    // MARK: - Derived Properties

    private var current: CatalogItem {
        guard queue.indices.contains(queueIndex) else { return item }
        return queue[queueIndex]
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

    private var stageInk: Color {
        backdropMode == .solidHSB ? app.theme.inkColor : Color(hex: "#F5F5F7")
    }

    private var stageSecondaryInk: Color {
        stageInk.opacity(0.74)
    }

    private var activeDSPBadgeText: String? {
        var parts: [String] = []
        if spatialMode == .eightD { parts.append("8D") }
        else if spatialMode == .concertHall { parts.append("HALL") }
        if speedPreset != .normal {
            parts.append(String(format: "%.2gx", speedPreset.varispeedRate))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - 3 Backdrop Options (Native 120Hz ProMotion Fluid Mesh / Solid HSB / Personal Photo)

    @ViewBuilder
    private var backdropView: some View {
        switch backdropMode {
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
                    GeometryReader { geo in
                        Rectangle()
                            .fill(.black)
                            .colorEffect(
                                ShaderLibrary.meineFluidMesh(
                                    .float2(Float(geo.size.width), Float(geo.size.height)),
                                    .float(elapsed),
                                    .color(c0),
                                    .color(c1),
                                    .color(c2),
                                    .color(c3)
                                )
                            )
                    }
                }
                .ignoresSafeArea()
            }
        case .solidHSB:
            app.theme.backgroundColor.ignoresSafeArea()
        case .personalPhoto:
            ZStack {
                if let customPhotoImage {
                    Image(uiImage: customPhotoImage)
                        .resizable()
                        .scaledToFill()
                        .ignoresSafeArea()
                        .blur(radius: 4)
                    Color.black.opacity(0.46).ignoresSafeArea()
                } else {
                    LinearGradient(
                        colors: [Color(hex: "#1A2634"), Color(hex: "#0D131A")],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()
                }
            }
        }
    }

    // MARK: - Top & Bottom Icon-First Chrome

    private var topChrome: some View {
        HStack(spacing: 4) {
            IconButton(systemName: "chevron.down", tooltip: "Thu gọn trình phát") {
                persist()
                dismiss()
            }
            Spacer()
            if let dspText = activeDSPBadgeText {
                Button {
                    HapticTap.light()
                    audioModeOpen = true
                } label: {
                    Text(dspText)
                        .font(.system(.caption2, design: .monospaced).weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chế độ âm thanh đang bật: \(dspText)")
            }
            if engine.usingVLC {
                Text("VLC")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.ultraThinMaterial, in: Capsule())
                    .accessibilityLabel("Đang giải mã bằng VLC Lossless")
            }
            IconButton(
                systemName: "headphones",
                tooltip: "Chế độ âm thanh (8D / Phòng hoà nhạc / Slowed & Nightcore)",
                isActive: audioModeOpen || spatialMode != .normal || speedPreset != .normal
            ) {
                audioModeOpen = true
            }
            IconButton(systemName: "slider.vertical.3", tooltip: "10-Band EQ & Bass Boost", isActive: eqOpen) {
                eqOpen = true
            }
            IconButton(systemName: backdropMode.symbol, tooltip: "Nền sóng màu & Font chữ lời nhạc", isActive: styleOpen) {
                styleOpen = true
            }
            IconButton(systemName: "text.quote", tooltip: "Thiệp trích dẫn lời nhạc") {
                sharePicks = lines.isEmpty ? [] : [activeLine]
                shareOpen = true
            }
        }
        .foregroundStyle(stageInk)
    }

    private var bottomChrome: some View {
        HStack(spacing: 6) {
            IconButton(
                systemName: lyricsFull ? "arrow.down.right.and.arrow.up.left" : "quote.bubble.fill",
                tooltip: lyricsFull ? "Chế độ nửa màn hình" : "Lời toàn màn hình",
                isActive: lyricsFull
            ) {
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
                    lyricsFull.toggle()
                    showFullChromeOverlay = false
                }
            }
            IconButton(
                systemName: "list.bullet",
                tooltip: "Hàng đợi phát",
                isActive: showQueue
            ) {
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) { showQueue.toggle() }
            }
            Spacer()
            IconButton(
                systemName: app.inVault(sourceID: sourceID, item: current) ? "bookmark.fill" : "bookmark",
                tooltip: "Thư viện riêng",
                isActive: app.inVault(sourceID: sourceID, item: current)
            ) {
                app.toggleVault(sourceID: sourceID, item: current)
            }
            IconButton(
                systemName: "moon.zzz",
                tooltip: "Hẹn giờ tắt thông minh",
                isActive: app.sleepTimer.deadline != nil || app.sleepTimer.endOfTrack
            ) {
                sleepOpen = true
            }
        }
        .foregroundStyle(stageInk)
    }

    // MARK: - Stage (Full-Screen Flowing Lyrics vs Half-Screen Vinyl + Lyrics + Queue)

    @ViewBuilder
    private var stageView: some View {
        if lyricsFull {
            dynamicLyricsList(centered: false)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                        showFullChromeOverlay.toggle()
                    }
                }
        } else {
            VStack(spacing: 14) {
                if showHalfLyrics && !lines.isEmpty {
                    dynamicLyricsList(centered: true)
                        .frame(maxHeight: 240)
                }

                if showQueue {
                    queuePanel
                } else {
                    compactVinylDisc(compactSize: showHalfLyrics && !lines.isEmpty ? 156 : 230)
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func compactVinylDisc(compactSize: CGFloat) -> some View {
        VStack(spacing: 14) {
            ZStack {
                if let artworkImage {
                    Image(uiImage: artworkImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: compactSize, height: compactSize)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(stageInk.opacity(0.24), lineWidth: 3))
                        .overlay(Circle().fill(app.theme.activeColor).frame(width: 24, height: 24))
                } else {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [stageInk.opacity(0.14), app.theme.primaryColor.opacity(0.82), Color(hex: "#0E1621")],
                                center: .center,
                                startRadius: 16,
                                endRadius: compactSize * 0.56
                            )
                        )
                        .frame(width: compactSize, height: compactSize)
                        .overlay {
                            Circle().strokeBorder(stageInk.opacity(0.20), lineWidth: 6)
                            Circle().strokeBorder(stageInk.opacity(0.10), lineWidth: 1).padding(20)
                            Image(systemName: current.symbol.contains(".") ? current.symbol : "music.note")
                                .font(.system(size: compactSize * 0.24, weight: .light))
                                .foregroundStyle(stageInk.opacity(0.9))
                                .accessibilityHidden(true)
                        }
                }
            }
            .rotationEffect(.degrees(engine.playing && !reduceMotion ? engine.seconds * 16 : 0))
            .shadow(color: Color.black.opacity(0.28), radius: 22, y: 12)
            .onTapGesture {
                HapticTap.selection()
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) { showHalfLyrics.toggle() }
            }

            VStack(spacing: 4) {
                Text(embeddedTitle ?? current.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(stageInk)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if engine.isBuffering || engine.preparingLocalDSP {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(stageInk)
                    }
                    Text(
                        engine.isBuffering
                            ? "Đang đệm luồng âm thanh…"
                            : (engine.preparingLocalDSP ? "Đang chuẩn bị DSP không gian…" : (embeddedArtist ?? current.artist ?? current.subtitle))
                    )
                    .font(.subheadline)
                    .foregroundStyle(stageSecondaryInk)
                    .lineLimit(1)
                }
            }
        }
    }

    private var queuePanel: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(Array(queue.enumerated()), id: \.element.id) { idx, track in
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
                            isPlayingTrack ? stageInk.opacity(0.14) : stageInk.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxHeight: 220)
    }

    private func lyricBadgeLabel(for track: CatalogItem) -> String? {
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

    /// True Sync-Granularity Lyrics Renderer:
    /// - `.wordSynced` (ELRC / TTML spans / YRC / KRC / QRC / ASS karaoke): 60–120fps `TimelineView` word-by-word illumination.
    /// - `.lineSynced` (standard LRC / SRT / line-only TTML / plain ASS): pure sentence-by-sentence (`theo câu`) highlight without fake word timings.
    /// - `.unsynced`: clean static lyrics view.
    private func dynamicLyricsList(centered: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: centered ? .center : .leading, spacing: lyricsFull ? 22 : 14) {
                    if loadingLyrics && lines.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().tint(stageInk)
                            Text("Đang tải lời bài hát…")
                                .font(.subheadline)
                                .foregroundStyle(stageSecondaryInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 56)
                    } else if lines.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "quote.bubble")
                                .font(.title2)
                                .foregroundStyle(stageSecondaryInk.opacity(0.7))
                            Text("Chưa có lời cho bài hát này")
                                .font(.subheadline)
                                .foregroundStyle(stageSecondaryInk)
                            if lyricsFull {
                                Button("Quay lại đĩa nhạc") {
                                    HapticTap.light()
                                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
                                        lyricsFull = false
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(stageInk)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(stageInk.opacity(0.14), in: Capsule())
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                    } else {
                        Color.clear.frame(height: lyricsFull ? 24 : 6)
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
                        .background(stageInk.opacity(0.09), in: Capsule())
                        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)

                        ForEach(lines) { line in
                            let isActive = lyricsAreSynced ? (line.id == activeLine) : true
                            let distance = lyricsAreSynced ? abs(line.id - activeLine) : 0
                            let blurRadius: CGFloat = (!lyricsAreSynced || isActive) ? 0 : min(CGFloat(distance) * 1.05, 3.0)
                            let lineOpacity: Double = !lyricsAreSynced ? 0.90 : (isActive ? 1.0 : max(0.24, 0.56 - Double(distance) * 0.12))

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
                                    engine.seek(to: line.time)
                                }
                                .animation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.42, dampingFraction: 0.78), value: activeLine)
                        }
                        Color.clear.frame(height: lyricsFull ? 80 : 18)
                    }
                }
                .padding(.vertical, 8)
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
                // Pure line-synced (`theo câu`) or inactive/unsynced line
                Text(line.text)
                    .font(font.weight(isActive ? .bold : .medium))
                    .foregroundColor(stageInk)
            }

            if let trans = line.translation, !trans.isEmpty {
                let subFont = CustomFontManager.resolvedFont(
                    choice: app.theme.lyricFontName,
                    size: max(12, scaledSize * 0.68),
                    fallbackDesign: .default
                )
                Text(trans)
                    .font(subFont.weight(isActive ? .medium : .regular))
                    .foregroundStyle(isActive ? stageInk.opacity(0.84) : stageSecondaryInk.opacity(0.72))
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

    // MARK: - Timeline (Seek on Release) & Transport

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
                        engine.seek(to: target)
                        scrubPreview = nil
                        updateNowPlaying()
                    }
                }
            )
            .tint(app.theme.primaryColor)
            .accessibilityLabel("Tiến trình bài hát")

            HStack {
                Text(TimeCodes.format(shownSeconds)).font(.caption2.monospacedDigit())
                Spacer()
                Text("-\(TimeCodes.format(max(engine.duration - shownSeconds, 0)))").font(.caption2.monospacedDigit())
            }
            .foregroundStyle(stageSecondaryInk)
        }
    }

    private func transport(now: Date) -> some View {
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
                    .foregroundStyle(backdropMode == .solidHSB ? app.theme.backgroundColor : Color(hex: "#0D131A"))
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
            if let left = sleepLeft(now: now) {
                Text("Hẹn tắt · \(left)")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(app.theme.primaryColor)
                    .offset(y: -20)
            }
        }
    }

    // MARK: - In-Context Drawer 1: 10-Band Audiophile EQ & ReplayGain

    private var eqDrawer: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("10-Band Audiophile Equalizer")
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
                            engine.apply(bands: bands, bass: bassBoost)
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

            // Custom vertical EQ sliders in horizontal ScrollView so every band meets Apple HIG 44pt width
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
                                    engine.apply(bands: bands, bass: bassBoost)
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
                    Text("Bass Boost")
                    Spacer()
                    Text("+\(Int(bassBoost)) dB").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(bassBoost) },
                        set: {
                            bassBoost = Float($0)
                            app.audioBassBoost = bassBoost
                            engine.apply(bands: bands, bass: bassBoost)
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

    // MARK: - In-Context Drawer 2: Backdrop Mode, 12-Color HSB, Photo & Lyric Font

    private var styleDrawer: some View {
        @Bindable var theme = app.theme
        return VStack(alignment: .leading, spacing: 18) {
            Text("Giao diện & Nền phát nhạc")
                .font(.headline)

            Picker("Loại nền", selection: $backdropMode) {
                ForEach(AudioBackdropMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if backdropMode == .solidHSB {
                HSBColorMatrixView(color: $theme.background) {
                    app.persistSoon()
                }
            } else if backdropMode == .personalPhoto {
                PhotosPicker(selection: $customPhotoItem, matching: .images) {
                    Label("Chọn ảnh cá nhân từ Thư viện Ảnh", systemImage: "photo.badge.plus")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(app.theme.filledAccentColor)
            } else {
                Text("Metal Shader trích xuất 4 gam màu từ bìa album và chuyển động mượt mà ở tốc độ làm tươi màn hình ProMotion.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Font chữ lời bài hát")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        HapticTap.light()
                        showLyricFontPicker = true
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
        .sheet(isPresented: $showLyricFontPicker) {
            DocumentPicker(contentTypes: [.font, .data, .item]) { url in
                importCustomLyricFont(url)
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

    // MARK: - In-Context Drawer 2B: Chế độ âm thanh (8D / Phòng hoà nhạc / Varispeed & Diagnostic Log)

    private var audioModeDrawer: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "headphones")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(width: 40, height: 40)
                    .background(app.theme.primaryColor.opacity(0.22), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text("Chế độ âm thanh")
                        .font(.headline)
                    Text("Dùng tai nghe cho 8D và Phòng hoà nhạc. Nhạc online sẽ tự tải nền vào bộ đệm cục bộ để kích hoạt đầy đủ hiệu ứng không gian & reverb.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Spatial Audio Modes: Bình thường / 8D (xoay quanh đầu) / Phòng hoà nhạc
            VStack(spacing: 8) {
                ForEach(SpatialAudioMode.allCases) { mode in
                    let selected = spatialMode == mode
                    Button {
                        HapticTap.selection()
                        applySelectedAudioMode(spatial: mode, speed: speedPreset)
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
                        .padding(.vertical, 12)
                        .frame(minHeight: 48)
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
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            Divider()

            // Varispeed (tempo + pitch together)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Tốc độ (đổi cả cao độ)")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(String(format: "%.2gx", speedPreset.varispeedRate))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                    ForEach(AudioSpeedPreset.allCases) { preset in
                        let selected = speedPreset == preset
                        Button {
                            HapticTap.selection()
                            applySelectedAudioMode(spatial: spatialMode, speed: preset)
                        } label: {
                            Text(preset.title)
                                .font(.caption.weight(selected ? .semibold : .medium))
                                .foregroundStyle(selected ? .white : .primary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .padding(.horizontal, 10)
                                .background(
                                    selected ? app.theme.filledAccentColor : app.theme.elevatedSurfaceColor.opacity(0.70),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().strokeBorder(selected ? Color.clear : app.theme.hairlineBorderColor, lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            if engine.preparingLocalDSP {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Đang tải nền bài hát vào bộ đệm cục bộ để kích hoạt 8D / Reverb…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(app.theme.primaryColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if (spatialMode != .normal || speedPreset.requiresLocalEngineDSP) && engine.isUsingLocalDSPEngine {
                HStack(spacing: 8) {
                    Circle().fill(Color.green).frame(width: 7, height: 7)
                    Text("AVAudioEngine DSP không gian đang chạy trực tiếp (0ms trễ)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.green.opacity(0.12), in: Capsule())
            }

            Divider()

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

    // MARK: - In-Context Drawer 3: Smart Sleep Timer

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
                        sleepOpen = false
                        app.showHUD("Hẹn tắt sau \(minutes) phút")
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
            }

            Button {
                HapticTap.selection()
                app.sleepTimer = SleepTimerState(deadline: nil, endOfTrack: true, fadeStarted: nil)
                sleepOpen = false
                app.showHUD("Tự dừng khi hết bài hiện tại")
            } label: {
                Label("Dừng khi hết bài này", systemImage: "stop.circle")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(app.theme.filledAccentColor)

            if app.sleepTimer.deadline != nil || app.sleepTimer.endOfTrack {
                Button("Tắt hẹn giờ", role: .destructive) {
                    app.sleepTimer = SleepTimerState(deadline: nil, endOfTrack: false, fadeStarted: nil)
                    engine.setSleepGain(1.0)
                    sleepOpen = false
                }
                .frame(minHeight: 44)
            }
        }
    }

    // MARK: - Lyric Share Card Sheet (9:16 Story & 1:1 Feed)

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
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        renderCard()
                        showSystemShare = shareImage != nil
                    } label: {
                        Label("Chia sẻ", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 44)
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
                    Button("Xong") { shareOpen = false }
                }
            }
            .sheet(isPresented: $showSystemShare) {
                if let shareImage { ShareSheet(items: [shareImage]) }
            }
        }
        .presentationDetents([.large])
        .onAppear { renderCard() }
        .onChange(of: sharePicks) { _, _ in renderCard() }
        .onChange(of: shareAspect) { _, _ in renderCard() }
    }

    private var cardPreview: some View {
        AudioShareCard(
            title: current.title,
            artist: current.artist ?? current.subtitle,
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

    // MARK: - Playback Coordination, Lock Screen & Persistence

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
        engine.applyAudioMode(spatial: spatialMode, speed: speedPreset)

        if let series = item.seriesID {
            let found = app.itemsForSeries(series, sourceID: sourceID)
            queue = found.isEmpty ? [item] : found
        } else if let src = app.sources.first(where: { $0.id == sourceID }) {
            let allMusic = src.catalog.filter { $0.kind == .music }
            queue = allMusic.isEmpty ? [item] : allMusic
        } else {
            queue = [item]
        }
        if let idx = queue.firstIndex(where: { $0.id == item.id }) {
            queueIndex = idx
        }
        rebuildOrder()
        configureRemoteCommands()

        // If the user returned to the track already playing in background, resume UI smoothly without restarting playback!
        if app.activeAudioSourceID == sourceID && app.activeAudioItem?.id == current.id && (engine.playing || engine.seconds > 0.5) {
            restored = true
            engine.preparingLocalDSP = false
            Task { await AudioSessionCoordinator.shared.request(.music) }
            loadArtworkAndColors(for: current)
            loadLyricsAndMetadata(for: current)
            if (spatialMode != .normal || speedPreset.requiresLocalEngineDSP) && !engine.isUsingLocalDSPEngine {
                applySelectedAudioMode(spatial: spatialMode, speed: speedPreset)
            } else {
                updateNowPlaying()
            }
            return
        }

        Task { await AudioSessionCoordinator.shared.request(.music) }
        let seekTo = restoreProgress()
        playCurrent(seek: seekTo)
    }

    private func applySelectedAudioMode(spatial: SpatialAudioMode, speed: AudioSpeedPreset) {
        spatialMode = spatial
        speedPreset = speed
        app.audioSpatialMode = spatial
        app.audioSpeedPreset = speed
        app.persistSoon()
        engine.applyAudioMode(spatial: spatial, speed: speed)
        updateNowPlaying()

        let needsLocalDSP = spatial != .normal || speed.requiresLocalEngineDSP
        if needsLocalDSP && !engine.isUsingLocalDSPEngine {
            let track = current
            let trackID = track.id
            dspCacheTask?.cancel()
            engine.preparingLocalDSP = true
            dspCacheTask = Task {
                let cached = await AudioStreamCache.shared.cachedURL(for: track)
                let local: URL?
                if let cached {
                    local = cached
                } else {
                    local = await AudioStreamCache.shared.cacheInBackground(item: track)
                }
                guard !Task.isCancelled, current.id == trackID else { return }
                if let local {
                    engine.upgradeToLocalDSPIfNeeded(localURL: local, originalItem: track)
                    updateNowPlaying()
                } else {
                    engine.preparingLocalDSP = false
                    app.showHUD("Chế độ tốc độ đã bật; hiệu ứng không gian cần tệp âm thanh cục bộ")
                }
            }
        } else if !needsLocalDSP {
            engine.preparingLocalDSP = false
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

    private func restoreProgress() -> Double {
        guard !restored else { return 0 }
        restored = true
        let ref = app.mediaRef(sourceID: sourceID, item: current)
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
        if url.isFileURL, let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
            artworkImage = img
            meshColors = ArtworkColorExtractor.palette(from: img, fallbackSeed: track.title)
            updateNowPlaying()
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

    /// 4-tier lyrics & metadata loader preserving exact sync granularity (LRC line-sync vs ELRC/YRC/KRC/QRC/TTML/ASS word-sync):
    /// 1) Inline manifest lyrics (instant 0ms)
    /// 1.5) Pre-harvested embedded lyrics from AudioMetadataHarvester cache
    /// 2) Sidecar `.ttml`/`.yrc`/`.krc` (including binary `krc1`)/`.qrc`/`.elrc`/`.lrc`/`.ass`/`.srt` URL
    /// 3) Live embedded audio metadata (`AVURLAsset` `©lyr` / `USLT` / `SYLT` / `LYRICS` + embedded artwork & artist)
    private func loadLyricsAndMetadata(for track: CatalogItem) {
        metadataTask?.cancel()
        embeddedArtist = nil
        embeddedTitle = nil

        let tagFormatHint: LyricFormat? = {
            for tag in track.tags {
                if let fmt = LyricFormat(rawValue: tag.lowercased()) { return fmt }
            }
            return track.lyricsURL.flatMap(LyricParser.formatFromFilename)
        }()

        // Tier 1: Inline lyrics
        if let inline = track.lyrics, !inline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = LyricParser.parseWithMode(inline, formatHint: tagFormatHint)
            parsedLines = parsed.lines
            lyricSyncMode = parsed.syncMode
            lyricFormat = parsed.format
            loadingLyrics = false
        } else {
            parsedLines = []
            lyricSyncMode = .lineSynced
            lyricFormat = tagFormatHint ?? .lrc
            loadingLyrics = true
        }

        let trackID = track.id
        let activeAsset = engine.activeURLAsset
        metadataTask = Task {
            defer {
                if current.id == trackID {
                    loadingLyrics = false
                }
            }

            // Tier 1.5: Harvested embedded lyrics cached in LRUDiskCache
            if parsedLines.isEmpty,
               let cachedEmb = await LRUDiskCache.shared.get(key: "embedded-lyrics:\(track.id)") {
                let parsed = LyricParser.parseData(cachedEmb, filenameHint: track.lyricsURL, formatHint: tagFormatHint)
                if !parsed.lines.isEmpty, !Task.isCancelled, current.id == trackID {
                    parsedLines = parsed.lines
                    lyricSyncMode = parsed.syncMode
                    lyricFormat = parsed.format
                    loadingLyrics = false
                }
            }

            // Tier 2: Remote or local sidecar (.ttml / .yrc / .krc / .qrc / .elrc / .lrc / .ass / .srt)
            if parsedLines.isEmpty, let rawLRC = track.lyricsURL, let lrcURL = MediaLocator.url(for: rawLRC) {
                if let rawData = await Self.fetchLyricData(from: lrcURL) {
                    let hintName = lrcURL.lastPathComponent.isEmpty ? track.lyricsURL : lrcURL.lastPathComponent
                    let parsed = LyricParser.parseData(rawData, filenameHint: hintName, formatHint: tagFormatHint)
                    if !parsed.lines.isEmpty, !Task.isCancelled, current.id == trackID {
                        parsedLines = parsed.lines
                        lyricSyncMode = parsed.syncMode
                        lyricFormat = parsed.format
                        loadingLyrics = false
                    }
                }
            }

            // Tier 3: Embedded metadata (lyrics + cover artwork + artist/title) from AVURLAsset
            let asset: AVURLAsset?
            if let activeAsset {
                asset = activeAsset
            } else if let local = await AudioStreamCache.shared.cachedURL(for: track) {
                asset = AVURLAsset(url: local)
            } else if let raw = track.streamURL, let url = MediaLocator.url(for: raw) {
                var opts: [String: Any] = [:]
                if let mime = AudioFormatSupport.mimeType(forBadge: track.badge, url: url) {
                    opts[AVURLAssetOverrideMIMETypeKey] = mime
                }
                asset = AVURLAsset(url: url, options: opts.isEmpty ? nil : opts)
            } else {
                asset = nil
            }
            guard let asset, !Task.isCancelled else { return }

            let extracted = await Self.extractEmbeddedMetadata(from: asset)
            guard !Task.isCancelled, current.id == trackID else { return }

            if parsedLines.isEmpty, let rawEmbedded = extracted.lyrics {
                let parsed = LyricParser.parseWithMode(rawEmbedded)
                if !parsed.lines.isEmpty {
                    parsedLines = parsed.lines
                    lyricSyncMode = parsed.syncMode
                    lyricFormat = parsed.format
                }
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
            return try? Data(contentsOf: url)
        }
        let cacheKey = "lyrics:\(url.absoluteString)"
        if let cached = await LRUDiskCache.shared.get(key: cacheKey), !cached.isEmpty {
            return cached
        }

        // Try direct URL first, then legacy Drive fallback if applicable
        var candidates: [URL] = [url]
        if url.absoluteString.contains("drive.usercontent.google.com"),
           let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
           let fallback = DrivePublicResolver.legacyFallbackDownload(fileID: id) {
            candidates.append(fallback)
        }
        for candidate in candidates {
            var req = URLRequest(url: candidate)
            req.timeoutInterval = 18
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

        // Inspect format-specific metadata (MP4 iTunes `©lyr`, ID3 `USLT`/`SYLT`, FLAC/Vorbis `LYRICS`)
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
        let track = current
        let trackID = track.id
        app.activeAudioSourceID = sourceID
        app.activeAudioItem = track
        app.activeAudioQueue = queue
        app.activeAudioQueueIndex = queueIndex

        loadArtworkAndColors(for: track)
        // Instant start without blocking HEAD requests; AudioPlaybackEngine checks local disk cache first
        // and streams immediately via MIME-hinted AVURLAsset with automatic mirror failover!
        playTask = Task {
            let cachedLocal = await AudioStreamCache.shared.cachedURL(for: track)
            guard !Task.isCancelled, current.id == trackID else { return }
            var playableItem = track
            if let cachedLocal {
                playableItem.streamURL = cachedLocal.absoluteString
            }
            engine.applyAudioMode(spatial: spatialMode, speed: speedPreset)
            engine.play(item: playableItem, seek: seek, bands: bands, bass: bassBoost, replayGain: replayGainEnabled) { msg in
                app.showHUD(msg)
            }
            loadLyricsAndMetadata(for: track)
            updateNowPlaying()
            scheduleBackgroundCacheAndPrefetch(currentTrack: track)
        }
    }

    private func scheduleBackgroundCacheAndPrefetch(currentTrack: CatalogItem) {
        prefetchTask?.cancel()
        let trackID = currentTrack.id
        let alreadyLocal = engine.isUsingLocalDSPEngine
        let needsDSP = spatialMode != .normal || speedPreset.requiresLocalEngineDSP
        if needsDSP && !alreadyLocal {
            engine.preparingLocalDSP = true
        }
        let nextTrack: CatalogItem? = nextIndex(forward: true).flatMap { queue.indices.contains($0) ? queue[$0] : nil }
        prefetchTask = Task(priority: needsDSP ? .userInitiated : .utility) {
            if !alreadyLocal {
                let saved = await AudioStreamCache.shared.cacheInBackground(item: currentTrack)
                guard !Task.isCancelled else { return }
                if let saved {
                    if current.id == trackID {
                        engine.upgradeToLocalDSPIfNeeded(localURL: saved, originalItem: currentTrack)
                        updateNowPlaying()
                    }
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
            MPNowPlayingInfoPropertyPlaybackRate: engine.playing ? Double(speedPreset.varispeedRate) : 0.0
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
            engine.seek(to: 0)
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

    private func sleepLeft(now: Date) -> String? {
        guard let deadline = app.sleepTimer.deadline else {
            return app.sleepTimer.endOfTrack ? "Hết bài" : nil
        }
        return TimeCodes.format(max(0, deadline.timeIntervalSince(now)))
    }

    private func persist() {
        app.saveProgress(
            ProgressSnapshot(
                ref: app.mediaRef(sourceID: sourceID, item: current),
                updatedAt: Date(),
                payload: .music(seconds: engine.seconds, trackID: current.id, repeatMode: repeatMode, shuffle: shuffle)
            )
        )
    }

    private func hzLabel(_ hz: Float) -> String {
        hz >= 1000 ? "\(Int(hz / 1000))k" : "\(Int(hz))"
    }
}

// MARK: - Clean Vertical EQ Slider Bar (Apple HIG 44pt Touch Width, Dynamic Type)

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

        ZStack {
            LinearGradient(colors: [c0, c1.opacity(0.85), c2], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 24)
                    .opacity(0.45)
            }
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    if let artwork {
                        Image(uiImage: artwork)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 42, height: 42)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.white.opacity(0.18))
                            .frame(width: 42, height: 42)
                            .overlay(Image(systemName: "music.note").foregroundStyle(.white))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.subheadline.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                        Text(artist).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                    }
                }

                Spacer()

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(lines, id: \.self) { line in
                        Text(line)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer()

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
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Hybrid AVAudioEngine (8D + Reverb + Varispeed + 10-Band EQ) + AVPlayer + VLCKit Engine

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
    var activeURLAsset: AVURLAsset?
    var spatialMode: SpatialAudioMode = .normal
    var speedPreset: AudioSpeedPreset = .normal

    var isUsingLocalDSPEngine: Bool { usingEngine }

    private var player: AVPlayer?
    private nonisolated(unsafe) var endObserver: NSObjectProtocol?
    private nonisolated(unsafe) var policyObserver: NSObjectProtocol?
    private nonisolated(unsafe) var interruptionObserver: NSObjectProtocol?
    private nonisolated(unsafe) var configChangeObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var remainingMirrors: [URL] = []
    private var originalStreamURL: URL?
    private var streamGeneration: UInt64 = 0
    private var engineGeneration: UInt64 = 0
    private var lastBands: [Float] = []
    private var lastBass: Float = 0
    private var lastReplayGain = true
    private var lastBadge: String?
    private var lastSeek: Double = 0
    private var engine: AVAudioEngine?
    private var node: AVAudioPlayerNode?
    private var panMixer: AVAudioMixerNode?
    private var varispeed: AVAudioUnitVarispeed?
    private var eq: AVAudioUnitEQ?
    private var reverb: AVAudioUnitReverb?
    private var file: AVAudioFile?
    private var sampleRate: Double = 44_100
    private var anchorMediaSeconds: Double = 0
    private var anchorWallDate: Date = Date()
    private var eightDPhase: Double = 0
    private var lastTickDate: Date = Date()
    private var usingEngine = false
    private var wasPlayingBeforeInterruption = false
    private var needsRescheduleOnResume = false
    private var duck: Float = 1
    private var sleepGain: Float = 1
    private var userVolume: Float = 1
    private var replayGainLinear: Float = 1
    private var measuredRMS: Float = 0.24
    private var measuredPeak: Float = 0.92
    private var fading = false
    private var scheduleGeneration: UInt64 = 0
    private var diagnosticEntries: [AudioDiagnosticEntry] = []
    #if canImport(VLCKitSPM)
    private var vlcPlayer: VLCMediaPlayer?
    #endif

    init() {
        log("INIT", "AudioPlaybackEngine initialized")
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

    func exportDiagnosticLog(track: CatalogItem?) -> String {
        let df = ISO8601DateFormatter()
        df.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let session = AVAudioSession.sharedInstance()
        let outputs = session.currentRoute.outputs.map { "\($0.portType.rawValue) (\($0.portName))" }.joined(separator: ", ")
        let backend = usingVLC ? "VLCKit" : (usingEngine ? "AVAudioEngine (Local DSP)" : (player != nil ? "AVPlayer (Streaming)" : "Idle"))

        var lines: [String] = [
            "=== MEINE v2 AUDIO DIAGNOSTIC LOG ===",
            "Generated: \(df.string(from: Date()))",
            "Track: \(track?.title ?? "None") | Artist: \(track?.artist ?? "-") | Badge: \(track?.badge ?? "-")",
            "Backend: \(backend) | Playing: \(playing) | Buffering: \(isBuffering) | PreparingDSP: \(preparingLocalDSP)",
            "Position: \(String(format: "%.2f", seconds))s / \(String(format: "%.2f", duration))s | SampleRate: \(Int(sampleRate)) Hz",
            "SpatialMode: \(spatialMode.title) | SpeedPreset: \(speedPreset.title) (\(speedPreset.varispeedRate)x)",
            "AudioRoute: \(outputs.isEmpty ? "Unknown" : outputs) | OutputVolume: \(String(format: "%.2f", session.outputVolume))",
            "EQ Bass: +\(Int(lastBass)) dB | ReplayGain: \(lastReplayGain) (linear=\(String(format: "%.3f", replayGainLinear)))",
            "--- Recent Engine Events (\(diagnosticEntries.count)) ---"
        ]
        for entry in diagnosticEntries {
            lines.append("[\(df.string(from: entry.timestamp))] [\(entry.category)] \(entry.message)")
        }
        return lines.joined(separator: "\n")
    }

    /// Returns exact live playback seconds scaled by active Varispeed rate so word-synced lyrics stay locked at any speed.
    func currentLiveSeconds(at date: Date) -> Double {
        if usingEngine {
            if playing {
                let elapsed = max(0, date.timeIntervalSince(anchorWallDate)) * Double(speedPreset.varispeedRate)
                return min(duration, anchorMediaSeconds + elapsed)
            }
            return anchorMediaSeconds
        }
        if let item = player?.currentItem {
            let t = item.currentTime().seconds
            if t.isFinite { return max(0, t) }
        }
        return seconds
    }

    func applyAudioMode(spatial: SpatialAudioMode, speed: AudioSpeedPreset) {
        let now = Date()
        let changed = (spatial != spatialMode || speed != speedPreset)
        if usingEngine {
            // Snapshot exact media timeline BEFORE changing varispeed rate so lyrics & scrubber never jump!
            anchorMediaSeconds = currentLiveSeconds(at: now)
            anchorWallDate = now
            seconds = anchorMediaSeconds
        }
        self.spatialMode = spatial
        self.speedPreset = speed

        if changed {
            log("DSP", "Mode updated -> spatial=\(spatial.rawValue), speed=\(speed.rawValue) (\(speed.varispeedRate)x)")
        }

        if usingEngine {
            varispeed?.rate = speed.varispeedRate
            applySpatialParameters()
            preparingLocalDSP = false
        } else if let player {
            player.currentItem?.audioTimePitchAlgorithm = .varispeed
            if playing {
                player.rate = speed.varispeedRate
            }
        }
        #if canImport(VLCKitSPM)
        if usingVLC, let vp = vlcPlayer {
            vp.rate = speed.varispeedRate
        }
        #endif
    }

    /// Seamlessly hot-swaps a remote AVPlayer stream into local AVAudioEngine at the exact live second once cached,
    /// activating full 8D stereo panning, Concert Hall / Slowed+Reverb DSP, and 10-band EQ.
    /// Builds and starts the new AVAudioEngine BEFORE tearing down the active AVPlayer so any decode/engine error
    /// keeps streaming playback alive without silence or state desync.
    func upgradeToLocalDSPIfNeeded(localURL: URL, originalItem: CatalogItem) {
        let needsLocalDSP = spatialMode != .normal || speedPreset.requiresLocalEngineDSP
        guard needsLocalDSP else {
            preparingLocalDSP = false
            return
        }
        guard !usingEngine, !usingVLC, player != nil else {
            preparingLocalDSP = false
            return
        }
        do {
            let prepared = try prepareAndStartEngineGraph(
                url: localURL,
                bands: lastBands,
                bass: lastBass,
                replayGain: lastReplayGain
            )
            let livePos = currentLiveSeconds(at: Date())
            let wasPlaying = playing
            log("HOTSWAP", "Upgrading remote stream to local AVAudioEngine at \(String(format: "%.2f", livePos))s (playing=\(wasPlaying))")
            streamGeneration &+= 1
            clearStreamPlayerAndObservers()
            commitPreparedEngine(prepared, seek: livePos, autoPlay: wasPlaying)
        } catch {
            preparingLocalDSP = false
            log("HOTSWAP_ERR", "Local DSP upgrade failed (keeping AVPlayer stream): \(error.localizedDescription)")
        }
    }

    private func targetReverbMix() -> Float {
        min(74, spatialMode.reverbWetDryMix + speedPreset.extraReverbWetDry)
    }

    private func applySpatialParameters() {
        let mix = targetReverbMix()
        reverb?.wetDryMix = mix
        if spatialMode != .eightD {
            node?.pan = 0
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
            log("INTERRUPTION", "AudioSession interruption began (wasPlaying=\(playing))")
            wasPlayingBeforeInterruption = playing
            if playing {
                pause()
            }
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            let shouldResume = options.contains(.shouldResume) && wasPlayingBeforeInterruption
            log("INTERRUPTION", "AudioSession interruption ended (shouldResume=\(shouldResume))")
            wasPlayingBeforeInterruption = false
            if shouldResume {
                resume()
            }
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
        guard usingEngine, engine != nil, file != nil else { return }
        let now = Date()
        let livePos = currentLiveSeconds(at: now)
        let shouldResume = playing
        anchorMediaSeconds = livePos
        anchorWallDate = now
        seconds = livePos
        log("ROUTE", "AVAudioEngineConfigurationChange at \(String(format: "%.2f", livePos))s (wasPlaying=\(shouldResume))")
        if shouldResume {
            if ensureEngineRunning() {
                scheduleEngine(from: livePos, play: true)
            } else {
                needsRescheduleOnResume = true
                playing = false
            }
        } else {
            needsRescheduleOnResume = true
        }
    }

    private func ensureEngineRunning() -> Bool {
        guard let engine else { return false }
        if engine.isRunning { return true }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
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
        self.duck = 1.0
        self.sleepGain = 1.0
        self.seconds = seek
        self.anchorMediaSeconds = seek
        self.anchorWallDate = Date()
        self.lastTickDate = Date()
        self.lastBands = bands
        self.lastBass = bass
        self.lastReplayGain = replayGain
        self.lastBadge = item.badge
        self.lastSeek = seek
        self.remainingMirrors = item.mirrors.compactMap(MediaLocator.url)
        self.measuredRMS = 0.24
        self.measuredPeak = 0.92
        self.replayGainLinear = replayGain ? ReplayGainDSP.linearGain(rms: measuredRMS, peak: measuredPeak) : 1.0

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)

        let url = item.streamURL.flatMap(MediaLocator.url)
        self.originalStreamURL = url
        log("PLAY", "Start '\(item.title)' seek=\(String(format: "%.1f", seek))s url=\(url?.scheme ?? "none") badge=\(item.badge ?? "-")")

        // Route exotic lossless formats (.dsf, .dff, .ape, .ogg, .opus, .wma, .mpc, .tta) to VLCKit 4.0!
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
            try startEngine(item: item, seek: seek, bands: bands, bass: bass, replayGain: replayGain, autoPlay: true)
        } catch {
            log("ENGINE_ERR", "AVAudioEngine open failed: \(error.localizedDescription)")
            #if canImport(VLCKitSPM)
            if let url {
                startVLC(url: url, seek: seek, bands: bands, bass: bass)
                return
            }
            #endif
            hud("Chuyển sang trình phát dự phòng")
            fallbackPlayer(seek: seek)
        }
    }

    /// Fast-start streaming with public MIME-type hints (skips extensionless Drive probing), instant Varispeed support,
    /// low buffer threshold, live buffering indicator, and leak-free mirror / VLCKit failover on stream error.
    private func startFastStreaming(url: URL, badge: String?, seek: Double) {
        streamGeneration &+= 1
        let gen = streamGeneration
        clearStreamPlayerAndObservers()

        usingEngine = false
        usingVLC = false
        isBuffering = true
        preparingLocalDSP = (spatialMode != .normal || speedPreset.requiresLocalEngineDSP)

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
        applyVolume()
        observeEnd(player, generation: gen)
        log("STREAM", "AVPlayer fast streaming (rate=\(speedPreset.varispeedRate)x, mime=\(options[AVURLAssetOverrideMIMETypeKey] as? String ?? "auto"))")

        statusObservation = playerItem.observe(\.status, options: [.new]) { [weak self] item, _ in
            let st = item.status
            let errDesc = item.error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, self.streamGeneration == gen else { return }
                switch st {
                case .readyToPlay:
                    self.isBuffering = false
                    self.log("STREAM", "AVPlayer readyToPlay")
                    if seek > 0 {
                        self.player?.seek(to: CMTime(seconds: seek, preferredTimescale: 600))
                    }
                    if self.playing {
                        self.player?.playImmediately(atRate: self.speedPreset.varispeedRate)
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
                } else {
                    self.isBuffering = (st == .waitingToPlayAtSpecifiedRate || itemStatus == .unknown)
                }
            }
        }

        player.playImmediately(atRate: speedPreset.varispeedRate)
        Task { await loadDuration(player, generation: gen) }
    }

    private func clearStreamPlayerAndObservers() {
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
        vp.rate = speedPreset.varispeedRate
        if seek > 0 {
            vp.time = VLCTime(int: Int32(seek * 1000))
        }
        self.vlcPlayer = vp
        self.usingVLC = true
        self.usingEngine = false
        self.isBuffering = false
        self.preparingLocalDSP = false
        self.playing = true
        applyVolume()
        log("VLC", "Started VLCKit playback rate=\(speedPreset.varispeedRate)x")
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
        let now = Date()
        #if canImport(VLCKitSPM)
        if usingVLC {
            vlcPlayer?.pause()
            playing = false
            return
        }
        #endif
        if usingEngine {
            anchorMediaSeconds = currentLiveSeconds(at: now)
            anchorWallDate = now
            seconds = anchorMediaSeconds
            node?.pause()
        } else {
            player?.pause()
        }
        isBuffering = false
        playing = false
    }

    func resume() {
        let now = Date()
        #if canImport(VLCKitSPM)
        if usingVLC {
            vlcPlayer?.play()
            vlcPlayer?.rate = speedPreset.varispeedRate
            playing = true
            applyVolume()
            return
        }
        #endif
        if usingEngine {
            let wasEngineRunning = engine?.isRunning ?? false
            guard ensureEngineRunning() else {
                playing = false
                return
            }
            if !wasEngineRunning || needsRescheduleOnResume {
                // CoreAudio clears scheduled playerNode buffers whenever AVAudioEngine stops; reschedule safely.
                scheduleEngine(from: anchorMediaSeconds, play: true)
            } else {
                anchorWallDate = now
                lastTickDate = now
                node?.play()
                playing = true
            }
            applyVolume()
            return
        } else {
            player?.currentItem?.audioTimePitchAlgorithm = .varispeed
            player?.playImmediately(atRate: speedPreset.varispeedRate)
        }
        playing = true
        applyVolume()
    }

    func stop() {
        scheduleGeneration &+= 1
        streamGeneration &+= 1
        engineGeneration &+= 1
        wasPlayingBeforeInterruption = false
        needsRescheduleOnResume = false
        clearStreamPlayerAndObservers()
        if let configChangeObserver { NotificationCenter.default.removeObserver(configChangeObserver) }
        configChangeObserver = nil
        #if canImport(VLCKitSPM)
        vlcPlayer?.stop()
        vlcPlayer = nil
        #endif
        node?.stop()
        engine?.stop()
        engine = nil
        node = nil
        panMixer = nil
        varispeed = nil
        eq = nil
        reverb = nil
        file = nil
        originalStreamURL = nil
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
        anchorMediaSeconds = target
        anchorWallDate = Date()
        #if canImport(VLCKitSPM)
        if usingVLC {
            vlcPlayer?.time = VLCTime(int: Int32(target * 1000))
            return
        }
        #endif
        if usingEngine {
            if playing || (engine?.isRunning ?? false) {
                scheduleEngine(from: target, play: playing)
            } else {
                needsRescheduleOnResume = true
            }
        } else {
            player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        }
    }

    func apply(bands: [Float], bass: Float) {
        self.lastBands = bands
        self.lastBass = bass
        #if canImport(VLCKitSPM)
        if usingVLC, let vp = vlcPlayer {
            applyVLCEQ(to: vp, bands: bands, bass: bass)
        }
        #endif
        guard let eq else { return }
        for (index, band) in eq.bands.enumerated() where bands.indices.contains(index) {
            band.gain = bands[index]
        }
        eq.globalGain = min(12, max(-12, bass))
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
        let dt = min(max(date.timeIntervalSince(lastTickDate), 0), 0.25)
        lastTickDate = date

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

        if usingEngine {
            if playing {
                seconds = currentLiveSeconds(at: date)
                if spatialMode == .eightD {
                    // Smooth 360° 8D orbit (~8.5s per revolution) with front/back spatial depth modulation
                    eightDPhase += dt * ((2.0 * Double.pi) / 8.5)
                    let panVal = Float(sin(eightDPhase) * 0.92)
                    node?.pan = panVal
                    let depthReverb = min(74, targetReverbMix() + Float((1.0 - abs(Double(panVal))) * 7.0))
                    reverb?.wetDryMix = depthReverb
                }
            }
            let remaining = duration - seconds
            if playing, remaining < crossfade, remaining > 0 {
                userVolume = max(0.08, Float(remaining / max(crossfade, 0.5)))
                fading = true
                applyVolume()
            } else if fading {
                userVolume = 1
                fading = false
                applyVolume()
            } else {
                applyVolume()
            }
            if playing, seconds >= duration {
                shouldAdvance = true
                playing = false
            }
        } else if let item = player?.currentItem {
            let current = item.currentTime().seconds
            if current.isFinite { seconds = current }
            let length = item.duration.seconds
            if length.isFinite, length > 0 { duration = length }
            let remaining = duration - seconds
            if playing, remaining < crossfade, remaining > 0 {
                userVolume = max(0.05, Float(remaining / max(crossfade, 0.5)))
                fading = true
                applyVolume()
            } else if fading, remaining >= crossfade {
                userVolume = 1
                fading = false
                applyVolume()
            } else {
                applyVolume()
            }
        }
    }

    private struct PreparedEngineGraph {
        let file: AVAudioFile
        let engine: AVAudioEngine
        let node: AVAudioPlayerNode
        let panMixer: AVAudioMixerNode
        let varispeed: AVAudioUnitVarispeed
        let eq: AVAudioUnitEQ
        let reverb: AVAudioUnitReverb
        let rms: Float
        let peak: Float
        let replayGainLinear: Float
    }

    private func prepareAndStartEngineGraph(
        url: URL,
        bands: [Float],
        bass: Float,
        replayGain: Bool
    ) throws -> PreparedEngineGraph {
        let file = try AVAudioFile(forReading: url)
        let loudness = Self.measureLoudness(of: file)
        let rgLinear = replayGain ? ReplayGainDSP.linearGain(rms: loudness.rms, peak: loudness.peak) : 1.0

        let audioEngine = AVAudioEngine()
        let playerNode = AVAudioPlayerNode()
        let mixer = AVAudioMixerNode()
        let speedUnit = AVAudioUnitVarispeed()
        speedUnit.rate = speedPreset.varispeedRate

        let eqUnit = AVAudioUnitEQ(numberOfBands: AudioEQBands.frequencies.count)
        for (index, frequency) in AudioEQBands.frequencies.enumerated() where eqUnit.bands.indices.contains(index) {
            let band = eqUnit.bands[index]
            band.filterType = .parametric
            band.frequency = frequency
            band.bandwidth = 1.0
            band.bypass = false
            band.gain = bands.indices.contains(index) ? bands[index] : 0
        }
        eqUnit.globalGain = min(12, max(-12, bass))

        let reverbUnit = AVAudioUnitReverb()
        reverbUnit.loadFactoryPreset(.largeHall2)
        reverbUnit.wetDryMix = targetReverbMix()

        let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: file.processingFormat.sampleRate, channels: 2) ?? file.processingFormat

        audioEngine.attach(playerNode)
        audioEngine.attach(mixer)
        audioEngine.attach(speedUnit)
        audioEngine.attach(eqUnit)
        audioEngine.attach(reverbUnit)

        // playerNode -> panMixer (applies real stereo 8D pan) -> varispeed -> 10-band EQ -> concert reverb -> mainMixer
        audioEngine.connect(playerNode, to: mixer, format: file.processingFormat)
        audioEngine.connect(mixer, to: speedUnit, format: stereoFormat)
        audioEngine.connect(speedUnit, to: eqUnit, format: stereoFormat)
        audioEngine.connect(eqUnit, to: reverbUnit, format: stereoFormat)
        audioEngine.connect(reverbUnit, to: audioEngine.mainMixerNode, format: stereoFormat)

        audioEngine.prepare()
        try audioEngine.start()

        return PreparedEngineGraph(
            file: file,
            engine: audioEngine,
            node: playerNode,
            panMixer: mixer,
            varispeed: speedUnit,
            eq: eqUnit,
            reverb: reverbUnit,
            rms: loudness.rms,
            peak: loudness.peak,
            replayGainLinear: rgLinear
        )
    }

    private func commitPreparedEngine(_ prepared: PreparedEngineGraph, seek: Double, autoPlay: Bool) {
        engineGeneration &+= 1
        let gen = engineGeneration
        node?.stop()
        engine?.stop()

        self.measuredRMS = prepared.rms
        self.measuredPeak = prepared.peak
        self.replayGainLinear = prepared.replayGainLinear
        self.file = prepared.file
        self.engine = prepared.engine
        self.node = prepared.node
        self.panMixer = prepared.panMixer
        self.varispeed = prepared.varispeed
        self.eq = prepared.eq
        self.reverb = prepared.reverb
        self.usingEngine = true
        self.usingVLC = false
        self.isBuffering = false
        self.preparingLocalDSP = false
        self.needsRescheduleOnResume = false
        sampleRate = prepared.file.processingFormat.sampleRate
        duration = sampleRate > 0 ? Double(prepared.file.length) / sampleRate : 12
        observeEngineConfigurationChange(prepared.engine, generation: gen)
        applySpatialParameters()
        scheduleEngine(from: seek, play: autoPlay)
        if !autoPlay {
            playing = false
        }
        applyVolume()
        log("ENGINE", "AVAudioEngine started sr=\(Int(sampleRate))Hz dur=\(String(format: "%.1f", duration))s rate=\(speedPreset.varispeedRate)x reverb=\(Int(prepared.reverb.wetDryMix))%")
    }

    private func startEngine(
        item: CatalogItem,
        seek: Double,
        bands: [Float],
        bass: Float,
        replayGain: Bool,
        autoPlay: Bool
    ) throws {
        let url = try previewURL(for: item)
        let prepared = try prepareAndStartEngineGraph(
            url: url,
            bands: bands,
            bass: bass,
            replayGain: replayGain
        )
        commitPreparedEngine(prepared, seek: seek, autoPlay: autoPlay)
    }

    private func scheduleEngine(from seek: Double, play: Bool) {
        guard let node, let file, file.length > 0 else { return }
        scheduleGeneration &+= 1
        let expectedGen = scheduleGeneration
        needsRescheduleOnResume = false
        node.stop()
        let maxStart = max(AVAudioFramePosition(0), file.length - 1)
        let startFrame = min(AVAudioFramePosition(max(0, seek) * sampleRate), maxStart)
        let remain = max(AVAudioFramePosition(1), file.length - startFrame)
        let frameCount = AVAudioFrameCount(min(remain, AVAudioFramePosition(UInt32.max)))
        node.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: frameCount,
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.scheduleGeneration == expectedGen else { return }
                self.shouldAdvance = true
                self.playing = false
            }
        }
        anchorMediaSeconds = seek
        anchorWallDate = Date()
        seconds = seek
        if play {
            if ensureEngineRunning() {
                node.play()
                playing = true
            } else {
                needsRescheduleOnResume = true
                playing = false
            }
        }
    }

    /// Samples up to 65,536 frames from the AVAudioFile to measure actual RMS & peak for ReplayGain EBU R128.
    private static func measureLoudness(of file: AVAudioFile) -> (rms: Float, peak: Float) {
        let format = file.processingFormat
        let framesToRead = AVAudioFrameCount(min(file.length, 65_536))
        guard framesToRead > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: framesToRead) else {
            return (0.24, 0.92)
        }
        let savedPos = file.framePosition
        file.framePosition = 0
        defer { file.framePosition = savedPos }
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

    private func applyVolume() {
        let value = min(1.5, max(0, userVolume * duck * sleepGain * replayGainLinear))
        #if canImport(VLCKitSPM)
        if usingVLC {
            vlcPlayer?.audio?.volume = Int32(min(150, max(0, Int(value * 100))))
            return
        }
        #endif
        if usingEngine {
            engine?.mainMixerNode.outputVolume = min(1.0, value)
        } else {
            player?.volume = min(1.0, value)
        }
    }
}
