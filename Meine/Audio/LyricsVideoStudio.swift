import AVFoundation
import CoreGraphics
import PhotosUI
import QuartzCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - PhotosPicker Video Transferable

private struct PickedStudioVideo: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("meine_lvs_picks", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = dir.appendingPathComponent("vid_\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return Self(url: copy)
        }
    }
}

// MARK: - Lyrics Video Studio View

struct LyricsVideoStudioView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppModel.self) private var app

    let track: CatalogItem
    let sourceID: SourceID
    let displayTitle: String
    let displayArtist: String
    let lines: [LyricLine]
    let syncMode: LyricSyncMode
    let translations: [Int: String]
    let artwork: UIImage?
    let fallbackBackdrop: UIImage?
    let initialLineID: Int?
    let initialOffset: Double
    let engine: AudioPlaybackEngine
    let onSeek: (Double) -> Void
    let onImportFontURL: (URL) -> Void

    private enum InspectorTab: String, CaseIterable, Identifiable {
        case templates
        case media
        case playerWidget
        case visualizer
        case layout
        case typography
        case labels
        case effects
        case exportYT

        var id: String { rawValue }
        var title: String {
            switch self {
            case .templates: return "Mẫu MV"
            case .media: return "Nền & Màu"
            case .playerWidget: return "Hình phát"
            case .visualizer: return "Sóng nhạc"
            case .layout: return "Bố cục"
            case .typography: return "Chữ & Từ"
            case .labels: return "Nhãn"
            case .effects: return "Hiệu ứng"
            case .exportYT: return "Xuất & YT"
            }
        }
        var symbol: String {
            switch self {
            case .templates: return "sparkles.rectangle.stack"
            case .media: return "photo.on.rectangle"
            case .playerWidget: return "opticaldisc"
            case .visualizer: return "waveform"
            case .layout: return "square.grid.2x2"
            case .typography: return "textformat"
            case .labels: return "tag.fill"
            case .effects: return "wand.and.stars"
            case .exportYT: return "square.and.arrow.up"
            }
        }
    }

    private enum FontEditTarget: String, CaseIterable, Identifiable {
        case global
        case selectedLine
        case keyword
        case title
        case translation

        var id: String { rawValue }
        var title: String {
            switch self {
            case .global: return "Toàn bài"
            case .selectedLine: return "Câu chọn"
            case .keyword: return "Từ khoá"
            case .title: return "Tiêu đề"
            case .translation: return "Dịch"
            }
        }
    }

    @State private var project = LyricsVideoProject()
    @State private var activeTab: InspectorTab = .templates
    @State private var canvasTarget: LyricsVideoCanvasTarget = .lyrics
    @State private var fontTarget: FontEditTarget = .global
    @State private var selectedLineID: Int? = nil
    @State private var selectedClipID: UUID? = nil
    @State private var selectedOverlayID: UUID? = nil
    @State private var rotateStartDeg: Double? = nil

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isLoadingMedia = false
    @State private var showFontImporter = false

    // Preview cache (all CGImages scaled & blurred once per media/blur change)
    @State private var previewCache = LyricsVideoRenderCache()
    @State private var blurRebuildTask: Task<Void, Never>? = nil
    @State private var cachedFallbackBG: CGImage? = nil
    @State private var cachedClipImages: [UUID: CGImage] = [:]
    @State private var clipThumbnails: [UUID: UIImage] = [:]
    @State private var cachedArtworkCG: CGImage? = nil
    @State private var dragStartOffset: CGSize? = nil
    @State private var pinchStartScale: Double? = nil
    @State private var scrubPreviewTime: Double? = nil
    @State private var loopTrimPreview: Bool = true

    // Export modal & thumbnail state
    @AppStorage("meine.lvs.lastResolution") private var savedResolutionRaw: String = ""
    @AppStorage("meine.lvs.lastFPS") private var savedFPS: Int = 0
    @AppStorage("meine.lvs.lastCodec") private var savedCodecRaw: String = ""
    @AppStorage("meine.lvs.autoSavePhotos") private var autoSaveToPhotos: Bool = true

    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var exportStatus: String = ""
    @State private var exportedURL: URL? = nil
    @State private var exportedFileSize: Int64 = 0
    @State private var exportElapsedSeconds: Double = 0
    @State private var exportError: String? = nil
    @State private var exportErrorIsVideoCodec = false
    @State private var photoSaveError: String? = nil
    @State private var showExportSheet = false
    @State private var showShareSheet = false
    @State private var savedToPhotos = false
    @State private var isSavingToPhotos = false
    @State private var thumbnailStatus: String? = nil
    @State private var exportTask: Task<Void, Never>? = nil
    @State private var savedPlaybackSpeed: PlaybackSpeedSnapshot? = nil

    private let tealFill = Color(red: 23.0 / 255.0, green: 122.0 / 255.0, blue: 148.0 / 255.0)
    private let studioBG = Color(red: 11.0 / 255.0, green: 14.0 / 255.0, blue: 18.0 / 255.0)
    private let panelBG = Color(red: 20.0 / 255.0, green: 24.0 / 255.0, blue: 30.0 / 255.0)

    private var trackDuration: Double {
        max(1.0, engine.duration.isFinite && engine.duration > 1 ? engine.duration : (track.duration ?? 180))
    }

    private var currentPreviewTime: Double {
        scrubPreviewTime ?? engine.effectiveAudioSeconds
    }

    private var selectedOverlayIndex: Int? {
        guard let id = selectedOverlayID else { return nil }
        return project.overlays.firstIndex(where: { $0.id == id })
    }

    var body: some View {
        ZStack {
            studioBG.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                previewStage
                transportStrip
                inspectorTabBar
                inspectorContent
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            setupInitialState()
        }
        .onDisappear {
            exportTask?.cancel()
            blurRebuildTask?.cancel()
            if let snap = savedPlaybackSpeed {
                engine.restorePlaybackSpeed(snap)
                savedPlaybackSpeed = nil
            }
            previewCache.clear()
            cleanupSessionTempFiles()
        }
        .onChange(of: pickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            loadPickedMedia(newItems)
        }
        .onChange(of: project.aspect) { _, _ in
            previewCache.clear()
        }
        .onChange(of: project.backgroundBlur) { _, _ in
            rebuildBlurredCaches(immediate: false)
        }
        .onChange(of: project.mediaClips.map(\.id)) { _, _ in
            rebuildBlurredCaches(immediate: true)
        }
        .sheet(isPresented: $showFontImporter) {
            DocumentPicker(contentTypes: [.font, .zip, .data, .item]) { url in
                onImportFontURL(url)
                if let latest = app.customFonts.last {
                    applyFontChoice(latest.postScriptName, defaultWeight: 700)
                }
            }
        }
        .sheet(isPresented: $showExportSheet, onDismiss: {
            if isExporting {
                exportTask?.cancel()
                isExporting = false
            }
        }) {
            exportProgressSheet
        }
    }

    // MARK: - Top Navigation Bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                HapticTap.light()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Đóng trình thiết kế Lyrics Video")

            Button {
                HapticTap.light()
                openExportSheet()
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lyrics Video Studio")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(project.aspect.title) · \(project.resolution == .hd720 ? "720p" : "1080p") \(project.fps)fps · \(lines.count) câu")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.65))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            Button {
                HapticTap.medium()
                openExportSheet()
            } label: {
                let r = project.effectiveClipRange(trackDuration: trackDuration)
                let exportLabel = project.useTrim ? "Xuất \(formatTime(r.end - r.start))" : "Xuất video"
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.caption.weight(.bold))
                    Text(exportLabel)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(tealFill, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Xuất video hoàn chỉnh")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    // MARK: - Interactive Live Preview Stage (Drag + Pinch-to-Zoom on Lời / Hình phát / Sóng nhạc)

    private var activeCanvasOffset: (x: Double, y: Double) {
        switch canvasTarget {
        case .lyrics: return (project.offsetX, project.offsetY)
        case .playerWidget: return (project.trackCardOffsetX, project.trackCardOffsetY)
        case .visualizer: return (project.visualizerOffsetX, project.visualizerOffsetY)
        case .overlay:
            if let idx = selectedOverlayIndex {
                return (project.overlays[idx].x, project.overlays[idx].y)
            }
            return (0, 0)
        }
    }

    private var activeCanvasScale: Double {
        switch canvasTarget {
        case .lyrics: return project.lyricsScale
        case .playerWidget: return project.trackCardScale
        case .visualizer: return project.visualizerScale
        case .overlay:
            if let idx = selectedOverlayIndex {
                return project.overlays[idx].scale
            }
            return 1.0
        }
    }

    private var previewStage: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let availW = max(120, geo.size.width - 28)
                let availH = max(110, geo.size.height - 6)
                let ratio = project.aspect.ratio
                let fitW = min(availW, availH * ratio)
                let fitH = fitW / ratio

                TimelineView(.animation(minimumInterval: ThermalGovernor.shared.tier >= .throttled ? 0.12 : 0.066, paused: !engine.playing || isExporting || scenePhase != .active)) { ctx in
                    let t = scrubPreviewTime ?? (engine.playing ? engine.currentLiveSeconds(at: ctx.date) : engine.effectiveAudioSeconds)
                    let frameImg = renderedCanvasImage(at: t, canvasSize: CGSize(width: fitW, height: fitH))
                    let off = activeCanvasOffset
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.black)
                        if let frameImg {
                            Image(uiImage: frameImg)
                                .resizable()
                                .scaledToFill()
                        }
                        if dragStartOffset != nil {
                            if abs(off.x) < 0.015 {
                                Rectangle().fill(Color.cyan.opacity(0.75)).frame(width: 1)
                            }
                            if abs(off.y) < 0.015 {
                                Rectangle().fill(Color.cyan.opacity(0.75)).frame(height: 1)
                            }
                        }
                        if dragStartOffset != nil || pinchStartScale != nil || rotateStartDeg != nil {
                            VStack {
                                Text("\(canvasTarget.title) · \(String(format: "%.2f×", activeCanvasScale)) · \(Int(off.x * 100))%, \(Int(off.y * 100))%")
                                    .font(.system(size: 11, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.72), in: Capsule())
                                    .padding(.top, 8)
                                Spacer()
                            }
                        }
                    }
                    .frame(width: fitW, height: fitH)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
                    )
                    .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
                    .gesture(canvasDragGesture(fitW: fitW, fitH: fitH))
                    .simultaneousGesture(canvasPinchGesture)
                    .simultaneousGesture(canvasRotateGesture)
                    .onChange(of: t) { _, newT in
                        if engine.playing && project.useTrim && loopTrimPreview && scrubPreviewTime == nil {
                            let r = project.effectiveClipRange(trackDuration: trackDuration)
                            if newT >= r.end - 0.08 {
                                onSeek(r.start)
                                return
                            }
                        }
                        let idx = LyricsVideoFrameRenderer.activeLineIndex(at: newT + project.lyricTimeOffset, in: lines, syncMode: syncMode)
                        if idx >= 0 && idx < lines.count && fontTarget != .selectedLine && fontTarget != .keyword {
                            selectedLineID = lines[idx].id
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minHeight: 190, maxHeight: 330)

            canvasTargetPickerBar
        }
    }

    private func canvasDragGesture(fitW: CGFloat, fitH: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 5)
            .onChanged { val in
                if canvasTarget == .overlay && selectedOverlayID == nil {
                    selectedOverlayID = project.overlays.first?.id
                }
                if dragStartOffset == nil {
                    let o = activeCanvasOffset
                    dragStartOffset = CGSize(width: o.x, height: o.y)
                }
                let base = dragStartOffset ?? .zero
                var nx = Double(base.width) + Double(val.translation.width / max(1, fitW))
                var ny = Double(base.height) + Double(val.translation.height / max(1, fitH))
                if abs(nx) < 0.014 { nx = 0 }
                if abs(ny) < 0.014 { ny = 0 }
                switch canvasTarget {
                case .lyrics:
                    project.offsetX = min(max(nx, -0.35), 0.35)
                    project.offsetY = min(max(ny, -0.35), 0.35)
                case .playerWidget:
                    project.trackCardOffsetX = min(max(nx, -0.45), 0.45)
                    project.trackCardOffsetY = min(max(ny, -0.45), 0.45)
                case .visualizer:
                    project.visualizerOffsetX = min(max(nx, -0.45), 0.45)
                    project.visualizerOffsetY = min(max(ny, -0.45), 0.45)
                case .overlay:
                    if selectedOverlayID == nil { selectedOverlayID = project.overlays.first?.id }
                    if let idx = selectedOverlayIndex {
                        project.overlays[idx].x = min(max(nx, -0.48), 0.48)
                        project.overlays[idx].y = min(max(ny, -0.48), 0.48)
                    }
                }
            }
            .onEnded { _ in
                dragStartOffset = nil
                if canvasTarget == .lyrics && project.batchSync.autoSyncEnabled && project.batchSync.syncPosition {
                    project.applyBatchSync(fromLineID: nil, options: LyricsVideoBatchSyncOptions(autoSyncEnabled: true, syncPosition: true, syncFontSize: false, syncFontFamily: false, syncColors: false, syncMotionAndFill: false))
                }
                HapticTap.light()
            }
    }

    private var canvasPinchGesture: some Gesture {
        MagnifyGesture()
            .onChanged { val in
                if pinchStartScale == nil {
                    pinchStartScale = activeCanvasScale
                }
                let start = pinchStartScale ?? 1.0
                let scaled = start * Double(val.magnification)
                switch canvasTarget {
                case .lyrics:
                    project.lyricsScale = min(max(scaled, 0.45), 2.2)
                case .playerWidget:
                    project.trackCardScale = min(max(scaled, 0.40), 2.2)
                case .visualizer:
                    project.visualizerScale = min(max(scaled, 0.40), 2.4)
                case .overlay:
                    if let idx = selectedOverlayIndex {
                        project.overlays[idx].scale = min(max(scaled, 0.30), 3.0)
                    }
                }
            }
            .onEnded { _ in
                pinchStartScale = nil
                HapticTap.light()
            }
    }

    private var canvasRotateGesture: some Gesture {
        RotateGesture()
            .onChanged { val in
                guard canvasTarget == .overlay, let idx = selectedOverlayIndex else { return }
                if rotateStartDeg == nil {
                    rotateStartDeg = project.overlays[idx].rotationDeg
                }
                let base = rotateStartDeg ?? 0
                var deg = base + val.rotation.degrees
                let snapped = (deg / 45.0).rounded() * 45.0
                if abs(deg - snapped) < 3.0 { deg = snapped }
                project.overlays[idx].rotationDeg = max(-180, min(180, deg))
            }
            .onEnded { _ in
                rotateStartDeg = nil
                HapticTap.light()
            }
    }

    private var canvasTargetPickerBar: some View {
        HStack(spacing: 6) {
            Text("Chỉnh:")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.48))
            ForEach(LyricsVideoCanvasTarget.allCases) { target in
                let sel = (canvasTarget == target)
                Button {
                    HapticTap.selection()
                    canvasTarget = target
                    if target == .playerWidget && (!project.showTrackInfo || project.trackCardStyle == .none) {
                        project.showTrackInfo = true
                        if project.trackCardStyle == .none { project.trackCardStyle = .vinyl }
                    } else if target == .visualizer && !project.showVisualizer {
                        project.showVisualizer = true
                    } else if target == .overlay && selectedOverlayID == nil {
                        selectedOverlayID = project.overlays.first?.id
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: target.symbol).font(.system(size: 10, weight: .semibold))
                        Text(target.title).font(.system(size: 10, weight: sel ? .bold : .medium))
                    }
                    .foregroundStyle(sel ? .white : .white.opacity(0.62))
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(sel ? tealFill.opacity(0.85) : Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 2)
    }

    // MARK: - CapCut-Minimalist Trim & Lyric Timeline

    private var transportStrip: some View {
        LyricsVideoTimelineView(
            project: $project,
            selectedLineID: $selectedLineID,
            scrubPreviewTime: $scrubPreviewTime,
            loopTrimPreview: $loopTrimPreview,
            lines: lines,
            trackDuration: trackDuration,
            currentTime: currentPreviewTime,
            isPlaying: engine.playing,
            tealFill: tealFill,
            onTogglePlay: {
                if !engine.playing && project.useTrim {
                    let r = project.effectiveClipRange(trackDuration: trackDuration)
                    if currentPreviewTime < r.start || currentPreviewTime >= r.end - 0.15 {
                        onSeek(r.start)
                    }
                }
                engine.toggle()
            },
            onSeek: { t in onSeek(t) },
            onSelectLine: { line in
                selectedLineID = line.id
                fontTarget = .selectedLine
                onSeek(max(0, line.time - project.lyricTimeOffset + 0.05))
            },
            onToggleVocalRemoval: { toggleStudioVocalRemoval() }
        )
    }

    // MARK: - 9-Tab Bottom Inspector

    private var inspectorTabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(InspectorTab.allCases) { tab in
                    let active = (activeTab == tab)
                    Button {
                        HapticTap.selection()
                        activeTab = tab
                        switch tab {
                        case .playerWidget: canvasTarget = .playerWidget
                        case .visualizer: canvasTarget = .visualizer
                        case .layout, .typography: canvasTarget = .lyrics
                        case .labels:
                            canvasTarget = .overlay
                            if selectedOverlayID == nil { selectedOverlayID = project.overlays.first?.id }
                        case .templates, .media, .effects, .exportYT: break
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.symbol)
                                .font(.caption.weight(active ? .bold : .medium))
                            Text(tab.title)
                                .font(.system(size: 10, weight: active ? .semibold : .regular))
                                .lineLimit(1)
                        }
                        .foregroundStyle(active ? .white : .white.opacity(0.56))
                        .frame(minWidth: 58, minHeight: 46)
                        .padding(.horizontal, 6)
                        .background(
                            active ? tealFill.opacity(0.32) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
        }
        .background(panelBG)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5)
        }
    }

    private var inspectorContent: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                switch activeTab {
                case .templates:
                    LyricsVideoTemplatesPanel(project: $project, tealFill: tealFill)
                case .media:
                    mediaInspector
                case .playerWidget:
                    LyricsVideoPlayerWidgetPanel(project: $project, tealFill: tealFill)
                case .visualizer:
                    LyricsVideoVisualizerPanel(project: $project, tealFill: tealFill)
                case .layout:
                    layoutInspector
                case .typography:
                    typographyInspector
                case .labels:
                    LyricsVideoLabelsPanel(
                        project: $project,
                        selectedOverlayID: $selectedOverlayID,
                        tealFill: tealFill,
                        currentTime: currentPreviewTime,
                        onSelectOverlayCanvas: { canvasTarget = .overlay }
                    )
                case .effects:
                    effectsInspector
                case .exportYT:
                    LyricsVideoYouTubeExportPanel(
                        project: $project,
                        songTitle: displayTitle,
                        artist: displayArtist,
                        lines: lines,
                        trackDuration: trackDuration,
                        currentPreviewTime: currentPreviewTime,
                        tealFill: tealFill,
                        onSaveThumbnail: { saveCurrentThumbnail() },
                        thumbnailStatus: thumbnailStatus
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 256)
        .background(panelBG)
    }

    // MARK: - Tab 1: Background & User Media

    @ViewBuilder
    private var mediaInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Tỉ lệ khung hình")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoAspect.allCases) { asp in
                        let sel = (project.aspect == asp)
                        Button {
                            HapticTap.selection()
                            project.aspect = asp
                        } label: {
                            VStack(spacing: 2) {
                                Text(asp.title).font(.caption.weight(.bold))
                                Text(asp.subtitle).font(.caption2).opacity(0.75).lineLimit(1)
                            }
                            .foregroundStyle(.white)
                            .frame(minWidth: 66, minHeight: 46)
                            .padding(.horizontal, 6)
                            .background(sel ? tealFill : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle("Nguồn nền")
                Spacer()
                PhotosPicker(
                    selection: $pickerItems,
                    maxSelectionCount: 12,
                    matching: .any(of: [.images, .videos]),
                    photoLibrary: .shared()
                ) {
                    Label("Thêm ảnh / video", systemImage: "plus.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(tealFill, in: Capsule())
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoBackgroundMode.allCases) { mode in
                        pillButton(mode.title, symbol: mode.symbol, selected: project.backgroundMode == mode) {
                            project.backgroundMode = mode
                        }
                    }
                }
            }

            if isLoadingMedia {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Đang nạp ảnh/video…").font(.caption).foregroundStyle(.white.opacity(0.7))
                }
            }

            if !project.mediaClips.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(project.mediaClips.enumerated()), id: \.element.id) { idx, clip in
                            clipThumbCard(clip: clip, index: idx)
                        }
                    }
                }
                if let selID = selectedClipID,
                   let idx = project.mediaClips.firstIndex(where: { $0.id == selID }),
                   project.mediaClips.indices.contains(idx),
                   project.mediaClips[idx].kind == .image {
                    let currentDuration = project.mediaClips[idx].duration
                    studioSlider(
                        title: "Thời lượng ảnh #\(idx + 1)",
                        value: Binding(
                            get: {
                                if let liveIdx = project.mediaClips.firstIndex(where: { $0.id == selID }),
                                   project.mediaClips.indices.contains(liveIdx) {
                                    return project.mediaClips[liveIdx].duration
                                }
                                return currentDuration
                            },
                            set: { newVal in
                                if let liveIdx = project.mediaClips.firstIndex(where: { $0.id == selID }),
                                   project.mediaClips.indices.contains(liveIdx) {
                                    project.mediaClips[liveIdx].duration = newVal
                                }
                            }
                        ),
                        range: 1.5...20.0,
                        valueText: String(format: "%.1fs", currentDuration)
                    )
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Nền & chuyển động")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoBackgroundMotion.allCases) { m in
                        pillButton(m.title, selected: project.backgroundMotion == m) {
                            project.backgroundMotion = m
                        }
                    }
                    ForEach(LyricsVideoBackgroundFit.allCases) { f in
                        pillButton(f.title, selected: project.backgroundFit == f) {
                            project.backgroundFit = f
                        }
                    }
                }
            }
            studioSlider(title: "Làm mờ nền", value: $project.backgroundBlur, range: 0...32, valueText: "\(Int(project.backgroundBlur))")
            studioSlider(title: "Phủ tối", value: $project.backgroundDim, range: 0...0.85, valueText: "\(Int(project.backgroundDim * 100))%")
            studioSlider(title: "Tối 4 góc", value: $project.vignetteStrength, range: 0...1.0, valueText: "\(Int(project.vignetteStrength * 100))%")
        }

        mediaGradeAndStrobeSection
        colorsInspector
    }

    @ViewBuilder
    private var mediaGradeAndStrobeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Màu phim")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoColorGrade.allCases) { g in
                        pillButton(g.title, selected: project.colorGrade == g) {
                            project.colorGrade = g
                        }
                    }
                }
            }
            sectionTitle("Chuyển cảnh")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoClipTransition.allCases) { tr in
                        pillButton(tr.title, selected: project.clipTransition == tr) {
                            project.clipTransition = tr
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                pillButton("Cắt theo câu", selected: project.cutOnLineChange) {
                    project.cutOnLineChange.toggle()
                    if project.cutOnLineChange { project.cutOnBeat = false }
                }
                pillButton("Cắt theo nhịp", selected: project.cutOnBeat) {
                    project.cutOnBeat.toggle()
                    if project.cutOnBeat { project.cutOnLineChange = false }
                }
            }
            if project.cutOnBeat || project.bicolorStrobe == .perBeat || project.beatZoomBurst > 0.05 {
                studioSlider(title: "Nhịp (BPM)", value: $project.bpm, range: 60...180, valueText: "\(Int(project.bpm))")
            }
            sectionTitle("Đảo màu nền")
            HStack(spacing: 8) {
                ForEach(LyricsVideoBicolorStrobe.allCases) { st in
                    pillButton(st.title, selected: project.bicolorStrobe == st) {
                        project.bicolorStrobe = st
                    }
                }
            }
            if project.bicolorStrobe != .off {
                colorRow("Màu nền chính (Strobe)", binding: rgbaBinding(\.strobePrimaryBG))
                colorRow("Màu nền đảo (Strobe)", binding: rgbaBinding(\.strobeSecondaryBG))
            }
        }
    }

    @ViewBuilder
    private func clipThumbCard(clip: LyricsVideoMediaClip, index: Int) -> some View {
        let isSel = (selectedClipID == clip.id)
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let thumb = clipThumbnails[clip.id] {
                        Image(uiImage: thumb).resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.10)
                    }
                }
                .frame(width: 68, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isSel ? tealFill : Color.white.opacity(0.18), lineWidth: isSel ? 2 : 0.7)
                )
                .overlay(alignment: .bottomLeading) {
                    Text(clip.kind == .video ? "VID" : String(format: "%.0fs", clip.duration))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
                        .padding(3)
                }
                .onTapGesture {
                    HapticTap.selection()
                    selectedClipID = clip.id
                }

                Button {
                    HapticTap.light()
                    removeClip(clip.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.white, Color.black.opacity(0.75))
                }
                .offset(x: 4, y: -4)
            }
            HStack(spacing: 12) {
                Button {
                    moveClip(at: index, delta: -1)
                } label: {
                    Image(systemName: "chevron.left").font(.caption2).foregroundStyle(index > 0 ? .white : .white.opacity(0.25))
                }
                .disabled(index == 0)
                Button {
                    moveClip(at: index, delta: 1)
                } label: {
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(index + 1 < project.mediaClips.count ? .white : .white.opacity(0.25))
                }
                .disabled(index + 1 >= project.mediaClips.count)
            }
        }
    }

    // MARK: - Tab 2: Layout & Arrangement

    @ViewBuilder
    private var layoutInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Bố cục lời")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(LyricsVideoLayoutPreset.allCases) { preset in
                    let sel = (project.layoutPreset == preset)
                    Button {
                        HapticTap.selection()
                        project.layoutPreset = preset
                        project.offsetX = 0
                        project.offsetY = 0
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: preset.symbol).font(.caption.weight(.bold))
                            Text(preset.title).font(.caption2.weight(.semibold)).lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(sel ? tealFill : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Căn lề & vị trí")
            HStack(spacing: 8) {
                ForEach(LyricsVideoAlignment.allCases) { al in
                    pillButton(al.title, symbol: al.symbol, selected: project.alignment == al) {
                        project.alignment = al
                    }
                }
                Spacer()
                Button("Về tâm") {
                    HapticTap.light()
                    project.offsetX = 0
                    project.offsetY = 0
                    project.lyricsScale = 1.0
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.cyan)
                .frame(minHeight: 44)
            }
            studioSlider(title: "Cỡ khối lời", value: $project.lyricsScale, range: 0.45...2.2, valueText: "\(Int(round(project.lyricsScale * 100)))%")
            studioSlider(title: "Vị trí dọc (Y)", value: $project.offsetY, range: -0.35...0.35, valueText: "\(Int(project.offsetY * 100))%")
            studioSlider(title: "Vị trí ngang (X)", value: $project.offsetX, range: -0.35...0.35, valueText: "\(Int(project.offsetX * 100))%")
            studioSlider(title: "Xoay khối chữ (Z)", value: $project.rotationZDeg, range: -20...20, valueText: String(format: "%.1f°", project.rotationZDeg))
            studioSlider(title: "Nghiêng phối cảnh 3D", value: $project.perspectiveSkewY, range: -0.35...0.35, valueText: String(format: "%.2f", project.perspectiveSkewY))
        }

        layoutFrameAndCardSection

        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Thành phần hiển thị")
            Toggle("Hiện bìa & tên bài hát", isOn: $project.showTrackInfo).tint(tealFill)
            Toggle("Hiện dải sóng âm thanh", isOn: $project.showVisualizer).tint(tealFill)
            Toggle("Hiện dòng dịch song ngữ", isOn: $project.showTranslation).tint(tealFill)
        }
        .font(.subheadline)
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private var layoutFrameAndCardSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Khung hình")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoFrameMask.allCases) { m in
                        pillButton(m.title, selected: project.frameMask == m) {
                            project.frameMask = m
                        }
                    }
                }
            }
            sectionTitle("Dải tối nền")
            HStack(spacing: 8) {
                ForEach(LyricsVideoContrastVeil.allCases) { v in
                    pillButton(v.title, selected: project.contrastVeil == v) {
                        project.contrastVeil = v
                    }
                }
            }
            sectionTitle("Thẻ bài hát")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoTrackCardStyle.allCases) { st in
                        pillButton(st.title, selected: project.trackCardStyle == st) {
                            project.trackCardStyle = st
                            project.showTrackInfo = (st != .none)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: Multi-Font & Per-Line Typography

    @ViewBuilder
    private var typographyInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle("Áp dụng cho")
                Spacer()
                Button {
                    HapticTap.light()
                    showFontImporter = true
                } label: {
                    Label("Nhập font", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                ForEach(FontEditTarget.allCases) { target in
                    let sel = (fontTarget == target)
                    Button {
                        HapticTap.selection()
                        fontTarget = target
                        if (target == .selectedLine || target == .keyword) && selectedLineID == nil {
                            let idx = LyricsVideoFrameRenderer.activeLineIndex(at: currentPreviewTime + project.lyricTimeOffset, in: lines, syncMode: syncMode)
                            selectedLineID = lines.indices.contains(idx) ? lines[idx].id : lines.first?.id
                        }
                    } label: {
                        Text(target.title)
                            .font(.caption.weight(sel ? .bold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(sel ? tealFill : Color.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if fontTarget == .selectedLine, !lines.isEmpty {
                lineSelectorStrip
            }

            // Curated Vietnamese-ready fonts + user-imported fonts (rendered in their own typeface!)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CustomFontManager.curatedLyricFonts) { spec in
                        fontChoiceCard(id: spec.id, title: spec.displayName, category: spec.category, defaultWeight: spec.defaultWeight, vnOK: spec.supportsVietnamese)
                    }
                    ForEach(app.customFonts) { rec in
                        fontChoiceCard(id: rec.postScriptName, title: rec.displayName, category: "Đã nhập", defaultWeight: 700, vnOK: rec.supportsVietnamese)
                    }
                }
            }
        }

        if fontTarget == .global {
            textEffectPresetsStrip
        }

        if fontTarget == .global || fontTarget == .selectedLine {
            let activeStyle = currentEditingFontStyle
            LyricsVideoBatchSyncSection(project: $project, selectedLineID: selectedLineID, tealFill: tealFill)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    sectionTitle(fontTarget == .selectedLine ? "Câu đang chọn" : "Tuỳ chỉnh kiểu chữ")
                    Spacer()
                    if fontTarget == .selectedLine, let sid = selectedLineID, project.lineOverrides[sid] != nil {
                        Button("Đặt lại câu") {
                            HapticTap.light()
                            project.lineOverrides.removeValue(forKey: sid)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                    }
                }
                studioSlider(
                    title: "Cỡ chữ",
                    value: Binding(get: { activeStyle.fontSize }, set: { updateFontStyle { $0.fontSize = $1 }($0) }),
                    range: 20...130,
                    valueText: "\(Int(activeStyle.fontSize))"
                )
                studioSlider(
                    title: "Độ đậm",
                    value: Binding(get: { activeStyle.weight }, set: { updateFontStyle { $0.weight = $1 }($0) }),
                    range: 100...900,
                    valueText: "\(Int(round(activeStyle.weight / 100) * 100))"
                )
                studioSlider(
                    title: "Giãn chữ",
                    value: Binding(get: { activeStyle.tracking }, set: { updateFontStyle { $0.tracking = $1 }($0) }),
                    range: -4...14,
                    valueText: String(format: "%.1f", activeStyle.tracking)
                )
                if fontTarget == .global {
                    studioSlider(
                        title: "Giãn dòng",
                        value: $project.baseFont.lineSpacing,
                        range: -6...28,
                        valueText: "\(Int(project.baseFont.lineSpacing))"
                    )
                }
                studioSlider(
                    title: "Viền chữ",
                    value: Binding(get: { activeStyle.strokeWidth }, set: { updateFontStyle { $0.strokeWidth = $1 }($0) }),
                    range: 0...7,
                    valueText: String(format: "%.1f", activeStyle.strokeWidth)
                )
                if fontTarget == .global {
                    studioSlider(
                        title: "Đổ bóng",
                        value: $project.baseFont.shadowRadius,
                        range: 0...18,
                        valueText: "\(Int(project.baseFont.shadowRadius))"
                    )
                    studioSlider(
                        title: "Phát sáng",
                        value: $project.glowRadius,
                        range: 0...28,
                        valueText: "\(Int(project.glowRadius))"
                    )
                    if project.glowRadius > 0.5 {
                        colorRow("Màu phát sáng", binding: rgbaBinding(\.glowColor), supportsOpacity: true)
                    }
                    extraTextEffectSliders
                }
                HStack(spacing: 8) {
                    pillButton("In nghiêng", symbol: "italic", selected: activeStyle.isItalic) {
                        updateFontStyle { $0.isItalic = $1 }(!activeStyle.isItalic)
                    }
                    pillButton("IN HOA", symbol: "textformat.size.larger", selected: activeStyle.isUppercase) {
                        updateFontStyle { $0.isUppercase = $1 }(!activeStyle.isUppercase)
                    }
                    if fontTarget == .selectedLine, let sid = selectedLineID {
                        let isEmph = project.lineOverrides[sid]?.isEmphasis == true
                        pillButton("Câu nhấn ×1.55", symbol: "star.fill", selected: isEmph) {
                            var ov = project.lineOverrides[sid] ?? LyricsVideoLineOverride()
                            ov.isEmphasis.toggle()
                            project.lineOverrides[sid] = ov.isEmpty ? nil : ov
                        }
                    }
                }

                sectionTitle("Kiểu tô chữ")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(LyricsVideoTextFillMode.allCases) { fm in
                            let currentFM = (fontTarget == .selectedLine ? (selectedLineID.flatMap { project.lineOverrides[$0]?.fillMode } ?? project.textFillMode) : project.textFillMode)
                            pillButton(fm.title, selected: currentFM == fm) {
                                if fontTarget == .selectedLine, let sid = selectedLineID {
                                    var ov = project.lineOverrides[sid] ?? LyricsVideoLineOverride()
                                    ov.fillMode = (fm == project.textFillMode) ? nil : fm
                                    project.lineOverrides[sid] = ov.isEmpty ? nil : ov
                                } else {
                                    project.textFillMode = fm
                                }
                            }
                        }
                    }
                }
            }
        }

        if fontTarget == .keyword || fontTarget == .selectedLine {
            let selLine = selectedLineID.flatMap { sid in lines.first(where: { $0.id == sid }) }
            LyricsVideoKeywordControlsPanel(project: $project, selectedLine: selLine, tealFill: tealFill)
        }
    }

    private var textEffectPresetsStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Hiệu ứng chữ nhanh")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoTextEffectPreset.all) { preset in
                        Button {
                            HapticTap.medium()
                            preset.apply(to: &project)
                        } label: {
                            VStack(spacing: 3) {
                                Text("Aa")
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundStyle(preset.previewFG.swiftUIColor)
                                    .shadow(color: preset.previewAccent.swiftUIColor.opacity(0.85), radius: 4, x: 1, y: 1)
                                    .frame(width: 64, height: 34)
                                    .background(preset.previewBG.swiftUIColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(preset.previewAccent.swiftUIColor.opacity(0.65), lineWidth: 1.0)
                                    )
                                Text(preset.name)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .lineLimit(1)
                                    .frame(width: 68)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var extraTextEffectSliders: some View {
        if project.glowRadius > 0.5 || project.textFillMode == .neonTube {
            studioSlider(title: "Cường độ sáng", value: $project.glowIntensity, range: 0.3...2.0, valueText: String(format: "%.1f×", project.glowIntensity))
        }
        if project.baseFont.shadowRadius > 0.5 || project.textFillMode == .retroShadow || project.textFillMode == .extrude3D {
            studioSlider(title: "Lệch bóng X", value: $project.shadowOffsetX, range: -16...16, valueText: "\(Int(project.shadowOffsetX))")
            studioSlider(title: "Lệch bóng Y", value: $project.shadowOffsetY, range: -16...16, valueText: "\(Int(project.shadowOffsetY))")
        }
        studioSlider(title: "Viền ngoài", value: $project.outerStrokeWidth, range: 0...10, valueText: String(format: "%.1f", project.outerStrokeWidth))
        if project.outerStrokeWidth > 0.1 || project.textFillMode == .doubleOutline || project.textFillMode == .stickerCutout {
            colorRow("Màu viền ngoài", binding: rgbaBinding(\.outerStrokeColor), supportsOpacity: true)
        }
        if project.textFillMode == .extrude3D {
            studioSlider(title: "Độ sâu 3D", value: $project.extrudeDepth, range: 2...16, valueText: "\(Int(project.extrudeDepth))")
            colorRow("Màu khối 3D", binding: rgbaBinding(\.extrudeColor), supportsOpacity: true)
        }
        if project.textFillMode == .linearGradient || project.textFillMode == .verticalGradient {
            colorRow("Gradient đầu", binding: rgbaBinding(\.gradientTextStart))
            colorRow("Gradient cuối", binding: rgbaBinding(\.gradientTextEnd))
            if project.textFillMode == .linearGradient {
                studioSlider(title: "Góc gradient", value: $project.gradientAngleDeg, range: 0...360, valueText: "\(Int(project.gradientAngleDeg))°")
            }
        }
    }

    @ViewBuilder
    private var lineSelectorStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(lines) { line in
                    let isSel = (selectedLineID == line.id)
                    let hasOverride = (project.lineOverrides[line.id]?.isEmpty == false)
                    Button {
                        HapticTap.selection()
                        selectedLineID = line.id
                        onSeek(max(0, line.time - project.lyricTimeOffset + 0.05))
                    } label: {
                        HStack(spacing: 5) {
                            if hasOverride {
                                Circle().fill(Color.cyan).frame(width: 6, height: 6)
                            }
                            Text(line.text)
                                .font(.caption2.weight(isSel ? .bold : .regular))
                                .lineLimit(1)
                                .frame(maxWidth: 160, alignment: .leading)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 36)
                        .background(isSel ? tealFill : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func fontChoiceCard(id: String, title: String, category: String, defaultWeight: Double, vnOK: Bool) -> some View {
        let isSel = (currentEditingFontChoice == id)
        let ui = CustomFontManager.resolvedStudioUIFont(choice: id, size: 15, weight: defaultWeight)
        Button {
            HapticTap.selection()
            applyFontChoice(id, defaultWeight: defaultWeight)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Font(ui))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(category)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.62))
                    if !vnOK {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(minWidth: 112, minHeight: 52, alignment: .leading)
            .background(isSel ? tealFill : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSel ? Color.white.opacity(0.45) : Color.white.opacity(0.10), lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 4: Colors & Palettes

    @ViewBuilder
    private var colorsInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Bảng màu nhanh")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(LyricsVideoColorPalette.presets) { pal in
                        Button {
                            HapticTap.selection()
                            project.applyPalette(pal)
                        } label: {
                            VStack(spacing: 5) {
                                HStack(spacing: 0) {
                                    pal.bgTop.swiftUIColor
                                    pal.active.swiftUIColor
                                    pal.accent.swiftUIColor
                                }
                                .frame(width: 66, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
                                Text(pal.name)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Tuỳ chỉnh từng màu")
            colorRow("Chữ đang hát", binding: rgbaBinding(\.activeColor))
            colorRow("Chữ chờ hát", binding: rgbaBinding(\.inactiveColor))
            colorRow("Màu nhấn / quét Karaoke", binding: rgbaBinding(\.accentColor))
            colorRow("Màu viền chữ", binding: rgbaBinding(\.strokeColor))
            colorRow("Màu đổ bóng", binding: rgbaBinding(\.shadowColor))
            colorRow("Màu phủ nền", binding: rgbaBinding(\.tintColor), supportsOpacity: true)
            if project.backgroundMode == .gradient {
                colorRow("Gradient trên", binding: rgbaBinding(\.gradientTop))
                colorRow("Gradient dưới", binding: rgbaBinding(\.gradientBottom))
            }
        }
    }

    private func colorRow(_ title: String, binding: Binding<Color>, supportsOpacity: Bool = false) -> some View {
        ColorPicker(title, selection: binding, supportsOpacity: supportsOpacity)
            .font(.subheadline)
            .foregroundStyle(.white)
            .frame(minHeight: 38)
    }

    // MARK: - Tab 5: Motion Effects, Karaoke Vocal Remover & Trim

    @ViewBuilder
    private var effectsInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Hiệu ứng lời")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoMotionStyle.allCases) { st in
                        pillButton(st.title, symbol: st.symbol, selected: project.motionStyle == st) {
                            project.motionStyle = st
                        }
                    }
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Hiệu ứng thoát")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoExitStyle.allCases) { ex in
                        pillButton(ex.title, selected: project.exitStyle == ex) {
                            project.exitStyle = ex
                        }
                    }
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Tắt tiếng ca sĩ")
            Toggle("Tắt tiếng ca sĩ", isOn: Binding(
                get: { project.vocalRemovalEnabled },
                set: { enabled in
                    project.vocalRemovalEnabled = enabled
                    engine.applyVocalRemoval(enabled: enabled, strength: project.vocalRemovalStrength, preserveBass: project.vocalRemovalPreserveBass)
                }
            ))
            .font(.subheadline)
            .foregroundStyle(.white)
            .tint(tealFill)

            if project.vocalRemovalEnabled {
                studioSlider(
                    title: "Mức độ tách giọng",
                    value: Binding(
                        get: { Double(project.vocalRemovalStrength) },
                        set: { v in
                            project.vocalRemovalStrength = Float(v)
                            engine.applyVocalRemoval(enabled: true, strength: Float(v), preserveBass: project.vocalRemovalPreserveBass)
                        }
                    ),
                    range: 0.25...1.0,
                    valueText: "\(Int(project.vocalRemovalStrength * 100))%"
                )
                HStack(spacing: 8) {
                    pillButton("Nhẹ 55%", selected: abs(project.vocalRemovalStrength - 0.55) < 0.05) {
                        setVocalStrength(0.55)
                    }
                    pillButton("Karaoke 85%", selected: abs(project.vocalRemovalStrength - 0.85) < 0.05) {
                        setVocalStrength(0.85)
                    }
                    pillButton("Tối đa 100%", selected: project.vocalRemovalStrength >= 0.96) {
                        setVocalStrength(1.0)
                    }
                }
                Toggle("Giữ âm Bass & Trống (<140 Hz)", isOn: Binding(
                    get: { project.vocalRemovalPreserveBass },
                    set: { pb in
                        project.vocalRemovalPreserveBass = pb
                        engine.applyVocalRemoval(enabled: true, strength: project.vocalRemovalStrength, preserveBass: pb)
                    }
                ))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
                .tint(tealFill)

                if engine.isMonoTrackDetected {
                    Text("Nhạc Mono không tách được giọng.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                } else if engine.isCurrentStreamHLS {
                    Text("HLS chưa hỗ trợ tách giọng.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
        }

        effectsAtmosphereSection
        effectsBookendsSection
    }

    @ViewBuilder
    private var effectsAtmosphereSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Hiệu ứng hạt & không khí")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoParticleStyle.allCases) { ps in
                        pillButton(ps.title, selected: project.particleStyle == ps) {
                            project.particleStyle = ps
                        }
                    }
                }
            }
            if project.particleStyle != .none {
                studioSlider(title: "Mật độ hạt", value: $project.particleIntensity, range: 0.1...1.0, valueText: "\(Int(project.particleIntensity * 100))%")
            }
            studioSlider(title: "Nhiễu phim", value: $project.filmGrain, range: 0...1.0, valueText: "\(Int(project.filmGrain * 100))%")
            studioSlider(title: "Loé sáng", value: $project.lightLeakIntensity, range: 0...1.0, valueText: "\(Int(project.lightLeakIntensity * 100))%")
            studioSlider(title: "Tách màu RGB", value: $project.chromaticAberration, range: 0...1.0, valueText: "\(Int(project.chromaticAberration * 100))%")
            studioSlider(title: "Zoom giật theo nhịp", value: $project.beatZoomBurst, range: 0...1.0, valueText: "\(Int(project.beatZoomBurst * 100))%")
            studioSlider(title: "Rung nhẹ theo nhịp", value: $project.beatShake, range: 0...1.0, valueText: "\(Int(project.beatShake * 100))%")
            Toggle("Trượt cả khối chữ ra trái khi đổi câu", isOn: $project.stanzaExitEnabled)
                .font(.caption).foregroundStyle(.white).tint(tealFill)
            Toggle("Làm mờ âm cuối bài", isOn: $project.audioMuffleEnabled)
                .font(.caption).foregroundStyle(.white).tint(tealFill)
        }
    }

    @ViewBuilder
    private var effectsBookendsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Intro · Outro · Watermark · Sticker")
            Toggle("Intro chớp chữ", isOn: $project.introFlashEnabled)
                .font(.caption).foregroundStyle(.white).tint(tealFill)
            if project.introFlashEnabled {
                TextField("Từ chớp (cách bằng dấu phẩy)", text: $project.introFlashWords)
                    .font(.caption).foregroundStyle(.white)
                    .padding(8).background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            }
            Toggle("Outro \"MADE BY\" cuối video", isOn: $project.outroEnabled)
                .font(.caption).foregroundStyle(.white).tint(tealFill)
            if project.outroEnabled {
                TextField("Chữ Outro", text: $project.outroText)
                    .font(.caption).foregroundStyle(.white)
                    .padding(8).background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsVideoWatermarkPosition.allCases) { pos in
                        pillButton(pos.title, selected: project.watermarkPosition == pos) {
                            project.watermarkPosition = pos
                        }
                    }
                }
            }
            if project.watermarkPosition != .off {
                TextField("Watermark (vd: @ten_kenh)", text: $project.watermarkText)
                    .font(.caption).foregroundStyle(.white)
                    .padding(8).background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Text("Sticker:").font(.caption).foregroundStyle(.white.opacity(0.75))
                    ForEach(["", "✨", "🦋", "🌙", "🌹", "💫", "❤️‍🔥"], id: \.self) { em in
                        pillButton(em.isEmpty ? "Tắt" : em, selected: project.stickerEmoji == em) {
                            project.stickerEmoji = em
                        }
                    }
                }
            }
        }
    }

    // MARK: - Export Progress & Completion Sheet

    private var exportProgressSheet: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 18) {
                    Spacer(minLength: 4)
                    if let url = exportedURL, !isExporting {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(.green)
                        Text("Xuất video thành công")
                            .font(.title3.weight(.bold))
                        let clipR = project.effectiveClipRange(trackDuration: trackDuration)
                        let sizeMB = Double(exportedFileSize) / (1024.0 * 1024.0)
                        let sizeTag = exportedFileSize > 0 ? String(format: " · %.1f MB", sizeMB) : ""
                        let timeTag = exportElapsedSeconds >= 0.2 ? String(format: " · %.1fs", exportElapsedSeconds) : ""
                        let trimTag = project.useTrim ? " · \(formatTime(clipR.start))–\(formatTime(clipR.end))" : ""
                        Text("\(project.aspect.title) · \(project.resolution == .hd720 ? "720p" : "1080p") \(project.fps)fps\(trimTag)\(sizeTag)\(timeTag)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .monospacedDigit()
                        if let pErr = photoSaveError {
                            Text(pErr)
                                .font(.caption2)
                                .foregroundStyle(.orange)
                                .multilineTextAlignment(.center)
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        VStack(spacing: 10) {
                            Button {
                                saveExportedVideoToPhotos(url)
                            } label: {
                                let labelText = isSavingToPhotos ? "Đang lưu vào Ảnh…" : (savedToPhotos ? "Đã lưu vào Ảnh" : "Lưu vào Ảnh")
                                let iconName = savedToPhotos ? "checkmark" : "square.and.arrow.down"
                                Label(labelText, systemImage: iconName)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(savedToPhotos ? Color.green.opacity(0.85) : tealFill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(savedToPhotos || isSavingToPhotos)

                            HStack(spacing: 10) {
                                Button {
                                    showShareSheet = true
                                } label: {
                                    Label("Chia sẻ", systemImage: "square.and.arrow.up")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    HapticTap.light()
                                    exportedURL = nil
                                    exportError = nil
                                    exportErrorIsVideoCodec = false
                                    photoSaveError = nil
                                    savedToPhotos = false
                                } label: {
                                    Label("Xuất lại", systemImage: "arrow.clockwise")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 6)
                    } else if let err = exportError, !isExporting {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(.orange)
                        Text("Không thể xuất video")
                            .font(.title3.weight(.bold))
                        Text(err)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        VStack(spacing: 10) {
                            Button {
                                HapticTap.medium()
                                startExport()
                            } label: {
                                Label("Thử lại", systemImage: "arrow.clockwise")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(tealFill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            if project.codec == .hevc && exportErrorIsVideoCodec {
                                Button {
                                    HapticTap.medium()
                                    project.codec = .h264
                                    startExport(forceH264: true)
                                } label: {
                                    Text("Thử lại với H.264")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 6)
                    } else if isExporting {
                        ProgressView(value: exportProgress, total: 1.0)
                            .progressViewStyle(.linear)
                            .tint(tealFill)
                            .padding(.horizontal, 12)
                        Text("\(Int(exportProgress * 100))%")
                            .font(.title2.weight(.bold))
                            .monospacedDigit()
                        if project.useTrim {
                            let clipR = project.effectiveClipRange(trackDuration: trackDuration)
                            Text("Đoạn \(formatTime(clipR.start))–\(formatTime(clipR.end)) (\(formatTime(clipR.end - clipR.start)))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Text(exportStatus)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .monospacedDigit()
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        Button("Huỷ xuất", role: .destructive) {
                            exportTask?.cancel()
                            isExporting = false
                            showExportSheet = false
                        }
                        .padding(.top, 8)
                    } else {
                        quickExportConfigContent
                    }
                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity)
                .padding(22)
            }
            .navigationTitle("Xuất Lyrics Video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if !isExporting {
                        Button("Xong") { showExportSheet = false }
                    }
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let url = exportedURL {
                    ShareSheet(items: [url])
                }
            }
        }
        .interactiveDismissDisabled(isExporting)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var quickExportConfigContent: some View {
        let clipR = project.effectiveClipRange(trackDuration: trackDuration)
        let dur = max(1.0, clipR.end - clipR.start)
        let vRate = project.codec == .hevc ? Double(project.resolution.videoBitrate) * 0.72 : Double(project.resolution.videoBitrate)
        let estMB = max(0.5, ((vRate + 192_000) * dur) / 8.0 / (1024.0 * 1024.0))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                quickPresetCard("Nhanh", sub: "720p · 30fps", selected: project.resolution == .hd720 && project.fps == 30) {
                    project.resolution = .hd720
                    project.fps = 30
                }
                quickPresetCard("Chuẩn", sub: "1080p · 30fps", selected: project.resolution == .fhd1080 && project.fps == 30) {
                    project.resolution = .fhd1080
                    project.fps = 30
                }
                quickPresetCard("Mượt", sub: "1080p · 60fps", selected: project.resolution == .fhd1080 && project.fps == 60) {
                    project.resolution = .fhd1080
                    project.fps = 60
                }
            }

            HStack {
                Text("Định dạng")
                    .font(.subheadline)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(LyricsVideoCodec.allCases) { codec in
                        let sel = (project.codec == codec)
                        Button {
                            HapticTap.selection()
                            project.codec = codec
                        } label: {
                            Text(codec.title)
                                .font(.caption.weight(sel ? .bold : .medium))
                                .foregroundStyle(sel ? .white : .primary)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .background(sel ? tealFill : Color.secondary.opacity(0.16), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Toggle("Tự lưu vào Ảnh", isOn: $autoSaveToPhotos)
                .font(.subheadline)
                .tint(tealFill)

            HStack {
                Text(project.useTrim ? "Đoạn \(formatTime(clipR.start))–\(formatTime(clipR.end))" : "Toàn bài (\(formatTime(dur)))")
                Spacer()
                Text(String(format: "~%.1f MB · %@", estMB, project.aspect.title))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()

            Button {
                HapticTap.medium()
                startExport()
            } label: {
                Label("Bắt đầu xuất (\(formatTime(dur)))", systemImage: "square.and.arrow.up")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(tealFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
    }

    private func quickPresetCard(_ title: String, sub: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            action()
        } label: {
            VStack(spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                Text(sub)
                    .font(.caption2)
                    .foregroundStyle(selected ? .white.opacity(0.86) : .secondary)
                    .monospacedDigit()
            }
            .foregroundStyle(selected ? .white : .primary)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(selected ? tealFill : Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Small Reusable Controls

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.68))
    }

    private func pillButton(_ title: String, symbol: String? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            action()
        } label: {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).font(.caption.weight(.semibold))
                }
                Text(title).font(.caption.weight(selected ? .bold : .medium)).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(selected ? tealFill : Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func studioSlider(title: String, value: Binding<Double>, range: ClosedRange<Double>, valueText: String) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.white.opacity(0.78))
                Spacer()
                Text(valueText).font(.caption.weight(.semibold)).foregroundStyle(.white).monospacedDigit()
            }
            Slider(value: value, in: range).tint(tealFill)
        }
    }

    private func rgbaBinding(_ keyPath: WritableKeyPath<LyricsVideoProject, LyricsVideoRGBA>) -> Binding<Color> {
        Binding(
            get: { project[keyPath: keyPath].swiftUIColor },
            set: { project[keyPath: keyPath] = LyricsVideoRGBA(color: $0) }
        )
    }

    // MARK: - Font Editing Helpers

    private var currentEditingFontChoice: String {
        switch fontTarget {
        case .global: return project.baseFont.fontChoice
        case .selectedLine:
            if let sid = selectedLineID, let ov = project.lineOverrides[sid]?.fontChoice { return ov }
            return project.baseFont.fontChoice
        case .keyword: return project.keywordFontChoice.isEmpty ? project.baseFont.fontChoice : project.keywordFontChoice
        case .title: return project.titleFontChoice
        case .translation: return project.translationFontChoice
        }
    }

    private var currentEditingFontStyle: LyricsVideoFontStyle {
        if fontTarget == .selectedLine, let sid = selectedLineID {
            return project.effectiveFontStyle(forLineID: sid)
        }
        return project.baseFont
    }

    private func applyFontChoice(_ id: String, defaultWeight: Double) {
        switch fontTarget {
        case .global:
            project.baseFont.fontChoice = id
            project.baseFont.weight = defaultWeight
        case .selectedLine:
            guard let sid = selectedLineID else { return }
            var ov = project.lineOverrides[sid] ?? LyricsVideoLineOverride()
            ov.fontChoice = id
            ov.weight = defaultWeight
            project.lineOverrides[sid] = ov
            if project.batchSync.autoSyncEnabled {
                project.applyBatchSync(fromLineID: sid)
            }
        case .keyword:
            project.keywordFontChoice = id
            if project.keywordMode == .off { project.keywordMode = .longestWord }
        case .title:
            project.titleFontChoice = id
        case .translation:
            project.translationFontChoice = id
        }
    }

    private func updateFontStyle<T>(_ mutate: @escaping (inout LyricsVideoFontStyle, T) -> Void) -> (T) -> Void {
        return { newValue in
            if fontTarget == .selectedLine, let sid = selectedLineID {
                var merged = project.effectiveFontStyle(forLineID: sid)
                mutate(&merged, newValue)
                var ov = project.lineOverrides[sid] ?? LyricsVideoLineOverride()
                ov.fontChoice = merged.fontChoice == project.baseFont.fontChoice ? nil : merged.fontChoice
                ov.fontSize = merged.fontSize == project.baseFont.fontSize ? nil : merged.fontSize
                ov.weight = merged.weight == project.baseFont.weight ? nil : merged.weight
                ov.isItalic = merged.isItalic == project.baseFont.isItalic ? nil : merged.isItalic
                ov.isUppercase = merged.isUppercase == project.baseFont.isUppercase ? nil : merged.isUppercase
                ov.tracking = merged.tracking == project.baseFont.tracking ? nil : merged.tracking
                ov.strokeWidth = merged.strokeWidth == project.baseFont.strokeWidth ? nil : merged.strokeWidth
                project.lineOverrides[sid] = ov.isEmpty ? nil : ov
                if project.batchSync.autoSyncEnabled {
                    project.applyBatchSync(fromLineID: sid)
                }
            } else {
                mutate(&project.baseFont, newValue)
            }
        }
    }

    // MARK: - State, Media Loading & Rendering

    private func setupInitialState() {
        if savedPlaybackSpeed == nil {
            savedPlaybackSpeed = engine.snapshotPlaybackSpeed()
        }
        engine.forceOriginalPlaybackSpeed()
        CustomFontManager.registerBundledLyricFonts()
        if let res = LyricsVideoResolution(rawValue: savedResolutionRaw) {
            project.resolution = res
        }
        if [24, 30, 60].contains(savedFPS) {
            project.fps = Int32(savedFPS)
        }
        if let codec = LyricsVideoCodec(rawValue: savedCodecRaw) {
            project.codec = codec
        }
        project.lyricTimeOffset = initialOffset
        project.vocalRemovalEnabled = engine.vocalRemovalEnabled
        project.vocalRemovalStrength = engine.vocalRemovalStrength
        project.vocalRemovalPreserveBass = engine.vocalRemovalPreserveBass
        if !app.theme.lyricFontName.isEmpty {
            project.baseFont.fontChoice = app.theme.lyricFontName
        }
        if let initID = initialLineID, let line = lines.first(where: { $0.id == initID }) {
            selectedLineID = initID
            onSeek(max(0, line.time - initialOffset + 0.05))
        } else {
            let idx = LyricsVideoFrameRenderer.activeLineIndex(at: engine.effectiveAudioSeconds + initialOffset, in: lines, syncMode: syncMode)
            selectedLineID = lines.indices.contains(idx) ? lines[idx].id : lines.first?.id
        }
        if syncMode == .lineSynced {
            project.motionStyle = .spotifyFlow
        }
        if let art = artwork?.cgImage {
            cachedArtworkCG = art
        }
        rebuildBlurredCaches(immediate: true)
    }

    private func rebuildBlurredCaches(immediate: Bool = true) {
        blurRebuildTask?.cancel()
        let blur = project.backgroundBlur
        let fbRaw = (fallbackBackdrop ?? artwork)?.cgImage
        let clips = project.mediaClips
        let thumbs = clipThumbnails.compactMapValues { $0.cgImage }
        blurRebuildTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 120_000_000)
                if Task.isCancelled { return }
            }
            let result: (CGImage?, [UUID: CGImage]) = await Task.detached(priority: .userInitiated) {
                let previewSize = CGSize(width: 480, height: 480)
                let builtFB: CGImage?
                if let fb = fbRaw {
                    builtFB = blur > 0.5
                        ? LyricsVideoFrameRenderer.makeBlurredImage(fb, radius: blur, targetSize: previewSize)
                        : fb
                } else {
                    builtFB = nil
                }
                var nextCache: [UUID: CGImage] = [:]
                for clip in clips {
                    if let raw = thumbs[clip.id] ?? LyricsVideoFrameRenderer.downsampleImage(at: clip.fileURL, maxPixel: 720) {
                        nextCache[clip.id] = blur > 0.5
                            ? LyricsVideoFrameRenderer.makeBlurredImage(raw, radius: blur, targetSize: previewSize)
                            : raw
                    }
                }
                return (builtFB, nextCache)
            }.value
            if Task.isCancelled { return }
            await MainActor.run {
                cachedFallbackBG = result.0
                cachedClipImages = result.1
                previewCache.clear()
            }
        }
    }

    private func renderedCanvasImage(at time: Double, canvasSize: CGSize) -> UIImage? {
        let scale: CGFloat = 1.4
        let size = CGSize(width: max(120, canvasSize.width * scale), height: max(120, canvasSize.height * scale))
        let snap = engine.playing ? engine.liveVocalEnergy() : (energy: Float(0), isLiveTap: false)
        let energy: Double = engine.playing ? (snap.isLiveTap ? Double(snap.energy) : 0.42) : 0.28
        let range = project.effectiveClipRange(trackDuration: trackDuration)
        let elapsed = max(0, time - range.start)
        let exportDur = max(1.0, range.end - range.start)
        let curLineIdx = LyricsVideoFrameRenderer.activeLineIndex(at: time + project.lyricTimeOffset, in: lines, syncMode: syncMode)
        let curLineFill: LyricsVideoTextFillMode = (curLineIdx >= 0 && curLineIdx < lines.count)
            ? (project.lineOverrides[lines[curLineIdx].id]?.fillMode ?? project.textFillMode)
            : project.textFillMode
        var primaryBG = cachedFallbackBG
        var nextBG: CGImage? = nil
        var cf: Double = 0
        if project.backgroundMode == .userMedia,
           let info = project.clipIndexAndLocalTime(at: elapsed, lineIndex: curLineIdx >= 0 ? curLineIdx : 0) {
            let clip = project.mediaClips[info.index]
            primaryBG = cachedClipImages[clip.id] ?? cachedFallbackBG
            let needsNext = (info.crossfade > 0.005) || (project.textFillMode == .videoInText) || (curLineFill == .videoInText)
            if let ni = info.nextIndex, needsNext {
                nextBG = cachedClipImages[project.mediaClips[ni].id] ?? cachedFallbackBG
                cf = info.crossfade
            }
        }
        return LyricsVideoFrameRenderer.renderPreviewImage(
            size: size,
            time: time,
            duration: trackDuration,
            project: project,
            lines: lines,
            syncMode: syncMode,
            translations: translations,
            title: displayTitle,
            artist: displayArtist,
            primaryBackground: primaryBG,
            nextBackground: nextBG,
            crossfade: cf,
            artwork: cachedArtworkCG,
            audioEnergy: energy,
            elapsed: elapsed,
            exportDuration: exportDur,
            cache: previewCache
        )
    }

    private func saveCurrentThumbnail() {
        let thumbSize = project.aspect.pixelSize(for: .hd720)
        let t = currentPreviewTime
        let projSnap = project
        let range = projSnap.effectiveClipRange(trackDuration: trackDuration)
        let elapsed = max(0, t - range.start)
        let curLineIdx = LyricsVideoFrameRenderer.activeLineIndex(at: t + projSnap.lyricTimeOffset, in: lines, syncMode: syncMode)
        let curLineFill: LyricsVideoTextFillMode = (curLineIdx >= 0 && curLineIdx < lines.count)
            ? (projSnap.lineOverrides[lines[curLineIdx].id]?.fillMode ?? projSnap.textFillMode)
            : projSnap.textFillMode
        var primaryBG: CGImage?
        var primaryAlreadyBlurred = false
        if let rawFB = (fallbackBackdrop ?? artwork)?.cgImage {
            primaryBG = rawFB
            primaryAlreadyBlurred = false
        } else {
            primaryBG = cachedFallbackBG
            primaryAlreadyBlurred = true
        }
        var nextBG: CGImage? = nil
        var cf: Double = 0
        if projSnap.backgroundMode == .userMedia,
           let info = projSnap.clipIndexAndLocalTime(at: elapsed, lineIndex: curLineIdx >= 0 ? curLineIdx : 0) {
            let clip = projSnap.mediaClips[info.index]
            if clip.kind == .image,
               let sharp = LyricsVideoFrameRenderer.downsampleImage(at: clip.fileURL, maxPixel: Int(max(thumbSize.width, thumbSize.height))) {
                primaryBG = sharp
                primaryAlreadyBlurred = false
            } else if let cached = cachedClipImages[clip.id] {
                primaryBG = cached
                primaryAlreadyBlurred = true
            }
            if let ni = info.nextIndex, (info.crossfade > 0.005 || projSnap.textFillMode == .videoInText || curLineFill == .videoInText) {
                nextBG = cachedClipImages[projSnap.mediaClips[ni].id]
                cf = info.crossfade
            }
        }
        if !primaryAlreadyBlurred, projSnap.backgroundBlur > 0.5, let p = primaryBG {
            primaryBG = LyricsVideoFrameRenderer.makeBlurredImage(p, radius: projSnap.backgroundBlur, targetSize: thumbSize) ?? p
        }
        guard let img = LyricsVideoFrameRenderer.renderPreviewImage(
            size: thumbSize, time: t, duration: trackDuration, project: projSnap,
            lines: lines, syncMode: syncMode, translations: translations,
            title: displayTitle, artist: displayArtist,
            primaryBackground: primaryBG, nextBackground: nextBG, crossfade: cf,
            artwork: artwork?.cgImage ?? cachedArtworkCG, audioEnergy: 0.45,
            elapsed: elapsed, exportDuration: max(1.0, range.end - range.start)
        ) else {
            thumbnailStatus = "Không tạo được ảnh bìa"
            return
        }
        thumbnailStatus = "Đang lưu vào Ảnh…"
        Task {
            do {
                try await LyricsVideoExporter.saveThumbnailToPhotos(img)
                await MainActor.run {
                    thumbnailStatus = "Đã lưu vào Ảnh ✓"
                    HapticTap.medium()
                }
            } catch {
                await MainActor.run {
                    thumbnailStatus = error.localizedDescription
                }
            }
        }
    }

    private func loadPickedMedia(_ items: [PhotosPickerItem]) {
        isLoadingMedia = true
        Task {
            defer {
                Task { @MainActor in
                    isLoadingMedia = false
                    pickerItems = []
                }
            }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("meine_lvs_picks", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var addedClips: [LyricsVideoMediaClip] = []
            var addedThumbs: [UUID: UIImage] = [:]
            for item in items {
                if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) || $0.conforms(to: .video) }),
                   let picked = try? await item.loadTransferable(type: PickedStudioVideo.self) {
                    let asset = AVURLAsset(url: picked.url)
                    let dur = (try? await asset.load(.duration).seconds) ?? 5.0
                    let safeDur = max(1.0, dur.isFinite ? dur : 5.0)
                    let clip = LyricsVideoMediaClip(kind: .video, fileURL: picked.url, duration: safeDur, naturalDuration: safeDur)
                    addedClips.append(clip)
                    let gen = AVAssetImageGenerator(asset: asset)
                    gen.appliesPreferredTrackTransform = true
                    gen.maximumSize = CGSize(width: 720, height: 720)
                    if let cg = try? gen.copyCGImage(at: .zero, actualTime: nil) {
                        addedThumbs[clip.id] = UIImage(cgImage: cg)
                    }
                } else if let data = try? await item.loadTransferable(type: Data.self),
                          !data.isEmpty {
                    let dest = dir.appendingPathComponent("img_\(UUID().uuidString).jpg")
                    try? data.write(to: dest)
                    if let cg = LyricsVideoFrameRenderer.downsampleImage(at: dest, maxPixel: 720) {
                        let clip = LyricsVideoMediaClip(kind: .image, fileURL: dest, duration: 4.5, naturalDuration: 4.5)
                        addedClips.append(clip)
                        addedThumbs[clip.id] = UIImage(cgImage: cg)
                    }
                }
            }
            await MainActor.run {
                guard !addedClips.isEmpty else { return }
                for (k, v) in addedThumbs { clipThumbnails[k] = v }
                project.mediaClips.append(contentsOf: addedClips)
                project.backgroundMode = .userMedia
                if project.backgroundBlur == 14 { project.backgroundBlur = 0 }
                selectedClipID = addedClips.last?.id
                rebuildBlurredCaches(immediate: true)
            }
        }
    }

    private func removeClip(_ id: UUID) {
        project.mediaClips.removeAll { $0.id == id }
        clipThumbnails.removeValue(forKey: id)
        cachedClipImages.removeValue(forKey: id)
        if selectedClipID == id { selectedClipID = project.mediaClips.first?.id }
        if project.mediaClips.isEmpty && project.backgroundMode == .userMedia {
            project.backgroundMode = .artworkBlur
        }
    }

    private func moveClip(at index: Int, delta: Int) {
        let target = index + delta
        guard project.mediaClips.indices.contains(index), project.mediaClips.indices.contains(target) else { return }
        HapticTap.light()
        project.mediaClips.swapAt(index, target)
    }

    private func toggleStudioVocalRemoval() {
        project.vocalRemovalEnabled.toggle()
        engine.applyVocalRemoval(enabled: project.vocalRemovalEnabled, strength: project.vocalRemovalStrength, preserveBass: project.vocalRemovalPreserveBass)
    }

    private func setVocalStrength(_ val: Float) {
        project.vocalRemovalStrength = val
        engine.applyVocalRemoval(enabled: project.vocalRemovalEnabled, strength: val, preserveBass: project.vocalRemovalPreserveBass)
    }

    private func openExportSheet() {
        if !isExporting {
            exportedURL = nil
            exportError = nil
            exportErrorIsVideoCodec = false
            photoSaveError = nil
            savedToPhotos = false
            isSavingToPhotos = false
        }
        showExportSheet = true
    }

    private func saveExportedVideoToPhotos(_ url: URL) {
        guard !isSavingToPhotos && !savedToPhotos else { return }
        isSavingToPhotos = true
        photoSaveError = nil
        Task {
            do {
                try await LyricsVideoExporter.saveVideoToPhotos(url)
                await MainActor.run {
                    self.savedToPhotos = true
                    self.isSavingToPhotos = false
                    HapticTap.medium()
                }
            } catch {
                await MainActor.run {
                    self.photoSaveError = error.localizedDescription
                    self.isSavingToPhotos = false
                }
            }
        }
    }

    private func startExport(forceH264: Bool = false) {
        if engine.playing { engine.toggle() }
        if forceH264 { project.codec = .h264 }
        savedResolutionRaw = project.resolution.rawValue
        savedFPS = Int(project.fps)
        savedCodecRaw = project.codec.rawValue

        isExporting = true
        exportProgress = 0.01
        exportStatus = "Đang tìm nguồn âm thanh…"
        exportedURL = nil
        exportedFileSize = 0
        exportElapsedSeconds = 0
        exportError = nil
        exportErrorIsVideoCodec = false
        photoSaveError = nil
        savedToPhotos = false
        isSavingToPhotos = false
        showExportSheet = true

        let projSnapshot = project
        let linesSnapshot = lines
        let syncSnapshot = syncMode
        let transSnapshot = translations
        let titleSnapshot = displayTitle
        let artistSnapshot = displayArtist
        let artCG = artwork?.cgImage
        let fbCG = (fallbackBackdrop ?? artwork)?.cgImage
        let trackSnapshot = track
        let sidSnapshot = sourceID
        let downloads = app.downloads
        let prefQ = app.preferredMusicQuality
        let musicUpstreams = app.allInstalledMusicUpstreams()
        let shouldAutoSave = autoSaveToPhotos
        let startedAt = CACurrentMediaTime()

        @MainActor final class BGTaskHolder {
            var id: UIBackgroundTaskIdentifier = .invalid
            func end() {
                UIApplication.shared.isIdleTimerDisabled = false
                if id != .invalid {
                    let current = id
                    id = .invalid
                    UIApplication.shared.endBackgroundTask(current)
                }
            }
        }
        let bgHolder = BGTaskHolder()
        UIApplication.shared.isIdleTimerDisabled = true
        bgHolder.id = UIApplication.shared.beginBackgroundTask(withName: "MeineLyricsVideoExport") {
            Task { @MainActor in bgHolder.end() }
        }
        let endBGTask: @MainActor () -> Void = {
            bgHolder.end()
        }

        exportTask?.cancel()
        exportTask = Task {
            var tempAudioToDelete: URL? = nil
            defer {
                if let tempAudioToDelete { try? FileManager.default.removeItem(at: tempAudioToDelete) }
                Task { @MainActor in endBGTask() }
            }
            do {
                var failedCandidateKeys = Set<String>()
                var lastAudioError: LyricsVideoExportError? = nil
                var outputURL: URL? = nil

                for attempt in 0..<6 {
                    if Task.isCancelled { throw LyricsVideoExportError.cancelled }
                    if let oldTemp = tempAudioToDelete {
                        try? FileManager.default.removeItem(at: oldTemp)
                        tempAudioToDelete = nil
                    }
                    let resolved: (url: URL, isTemporary: Bool, candidateKey: String)
                    do {
                        resolved = try await LyricsVideoExporter.resolveNextAudioCandidate(
                            track: trackSnapshot,
                            sourceID: sidSnapshot,
                            downloads: downloads,
                            engine: engine,
                            preferredQuality: prefQ,
                            installedUpstreams: musicUpstreams,
                            excludingKeys: failedCandidateKeys,
                            onStatus: { status in
                                Task { @MainActor in
                                    self.exportStatus = status
                                }
                            }
                        )
                    } catch let err as LyricsVideoExportError {
                        if let lastAudioError, case .noAudioSource = err {
                            throw lastAudioError
                        }
                        throw err
                    }
                    if resolved.isTemporary { tempAudioToDelete = resolved.url }
                    let audioFileURL = resolved.url
                    do {
                        outputURL = try await Task.detached(priority: .userInitiated) {
                            try await LyricsVideoExporter.export(
                                audioURL: audioFileURL,
                                project: projSnapshot,
                                lines: linesSnapshot,
                                syncMode: syncSnapshot,
                                translations: transSnapshot,
                                title: titleSnapshot,
                                artist: artistSnapshot,
                                artworkCG: artCG,
                                fallbackBackdropCG: fbCG,
                                onProgress: { p, status in
                                    Task { @MainActor in
                                        self.exportProgress = p
                                        self.exportStatus = status
                                    }
                                }
                            )
                        }.value
                        break
                    } catch let err as LyricsVideoExportError {
                        switch err {
                        case .audioUnreadable, .unsupportedAudioFormat:
                            failedCandidateKeys.insert(resolved.candidateKey)
                            lastAudioError = err
                            if attempt < 5 {
                                await MainActor.run {
                                    self.exportProgress = 0.01
                                    self.exportStatus = "Đang thử nguồn âm thanh khác…"
                                }
                                continue
                            }
                            throw err
                        default:
                            throw err
                        }
                    }
                }
                guard let output = outputURL else {
                    throw lastAudioError ?? LyricsVideoExportError.noAudioSource
                }
                let elapsed = max(0.1, CACurrentMediaTime() - startedAt)
                let fSize = ((try? FileManager.default.attributesOfItem(atPath: output.path))?[.size] as? Int64) ?? 0
                await MainActor.run {
                    self.exportedURL = output
                    self.exportedFileSize = fSize
                    self.exportElapsedSeconds = elapsed
                    self.isExporting = false
                    HapticTap.medium()
                    if shouldAutoSave {
                        self.saveExportedVideoToPhotos(output)
                    }
                }
            } catch {
                let isCodecErr: Bool = {
                    guard let lvErr = error as? LyricsVideoExportError else { return false }
                    if case .writerSetupFailed(let detail) = lvErr {
                        let low = detail.lowercased()
                        return !low.contains("âm thanh") && !low.contains("aac") && !low.contains("pcm")
                    }
                    return false
                }()
                await MainActor.run {
                    if !Task.isCancelled {
                        self.exportErrorIsVideoCodec = isCodecErr
                        self.exportError = error.localizedDescription
                    }
                    self.isExporting = false
                }
            }
        }
    }

    private func cleanupSessionTempFiles() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("meine_lvs_picks", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }

    private func formatTime(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let s = Int(sec)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
