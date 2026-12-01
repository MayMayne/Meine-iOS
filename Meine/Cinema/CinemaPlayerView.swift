import AVFoundation
import AVKit
import MediaPlayer
import SwiftUI
import UIKit
import UniformTypeIdentifiers
#if canImport(VLCKitSPM)
import VLCKitSPM
#endif

struct CinemaPlayerView: View {
    var sourceID: SourceID
    var item: CatalogItem

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var activeItem: CatalogItem
    @State private var host = CinemaPlaybackHost()
    @State private var engineMode: CinemaEngineMode = .auto
    @State private var chrome = true
    @State private var aspectMode: CinemaAspectMode = .fit
    @State private var landscapeLocked = false
    @State private var playbackRate: Float = 1.0
    @State private var smartSkipEnabled = true

    // Smooth Per-Series Intro/Outro Auto-Skip & Undo
    @State private var introSkipCancelledForEpisode = false
    @State private var outroSkipCancelledForEpisode = false
    @State private var introCountdownRemaining: Double?
    @State private var outroCountdownRemaining: Double?
    @State private var skipUndoContext: (label: String, returnTo: Double, expiresAt: Date)?
    @State private var isPerformingSmoothSkip = false

    // 2-Tier In-Stream Ad Blocker (HLS Proxy stats + Safe Anti-Loop Burn-In OCR)
    @State private var burnInAdDetector = CinemaBurnInAdDetector()
    @State private var hlsAdBlockedStats: (segments: Int, seconds: Double) = (0, 0)
    @State private var customAdKeywordDraft = ""

    private enum CinemaModal: String, Identifiable {
        case captions, options, openSubtitles, aiSubtitles, subtitleFilePicker
        var id: String { rawValue }
    }

    private struct ExportedSubtitleFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    // Subtitles, AI Translation & Danmaku
    @State private var cues: [SubtitleCue] = []
    @State private var importedCues: [SubtitleCue] = []
    @State private var subtitleTranslator = MovieSubtitleTranslator()
    @State private var subtitleDisplayMode: SubtitleDisplayMode = .bilingual
    @State private var exportSRTItem: ExportedSubtitleFile?
    @State private var newGlossaryOrig = ""
    @State private var newGlossaryTrans = ""
    @State private var newGlossaryPronoun = ""
    @State private var cueFontSize: Double = 18
    @State private var cueFontChoice: String = "system-sans"
    @State private var cueInk = Color.white
    @State private var cueInkOpacity: Double = 1.0
    @State private var cueBox = Color.black
    @State private var cueBoxOpacity: Double = 0.72
    @State private var danmakuOn = false
    @State private var danmakuOpacity: Double = 0.85
    @State private var danmakuSpeed: Double = 1.0
    @State private var danmakuLines = ["Cảnh này đẹp quá", "Âm thanh nổi thật", "Đoạn chuyển cảnh mượt", "Xem lại lần hai vẫn cuốn"]
    @State private var danmakuDraft = ""

    // Telemetry & Non-Cumulative Gestures
    @State private var volume: Double = 0.85
    @State private var brightnessLevel: Double = 0.7
    @State private var dragStartBrightness: Double?
    @State private var dragStartVolume: Double?
    @State private var dragStartSeconds: Double?
    @State private var gestureMeter: (symbol: String, value: Double)?
    @State private var seconds: Double = 0
    @State private var sliderPreview: Double?
    @State private var length: Double = 0
    @State private var videoSize = CGSize(width: 16, height: 9)
    @State private var scrubLabel: String?
    @State private var scrubTarget: Double?
    @State private var scrubThumbnail: UIImage?
    @State private var lastThumbRequestSecond: Double = -10

    // Unified Modal Router (Zero sibling sheet collisions)
    @State private var activeModal: CinemaModal?
    @State private var pendingModal: CinemaModal?
    @State private var openSubQuery = ""
    @State private var openSubResults: [OpenSubtitleHit] = []
    @State private var openSubSearching = false
    @State private var pipWanted = false
    @State private var sleepEndOfEpisode = false
    @State private var hideWork: Task<Void, Never>?
    @State private var bootTask: Task<Void, Never>?
    @State private var bootGeneration = 0
    @State private var showPlayTip = false
    @State private var suppressPlayTap = false

    private let hudObsidian = Color(hex: "#0D1018")
    private let hudCyan = Color(hex: "#7DD3FC")

    init(sourceID: SourceID, item: CatalogItem) {
        self.sourceID = sourceID
        self.item = item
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
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let fullSize = CGSize(
                width: geo.size.width + insets.leading + insets.trailing,
                height: geo.size.height + insets.top + insets.bottom
            )
            ZStack {
                Color.black.ignoresSafeArea()
                CinemaVolumeHostView()
                    .frame(width: 1, height: 1)
                    .opacity(0.001)
                    .allowsHitTesting(false)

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
                        reduceMotion: reduceMotion
                    )
                }

                captionOverlay(insets: insets)

                gestureCatcher(in: fullSize)

                if let scrubLabel {
                    scrubPreviewPill(label: scrubLabel)
                }
                if let gestureMeter {
                    meterPill(symbol: gestureMeter.symbol, value: gestureMeter.value)
                }

                if chrome {
                    controlsOverlay(in: fullSize, insets: insets)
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
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .enableInteractivePopBack()
        .persistentSystemOverlays(chrome ? .automatic : .hidden)
        .onAppear { boot(for: activeItem) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive {
                persist()
                subtitleTranslator.saveContextMetadata()
            }
        }
        .onDisappear {
            bootTask?.cancel()
            hideWork?.cancel()
            persist()
            subtitleTranslator.pause()
            host.stopAll()
            if landscapeLocked { unlockOrientation() }
        }
        .task { await playbackTickLoop() }
        .sheet(item: $activeModal, onDismiss: {
            if let next = pendingModal {
                pendingModal = nil
                activeModal = next
            }
        }) { modal in
            switch modal {
            case .captions:
                DrawerChrome { captionDrawer }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                    .presentationBackground(.ultraThinMaterial)
            case .options:
                DrawerChrome { optionsDrawer }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                    .presentationBackground(.ultraThinMaterial)
            case .openSubtitles:
                openSubtitlesSheet
            case .aiSubtitles:
                aiSubtitleSheet
            case .subtitleFilePicker:
                DocumentPicker(contentTypes: [.plainText, .data, .item]) { url in
                    loadSubtitleFile(url)
                }
            }
        }
    }

    // MARK: - Video Stage (True Edge-to-Edge Full-Screen Fill + Banner Edge Matte Mask)

    @ViewBuilder
    private func videoStage(in fullSize: CGSize) -> some View {
        if playURL == nil {
            VStack(spacing: 14) {
                Image(systemName: "film.stack")
                    .font(.system(size: 52, weight: .ultraLight))
                    .foregroundStyle(.white.opacity(0.6))
                Text(activeItem.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text("Chưa gắn luồng phát video. Nạp nguồn JSON hoặc thư mục cục bộ để xem.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.62))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
            .padding(32)
        } else {
            ZStack {
                if host.usingVLC {
                    #if canImport(VLCKitSPM)
                    CinemaVLCSurface(host: host, aspectMode: aspectMode)
                        .frame(width: fullSize.width, height: fullSize.height)
                    #endif
                } else {
                    CinemaVideoSurface(
                        host: host,
                        aspectMode: aspectMode,
                        videoSize: videoSize
                    )
                    .frame(width: fullSize.width, height: fullSize.height)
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
        VStack {
            Spacer()
            if let cue = activeCues.last(where: { seconds >= $0.start && seconds <= $0.end }) {
                let rendered = subtitleTranslator.displayLines(for: cue, mode: subtitleDisplayMode)
                VStack(spacing: 4) {
                    Text(rendered.primary)
                        .font(CustomFontManager.resolvedFont(choice: cueFontChoice, size: cueFontSize, fallbackDesign: .default).weight(.semibold))
                        .foregroundStyle(cueInk.opacity(cueInkOpacity))
                        .shadow(color: .black.opacity(0.85), radius: 2, y: 1)
                        .multilineTextAlignment(.center)
                    if let secondary = rendered.secondary, !secondary.isEmpty {
                        Text(secondary)
                            .font(CustomFontManager.resolvedFont(choice: cueFontChoice, size: max(11, cueFontSize * 0.76), fallbackDesign: .default).weight(.regular))
                            .foregroundStyle(cueInk.opacity(cueInkOpacity * 0.86))
                            .shadow(color: .black.opacity(0.85), radius: 2, y: 1)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    cueBox.opacity(cueBoxOpacity),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .padding(.horizontal, max(insets.leading, insets.trailing) + 28)
                .padding(.bottom, max(insets.bottom, 12) + (chrome ? 128 : 34))
                .accessibilityLabel(rendered.secondary.map { "\(rendered.primary). \($0)" } ?? rendered.primary)
            }
        }
        .allowsHitTesting(false)
    }

    private func scrubPreviewPill(label: String) -> some View {
        VStack(spacing: 8) {
            if let scrubThumbnail {
                Image(uiImage: scrubThumbnail)
                    .resizable()
                    .aspectRatio(16 / 9, contentMode: .fill)
                    .frame(width: 176, height: 100)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.32), lineWidth: 1))
            }
            Text(label)
                .font(.title3.monospacedDigit().weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(hudObsidian.opacity(0.84))
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 0.9))
                )
        }
        .shadow(color: .black.opacity(0.55), radius: 16, y: 6)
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
        .background(
            Capsule()
                .fill(hudObsidian.opacity(0.84))
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 0.9))
        )
        .shadow(color: .black.opacity(0.5), radius: 14, y: 5)
        .allowsHitTesting(false)
    }

    /// Always-visible high-contrast floating overlay for Smooth Intro/Outro Skip, Undo, and Safe Burn-In Ad Confirmation.
    private func floatingSkipAndAdOverlays(insets: EdgeInsets) -> some View {
        let introTarget = (smartSkipEnabled && !introSkipCancelledForEpisode && skipUndoContext == nil)
            ? IntroOutroHint.introSkipTarget(current: seconds, duration: length, markers: activeSkipMarkers)
            : nil
        let showOutro = smartSkipEnabled
            && !outroSkipCancelledForEpisode
            && !sleepEndOfEpisode
            && nextEpisode != nil
            && IntroOutroHint.isInOutro(current: seconds, duration: length, markers: activeSkipMarkers)

        return VStack {
            Spacer()
            VStack(alignment: .trailing, spacing: 10) {
                // 1. Safe Burn-In Ad Suggestion Pill (when auto-skip is off)
                if let ad = burnInAdDetector.suggestion {
                    HStack(spacing: 8) {
                        Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                            .foregroundStyle(hudCyan)
                        Text("Nghi QC (~\(Int(ad.durationSeconds))s)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Button {
                            HapticTap.medium()
                            let target = ad.targetSeconds
                            let dur = Int(ad.durationSeconds)
                            burnInAdDetector.markSkippedNow()
                            performSmoothSkip(to: target, label: "Đã vượt QC (~\(dur)s)", undoable: true)
                        } label: {
                            Text("Bỏ qua")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(app.theme.filledAccentInkColor)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(app.theme.filledAccentColor, in: Capsule())
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticTap.light()
                            burnInAdDetector.dismissSuggestion(ignoreKeyword: true)
                            app.showHUD("Đã bỏ qua mẫu chữ này cho tập hiện tại")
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
                    .background(frostedObsidianCapsule(opacity: 0.86))
                    .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }

                // 2. Smooth Skip Undo Pill (4.5s window after any Intro or Ad skip)
                if let undo = skipUndoContext {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color(hex: "#4ADE80"))
                        Text(undo.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Button {
                            HapticTap.medium()
                            let back = undo.returnTo
                            skipUndoContext = nil
                            introSkipCancelledForEpisode = true
                            performSmoothSkip(to: back, label: "Đã quay lại", undoable: false)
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
                    .background(frostedObsidianCapsule(opacity: 0.86))
                    .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }

                // 3. Smooth Intro Skip Pill (with animated auto-skip countdown ring when enabled)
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
                            HapticTap.medium()
                            introCountdownRemaining = nil
                            performSmoothSkip(to: target, label: "Đã bỏ qua Intro", undoable: true)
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
                                HapticTap.light()
                                introCountdownRemaining = nil
                                introSkipCancelledForEpisode = true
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
                    .background(frostedObsidianCapsule(opacity: 0.86))
                    .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }

                // 4. Smooth Outro Auto-Next Episode Pill (with 5s animated countdown & WCAG contrast ink)
                if showOutro, let next = nextEpisode {
                    let outroInk = app.theme.filledAccentInkColor
                    HStack(spacing: 10) {
                        if let rem = outroCountdownRemaining {
                            ZStack {
                                Circle().stroke(outroInk.opacity(0.26), lineWidth: 2.2)
                                Circle()
                                    .trim(from: 0, to: CGFloat(min(max(rem / 5.0, 0), 1)))
                                    .stroke(outroInk, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                    .animation(reduceMotion ? nil : .linear(duration: 0.25), value: rem)
                                Text("\(max(1, Int(ceil(rem))))")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(outroInk)
                            }
                            .frame(width: 24, height: 24)
                        }

                        Button {
                            HapticTap.medium()
                            outroCountdownRemaining = nil
                            smoothSwitchToEpisode(next)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "forward.end.fill")
                                    .font(.caption.weight(.bold))
                                Text("Tập tiếp: \(next.title)")
                                    .font(.caption.weight(.bold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(outroInk)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticTap.light()
                            outroCountdownRemaining = nil
                            outroSkipCancelledForEpisode = true
                        } label: {
                            Text("Ở lại")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(outroInk.opacity(0.84))
                                .padding(.horizontal, 8)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 8)
                    .background(
                        Capsule()
                            .fill(app.theme.filledAccentColor.opacity(0.95))
                            .overlay(Capsule().strokeBorder(outroInk.opacity(0.24), lineWidth: 1))
                    )
                    .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, max(insets.leading, 14) + 6)
            .padding(.trailing, max(insets.trailing, 14) + 6)
            .padding(.bottom, max(insets.bottom, 12) + (chrome ? 116 : 20))
        }
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: introTarget != nil)
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: showOutro)
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: skipUndoContext?.label)
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: burnInAdDetector.suggestion)
    }

    private func frostedObsidianCapsule(opacity: Double = 0.78) -> some View {
        Capsule()
            .fill(hudObsidian.opacity(opacity))
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.9))
    }

    private func frostedObsidianCircle(size: CGFloat, opacity: Double = 0.72) -> some View {
        Circle()
            .fill(hudObsidian.opacity(opacity))
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9))
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.50), radius: 12, y: 4)
    }

    // MARK: - High-Contrast Frosted Obsidian Cinema Chrome (Readable on 100% Pure White Scenes!)

    private func controlsOverlay(in fullSize: CGSize, insets: EdgeInsets) -> some View {
        let wideChrome = fullSize.width >= 430
        let hPad = max(max(insets.leading, insets.trailing), EdgeDeadzone.margin)

        return ZStack {
            // Top & bottom contrast gradient scrims guaranteeing WCAG legibility even on pure white frames
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(0.70), Color.black.opacity(0.28), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: max(insets.top, 20) + 104)

                Spacer()

                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.30), Color.black.opacity(0.76)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: max(insets.bottom, 20) + 148)
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // TOP FROSTED OBSIDIAN CAPSULE
                HStack(spacing: 2) {
                    IconButton(systemName: "chevron.backward", tooltip: "Quay lại", hierarchical: false, activeColor: hudCyan) {
                        persist()
                        dismiss()
                    }
                    Text(activeItem.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if host.usingVLC {
                        Text("FFmpeg")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(app.theme.filledAccentColor, in: Capsule())
                    }
                    if hlsAdBlockedStats.segments > 0 {
                        Image(systemName: "shield.checkmark.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color(hex: "#4ADE80"))
                            .padding(.leading, 4)
                            .accessibilityLabel("Đã chặn \(hlsAdBlockedStats.segments) đoạn quảng cáo")
                    }
                    Spacer(minLength: 6)
                    IconButton(
                        systemName: "sparkles",
                        tooltip: "AI Dịch phụ đề phim",
                        isActive: subtitleTranslator.isTranslating || subtitleTranslator.translatedCount > 0,
                        hierarchical: false,
                        activeColor: hudCyan
                    ) {
                        syncSubtitleTranslator()
                        presentModal(.aiSubtitles)
                    }
                    IconButton(systemName: "captions.bubble", tooltip: "Phụ đề & Đạn mạc", hierarchical: false, activeColor: hudCyan) {
                        presentModal(.captions)
                    }
                    IconButton(systemName: aspectMode.symbol, tooltip: aspectMode.title, hierarchical: false, activeColor: hudCyan) {
                        cycleAspectMode()
                    }
                    if wideChrome {
                        IconButton(systemName: "rotate.right", tooltip: landscapeLocked ? "Mở khóa hướng xoay" : "Khóa xoay ngang", isActive: landscapeLocked, hierarchical: false, activeColor: hudCyan) {
                            toggleLandscapeLock()
                        }
                        CinemaAirPlayButton()
                            .frame(width: 44, height: 44)
                            .accessibilityLabel("AirPlay xuất TV")
                        IconButton(systemName: pipWanted ? "pip.exit" : "pip.enter", tooltip: "Hình trong hình (PiP)", isActive: pipWanted, hierarchical: false, activeColor: hudCyan) {
                            togglePiP()
                        }
                    }
                    IconButton(systemName: "ellipsis.circle", tooltip: "Âm thanh, Cắt Intro/Outro, Chặn QC & Giải mã", hierarchical: false, activeColor: hudCyan) {
                        presentModal(.options)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(frostedObsidianCapsule(opacity: 0.78))
                .shadow(color: .black.opacity(0.45), radius: 14, y: 5)
                .padding(.horizontal, hPad)
                .padding(.top, max(insets.top, 10) + 6)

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
                        .background(frostedObsidianCapsule(opacity: 0.84))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                // CENTER PLAY/PAUSE + ±10s SEEK CLUSTER (Every button has a frosted obsidian halo!)
                HStack(spacing: 34) {
                    IconButton(systemName: "gobackward.10", tooltip: "Tua lùi 10 giây", hierarchical: false, activeColor: hudCyan) {
                        let t = max(0, seconds - 10)
                        host.seek(to: t)
                        seconds = t
                        armHide()
                    }
                    .background(frostedObsidianCircle(size: 52, opacity: 0.72))

                    Button {
                        if suppressPlayTap {
                            suppressPlayTap = false
                            return
                        }
                        HapticTap.medium()
                        host.togglePlayPause()
                        armHide()
                    } label: {
                        Image(systemName: host.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 68, height: 68)
                            .background(frostedObsidianCircle(size: 68, opacity: 0.76))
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
                        Text(host.isPlaying ? "Tạm dừng phát phim" : "Phát phim")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .presentationCompactAdaptation(.popover)
                            .presentationBackground(.ultraThinMaterial)
                    }

                    IconButton(systemName: "goforward.10", tooltip: "Tua tới 10 giây", hierarchical: false, activeColor: hudCyan) {
                        let t = min(max(length, 1), seconds + 10)
                        host.seek(to: t)
                        seconds = t
                        armHide()
                    }
                    .background(frostedObsidianCircle(size: 52, opacity: 0.72))
                }
                .foregroundStyle(.white)

                Spacer()

                bottomTransport
                    .padding(.horizontal, hPad)
                    .padding(.bottom, max(insets.bottom, 12) + 6)
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    private var bottomTransport: some View {
        let shownSeconds = sliderPreview ?? min(seconds, max(length, 1))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(TimeCodes.format(shownSeconds))
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 54, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { shownSeconds },
                        set: { sliderPreview = $0 }
                    ),
                    in: 0...max(length, 1),
                    onEditingChanged: { editing in
                        if !editing, let target = sliderPreview {
                            host.seek(to: target)
                            seconds = target
                            sliderPreview = nil
                            armHide()
                        }
                    }
                )
                .tint(hudCyan)
                .accessibilityLabel("Tiến trình phát")
                Text(TimeCodes.format(length))
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white.opacity(0.84))
                    .frame(width: 54, alignment: .trailing)

                IconButton(
                    systemName: app.inVault(sourceID: sourceID, item: activeItem) ? "bookmark.fill" : "bookmark",
                    tooltip: "Thư viện riêng",
                    isActive: app.inVault(sourceID: sourceID, item: activeItem),
                    hierarchical: false,
                    activeColor: hudCyan
                ) {
                    app.toggleVault(sourceID: sourceID, item: activeItem)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(hudObsidian.opacity(0.80))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.9)
                )
        )
        .shadow(color: .black.opacity(0.50), radius: 16, y: 6)
    }

    // MARK: - In-Context Drawer 1: Subtitles, Box Styling, OpenSubtitles & Danmaku

    private var captionDrawer: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Phụ đề mềm & Đạn mạc")
                .font(.headline)

            // AI Movie Subtitle Translation Card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(app.theme.filledAccentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI Dịch phụ đề phim dài")
                            .font(.subheadline.weight(.semibold))
                        Text(
                            activeCues.isEmpty
                            ? "Nạp tệp .srt / .ass / .vtt để AI dịch giữ trọn bối cảnh phim"
                            : (subtitleTranslator.translatedCount > 0
                               ? "Đã dịch \(subtitleTranslator.translatedCount)/\(activeCues.count) câu (\(subtitleTranslator.targetLanguage.title))"
                               : "Sẵn sàng dịch \(activeCues.count) câu — tự chia lô & lưu tiến độ")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                if !activeCues.isEmpty {
                    Picker("Hiển thị phụ đề", selection: $subtitleDisplayMode) {
                        ForEach(SubtitleDisplayMode.allCases) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Button {
                    HapticTap.light()
                    syncSubtitleTranslator()
                    presentModal(.aiSubtitles)
                } label: {
                    Label(
                        subtitleTranslator.isTranslating
                        ? "Xem tiến độ dịch (\(subtitleTranslator.translatedCount)/\(activeCues.count))"
                        : (subtitleTranslator.translatedCount > 0 && !subtitleTranslator.isComplete
                           ? "Tiếp tục dịch AI & Chỉnh bối cảnh"
                           : "Mở AI Dịch phụ đề & Bối cảnh phim"),
                        systemImage: "sparkles"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentInkColor)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(app.theme.filledAccentColor)
            }
            .padding(14)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Cỡ chữ phụ đề")
                    Spacer()
                    Text("\(Int(cueFontSize)) pt").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $cueFontSize, in: 12...36, step: 1).tint(app.theme.filledAccentColor)

                HStack {
                    Text("Độ đậm nhạt chữ phụ đề")
                    Spacer()
                    Text("\(Int(cueInkOpacity * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $cueInkOpacity, in: 0.3...1.0).tint(app.theme.filledAccentColor)

                HStack {
                    Text("Độ mờ hộp nền phụ đề (Box Opacity)")
                    Spacer()
                    Text("\(Int(cueBoxOpacity * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $cueBoxOpacity, in: 0...1.0).tint(app.theme.filledAccentColor)
            }

            HStack(spacing: 16) {
                ColorPicker("Màu chữ", selection: $cueInk, supportsOpacity: false)
                ColorPicker("Màu hộp nền", selection: $cueBox, supportsOpacity: false)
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

            HStack(spacing: 10) {
                Button {
                    openSubQuery = activeItem.title
                    presentModal(.openSubtitles)
                } label: {
                    Label("Tìm OpenSubtitles", systemImage: "text.magnifyingglass")
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(app.theme.filledAccentColor)

                Button {
                    presentModal(.subtitleFilePicker)
                } label: {
                    Label("Nạp .srt/.ass", systemImage: "doc")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
            }

            Divider()

            Toggle("Bình luận bay (Đạn mạc / Danmaku)", isOn: $danmakuOn)
                .tint(app.theme.filledAccentColor)
            if danmakuOn {
                HStack(spacing: 8) {
                    TextField("Gửi bình luận bay…", text: $danmakuDraft)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        let clean = danmakuDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty {
                            danmakuLines.append(clean)
                            danmakuDraft = ""
                        }
                    } label: {
                        Text("Gửi")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(app.theme.filledAccentColor)
                    .frame(minHeight: 44)
                }
                HStack {
                    Text("Tốc độ bay")
                    Spacer()
                    Text(String(format: "%.1fx", danmakuSpeed)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $danmakuSpeed, in: 0.4...2.4).tint(app.theme.filledAccentColor)
                HStack {
                    Text("Độ mờ đạn mạc")
                    Spacer()
                    Text("\(Int(danmakuOpacity * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $danmakuOpacity, in: 0.15...1.0).tint(app.theme.filledAccentColor)
            }
        }
    }

    private func subFontChip(_ id: String, _ title: String) -> some View {
        let selected = cueFontChoice == id
        return Button {
            HapticTap.selection()
            cueFontChoice = id
        } label: {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(selected ? app.theme.primaryColor.opacity(0.30) : Color.secondary.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - In-Context Drawer 2: Cinema Audio Modes, Intro/Outro Cut, In-Stream Ad Blocker, Decoder & Timer

    private var optionsDrawer: some View {
        let dlStatus = app.downloads.status(sourceID: sourceID, itemID: activeItem.id)
        let markers = activeSkipMarkers
        let isSeries = !(activeItem.seriesID ?? "").isEmpty

        return VStack(alignment: .leading, spacing: 18) {
            Text("Âm thanh, Intro/Outro & Tùy chọn phát")
                .font(.headline)

            // 1. Quick display, cast & offline download actions (accessible on both portrait & landscape)
            HStack(spacing: 10) {
                Button {
                    toggleLandscapeLock()
                } label: {
                    Label(landscapeLocked ? "Mở xoay" : "Khóa ngang", systemImage: "rotate.right")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)

                Button {
                    togglePiP()
                } label: {
                    Label(pipWanted ? "Tắt PiP" : "PiP", systemImage: pipWanted ? "pip.exit" : "pip.enter")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)

                CinemaAirPlayButton(tint: UIColor.label)
                    .frame(width: 44, height: 44)
                    .background(Color.secondary.opacity(0.14), in: Circle())
                    .accessibilityLabel("AirPlay xuất TV")
            }

            if activeItem.streamURL != nil {
                Button {
                    HapticTap.light()
                    switch dlStatus {
                    case .completed:
                        app.showHUD("Đã lưu offline trong Thư viện")
                    case .downloading:
                        app.downloads.cancel(key: OfflineDownloadManager.makeKey(sourceID: sourceID, itemID: activeItem.id))
                        app.showHUD("Đã huỷ tải")
                    case .idle, .failed:
                        app.downloads.download(sourceID: sourceID, item: activeItem) { app.showHUD($0) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        switch dlStatus {
                        case .downloading(let p):
                            DownloadProgressRing(progress: p, tint: app.theme.filledAccentColor, size: 18, lineWidth: 2.2)
                            Text("Đang tải offline (\(Int((p * 100).rounded()))%) — Chạm để huỷ")
                        case .completed:
                            Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color(hex: "#4ADE80"))
                            Text("Đã tải xem offline")
                        case .idle, .failed:
                            Image(systemName: "arrow.down.circle")
                            Text("Tải phim xem offline")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(dlStatus == .completed ? Color(hex: "#4ADE80") : app.theme.filledAccentColor)
            }

            Divider()

            // 2. Cinema Audio Modes (Real-Time 3-Band Biquad EQ + Night DRC + 200% Safe Limiter Boost)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Chế độ âm thanh phim", systemImage: "waveform.and.magnifyingglass")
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
                                host.configureAudioDSP(mode: mode, volumeBoost: app.cinemaVolumeBoost)
                                app.showHUD("Âm thanh phim: \(mode.title)")
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: mode.symbol)
                                        .font(.caption.weight(.semibold))
                                    Text(mode.title)
                                        .font(.caption.weight(selected ? .bold : .medium))
                                }
                                .foregroundStyle(selected ? app.theme.filledAccentInkColor : .primary)
                                .padding(.horizontal, 13)
                                .frame(minHeight: 44)
                                .background(
                                    selected ? app.theme.filledAccentColor : Color.secondary.opacity(0.16),
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Text(app.cinemaAudioMode.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if !host.usingVLC && !host.hasLiveAudioTap && (app.cinemaAudioMode != .standard || app.cinemaVolumeBoost > 1.02) {
                    Text("Luồng HLS trên VideoToolbox đang dùng tinh chỉnh AVAudioSession; chọn VLC / FFmpeg bên dưới nếu muốn khuếch đại phần mềm 200% cho HLS.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("Tăng âm lượng phim (Limiter chống rè)")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text("\(Int((app.cinemaVolumeBoost * 100).rounded()))%")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(app.cinemaVolumeBoost > 1.02 ? app.theme.filledAccentColor : .secondary)
                }
                Slider(
                    value: Binding(
                        get: { app.cinemaVolumeBoost },
                        set: { val in
                            app.cinemaVolumeBoost = min(max(val, 1.0), 2.0)
                            host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost)
                        }
                    ),
                    in: 1.0...2.0,
                    step: 0.05,
                    onEditingChanged: { editing in
                        if !editing { app.persistSoon() }
                    }
                )
                .tint(app.theme.filledAccentColor)
            }

            Divider()

            // 3. Per-Series Custom Intro / Outro Cut Markers (Applies Automatically to All Future Episodes!)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(isSeries ? "Cắt Intro / Outro cho cả bộ phim" : "Đánh dấu Intro / Outro", systemImage: "scissors")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if markers != nil {
                        Text("Đã lưu")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color(hex: "#4ADE80"))
                    }
                }

                if let m = markers {
                    HStack(spacing: 10) {
                        if let end = m.introEnd {
                            let start = m.introStart ?? 0
                            Label("Intro: \(TimeCodes.format(start)) → \(TimeCodes.format(end))", systemImage: "forward.fill")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.secondary.opacity(0.16), in: Capsule())
                        }
                        if let outro = m.outroOffsetFromEnd {
                            Label("Outro: \(TimeCodes.format(outro)) cuối", systemImage: "forward.end.fill")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.secondary.opacity(0.16), in: Capsule())
                        }
                    }
                } else {
                    Text("Tua đến đúng giây bắt đầu/kết thúc Intro hoặc Outro rồi chạm để tự áp dụng cho mọi tập tiếp theo.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    Button {
                        HapticTap.light()
                        captureIntroStart()
                    } label: {
                        VStack(spacing: 2) {
                            Text("Đầu Intro").font(.caption2.weight(.semibold))
                            Text(TimeCodes.format(seconds)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        HapticTap.medium()
                        captureIntroEnd()
                    } label: {
                        VStack(spacing: 2) {
                            Text("Hết Intro").font(.caption2.weight(.bold))
                            Text(TimeCodes.format(seconds)).font(.caption2.monospacedDigit()).opacity(0.85)
                        }
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(app.theme.filledAccentColor)

                    Button {
                        HapticTap.light()
                        captureOutroStart()
                    } label: {
                        VStack(spacing: 2) {
                            Text("Đầu Outro").font(.caption2.weight(.semibold))
                            Text(length > seconds ? "-\(TimeCodes.format(max(0, length - seconds)))" : TimeCodes.format(seconds))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }

                Toggle("Tự bỏ qua Intro mượt mà (đếm ngược 3s)", isOn: Binding(
                    get: { activeSkipMarkers?.autoSkipIntro ?? true },
                    set: { enabled in
                        var m = activeSkipMarkers ?? SeriesSkipMarkers(seriesKey: seriesSkipKey)
                        m.autoSkipIntro = enabled
                        app.saveSkipMarkers(m)
                    }
                ))
                .tint(app.theme.filledAccentColor)

                Toggle("Tự chuyển tập khi vào Outro (5s)", isOn: Binding(
                    get: { activeSkipMarkers?.autoNextOnOutro ?? true },
                    set: { enabled in
                        var m = activeSkipMarkers ?? SeriesSkipMarkers(seriesKey: seriesSkipKey)
                        m.autoNextOnOutro = enabled
                        app.saveSkipMarkers(m)
                    }
                ))
                .tint(app.theme.filledAccentColor)

                if markers != nil {
                    Button(role: .destructive) {
                        HapticTap.light()
                        app.clearSkipMarkers(for: seriesSkipKey)
                        introCountdownRemaining = nil
                        outroCountdownRemaining = nil
                        app.showHUD("Đã xóa mốc cắt Intro / Outro")
                    } label: {
                        Label("Xóa mốc Intro / Outro của bộ này", systemImage: "trash")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }

            Divider()

            // 4. Optimized 2-Tier In-Stream Ad Blocker + Banner Edge Matte Mask
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Chặn quảng cáo In-Stream & Banner", systemImage: "shield.lefthalf.filled")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if hlsAdBlockedStats.segments > 0 {
                        Text("-\(hlsAdBlockedStats.segments) đoạn (~\(Int(hlsAdBlockedStats.seconds))s)")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(Color(hex: "#4ADE80"))
                    }
                }

                Toggle("Tầng 1: Lọc QC luồng HLS (.m3u8 Proxy)", isOn: Binding(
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

                Toggle("Tầng 2: Quét QC chèn cứng (OCR Lookahead an toàn)", isOn: Binding(
                    get: { app.cinemaBurnInAdDetectEnabled },
                    set: { val in
                        app.cinemaBurnInAdDetectEnabled = val
                        app.persistSoon()
                    }
                ))
                .tint(app.theme.filledAccentColor)

                Text("Chỉ quét vùng giữa khung hình (bỏ qua 18% viền banner trên/dưới & lúc có phụ đề) và kiểm tra trước +15s/+30s/+45s để tuyệt đối không tua lặp khi dính banner chữ cố định.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if app.cinemaBurnInAdDetectEnabled {
                    Toggle("Tự tua mượt khi xác nhận QC chèn cứng", isOn: Binding(
                        get: { app.cinemaBurnInAutoSkip },
                        set: { val in
                            app.cinemaBurnInAutoSkip = val
                            app.persistSoon()
                        }
                    ))
                    .tint(app.theme.filledAccentColor)

                    HStack(spacing: 8) {
                        TextField("Thêm từ khóa QC (VD: abc88.vip)…", text: $customAdKeywordDraft)
                            .textFieldStyle(.roundedBorder)
                        Button {
                            let clean = customAdKeywordDraft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            if clean.count >= 3 && !app.cinemaCustomAdKeywords.contains(clean) {
                                app.cinemaCustomAdKeywords.append(clean)
                                app.persistSoon()
                                customAdKeywordDraft = ""
                                app.showHUD("Đã thêm từ khóa lọc QC: \(clean)")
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
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(app.cinemaCustomAdKeywords, id: \.self) { kw in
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
                                        .background(Color.secondary.opacity(0.18), in: Capsule())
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
                    Text("Che viền banner quảng cáo (Matte Mask)")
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

            Divider()

            // 5. Decoder Engine & Playback Speed
            VStack(alignment: .leading, spacing: 8) {
                Text("Bộ giải mã VideoToolbox / FFmpeg (VLCKit 4)")
                    .font(.subheadline.weight(.semibold))
                Picker("Động cơ", selection: $engineMode) {
                    ForEach(CinemaEngineMode.allCases) { m in
                        Text(m.title).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: engineMode) { _, _ in
                    boot(for: activeItem)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Tốc độ phát")
                    .font(.subheadline.weight(.semibold))
                HStack(spacing: 8) {
                    ForEach([Float(0.75), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        Button(String(format: "%.2gx", rate)) {
                            HapticTap.selection()
                            playbackRate = rate
                            host.setRate(rate)
                        }
                        .buttonStyle(.bordered)
                        .tint(playbackRate == rate ? app.theme.filledAccentColor : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }

            Toggle("Bật gợi ý bỏ qua Intro / chuyển tập Outro", isOn: $smartSkipEnabled)
                .tint(app.theme.filledAccentColor)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Hẹn giờ tắt phim (Smart Sleep Timer)")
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
                            app.showHUD("Hẹn tắt sau \(mins) phút (fade-out 60s)")
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                Toggle("Tự dừng khi hết tập phim này", isOn: $sleepEndOfEpisode)
                    .tint(app.theme.filledAccentColor)
            }
        }
    }

    // MARK: - OpenSubtitles Live Search Sheet

    private var openSubtitlesSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                SheetFeedbackBanner()
                HStack(spacing: 8) {
                    TextField("Tên phim tiếng Anh / tiếng Việt…", text: $openSubQuery)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await runOpenSubSearch() } }
                    Button {
                        Task { await runOpenSubSearch() }
                    } label: {
                        Text("Tìm")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(app.theme.filledAccentColor)
                    .frame(minHeight: 44)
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
                    Text("Tìm trực tuyến từ OpenSubtitles hoặc dán nhanh nội dung .srt / .ass / .vtt từ bảng tạm.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                Button {
                    pasteSubtitles()
                } label: {
                    Label("Dán phụ đề từ Clipboard", systemImage: "doc.on.clipboard")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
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
        .presentationDetents([.medium, .large])
    }

    // MARK: - AI Long-Movie Subtitle Translation Sheet (Context-Locked & Checkpoint-Resumable)

    private var aiSubtitleSheet: some View {
        let cuesList = activeCues
        let recentPreviewCues: [SubtitleCue] = Array(
            cuesList.filter { subtitleTranslator.translatedByCueID[$0.id]?.isEmpty == false }.suffix(4)
        )

        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SheetFeedbackBanner()

                    // 1. Progress & Resume Controls Card
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Tiến độ dịch phim", systemImage: "sparkles")
                                .font(.headline)
                            Spacer()
                            Text("\(subtitleTranslator.translatedCount) / \(cuesList.count) câu")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }

                        if cuesList.isEmpty {
                            Text("Chưa có phụ đề nào được nạp cho phim này. Hãy nạp tệp .srt / .ass / .vtt hoặc tải từ OpenSubtitles trước.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                Button {
                                    presentModal(.subtitleFilePicker)
                                } label: {
                                    Label("Nạp .srt/.ass", systemImage: "doc.badge.plus")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(app.theme.filledAccentColor)

                                Button {
                                    openSubQuery = activeItem.title
                                    presentModal(.openSubtitles)
                                } label: {
                                    Label("OpenSubtitles", systemImage: "text.magnifyingglass")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.bordered)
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
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.orange)
                                    Text(err)
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }

                            HStack(spacing: 10) {
                                if subtitleTranslator.isTranslating {
                                    Button {
                                        HapticTap.light()
                                        subtitleTranslator.pause()
                                    } label: {
                                        Label("Tạm dừng (đã lưu)", systemImage: "pause.fill")
                                            .font(.subheadline.weight(.semibold))
                                            .frame(maxWidth: .infinity, minHeight: 46)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(.orange)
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
                                               ? "Tiếp tục dịch (còn \(subtitleTranslator.remainingCount) câu)"
                                               : "Bắt đầu dịch toàn bộ phim"),
                                            systemImage: subtitleTranslator.translatedCount > 0 ? "play.fill" : "sparkles"
                                        )
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(app.theme.filledAccentInkColor)
                                        .frame(maxWidth: .infinity, minHeight: 46)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(app.theme.filledAccentColor)
                                    .disabled(subtitleTranslator.isComplete)
                                }
                            }

                            Picker("Chế độ hiển thị", selection: $subtitleDisplayMode) {
                                ForEach(SubtitleDisplayMode.allCases) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .padding(16)
                    .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // 2. Target Language & Film Genre Presets
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Ngôn ngữ đích")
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
                                            .foregroundStyle(active ? app.theme.filledAccentInkColor : .primary)
                                            .padding(.horizontal, 14)
                                            .frame(minHeight: 44)
                                            .background(
                                                active ? app.theme.filledAccentColor : Color.secondary.opacity(0.16),
                                                in: Capsule()
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Text("Thể loại phim (Khóa văn phong & xưng hô)")
                            .font(.subheadline.weight(.semibold))
                            .padding(.top, 4)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(FilmGenreLibrary.all) { genre in
                                    let selected = subtitleTranslator.selectedGenreID == genre.id
                                    Button {
                                        HapticTap.selection()
                                        subtitleTranslator.selectedGenreID = genre.id
                                        subtitleTranslator.saveContextMetadata()
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack(spacing: 6) {
                                                Image(systemName: genre.symbol)
                                                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                                                Text(genre.name)
                                                    .font(.caption.weight(.bold))
                                                    .lineLimit(1)
                                            }
                                            Text(genre.summary)
                                                .font(.caption2)
                                                .opacity(selected ? 0.90 : 0.72)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                        }
                                        .foregroundStyle(selected ? app.theme.filledAccentInkColor : .primary)
                                        .padding(12)
                                        .frame(width: 196, alignment: .leading)
                                        .background(
                                            selected ? app.theme.filledAccentColor : Color.secondary.opacity(0.14),
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // 3. Film Synopsis & Character Pronoun Glossary (Context Continuity Engine)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Bối cảnh phim & Tóm tắt cốt truyện")
                            .font(.subheadline.weight(.semibold))
                        TextField(
                            "VD: Phim hành động năm 2049, nhân vật chính K là cảnh sát đi tìm sự thật…",
                            text: Binding(
                                get: { subtitleTranslator.synopsis },
                                set: { subtitleTranslator.synopsis = $0 }
                            ),
                            axis: .vertical
                        )
                        .lineLimit(2...5)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { subtitleTranslator.saveContextMetadata() }

                        Text("Bảng nhân vật & xưng hô cố định")
                            .font(.subheadline.weight(.semibold))
                            .padding(.top, 4)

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
                            .accessibilityLabel("Thêm nhân vật vào bảng xưng hô")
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
                                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                        }

                        Text("Cơ chế chống ngắt phiên & giữ mạch phim dài: Meine tự cắt phụ đề theo khoảng nghỉ chuyển cảnh (~24 câu/lô), lưu tiến độ xuống bộ nhớ ngay sau từng lô và tự động nối kèm 6 câu thoại liền kề + mốc các cảnh trước để xưng hô không bao giờ bị trôi dù phải dừng giữa chừng.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    // 4. Live Preview & SRT Export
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
                                .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                                Label("Xuất tệp .srt", systemImage: "square.and.arrow.up")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)

                            Button(role: .destructive) {
                                HapticTap.light()
                                subtitleTranslator.clearSavedTranslations(cues: cuesList)
                            } label: {
                                Label("Xóa bản dịch", systemImage: "trash")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("AI Dịch Phụ Đề Phim")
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
        .presentationDetents([.large])
    }

    // MARK: - Gestures (True 24pt Edge Passthrough + >60° Vertical Lock + Non-Cumulative Drag)

    private func gestureCatcher(in size: CGSize) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        let globalX = value.startLocation.x + EdgeDeadzone.margin
                        guard globalX >= EdgeDeadzone.margin, globalX <= size.width - EdgeDeadzone.margin else { return }
                        let dx = value.translation.width
                        let dy = value.translation.height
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
                        } else if abs(dx) >= abs(dy) {
                            if dragStartSeconds == nil {
                                dragStartSeconds = seconds
                            }
                            let base = dragStartSeconds ?? seconds
                            let span = max(length, 30)
                            let preview = min(max(base + Double(dx / max(size.width, 1)) * span * 0.4, 0), max(length, 0))
                            scrubTarget = preview
                            scrubLabel = TimeCodes.format(preview)
                            requestThumbnail(at: preview)
                        }
                    }
                    .onEnded { value in
                        gestureMeter = nil
                        dragStartBrightness = nil
                        dragStartVolume = nil
                        dragStartSeconds = nil
                        let globalX = value.startLocation.x + EdgeDeadzone.margin
                        guard globalX >= EdgeDeadzone.margin, globalX <= size.width - EdgeDeadzone.margin else {
                            clearScrub()
                            return
                        }
                        if let target = scrubTarget {
                            host.seek(to: target)
                            seconds = target
                        }
                        clearScrub()
                    }
            )
            .onTapGesture {
                HapticTap.light()
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) { chrome.toggle() }
                if chrome { armHide() }
            }
            .padding(.horizontal, EdgeDeadzone.margin)
            .allowsHitTesting(playURL != nil)
    }

    private func clearScrub() {
        scrubLabel = nil
        scrubTarget = nil
        scrubThumbnail = nil
    }

    private func requestThumbnail(at targetSeconds: Double) {
        guard !host.usingVLC, abs(targetSeconds - lastThumbRequestSecond) >= 2.0 else { return }
        lastThumbRequestSecond = targetSeconds
        Task {
            if let img = await host.generateThumbnail(at: targetSeconds) {
                scrubThumbnail = img
            }
        }
    }

    // MARK: - Playback Lifecycle & Failover

    private var playURL: URL? {
        if let offline = app.downloads.localMediaURL(sourceID: sourceID, itemID: activeItem.id) {
            return offline
        }
        return MediaLocator.url(for: activeItem.streamURL ?? "")
    }

    private var activeCues: [SubtitleCue] {
        importedCues.isEmpty ? cues : importedCues
    }

    private var seriesSkipKey: String {
        if let sid = activeItem.seriesID, !sid.isEmpty {
            return "\(sourceID.rawValue)::\(sid)"
        }
        return "\(sourceID.rawValue)::\(activeItem.id)"
    }

    private var activeSkipMarkers: SeriesSkipMarkers? {
        app.skipMarkers(for: seriesSkipKey)
    }

    private var nextEpisode: CatalogItem? {
        guard let series = activeItem.seriesID, !series.isEmpty else { return nil }
        let rows = app.itemsForSeries(series, sourceID: sourceID)
        guard let idx = rows.firstIndex(where: { $0.id == activeItem.id }) else { return nil }
        let next = idx + 1
        return rows.indices.contains(next) ? rows[next] : nil
    }

    private func captureIntroStart() {
        var m = activeSkipMarkers ?? SeriesSkipMarkers(seriesKey: seriesSkipKey)
        m.introStart = max(0, seconds)
        if let end = m.introEnd, end <= (m.introStart ?? 0) + 2 {
            m.introEnd = nil
        }
        app.saveSkipMarkers(m)
        app.showHUD("Đã đặt đầu Intro tại \(TimeCodes.format(seconds))")
    }

    private func captureIntroEnd() {
        let endSec = max(2, seconds)
        var m = activeSkipMarkers ?? SeriesSkipMarkers(seriesKey: seriesSkipKey)
        if m.introStart == nil || (m.introStart ?? 0) >= endSec - 1 {
            m.introStart = 0
        }
        m.introEnd = endSec
        app.saveSkipMarkers(m)
        app.showHUD("Đã lưu mốc Intro (\(TimeCodes.format(m.introStart ?? 0)) → \(TimeCodes.format(endSec))) cho cả bộ phim")
    }

    private func captureOutroStart() {
        let total = max(length, seconds + 10)
        let remaining = max(5, total - seconds)
        var m = activeSkipMarkers ?? SeriesSkipMarkers(seriesKey: seriesSkipKey)
        m.outroOffsetFromEnd = remaining
        app.saveSkipMarkers(m)
        app.showHUD("Đã lưu mốc Outro (\(TimeCodes.format(remaining)) cuối tập) cho cả bộ phim")
    }

    private func performSmoothSkip(to target: Double, label: String, undoable: Bool) {
        guard !isPerformingSmoothSkip else { return }
        let clampedTarget = max(0, length > 1 ? min(target, length - 0.5) : target)
        let origin = seconds
        isPerformingSmoothSkip = true
        introCountdownRemaining = nil

        Task {
            defer { isPerformingSmoothSkip = false }
            // Silky 160ms audio fade-out before jumping keyframes (eliminates harsh audio pops)
            if !reduceMotion {
                for g in [Float(0.68), 0.34, 0.06] {
                    host.setTransitionGain(g)
                    try? await Task.sleep(nanoseconds: 45_000_000)
                }
            } else {
                host.setTransitionGain(0.08)
            }

            await host.seekAsync(to: clampedTarget)
            seconds = clampedTarget

            if undoable {
                skipUndoContext = (label: label, returnTo: origin, expiresAt: Date().addingTimeInterval(4.5))
            } else {
                app.showHUD(label)
            }

            // Silky 180ms audio fade-in after keyframe lands
            if !reduceMotion {
                for g in [Float(0.22), 0.54, 0.82, 1.0] {
                    host.setTransitionGain(g)
                    try? await Task.sleep(nanoseconds: 45_000_000)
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
            defer { isPerformingSmoothSkip = false }
            if !reduceMotion {
                for g in [Float(0.65), 0.30, 0.04] {
                    host.setTransitionGain(g)
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }
            }
            host.setTransitionGain(1.0)
            switchToEpisode(next)
        }
    }

    private func syncSubtitleTranslator() {
        let key = "\(sourceID.rawValue)::\(activeItem.id)"
        subtitleTranslator.bind(mediaKey: key, movieTitle: activeItem.title, cues: activeCues)
    }

    private func boot(for target: CatalogItem) {
        bootTask?.cancel()
        bootGeneration &+= 1
        let gen = bootGeneration

        cues = SubtitleParser.parse(target.subtitles ?? "")
        importedCues = []
        syncSubtitleTranslator()
        length = target.duration ?? 0
        introSkipCancelledForEpisode = false
        outroSkipCancelledForEpisode = false
        introCountdownRemaining = nil
        outroCountdownRemaining = nil
        skipUndoContext = nil
        hlsAdBlockedStats = (0, 0)
        burnInAdDetector.resetForNewEpisode()
        LocalHLSProxyServer.shared.resetStats()

        let targetID = target.id
        if cues.isEmpty, let subRaw = target.subtitleURL, let subURL = MediaLocator.url(for: subRaw) {
            Task {
                if let decoded = await Self.fetchSubtitleText(from: subURL) {
                    let parsed = SubtitleParser.parse(decoded)
                    if !parsed.isEmpty && activeItem.id == targetID && bootGeneration == gen {
                        cues = parsed
                        syncSubtitleTranslator()
                    }
                }
            }
        }
        bootTask = Task {
            await AudioSessionCoordinator.shared.request(.videoExclusive)
            guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }

            let playable: URL
            if let offline = app.downloads.localMediaURL(sourceID: sourceID, itemID: target.id) {
                playable = offline
            } else if let raw = target.streamURL, let preferred = MediaLocator.url(for: raw) {
                let mirrors = target.mirrors.compactMap(MediaLocator.url)
                playable = await StreamResolver.resolvePlayable(preferred: preferred, mirrors: mirrors)
            } else {
                return
            }
            guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }

            // Tier 1: Transparently route HLS .m3u8 playlists through our deterministic in-stream Ad Cleaner Proxy
            var effectiveURL = playable
            if app.cinemaHLSAdBlockEnabled && HLSAdCleaner.isHLSURL(playable) {
                effectiveURL = await LocalHLSProxyServer.shared.proxiedURL(for: playable)
            }
            guard !Task.isCancelled, bootGeneration == gen, activeItem.id == targetID else { return }

            let preferVLC: Bool
            switch engineMode {
            case .ffmpegVLC: preferVLC = true
            case .videoToolbox: preferVLC = false
            case .auto: preferVLC = CinemaFormatSupport.requiresExtendedDecoder(playable)
            }

            host.load(url: effectiveURL, preferVLC: preferVLC)
            host.setVolume(Float(volume))
            host.setRate(playbackRate)
            host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost)
            restore(for: target)
            host.play()
            armHide()
            if !host.usingVLC {
                await host.attachAudioMixIfPossible()
                guard !Task.isCancelled, bootGeneration == gen else { return }
                await readNaturalSize()
            }
        }
    }

    private static func fetchSubtitleText(from url: URL) async -> String? {
        if url.isFileURL {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return TextEncodingDecoder.decode(data)
        }
        let cacheKey = "sub:\(url.absoluteString)"
        if let cached = await LRUDiskCache.shared.get(key: cacheKey),
           let decoded = TextEncodingDecoder.decode(cached),
           !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return decoded
        }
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
               !(http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/html") ?? false),
               let decoded = TextEncodingDecoder.decode(data) {
                let lower = decoded.prefix(200).lowercased()
                if !lower.contains("<!doctype html") && !lower.contains("<html") {
                    try? await LRUDiskCache.shared.put(key: cacheKey, data: data)
                    return decoded
                }
            }
        }
        return nil
    }

    private func switchToEpisode(_ next: CatalogItem) {
        persist()
        activeItem = next
        seconds = 0
        app.showHUD("Đang chuyển: \(next.title)")
        boot(for: next)
    }

    private func restore(for target: CatalogItem) {
        let ref = app.mediaRef(sourceID: sourceID, item: target)
        guard let snapshot = app.progress(for: ref) else { return }
        let playing = length > 0 ? Duration.seconds(length) : nil
        let decision = ResumePolicy.decide(snapshot: snapshot, nowPlayingDuration: playing)
        switch decision.action {
        case .resume(let from, let toast):
            let mark = Double(from.components.seconds) + Double(from.components.attoseconds) / 1e18
            host.seek(to: mark)
            seconds = mark
            app.showHUD(toast)
        case .restart:
            host.seek(to: 0)
            seconds = 0
        default:
            break
        }
    }

    private func readNaturalSize() async {
        guard let asset = host.player.currentItem?.asset else { return }
        let tracks = try? await asset.loadTracks(withMediaType: .video)
        guard let track = tracks?.first else { return }
        if let size = try? await track.load(.naturalSize), size.width > 0, size.height > 0 {
            let transform = (try? await track.load(.preferredTransform)) ?? .identity
            let box = CGRect(origin: .zero, size: size).applying(transform)
            videoSize = CGSize(width: abs(box.width), height: abs(box.height))
        }
    }

    private func playbackTickLoop() async {
        var lastSave = Date.distantPast
        let tickSeconds = 0.25

        while !Task.isCancelled {
            let now = Date()
            if scrubLabel == nil && !isPerformingSmoothSkip {
                let t = host.currentSeconds()
                if t.isFinite && t >= 0 { seconds = t }
            }
            let total = host.durationSeconds()
            if total.isFinite && total > 0 { length = total }

            // Sync Tier 1 HLS ad-block stats
            let stats = LocalHLSProxyServer.shared.currentStats()
            if stats.segments != hlsAdBlockedStats.segments {
                hlsAdBlockedStats = stats
            }

            // Expire smooth skip Undo pill cleanly
            if let undo = skipUndoContext, now >= undo.expiresAt {
                skipUndoContext = nil
            }

            // Automatic AVPlayer -> VLCKit fallback if AVPlayerItem fails on unsupported codec
            if engineMode == .auto, !host.usingVLC, host.player.currentItem?.status == .failed, let url = playURL {
                var fallbackURL = url
                if app.cinemaHLSAdBlockEnabled && HLSAdCleaner.isHLSURL(url) {
                    fallbackURL = await LocalHLSProxyServer.shared.proxiedURL(for: url)
                }
                host.load(url: fallbackURL, preferVLC: true)
                host.configureAudioDSP(mode: app.cinemaAudioMode, volumeBoost: app.cinemaVolumeBoost)
                host.seek(to: seconds)
                host.play()
                app.showHUD("Chuyển sang giải mã FFmpeg/VLCKit")
            }

            // Smart Sleep Timer fade-out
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
                }
            }

            // Smooth Per-Series Intro Auto-Skip Countdown (only auto-counts when user saved series markers with autoSkipIntro enabled!)
            if smartSkipEnabled,
               !introSkipCancelledForEpisode,
               !isPerformingSmoothSkip,
               skipUndoContext == nil,
               host.isPlaying,
               let markers = activeSkipMarkers,
               markers.hasIntroRange,
               markers.autoSkipIntro,
               let target = IntroOutroHint.introSkipTarget(current: seconds, duration: length, markers: markers) {
                if let rem = introCountdownRemaining {
                    let nextRem = rem - tickSeconds
                    if nextRem <= 0 {
                        introCountdownRemaining = nil
                        performSmoothSkip(to: target, label: "Đã bỏ qua Intro", undoable: true)
                    } else {
                        introCountdownRemaining = nextRem
                    }
                } else {
                    introCountdownRemaining = 3.0
                }
            } else if introCountdownRemaining != nil {
                introCountdownRemaining = nil
            }

            // Smooth Outro Auto-Next Episode Countdown (5s countdown ring)
            if smartSkipEnabled,
               !outroSkipCancelledForEpisode,
               !sleepEndOfEpisode,
               !isPerformingSmoothSkip,
               host.isPlaying,
               let next = nextEpisode,
               (activeSkipMarkers?.autoNextOnOutro ?? true),
               IntroOutroHint.isInOutro(current: seconds, duration: length, markers: activeSkipMarkers) {
                if let rem = outroCountdownRemaining {
                    let nextRem = rem - tickSeconds
                    if nextRem <= 0 {
                        outroCountdownRemaining = nil
                        smoothSwitchToEpisode(next)
                    } else {
                        outroCountdownRemaining = nextRem
                    }
                } else {
                    outroCountdownRemaining = 5.0
                }
            } else if outroCountdownRemaining != nil {
                outroCountdownRemaining = nil
            }

            // Tier 2: Safe Anti-Loop Burn-In Interstitial Ad Probe (Center-zone Vision OCR + Lookahead Circuit Breaker)
            if app.cinemaBurnInAdDetectEnabled,
               !host.usingVLC,
               host.isPlaying,
               !isPerformingSmoothSkip,
               scrubLabel == nil {
                let subtitleActive = activeCues.contains(where: { seconds >= $0.start && seconds <= $0.end })
                let frameBox = host.ocrBox
                burnInAdDetector.maybeProbe(
                    currentSeconds: seconds,
                    duration: length,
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

            // End-of-episode handling
            if length > 2 && seconds >= length - 0.5 && host.isPlaying && !isPerformingSmoothSkip {
                if sleepEndOfEpisode {
                    host.pause()
                    sleepEndOfEpisode = false
                    app.showHUD("Đã dừng theo hẹn giờ hết tập")
                } else if smartSkipEnabled, let next = nextEpisode {
                    smoothSwitchToEpisode(next)
                }
            }

            if now.timeIntervalSince(lastSave) >= ResumePolicy.autosaveInterval {
                persist()
                lastSave = now
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    private func persist() {
        let total = max(length, 0.01)
        let completed = ResumePolicy.markCompleted(current: seconds, duration: total)
        app.saveProgress(
            ProgressSnapshot(
                ref: app.mediaRef(sourceID: sourceID, item: activeItem),
                updatedAt: Date(),
                payload: .cinema(current: .seconds(seconds), duration: .seconds(total), completed: completed)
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
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in }
    }

    private func unlockOrientation() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        landscapeLocked = false
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .all)) { _ in }
    }

    private func togglePiP() {
        guard !host.usingVLC else {
            app.showHUD("Chuyển sang VideoToolbox để dùng PiP")
            return
        }
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            app.showHUD("Thiết bị không hỗ trợ PiP")
            return
        }
        host.ensurePiP()
        guard let pip = host.pip, pip.isPictureInPicturePossible else {
            app.showHUD("Đang chuẩn bị luồng PiP…")
            return
        }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
            pipWanted = false
        } else {
            pip.startPictureInPicture()
            pipWanted = true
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
        host.setVolume(Float(next))
        CinemaVolumeBridge.shared.apply(next)
        gestureMeter = (next < 0.05 ? "speaker.slash.fill" : "speaker.wave.2.fill", next)
    }

    private func runOpenSubSearch() async {
        openSubSearching = true
        defer { openSubSearching = false }
        openSubResults = await OpenSubtitlesService.search(query: openSubQuery)
    }

    private func downloadSubtitle(_ hit: OpenSubtitleHit) async {
        guard let url = hit.downloadURL,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let raw = TextEncodingDecoder.decode(data) else {
            app.showHUD("Không tải được phụ đề trực tiếp; thử dán hoặc nạp tệp .srt")
            return
        }
        let parsed = SubtitleParser.parse(raw)
        if !parsed.isEmpty {
            importedCues = parsed
            syncSubtitleTranslator()
            activeModal = nil
            app.showHUD("Đã nạp \(parsed.count) dòng phụ đề")
        }
    }

    private func loadSubtitleFile(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let text = TextEncodingDecoder.decode(data) else {
            app.showHUD("Không đọc được tệp phụ đề")
            return
        }
        let parsed = SubtitleParser.parse(text)
        guard !parsed.isEmpty else {
            app.showHUD("Định dạng phụ đề chưa hợp lệ")
            return
        }
        importedCues = parsed
        syncSubtitleTranslator()
        app.showHUD("Đã nạp \(parsed.count) dòng phụ đề")
    }

    private func pasteSubtitles() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            app.showHUD("Clipboard đang trống")
            return
        }
        let parsed = SubtitleParser.parse(text)
        guard !parsed.isEmpty else {
            app.showHUD("Không nhận diện được SRT / ASS / VTT")
            return
        }
        importedCues = parsed
        syncSubtitleTranslator()
        activeModal = nil
        app.showHUD("Đã nạp \(parsed.count) dòng phụ đề")
    }

    private func armHide() {
        hideWork?.cancel()
        hideWork = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) { chrome = false }
            }
        }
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
        lock.lock()
        let gen = generator
        lock.unlock()
        guard let gen else { return nil }
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        return await withCheckedContinuation { cont in
            gen.generateCGImageAsynchronously(for: time) { cgImage, _, _ in
                cont.resume(returning: cgImage)
            }
        }
    }
}

// MARK: - Hybrid VideoToolbox + VLCKit Playback Host (With Real-Time Cinema DSP)

@MainActor
@Observable
final class CinemaPlaybackHost {
    let player = AVPlayer()
    @ObservationIgnored let audioDSP = CinemaAudioDSPProcessor()
    var usingVLC = false
    var isPlaying = false
    var hasLiveAudioTap = false
    private var desiredRate: Float = 1.0
    private var baseVolume: Float = 0.85
    private var sleepGain: Float = 1.0
    private var transitionGain: Float = 1.0
    private var currentAudioMode: CinemaAudioMode = .standard
    private var currentVolumeBoost: Double = 1.0
    private(set) var pip: AVPictureInPictureController?
    private weak var boundLayer: AVPlayerLayer?
    private var imageGenerator: AVAssetImageGenerator?
    @ObservationIgnored let ocrBox = CinemaOCRGeneratorBox()
    #if canImport(VLCKitSPM)
    let vlcPlayer = VLCMediaPlayer()
    #endif

    func load(url: URL, preferVLC: Bool) {
        stopAll()
        hasLiveAudioTap = false
        #if canImport(VLCKitSPM)
        if preferVLC {
            usingVLC = true
            imageGenerator = nil
            ocrBox.set(nil)
            vlcPlayer.media = VLCMedia(url: url)
            applyEffectiveVolume()
            return
        }
        #endif
        usingVLC = false
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 320, height: 180)
        imageGenerator = gen

        let ocrGen = AVAssetImageGenerator(asset: asset)
        ocrGen.appliesPreferredTrackTransform = true
        ocrGen.maximumSize = CGSize(width: 640, height: 360)
        ocrGen.requestedTimeToleranceBefore = CMTime(seconds: 1.5, preferredTimescale: 600)
        ocrGen.requestedTimeToleranceAfter = CMTime(seconds: 1.5, preferredTimescale: 600)
        ocrBox.set(ocrGen)

        let item = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: item)
        player.actionAtItemEnd = .pause
        applyEffectiveVolume()
    }

    func configureAudioDSP(mode: CinemaAudioMode, volumeBoost: Double) {
        currentAudioMode = mode
        currentVolumeBoost = min(max(volumeBoost, 1.0), 2.0)
        audioDSP.update(mode: mode, volumeBoost: currentVolumeBoost)
        CinemaAudioDSPProcessor.applyAudioSessionTuning(for: mode)
        applyEffectiveVolume()
    }

    func attachAudioMixIfPossible() async {
        guard !usingVLC, let currentItem = player.currentItem else {
            hasLiveAudioTap = false
            return
        }
        let tracks = try? await currentItem.asset.loadTracks(withMediaType: .audio)
        guard let track = tracks?.first, player.currentItem === currentItem else {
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
        #if canImport(VLCKitSPM)
        if usingVLC {
            vlcPlayer.play()
            vlcPlayer.rate = desiredRate
            isPlaying = true
            return
        }
        #endif
        player.play()
        player.rate = desiredRate
        isPlaying = true
    }

    func pause() {
        #if canImport(VLCKitSPM)
        if usingVLC {
            vlcPlayer.pause()
            isPlaying = false
            return
        }
        #endif
        player.pause()
        isPlaying = false
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func stopAll() {
        player.pause()
        pip?.stopPictureInPicture()
        ocrBox.set(nil)
        #if canImport(VLCKitSPM)
        vlcPlayer.stop()
        #endif
        isPlaying = false
    }

    func seek(to seconds: Double) {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        #if canImport(VLCKitSPM)
        if usingVLC {
            vlcPlayer.time = VLCTime(int: Int32(safe * 1000))
            return
        }
        #endif
        player.seek(to: CMTime(seconds: safe, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func seekAsync(to seconds: Double) async {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        #if canImport(VLCKitSPM)
        if usingVLC {
            vlcPlayer.time = VLCTime(int: Int32(safe * 1000))
            try? await Task.sleep(nanoseconds: 60_000_000)
            return
        }
        #endif
        guard player.currentItem != nil else { return }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            player.seek(
                to: CMTime(seconds: safe, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            ) { _ in
                cont.resume()
            }
        }
    }

    func setVolume(_ value: Float) {
        baseVolume = min(1, max(0, value))
        applyEffectiveVolume()
    }

    func setSleepGain(_ gain: Float) {
        sleepGain = min(1, max(0, gain))
        applyEffectiveVolume()
    }

    func setTransitionGain(_ gain: Float) {
        transitionGain = min(1, max(0, gain))
        applyEffectiveVolume()
    }

    private func applyEffectiveVolume() {
        let effective = min(1, max(0, baseVolume * sleepGain * transitionGain))
        #if canImport(VLCKitSPM)
        if usingVLC {
            // VLC supports software pre-amp gain up to 200% smoothly
            let vlcVol = Int32(min(200, max(0, (effective * 100.0 * Float(currentVolumeBoost)).rounded())))
            vlcPlayer.audio?.volume = vlcVol
            return
        }
        #endif
        player.volume = effective
    }

    func setRate(_ rate: Float) {
        desiredRate = rate
        #if canImport(VLCKitSPM)
        if usingVLC {
            vlcPlayer.rate = rate
            return
        }
        #endif
        if isPlaying { player.rate = rate }
    }

    func currentSeconds() -> Double {
        #if canImport(VLCKitSPM)
        if usingVLC {
            let ms = Double(vlcPlayer.time.intValue)
            return ms >= 0 ? ms / 1000.0 : 0
        }
        #endif
        let s = player.currentTime().seconds
        return s.isFinite ? max(0, s) : 0
    }

    func durationSeconds() -> Double {
        #if canImport(VLCKitSPM)
        if usingVLC {
            let ms = Double(vlcPlayer.media?.length.intValue ?? 0)
            return ms > 0 ? ms / 1000.0 : 0
        }
        #endif
        let d = player.currentItem?.duration.seconds ?? 0
        return d.isFinite && d > 0 ? d : 0
    }

    func generateThumbnail(at seconds: Double) async -> UIImage? {
        guard let imageGenerator else { return nil }
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        return await withCheckedContinuation { cont in
            imageGenerator.generateCGImageAsynchronously(for: time) { cgImage, _, _ in
                cont.resume(returning: cgImage.map { UIImage(cgImage: $0) })
            }
        }
    }

    nonisolated func generateOCRFrame(at seconds: Double) async -> CGImage? {
        await ocrBox.generateFrame(at: seconds)
    }

    func bind(layer: AVPlayerLayer) {
        boundLayer = layer
        layer.player = player
        ensurePiP()
    }

    func ensurePiP() {
        guard AVPictureInPictureController.isPictureInPictureSupported(), let layer = boundLayer else { return }
        if pip == nil {
            pip = AVPictureInPictureController(playerLayer: layer)
            pip?.canStartPictureInPictureAutomaticallyFromInline = true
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
        host.bind(layer: view.playerLayer)
        view.aspectMode = aspectMode
        view.videoSize = videoSize
        view.setNeedsLayout()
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
        host.vlcPlayer.drawable = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        host.vlcPlayer.drawable = uiView
        switch aspectMode {
        case .fit:
            host.vlcPlayer.videoFitMode = .smaller
        case .smartCrop:
            host.vlcPlayer.videoFitMode = .width
        case .fill:
            host.vlcPlayer.videoFitMode = .larger
        }
    }
}
#endif

struct CinemaAirPlayButton: UIViewRepresentable {
    var tint: UIColor = .white

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.tintColor = tint
        picker.activeTintColor = UIColor(Color(hex: "#8ECAE6"))
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tint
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
    var reduceMotion: Bool = false

    var body: some View {
        Group {
            if reduceMotion {
                VStack(alignment: .trailing, spacing: 8) {
                    ForEach(Array(lines.suffix(3).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(opacity))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.35), in: Capsule())
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 64)
                .padding(.trailing, 28)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                                let span = geo.size.width + 260
                                let phase = (t * 72 * speed + Double(index) * 155).truncatingRemainder(dividingBy: span)
                                Text(line)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white.opacity(opacity))
                                    .shadow(color: .black.opacity(0.6), radius: 2, y: 1)
                                    .position(x: span - phase - 50, y: 74 + CGFloat(index % 6) * 30)
                            }
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
