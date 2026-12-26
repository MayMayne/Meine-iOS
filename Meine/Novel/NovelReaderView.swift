import AVFoundation
import MediaPlayer
import Combine
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct NovelReaderView: View {
    let sourceID: SourceID
    let item: CatalogItem
    var initialChapterIndex: Int? = nil

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var chapters: [TextChapter] = []
    @State private var chapterIndex = 0
    @StateObject private var positionTracker = NovelPositionTracker()
    private var paragraphIndex: Int {
        get { positionTracker.paragraphIndex }
        nonmutating set { positionTracker.paragraphIndex = newValue }
    }
    @State private var pageIndex = 0
    @State private var textKitPages: [TextKitPage] = []
    @State private var rawViewportSize: CGSize = CGSize(width: 393, height: 852)
    @State private var readerViewportSize: CGSize = CGSize(width: 340, height: 640)
    @State private var bodies: [String] = []
    // Wattpad-Style Continuous Multi-Chapter Vertical Scroll State
    @State private var loadedChapterIndices: [Int] = []
    @State private var paragraphsByChapter: [Int: [String]] = [:]
    @State private var appendingNextChapter = false
    @State private var suppressTrackingUntil: Date = .distantPast
    @State private var pendingScrollAnchor: NovelParagraphAnchor?
    @State private var pendingScrollIsTTSFollow = false
    @State private var chapterSearchQuery = ""
    @State private var startTTSGeneration: UInt64 = 0
    @State private var chromeVisible = true
    @State private var fontScale: Double = 19
    @State private var lineSpacing: Double = 9
    @State private var horizontalMargin: Double = 24.0
    @State private var verticalMargin: Double = 20.0
    @State private var textOpacity: Double = 0.94
    @State private var useCustomTextColor = false
    @State private var customTextColor: Color = Color(hex: "#1E1E1E")
    @State private var pageMode = false
    @State private var autoScroll = false
    @State private var autoScrollSpeed: Double = 36

    private struct NovelAnnotationDraft: Identifiable, Hashable {
        let id = UUID()
        let existing: ReaderAnnotation?
        let chapterID: String
        let chapterTitle: String
        let paragraphIndex: Int
        let excerpt: String
        let initialKind: ReaderAnnotationKind
        let initialColor: ReaderHighlightColor
    }

    // In-context unified drawer (single sheet to prevent sibling .sheet collisions)
    private enum NovelDrawer: Identifiable {
        case chapters, display, translate, tts, ambient, webView, annotations, bookmarks
        case annotationEditor(NovelAnnotationDraft)

        var id: String {
            switch self {
            case .chapters: return "chapters"
            case .display: return "display"
            case .translate: return "translate"
            case .tts: return "tts"
            case .ambient: return "ambient"
            case .webView: return "webView"
            case .annotations: return "annotations"
            case .bookmarks: return "bookmarks"
            case .annotationEditor(let draft): return "annotationEditor-\(draft.id.uuidString)"
            }
        }
    }

    @State private var activeDrawer: NovelDrawer?
    @State private var showFontPicker = false

    // Translation state
    @State private var translateMode: NovelTranslateEngine = .aiGateway
    @State private var qtMode: QuickTransMode = .pure
    @State private var qtFreedomPercent: Int = 50
    @State private var qtProvider: QuickTransProvider = QuickTransEngine.shared.preferredProvider
    @State private var qtCustomURL: String = QuickTransEngine.shared.customEndpointURL
    @State private var showQTDictImporter = false
    @State private var qtDictStats = QuickTransEngine.shared.stats()
    @State private var showAppleSheet = false
    @State private var appleText = ""
    @State private var paragraphOpacities: [NovelParagraphAnchor: Double] = [:]
    @State private var isTranslating = false
    @State private var batchProgressText: String?
    @State private var batchTask: Task<Void, Never>?
    @State private var remainingBatchIndices: [Int] = []

    // 4-Layer AI inputs
    @State private var glossaryOriginal = ""
    @State private var glossaryTranslated = ""
    @State private var glossaryPronoun = ""
    @State private var storySynopsisDraft = ""
    @State private var pronounRulesDraft = ""
    @State private var customPromptDraft = ""
    @State private var negativeDraft = ""
    @State private var newPresetName = ""
    @State private var isSummarizingChapter = false
    @State private var chapterSummaryText: String? = nil
    @State private var showChapterSummarySheet = false

    // TTS & Procedural Ambient White Noise & Instrumental BGM state
    @StateObject private var ttsDriver = NovelTTSDriver()
    @StateObject private var ambientEngine = NovelAmbientSoundEngine()
    @ObservedObject private var bgmEngine = NovelBackgroundMusicEngine.shared
    @State private var lastSelectedAmbient: NovelAmbientSound = .rainWindow
    @State private var cachedSystemVoices: [AVSpeechSynthesisVoice] = []
    @State private var ttsSpeed: Double = 1.0
    @State private var ttsPitch: Double = 1.0
    @State private var ttsDialogueModulation = true
    @State private var ttsMixMusic = false
    @State private var ttsUseGateway = false
    @State private var phoneticSource = ""
    @State private var phoneticTarget = ""

    // Scroll & Anchor (scroll offset & visible anchors stored in non-observed box to eliminate 120Hz full-tree re-renders)
    @State private var scrollBox = NovelScrollOffsetBox()
    @State private var didRestore = false
    @State private var loadingRemoteNovel = false
    @State private var remoteChapterError: String? = nil
    @State private var lastPluginChapterError: String? = nil
    @State private var inflationTask: Task<Void, Never>? = nil
    @State private var inflationGeneration: Int = 0
    @State private var inflatingChapterID: String? = nil
    @State private var pendingRestoredParagraphIndex: Int? = nil
    @State private var requestedAppendChapterIndices: Set<Int> = []
    @State private var remoteCachedEPUBPath: String?
    @State private var epubEntries: [ZIPEntry]?
    @State private var showTTSTip = false
    @State private var suppressTTSTap = false

    init(sourceID: SourceID, item: CatalogItem, initialChapterIndex: Int? = nil) {
        self.sourceID = sourceID
        self.item = item
        self.initialChapterIndex = initialChapterIndex
    }

    var body: some View {
        readerLifecycleContainer
    }

    private var readerCanvasWithChrome: some View {
        GeometryReader { geo in
            let hw = MeineSafeArea.resolved(geo.safeAreaInsets, size: geo.size)
            let isPortrait = geo.size.height >= geo.size.width
            let globalMinY = geo.frame(in: .global).minY
            let extraTop = (isPortrait && globalMinY < 10) ? hw.top : 0
            let hPad = max(max(hw.leading, hw.trailing), 16)
            let bPad = max(hw.bottom, 10)
            ZStack(alignment: .top) {
                Group {
                    let isDarkPaper = app.theme.isDarkHSBCanvas
                    let paperCol = app.theme.backgroundColor
                    let activeTex = app.theme.effectiveCanvasTexture
                    let showPaperGrain = (app.theme.uiTemplate == .minimalInk && app.theme.uiStudio.textureOverride != MaterialTextureKind.none)
                        || activeTex == .paperTooth
                        || activeTex == .risograph
                    if showPaperGrain && !ProcessInfo.processInfo.isLowPowerModeEnabled {
                        let grainKind: MaterialTextureKind = (activeTex == .risograph) ? .risograph : .paperTooth
                        let highContrast = (colorSchemeContrast == .increased) || reduceTransparency
                        let computedAlpha = app.theme.effectiveTextureAlpha(
                            for: grainKind,
                            isHighContrast: highContrast,
                            isCanvas: true
                        )
                        let grainAlpha = computedAlpha > 0.004
                            ? max(computedAlpha, highContrast ? 0.025 : (isDarkPaper ? 0.045 : 0.085))
                            : 0.0
                        if grainAlpha > 0.004 {
                            ZStack {
                                paperCol
                                MaterialTextureOverlay(
                                    kind: grainKind,
                                    isDark: isDarkPaper,
                                    opacity: grainAlpha
                                )
                            }
                            .drawingGroup(opaque: true)
                        } else {
                            paperCol
                        }
                    } else {
                        paperCol
                    }
                }
                .ignoresSafeArea()
                readerStage
                if chromeVisible {
                    topBar(horizontalPadding: hPad)
                        .padding(.top, extraTop)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
                if let batchProgressText {
                    let isLightPaper = app.theme.hsbInk != .light
                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(batchProgressText)
                                .font(.caption.weight(.medium))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .meinePlayerGlass(
                            in: app.theme.uiTemplate.pillShape(),
                            cornerRadius: 999,
                            tone: .pill,
                            tint: isLightPaper ? .white : nil
                        )
                        .padding(.bottom, chromeVisible ? 84 : 24)
                    }
                    .allowsHitTesting(false)
                }
                if chromeVisible && !chapters.isEmpty {
                    VStack {
                        Spacer()
                        bottomBar(horizontalPadding: hPad, bottomPadding: bPad)
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .onAppear {
                updateViewportSize(geo.size)
            }
            .compatOnChange(of: geo.size) { _, newSize in
                updateViewportSize(newSize)
            }
        }
        .preferredColorScheme(app.theme.hsbInk == .light ? .dark : .light)
        .compatToolbarHidden(true, forNavigationBar: true, forTabBar: false)
        .compatToolbarHidden(true, forNavigationBar: false, forTabBar: true)
        .enableInteractivePopBack()
        .statusBarHidden(!chromeVisible)
        .compatPersistentSystemOverlaysHidden(!(chromeVisible ))
    }

    private var readerPresentedSheets: some View {
        readerCanvasWithChrome
            .sheet(item: $activeDrawer) { drawer in
                activeDrawerSheet(for: drawer)
            }
            .compatTranslationPresentation(isPresented: $showAppleSheet, text: appleText)
            .sheet(isPresented: $showChapterSummarySheet) {
                AnyView(chapterSummarySheetContent)
            }
    }

    private func activeDrawerSheet(for drawer: NovelDrawer) -> AnyView {
        switch drawer {
        case .webView:
            if let url = activeWebViewURL {
                return AnyView(
                    SourceWebViewSheet(url: url, title: item.title, onCookiesSynced: {
                        retryRemoteNovelLoad()
                    })
                )
            }
            return AnyView(EmptyView())
        case .chapters:
            return AnyView(
                chapterDrawer
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .annotations:
            return AnyView(
                ReaderAnnotationsManagerSheet(
                    workKey: readerWorkKey,
                    workTitle: item.title,
                    onJump: { annotation in
                        jumpToNovelAnnotation(annotation)
                    }
                )
                .meineSheetPresentation()
            )
        case .bookmarks:
            return AnyView(
                ReaderBookmarksManagerSheet(
                    workKey: readerWorkKey,
                    workTitle: item.title,
                    currentChapterID: currentChapterID,
                    currentChapterTitle: currentChapterTitle,
                    currentPageIndex: currentBookmarkPageIndex,
                    currentParagraphIndex: paragraphIndex,
                    currentPreviewText: currentParagraphPreviewText,
                    onJump: { bookmark in
                        jumpToNovelBookmark(bookmark)
                    }
                )
                .meineSheetPresentation()
            )
        case .annotationEditor(let draft):
            return AnyView(
                ReaderAnnotationEditorSheet(
                    existing: draft.existing,
                    workKey: readerWorkKey,
                    workTitle: item.title,
                    chapterID: draft.chapterID,
                    chapterTitle: draft.chapterTitle,
                    paragraphIndex: draft.paragraphIndex,
                    excerpt: draft.excerpt,
                    initialKind: draft.initialKind,
                    initialColor: draft.initialColor,
                    onSave: { saved in
                        app.showHUD("Đã lưu \(saved.kind.title.lowercased())")
                    },
                    onDelete: { _ in
                        app.showHUD("Đã xóa đánh dấu")
                    }
                )
                .meineSheetPresentation()
            )
        case .display:
            return AnyView(
                DrawerChrome { displayDrawer }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .translate:
            return AnyView(
                DrawerChrome { translateDrawer }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .tts:
            return AnyView(
                DrawerChrome { ttsDrawer }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .ambient:
            return AnyView(
                DrawerChrome { ambientDrawer }
                    .compatPresentationDetents([.medium])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        }
    }

    private var chapterSummarySheetContent: some View {
        CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let title = chapters.indices.contains(chapterIndex) ? chapters[chapterIndex].title : nil {
                        Text(title)
                            .font(.headline)
                    }
                    if isSummarizingChapter {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("AI đang tóm tắt chương hiện tại…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 12)
                    } else if let summary = chapterSummaryText, !summary.isEmpty {
                        Text(summary)
                            .font(.body)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                    } else {
                        Text("Chưa có nội dung tóm tắt.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(18)
            }
            .navigationTitle("Tóm tắt chương AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { showChapterSummarySheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let summary = chapterSummaryText, !summary.isEmpty {
                        Button("Lưu vào bối cảnh") {
                            if storySynopsisDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                storySynopsisDraft = summary
                            } else {
                                storySynopsisDraft += "\n\n" + summary
                            }
                            savePrompts()
                            showChapterSummarySheet = false
                            app.showHUD("Đã thêm vào Bối cảnh truyện")
                        }
                    }
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
    }

    private var readerSettingsObservers: some View {
        readerPresentedSheets
            .compatOnChange(of: fontScale) { _, _ in
                rebuildTextKitPages(anchorParagraph: paragraphIndex)
                saveNovelReaderDefaults()
            }
            .compatOnChange(of: lineSpacing) { _, _ in
                rebuildTextKitPages(anchorParagraph: paragraphIndex)
                saveNovelReaderDefaults()
            }
            .compatOnChange(of: horizontalMargin) { _, _ in
                updateViewportSize(rawViewportSize)
                saveNovelReaderDefaults()
            }
            .compatOnChange(of: verticalMargin) { _, _ in
                updateViewportSize(rawViewportSize)
                saveNovelReaderDefaults()
            }
            .compatOnChange(of: textOpacity) { _, _ in saveNovelReaderDefaults() }
            .compatOnChange(of: autoScrollSpeed) { _, _ in saveNovelReaderDefaults() }
            .compatOnChange(of: translateMode) { _, _ in saveNovelReaderDefaults() }
            .compatOnChange(of: qtMode) { _, _ in saveNovelReaderDefaults() }
            .compatOnChange(of: qtFreedomPercent) { _, _ in saveNovelReaderDefaults() }
            .compatOnChange(of: ttsSpeed) { _, newSpeed in
                saveNovelReaderDefaults()
                ttsDriver.updateLiveSpeed(newSpeed)
            }
            .compatOnChange(of: app.novelReaderDefaults.ttsSpeed) { _, updatedDefault in
                if abs(updatedDefault - ttsSpeed) > 0.001 {
                    ttsSpeed = updatedDefault
                }
                ttsDriver.updateLiveSpeed(updatedDefault)
            }
            .compatOnChange(of: ttsPitch) { _, newPitch in
                saveNovelReaderDefaults()
                ttsDriver.updateLivePitch(newPitch)
            }
            .compatOnChange(of: ttsDialogueModulation) { _, _ in saveNovelReaderDefaults() }
            .compatOnChange(of: ttsMixMusic) { _, _ in saveNovelReaderDefaults() }
            .compatOnChange(of: ttsUseGateway) { _, _ in saveNovelReaderDefaults() }
    }

    private var readerLifecycleContainer: some View {
        readerSettingsObservers
            .onAppear(perform: restore)
            .task {
                if chapters.isEmpty, let resolvedPath = resolvedNovelFilePath() {
                    let fileURL = URL(fileURLWithPath: resolvedPath)
                    let ready = await LocalFileAccessHelper.ensureLocalReady(fileURL, timeoutSeconds: 15)
                    if ready && !Task.isCancelled && chapters.isEmpty {
                        didRestore = false
                        restore()
                    }
                }
                await periodicAutosave()
            }
            .task(id: autoScroll) { await runAutoScroll() }
            .compatOnChange(of: chapterIndex) { _, newIdx in
                guard didRestore else { return }
                let targetID = chapters.indices.contains(newIdx) ? chapters[newIdx].id : nil
                let inflatingStillLoaded = inflatingChapterID.map { inflID in
                    loadedChapterIndices.contains { idx in
                        chapters.indices.contains(idx) && chapters[idx].id == inflID
                    }
                } ?? false
                if inflatingChapterID != nil && inflatingChapterID != targetID && !inflatingStillLoaded {
                    cancelActiveInflation()
                }
                inflateLazyChapterIfNeeded(index: newIdx)
                if pageMode {
                    rebuildTextKitPages(anchorParagraph: paragraphIndex)
                }
                persist()
            }
            .compatOnChange(of: pageMode) { _, enabled in
                if enabled {
                    rebuildTextKitPages(anchorParagraph: paragraphIndex)
                } else {
                    loadedChapterIndices = chapters.indices.contains(chapterIndex) ? [chapterIndex] : []
                    pendingScrollAnchor = NovelParagraphAnchor(chapterIndex: chapterIndex, paragraphIndex: paragraphIndex)
                }
                saveNovelReaderDefaults()
            }
            .compatOnChange(of: scenePhase) { _, phase in
                if phase == .background || phase == .inactive {
                    persist()
                    if isTranslating {
                        if !app.allowBackgroundTranslate {
                            batchTask?.cancel()
                            batchTask = nil
                            isTranslating = false
                            batchProgressText = nil
                            app.activeBackgroundStatus = nil
                            app.showHUD("Đã tạm dừng dịch hàng loạt khi chạy nền")
                        } else {
                            enqueueRemainingForBGTask()
                            BackgroundTranslateScheduler.syncPolicy(enabled: true)
                        }
                    }
                }
            }
            .onDisappear {
                autoScroll = false
                cancelActiveInflation()
                if !app.allowBackgroundTranslate {
                    batchTask?.cancel()
                    batchTask = nil
                }
                ttsDriver.stop()
                NovelBackgroundMusicEngine.shared.stopAllForReaderExit()
                ambientEngine.stop()
                persist()
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("meine.audio.policy"))) { note in
                let raw = note.object as? String ?? note.userInfo?["policy"] as? String
                if raw == "videoExclusive" {
                    ttsDriver.stop()
                    ambientEngine.stop()
                }
            }
    }

    // MARK: - Floating Liquid Glass Chrome

    private func topBar(horizontalPadding: CGFloat) -> some View {
        let isLightPaper = app.theme.hsbInk != .light
        let annotationStore = ReaderAnnotationsStore.shared
        let workAnnotationsCount = annotationStore.annotations(for: readerWorkKey).count
        let workBookmarksCount = annotationStore.bookmarks(for: readerWorkKey).count
        return MeineGlassContainer(spacing: 8) {
            HStack(spacing: 2) {
                IconButton(systemName: "chevron.backward", tooltip: "Quay lại") {
                    persist()
                    dismiss()
                }
                Spacer(minLength: 2)
                IconButton(
                    systemName: "highlighter",
                    tooltip: "Tô sáng & Ghi chú (\(workAnnotationsCount))",
                    isActive: workAnnotationsCount > 0
                ) {
                    activeDrawer = .annotations
                }
                .overlay(alignment: .topTrailing) {
                    badgedCountPill(
                        workAnnotationsCount,
                        tint: app.theme.filledAccentColor,
                        ink: app.theme.filledAccentInkColor
                    )
                }
                IconButton(
                    systemName: workBookmarksCount > 0 ? "bookmark.circle.fill" : "bookmark.circle",
                    tooltip: "Dấu trang theo trang (\(workBookmarksCount)) · Nhấn giữ để đánh dấu nhanh",
                    isActive: workBookmarksCount > 0,
                    onLongPress: {
                        toggleCurrentPositionBookmark()
                    }
                ) {
                    activeDrawer = .bookmarks
                }
                .overlay(alignment: .topTrailing) {
                    badgedCountPill(
                        workBookmarksCount,
                        tint: app.theme.filledAccentColor,
                        ink: app.theme.filledAccentInkColor
                    )
                }
                IconButton(systemName: "textformat.size", tooltip: "Hiển thị & Màu nền") {
                    activeDrawer = .display
                }
                IconButton(systemName: "character.book.closed", tooltip: "Dịch tại chỗ", isActive: isTranslating) {
                    activeDrawer = .translate
                }
                IconButton(
                    systemName: ttsDriver.isSpeaking ? "waveform" : "speaker.wave.2",
                    tooltip: "Giọng đọc AI",
                    isActive: ttsDriver.isSpeaking
                ) {
                    activeDrawer = .tts
                }
                IconButton(
                    systemName: app.inVault(sourceID: sourceID, item: item) ? "bookmark.fill" : "bookmark",
                    tooltip: "Thư viện riêng",
                    isActive: app.inVault(sourceID: sourceID, item: item)
                ) {
                    app.toggleVault(sourceID: sourceID, item: item)
                }
            }
            .foregroundStyle(app.theme.hsbInkColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .meinePlayerGlass(
                in: app.theme.uiTemplate.pillShape(),
                cornerRadius: 999,
                tone: .hud,
                tint: isLightPaper ? .white : nil
            )
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, 8)
    }

    private func bottomBar(horizontalPadding: CGFloat, bottomPadding: CGFloat) -> some View {
        let isLightPaper = app.theme.hsbInk != .light
        return MeineGlassContainer(spacing: 8) {
            HStack(spacing: 6) {
                IconButton(systemName: "chevron.left", tooltip: "Chương trước") {
                    if chapterIndex > 0 {
                        jumpToChapter(chapterIndex - 1)
                    }
                }
                .disabled(chapterIndex == 0)
                .opacity(chapterIndex == 0 ? 0.35 : 1)

                IconButton(systemName: "list.bullet.indent", tooltip: "Mục lục") {
                    activeDrawer = .chapters
                }

                Button {
                    HapticTap.light()
                    activeDrawer = .chapters
                } label: {
                    VStack(spacing: 3) {
                        Text(chapters.indices.contains(chapterIndex) ? chapters[chapterIndex].title : item.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.hsbInkColor)
                            .lineLimit(1)
                        NovelWorkProgressBar(
                            tracker: positionTracker,
                            chapterIndex: chapterIndex,
                            chapterCount: chapters.count,
                            paragraphCount: paragraphs.count,
                            tint: app.theme.filledAccentColor
                        )
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mở mục lục chương")

                IconButton(
                    systemName: ambientEngine.isRunning ? app.novelAmbientSound.symbol : "cloud.rain",
                    tooltip: "Âm thanh trắng đọc truyện",
                    isActive: ambientEngine.isRunning
                ) {
                    HapticTap.light()
                    activeDrawer = .ambient
                }

                IconButton(systemName: "chevron.right", tooltip: "Chương sau") {
                    if chapterIndex + 1 < chapters.count {
                        jumpToChapter(chapterIndex + 1)
                    }
                }
                .disabled(chapterIndex + 1 >= chapters.count)
                .opacity(chapterIndex + 1 >= chapters.count ? 0.35 : 1)
            }
            .foregroundStyle(app.theme.hsbInkColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .meinePlayerGlass(
                in: app.theme.uiTemplate.pillShape(),
                cornerRadius: 999,
                tone: .hud,
                tint: isLightPaper ? .white : nil
            )
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.bottom, bottomPadding)
    }

    // MARK: - Reading Stage (Wattpad Continuous Multi-Chapter Scroll + Paged Mode)

    @ViewBuilder
    private var readerStage: some View {
        if chapters.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                if loadingRemoteNovel {
                    ProgressView()
                        .controlSize(.large)
                        .tint(app.theme.filledAccentColor)
                    Text(item.title)
                        .font(.headline)
                        .foregroundStyle(effectiveInk)
                        .multilineTextAlignment(.center)
                    Text("Đang tải nội dung truyện…")
                        .font(.subheadline)
                        .foregroundStyle(app.theme.hsbSecondaryInkColor)
                } else if let err = remoteChapterError {
                    remoteChapterErrorView(message: err)
                } else {
                    Image(systemName: "book.closed")
                        .font(.system(size: 46, weight: .ultraLight))
                        .foregroundStyle(app.theme.hsbSecondaryInkColor)
                    Text("Chưa có nội dung chương")
                        .font(.subheadline)
                        .foregroundStyle(app.theme.hsbSecondaryInkColor)
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                    chromeVisible.toggle()
                }
            }
        } else if pageMode {
            pageReader
        } else {
            scrollReader
        }
    }

    private var activeWebViewURL: URL? {
        let src = app.source(byID: sourceID)
        if chapters.indices.contains(chapterIndex), let ref = chapters[chapterIndex].archiveEntryPath,
           let u = UpstreamRunner.unwrapSchemeWebURL(ref, in: src) {
            return u
        }
        if let raw = item.streamURL ?? item.detailURL,
           let u = UpstreamRunner.unwrapSchemeWebURL(raw, in: src) {
            return u
        }
        return src.flatMap { UpstreamRunner.webURL(forSource: $0) }
    }

    private func retryRemoteNovelLoad() {
        cancelActiveInflation()
        remoteChapterError = nil
        lastPluginChapterError = nil
        requestedAppendChapterIndices.removeAll()
        VBookJSRuntime.clearFastFetchCache()
        SharedDeadHostCache.shared.clearAll()
        VaxJSRuntime.shared.evictAllPooledContexts()
        VaxUpstreamEngine.clearDeadHosts()
        if chapters.isEmpty {
            didRestore = false
            restore()
        } else if chapters.indices.contains(chapterIndex) {
            if bodies.indices.contains(chapterIndex) {
                bodies[chapterIndex] = ""
            }
            inflateLazyChapterIfNeeded(index: chapterIndex)
        }
    }

    private func remoteChapterErrorView(message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(.orange)
            Text(message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(effectiveInk)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            HStack(spacing: 10) {
                Button {
                    HapticTap.selection()
                    retryRemoteNovelLoad()
                } label: {
                    Label("Thử lại", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(app.theme.filledAccentColor, in: Capsule())
                }
                .buttonStyle(.plain)

                if activeWebViewURL != nil {
                    Button {
                        HapticTap.light()
                        activeDrawer = .webView
                    } label: {
                        Label("Mở WebView", systemImage: "globe")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.hsbInkColor)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(app.theme.chipUnselectedFill, in: Capsule())
                            .overlay(Capsule().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .background(app.theme.elevatedSurfaceColor.opacity(0.65), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75)
        )
    }

    private var effectiveInk: Color {
        (useCustomTextColor ? customTextColor : app.theme.hsbInkColor).opacity(textOpacity)
    }

    private var effectiveFont: Font {
        CustomFontManager.resolvedFont(choice: app.theme.customFontName, size: fontScale)
    }

    private var readerWorkKey: String {
        let workID: String
        if let sid = item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
            workID = sid
        } else {
            workID = item.id
        }
        return "\(sourceID.rawValue)::\(workID)"
    }

    private var currentChapterID: String {
        chapters.indices.contains(chapterIndex) ? chapters[chapterIndex].id : item.id
    }

    private var currentChapterTitle: String {
        chapters.indices.contains(chapterIndex) ? chapters[chapterIndex].title : item.title
    }

    private var currentParagraphPreviewText: String {
        if paragraphs.indices.contains(paragraphIndex) {
            return paragraphs[paragraphIndex]
        }
        return currentChapterTitle
    }

    private var currentBookmarkPageIndex: Int {
        if pageMode {
            return max(0, pageIndex)
        }
        if !textKitPages.isEmpty {
            return CharacterAnchorLock.pageIndex(forParagraph: paragraphIndex, in: textKitPages)
        }
        return 0
    }

    private func toggleCurrentPositionBookmark() {
        let targetPageIdx = currentBookmarkPageIndex
        let added = ReaderAnnotationsStore.shared.togglePageBookmark(
            workKey: readerWorkKey,
            workTitle: item.title,
            chapterID: currentChapterID,
            chapterTitle: currentChapterTitle,
            pageIndex: targetPageIdx,
            paragraphIndex: paragraphIndex,
            previewText: currentParagraphPreviewText
        )
        if added {
            HapticTap.success()
            app.showHUD("Đã đánh dấu Trang \(targetPageIdx + 1) · Đoạn \(paragraphIndex + 1)")
        } else {
            HapticTap.light()
            app.showHUD("Đã bỏ dấu trang đoạn \(paragraphIndex + 1)")
        }
    }

    private func jumpToNovelAnnotation(_ annotation: ReaderAnnotation) {
        if let targetIdx = chapters.firstIndex(where: { $0.id == annotation.chapterID }) {
            jumpToChapter(targetIdx, startParagraph: annotation.paragraphIndex)
            app.showHUD("Đã nhảy tới \(annotation.chapterTitle) · Đoạn \(annotation.paragraphIndex + 1)")
        } else {
            jumpToChapter(chapterIndex, startParagraph: annotation.paragraphIndex)
        }
    }

    private func jumpToNovelBookmark(_ bookmark: ReaderBookmark) {
        let targetIdx = chapters.firstIndex(where: { $0.id == bookmark.chapterID }) ?? chapterIndex
        if targetIdx == chapterIndex && pageMode && !textKitPages.isEmpty {
            let clampedPage = min(max(bookmark.pageIndex, 0), textKitPages.count - 1)
            pageIndex = clampedPage
            paragraphIndex = textKitPages[clampedPage].startParagraphIndex
            persist()
            app.showHUD("Đã nhảy tới \(bookmark.resolvedLabel)")
            return
        }
        jumpToChapter(targetIdx, startParagraph: bookmark.paragraphIndex)
        if pageMode && !textKitPages.isEmpty {
            let clampedPage = min(max(bookmark.pageIndex, 0), textKitPages.count - 1)
            if bookmark.paragraphIndex == 0 && clampedPage > 0 {
                pageIndex = clampedPage
            }
        }
        app.showHUD("Đã nhảy tới \(bookmark.resolvedLabel)")
    }

    private static func deduplicatedPreservingOrder(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }

    @ViewBuilder
    private func badgedCountPill(_ count: Int, tint: Color, ink: Color) -> some View {
        if count > 0 {
            Text(count > 99 ? "99+" : "\(count)")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink)
                .padding(.horizontal, 4.5)
                .padding(.vertical, 1.5)
                .background(tint, in: Capsule())
                .offset(x: -2, y: 4)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func paragraphContextMenu(
        paragraph: String,
        chapIdx: Int,
        pIdx: Int,
        pageIdxForBookmark: Int,
        existingAnnotations: [ReaderAnnotation]
    ) -> some View {
        let chapID = chapters.indices.contains(chapIdx) ? chapters[chapIdx].id : item.id
        let chapTitle = chapters.indices.contains(chapIdx) ? chapters[chapIdx].title : item.title
        let store = ReaderAnnotationsStore.shared
        let isBookmarked = store.isPageBookmarked(
            workKey: readerWorkKey,
            chapterID: chapID,
            pageIndex: pageIdxForBookmark,
            paragraphIndex: pIdx
        )

        Button {
            HapticTap.success()
            store.addAnnotation(
                workKey: readerWorkKey,
                workTitle: item.title,
                chapterID: chapID,
                chapterTitle: chapTitle,
                paragraphIndex: pIdx,
                excerpt: paragraph,
                kind: .highlight,
                color: .amber
            )
            app.showHUD("Đã tô sáng đoạn \(pIdx + 1)")
        } label: {
            Label("Tô sáng (Highlight)", systemImage: "highlighter")
        }

        Button {
            HapticTap.success()
            store.addAnnotation(
                workKey: readerWorkKey,
                workTitle: item.title,
                chapterID: chapID,
                chapterTitle: chapTitle,
                paragraphIndex: pIdx,
                excerpt: paragraph,
                kind: .underline,
                color: .sky
            )
            app.showHUD("Đã gạch chân đoạn \(pIdx + 1)")
        } label: {
            Label("Gạch chân (Underline)", systemImage: "underline")
        }

        Button {
            HapticTap.light()
            activeDrawer = .annotationEditor(NovelAnnotationDraft(
                existing: nil,
                chapterID: chapID,
                chapterTitle: chapTitle,
                paragraphIndex: pIdx,
                excerpt: paragraph,
                initialKind: .note,
                initialColor: .amber
            ))
        } label: {
            Label("Thêm ghi chú (Note)", systemImage: "note.text.badge.plus")
        }

        if let existing = existingAnnotations.first {
            Button {
                HapticTap.light()
                activeDrawer = .annotationEditor(NovelAnnotationDraft(
                    existing: existing,
                    chapterID: chapID,
                    chapterTitle: chapTitle,
                    paragraphIndex: pIdx,
                    excerpt: existing.excerpt,
                    initialKind: existing.kind,
                    initialColor: existing.color
                ))
            } label: {
                Label("Sửa đánh dấu & màu…", systemImage: "paintbrush")
            }
        } else {
            Button {
                HapticTap.light()
                activeDrawer = .annotationEditor(NovelAnnotationDraft(
                    existing: nil,
                    chapterID: chapID,
                    chapterTitle: chapTitle,
                    paragraphIndex: pIdx,
                    excerpt: paragraph,
                    initialKind: .highlight,
                    initialColor: .amber
                ))
            } label: {
                Label("Chọn màu & kiểu đánh dấu…", systemImage: "paintpalette")
            }
        }

        Divider()

        Button {
            let added = store.togglePageBookmark(
                workKey: readerWorkKey,
                workTitle: item.title,
                chapterID: chapID,
                chapterTitle: chapTitle,
                pageIndex: pageIdxForBookmark,
                paragraphIndex: pIdx,
                previewText: paragraph
            )
            if added {
                HapticTap.success()
                app.showHUD("Đã đánh dấu Trang \(pageIdxForBookmark + 1) · Đoạn \(pIdx + 1)")
            } else {
                HapticTap.light()
                app.showHUD("Đã bỏ dấu trang đoạn \(pIdx + 1)")
            }
        } label: {
            Label(
                isBookmarked ? "Bỏ dấu trang đoạn này" : "Đánh dấu đoạn/trang này",
                systemImage: isBookmarked ? "bookmark.slash" : "bookmark.badge.plus"
            )
        }

        Button {
            HapticTap.light()
            UIPasteboard.general.string = paragraph
            app.showHUD("Đã sao chép đoạn văn")
        } label: {
            Label("Sao chép đoạn văn", systemImage: "doc.on.doc")
        }
    }

    private var scrollReader: some View {
        let activeIndices = loadedChapterIndices.isEmpty
            ? (chapters.indices.contains(chapterIndex) ? [chapterIndex] : [])
            : loadedChapterIndices

        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 18) {
                    Color.clear.frame(height: CGFloat(48 + verticalMargin))

                    // Top Previous Chapter pill when user started mid-book
                    if let firstIdx = activeIndices.first, firstIdx > 0, chapters.indices.contains(firstIdx - 1) {
                        let prevChapter = chapters[firstIdx - 1]
                        Button {
                            HapticTap.medium()
                            jumpToChapter(firstIdx - 1)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.up.circle.fill")
                                    .foregroundStyle(app.theme.filledAccentColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Chương trước")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(app.theme.hsbSecondaryInkColor)
                                    Text(prevChapter.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(effectiveInk)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text("Đọc")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(app.theme.filledAccentInkColor)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(app.theme.filledAccentColor, in: Capsule())
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(app.theme.elevatedSurfaceColor.opacity(0.65))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.8)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 8)
                    }

                    ForEach(activeIndices, id: \.self) { chapIdx in
                        if chapters.indices.contains(chapIdx) {
                            let chap = chapters[chapIdx]
                            let chapParagraphs = paragraphsForChapter(chapIdx)

                            // Editorial Chapter Header
                            VStack(alignment: .leading, spacing: 6) {
                                Text("CHƯƠNG \(chapIdx + 1) / \(chapters.count)")
                                    .font(.caption2.weight(.bold))
                                    .compatTracking(1.1)
                                    .foregroundStyle(app.theme.filledAccentColor)
                                Text(chap.title)
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(effectiveInk)
                                Rectangle()
                                    .fill(app.theme.filledAccentColor.opacity(0.45))
                                    .frame(width: 44, height: 2)
                                    .padding(.top, 4)
                            }
                            .padding(.top, chapIdx == activeIndices.first ? 4 : 18)
                            .padding(.bottom, 8)
                            .id("chapter-header-\(chapIdx)")
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                                    chromeVisible.toggle()
                                }
                            }

                            if chapParagraphs.isEmpty {
                                let isInflatingThis = (inflatingChapterID == chap.id) || (loadingRemoteNovel && chapIdx == chapterIndex)
                                if isInflatingThis {
                                    HStack(spacing: 10) {
                                        ProgressView().controlSize(.small)
                                        Text("Đang tải nội dung chương…")
                                            .font(.subheadline)
                                            .foregroundStyle(app.theme.hsbSecondaryInkColor)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 36)
                                } else if chapIdx == chapterIndex, let err = remoteChapterError {
                                    remoteChapterErrorView(message: err)
                                        .padding(.vertical, 24)
                                } else {
                                    VStack(spacing: 10) {
                                        Text("Chưa tải được nội dung Chương \(chapIdx + 1).")
                                            .font(.subheadline)
                                            .foregroundStyle(app.theme.hsbSecondaryInkColor)
                                        Button {
                                            HapticTap.light()
                                            chapterIndex = chapIdx
                                            remoteChapterError = nil
                                            inflateLazyChapterIfNeeded(index: chapIdx)
                                        } label: {
                                            Label("Tải lại Chương \(chapIdx + 1)", systemImage: "arrow.clockwise")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(app.theme.filledAccentInkColor)
                                                .padding(.horizontal, 16)
                                                .frame(minHeight: 40)
                                                .background(app.theme.filledAccentColor, in: app.theme.pillShape())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 28)
                                }
                            } else {
                                ForEach(Array(chapParagraphs.enumerated()), id: \.offset) { pIdx, paragraph in
                                    renderNovelParagraph(
                                        paragraph,
                                        chapIdx: chapIdx,
                                        pIdx: pIdx,
                                        totalParagraphs: chapParagraphs.count
                                    )
                                }

                                // Wattpad-Style Inter-Chapter Transition Divider (only shown once this chapter has actual content)
                                wattpadChapterDivider(after: chapIdx)
                            }
                        }
                    }

                    Color.clear.frame(height: CGFloat(76 + verticalMargin))
                }
                .padding(.horizontal, CGFloat(horizontalMargin))
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .background(
                    MeineContinuousAutoScrollBridge(
                        isActive: autoScroll && !pageMode && !loadingRemoteNovel,
                        pointsPerSecond: autoScrollSpeed,
                        reduceMotion: reduceMotion,
                        canStopAtEnd: ((activeIndices.last ?? chapterIndex) + 1 >= chapters.count) && !appendingNextChapter
                    ) {
                        autoScroll = false
                        app.showHUD("Đã cuộn đến cuối chương")
                    }
                    .frame(width: 0, height: 0)
                )
            }
            .compatOnScrollOffsetBucket(divisor: 16.0) { bucket in
                scrollBox.y = CGFloat(bucket) * 16
            }
            .compatOnChange(of: pendingScrollAnchor, initial: true) { _, target in
                guard let target else { return }
                let isTTSFollow = pendingScrollIsTTSFollow
                pendingScrollIsTTSFollow = false
                suppressTrackingUntil = Date().addingTimeInterval(0.45)

                let targetID: String
                let resolvedAnchor: UnitPoint
                if isTTSFollow {
                    targetID = target.domID
                    let viewportH = max(480.0, Double(readerViewportSize.height))
                    let colW = max(240.0, min(720.0, Double(readerViewportSize.width)))
                    let chapParas = paragraphsForChapter(target.chapterIndex)
                    let charCount = chapParas.indices.contains(target.paragraphIndex)
                        ? chapParas[target.paragraphIndex].count
                        : 80
                    let charsPerLine = max(16.0, floor(colW / (fontScale * 0.52)))
                    let estLines = ceil(Double(max(1, charCount)) / charsPerLine)
                    let estHeight = estLines * (fontScale * 1.24 + lineSpacing) + 16.0
                    let topInset = chromeVisible ? (96.0 + verticalMargin) : (8.0 + verticalMargin)
                    let bottomInset = chromeVisible ? (84.0 + verticalMargin) : (8.0 + verticalMargin)
                    let usableH = max(160.0, viewportH - topInset - bottomInset)
                    let anchorY: Double
                    if estHeight <= usableH * 0.62 {
                        anchorY = 0.44
                    } else if estHeight < viewportH - topInset - 16.0 {
                        anchorY = min(0.44, max(0.14, topInset / max(1.0, viewportH - estHeight)))
                    } else {
                        anchorY = min(0.20, topInset / viewportH)
                    }
                    resolvedAnchor = UnitPoint(x: 0.5, y: anchorY)
                } else if target.paragraphIndex == 0 {
                    targetID = "chapter-header-\(target.chapterIndex)"
                    resolvedAnchor = UnitPoint(x: 0.5, y: chromeVisible ? 0.14 : 0.04)
                } else {
                    targetID = target.domID
                    resolvedAnchor = UnitPoint(x: 0.5, y: chromeVisible ? 0.16 : 0.06)
                }

                withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeInOut(duration: 0.24)) {
                    proxy.scrollTo(targetID, anchor: resolvedAnchor)
                }
                pendingScrollAnchor = nil
            }
        }
    }

    @ViewBuilder
    private func renderNovelParagraph(
        _ paragraph: String,
        chapIdx: Int,
        pIdx: Int,
        totalParagraphs: Int
    ) -> some View {
        let anchor = NovelParagraphAnchor(chapterIndex: chapIdx, paragraphIndex: pIdx)
        let isSpeakingNow = ttsDriver.isSpeaking
            && ttsDriver.activeChapterIndex == chapIdx
            && ttsDriver.activeParagraph == pIdx
        let chapID = chapters.indices.contains(chapIdx) ? chapters[chapIdx].id : item.id
        let matchingAnnotations = paragraph.hasPrefix("[MEINE_IMG]")
            ? []
            : ReaderAnnotationsStore.shared.annotations(for: readerWorkKey, chapterID: chapID, paragraphIndex: pIdx)
        let scrollBookmarkPageIdx = (chapIdx == chapterIndex && !textKitPages.isEmpty)
            ? CharacterAnchorLock.pageIndex(forParagraph: pIdx, in: textKitPages)
            : 0
        Group {
            if paragraph.hasPrefix("[MEINE_IMG]") {
                let imgURL = String(paragraph.dropFirst("[MEINE_IMG]".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                CachedCoverImage(
                    urlString: imgURL,
                    fallbackSymbol: "photo",
                    contentMode: .fit,
                    maxPixelSize: 1200
                )
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
            } else {
                Group {
                    if matchingAnnotations.isEmpty {
                        Text(paragraph)
                    } else {
                        Text(ReaderAnnotationsStore.attributedParagraph(paragraph, annotations: matchingAnnotations))
                    }
                }
                .font(effectiveFont)
                .lineSpacing(lineSpacing)
                .foregroundStyle(effectiveInk)
                .opacity(paragraphOpacities[anchor] ?? 1.0)
                .padding(.horizontal, isSpeakingNow ? 10 : 0)
                .padding(.vertical, isSpeakingNow ? 6 : 0)
                .background(
                    isSpeakingNow ? app.theme.filledAccentColor.opacity(0.16) : Color.clear,
                    in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .contextMenu {
                    paragraphContextMenu(
                        paragraph: paragraph,
                        chapIdx: chapIdx,
                        pIdx: pIdx,
                        pageIdxForBookmark: scrollBookmarkPageIdx,
                        existingAnnotations: matchingAnnotations
                    )
                }
            }
        }
        .id(anchor.domID)
        .contentShape(Rectangle())
        .onTapGesture {
            chapterIndex = chapIdx
            paragraphIndex = pIdx
            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                chromeVisible.toggle()
            }
        }
        .onAppear {
            handleParagraphAppear(anchor: anchor, chapterTotalParagraphs: totalParagraphs)
        }
        .onDisappear {
            scrollBox.visibleAnchors.remove(anchor)
        }
    }

    private func wattpadChapterDivider(after chapIdx: Int) -> some View {
        let nextIdx = chapIdx + 1
        let hasNext = chapters.indices.contains(nextIdx)
        let nextLoaded = loadedChapterIndices.contains(nextIdx)

        return VStack(spacing: 12) {
            HStack(spacing: 10) {
                Rectangle().fill(app.theme.hairlineBorderColor).frame(height: 0.7)
                Image(systemName: "diamond.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(app.theme.filledAccentColor.opacity(0.75))
                Rectangle().fill(app.theme.hairlineBorderColor).frame(height: 0.7)
            }
            .padding(.horizontal, 24)

            Text("Hết Chương \(chapIdx + 1)")
                .font(.caption.weight(.bold))
                .foregroundStyle(app.theme.hsbSecondaryInkColor)

            if hasNext {
                Text(chapters[nextIdx].title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(effectiveInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                if nextLoaded {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down")
                        Text("Cuộn tiếp để đọc chương sau")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                } else if appendingNextChapter {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Đang nạp chương tiếp theo…")
                            .font(.caption)
                            .foregroundStyle(app.theme.hsbSecondaryInkColor)
                    }
                } else {
                    Button {
                        HapticTap.light()
                        requestedAppendChapterIndices.remove(nextIdx)
                        Task { await appendNextChapterIfNeeded() }
                    } label: {
                        Label("Tải ngay chương tiếp", systemImage: "arrow.down.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(app.theme.filledAccentColor, in: app.theme.pillShape())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("Bạn đã đọc đến chương cuối cùng (\(chapters.count) chương)")
                    .font(.caption)
                    .foregroundStyle(app.theme.hsbSecondaryInkColor)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(app.theme.elevatedSurfaceColor.opacity(0.55))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75)
                )
        )
        .padding(.vertical, 14)
        .onAppear {
            let currentHasContent = !paragraphsForChapter(chapIdx).isEmpty
            if currentHasContent && hasNext && !nextLoaded && !appendingNextChapter && !requestedAppendChapterIndices.contains(nextIdx) {
                requestedAppendChapterIndices.insert(nextIdx)
                Task { await appendNextChapterIfNeeded() }
            }
        }
    }

    private func handleParagraphAppear(anchor: NovelParagraphAnchor, chapterTotalParagraphs: Int) {
        scrollBox.visibleAnchors.insert(anchor)
        if Date() >= suppressTrackingUntil {
            if let topmost = scrollBox.visibleAnchors.min() {
                let earlierChapterStillInflating = inflatingChapterID != nil
                    && loadedChapterIndices.contains(where: { idx in
                        idx < topmost.chapterIndex
                            && chapters.indices.contains(idx)
                            && chapters[idx].id == inflatingChapterID
                    })
                if !earlierChapterStillInflating && chapterIndex != topmost.chapterIndex {
                    chapterIndex = topmost.chapterIndex
                }
                if !earlierChapterStillInflating && positionTracker.paragraphIndex != topmost.paragraphIndex {
                    positionTracker.paragraphIndex = topmost.paragraphIndex
                    let now = Date()
                    if didRestore && now.timeIntervalSince(scrollBox.lastPersistAt) >= 4.0 {
                        scrollBox.lastPersistAt = now
                        persist()
                    }
                }
            }
        }
        // Automatically append Chapter N+1 seamlessly when approaching the last 3 paragraphs of the last loaded chapter!
        if let lastLoaded = loadedChapterIndices.last,
           chapterTotalParagraphs > 0,
           anchor.chapterIndex == lastLoaded,
           anchor.paragraphIndex >= max(0, chapterTotalParagraphs - 3),
           lastLoaded + 1 < chapters.count,
           !appendingNextChapter,
           !requestedAppendChapterIndices.contains(lastLoaded + 1) {
            requestedAppendChapterIndices.insert(lastLoaded + 1)
            Task { await appendNextChapterIfNeeded() }
        }
    }

    private func jumpToChapter(_ targetIndex: Int, startParagraph: Int = 0) {
        guard chapters.indices.contains(targetIndex) else { return }
        persist()
        if inflatingChapterID != nil && inflatingChapterID != chapters[targetIndex].id {
            cancelActiveInflation()
        }
        remoteChapterError = nil
        requestedAppendChapterIndices.removeAll()
        let needsRemoteInflation = bodies.indices.contains(targetIndex)
            && bodies[targetIndex].isEmpty
            && (chapters[targetIndex].archiveEntryPath?.isEmpty == false)
        pendingRestoredParagraphIndex = (startParagraph > 0 && needsRemoteInflation) ? startParagraph : nil
        inflateLazyChapterIfNeeded(index: targetIndex)
        let clampedP = max(0, min(startParagraph, max(paragraphsForChapter(targetIndex).count - 1, 0)))
        suppressTrackingUntil = Date().addingTimeInterval(0.50)
        scrollBox.visibleAnchors.removeAll()
        chapterIndex = targetIndex
        paragraphIndex = clampedP
        pageIndex = 0
        loadedChapterIndices = [targetIndex]
        if pageMode {
            rebuildTextKitPages(anchorParagraph: clampedP)
        } else {
            pendingScrollIsTTSFollow = false
            pendingScrollAnchor = NovelParagraphAnchor(chapterIndex: targetIndex, paragraphIndex: clampedP)
        }
        persist()
    }

    private var pageReader: some View {
        let pages = textKitPages.isEmpty
            ? paragraphs.enumerated().map {
                TextKitPage(
                    text: $0.element,
                    startParagraphIndex: $0.offset,
                    startCharOffset: 0,
                    paragraphSlices: [NovelPageParagraphSlice(paragraphIndex: $0.offset, text: $0.element)]
                )
            }
            : textKitPages
        let chapID = currentChapterID
        return TabView(selection: Binding(
            get: { min(max(pageIndex, 0), max(pages.count - 1, 0)) },
            set: { nextPage in
                let clamped = min(max(nextPage, 0), max(pages.count - 1, 0))
                pageIndex = clamped
                if pages.indices.contains(clamped) {
                    paragraphIndex = pages[clamped].startParagraphIndex
                }
            }
        )) {
            ForEach(Array(pages.enumerated()), id: \.offset) { idx, page in
                let anchor = NovelParagraphAnchor(chapterIndex: chapterIndex, paragraphIndex: page.startParagraphIndex)
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        Color.clear.frame(height: CGFloat(50 + verticalMargin))
                        if idx == 0, chapters.indices.contains(chapterIndex) {
                            Text(chapters[chapterIndex].title)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(effectiveInk)
                        }
                        if !page.paragraphSlices.isEmpty {
                            ForEach(Array(page.paragraphSlices.enumerated()), id: \.offset) { _, slice in
                                let sliceAnchor = NovelParagraphAnchor(chapterIndex: chapterIndex, paragraphIndex: slice.paragraphIndex)
                                let isSpeakingNow = ttsDriver.isSpeaking
                                    && ttsDriver.activeChapterIndex == chapterIndex
                                    && ttsDriver.activeParagraph == slice.paragraphIndex
                                let matchingAnnotations = slice.text.hasPrefix("[MEINE_IMG]")
                                    ? []
                                    : ReaderAnnotationsStore.shared.annotations(
                                        for: readerWorkKey,
                                        chapterID: chapID,
                                        paragraphIndex: slice.paragraphIndex
                                    )
                                if slice.text.hasPrefix("[MEINE_IMG]") {
                                    let imgURL = String(slice.text.dropFirst("[MEINE_IMG]".count))
                                        .trimmingCharacters(in: .whitespacesAndNewlines)
                                    CachedCoverImage(
                                        urlString: imgURL,
                                        fallbackSymbol: "photo",
                                        contentMode: .fit,
                                        maxPixelSize: 1200
                                    )
                                    .frame(maxWidth: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                } else {
                                    Group {
                                        if matchingAnnotations.isEmpty {
                                            Text(slice.text)
                                        } else {
                                            Text(ReaderAnnotationsStore.attributedParagraph(slice.text, annotations: matchingAnnotations))
                                        }
                                    }
                                    .font(effectiveFont)
                                    .lineSpacing(lineSpacing)
                                    .foregroundStyle(effectiveInk)
                                    .opacity(paragraphOpacities[sliceAnchor] ?? 1.0)
                                    .padding(.horizontal, isSpeakingNow ? 10 : 0)
                                    .padding(.vertical, isSpeakingNow ? 6 : 0)
                                    .background(
                                        isSpeakingNow ? app.theme.filledAccentColor.opacity(0.16) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    )
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contextMenu {
                                        paragraphContextMenu(
                                            paragraph: slice.text,
                                            chapIdx: chapterIndex,
                                            pIdx: slice.paragraphIndex,
                                            pageIdxForBookmark: idx,
                                            existingAnnotations: matchingAnnotations
                                        )
                                    }
                                }
                            }
                        } else {
                            let isSpeakingNow = ttsDriver.isSpeaking
                                && ttsDriver.activeChapterIndex == chapterIndex
                                && ttsDriver.activeParagraph == page.startParagraphIndex
                            let matchingAnnotations = ReaderAnnotationsStore.shared.annotations(
                                for: readerWorkKey,
                                chapterID: chapID,
                                paragraphIndex: page.startParagraphIndex
                            )
                            Group {
                                if matchingAnnotations.isEmpty {
                                    Text(page.text)
                                } else {
                                    Text(ReaderAnnotationsStore.attributedParagraph(page.text, annotations: matchingAnnotations))
                                }
                            }
                            .font(effectiveFont)
                            .lineSpacing(lineSpacing)
                            .foregroundStyle(effectiveInk)
                            .opacity(paragraphOpacities[anchor] ?? 1.0)
                            .padding(.horizontal, isSpeakingNow ? 10 : 0)
                            .padding(.vertical, isSpeakingNow ? 6 : 0)
                            .background(
                                isSpeakingNow ? app.theme.filledAccentColor.opacity(0.16) : Color.clear,
                                in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contextMenu {
                                paragraphContextMenu(
                                    paragraph: page.text,
                                    chapIdx: chapterIndex,
                                    pIdx: page.startParagraphIndex,
                                    pageIdxForBookmark: idx,
                                    existingAnnotations: matchingAnnotations
                                )
                            }
                        }
                        HStack {
                            Spacer()
                            Text("Trang \(idx + 1)/\(pages.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(app.theme.hsbSecondaryInkColor)
                        }
                        .padding(.top, 8)
                        Color.clear.frame(height: CGFloat(54 + verticalMargin))
                    }
                    .padding(.horizontal, CGFloat(horizontalMargin))
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) { chromeVisible.toggle() }
                }
                .tag(idx)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }

    // MARK: - Drawer 1: Virtualized Centered Volume -> Chapter TOC (O(1) UICollectionView Jump)

    private var chapterDrawer: some View {
        let volumes = HeuristicChapterSplitter.groupVolumes(chapters)
        let indexByID: [String: Int] = Dictionary(
            chapters.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        let activeChapterID: String? = chapters.indices.contains(chapterIndex) ? chapters[chapterIndex].id : nil
        let trimmedQuery = chapterSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let annotationStore = ReaderAnnotationsStore.shared
        let workAnnotationsCount = annotationStore.annotations(for: readerWorkKey).count
        let workBookmarksCount = annotationStore.bookmarks(for: readerWorkKey).count

        return DrawerListChrome {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(chapterIndex + 1) / \(chapters.count) chương")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)

                HStack(spacing: 8) {
                    Button {
                        HapticTap.light()
                        activeDrawer = .annotations
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "highlighter")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                            Text("Tô sáng & Ghi chú")
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            if workAnnotationsCount > 0 {
                                Text("\(workAnnotationsCount)")
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .foregroundStyle(app.theme.filledAccentInkColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(app.theme.filledAccentColor, in: Capsule())
                            }
                        }
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        HapticTap.light()
                        activeDrawer = .bookmarks
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bookmark.circle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                            Text("Dấu trang")
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            if workBookmarksCount > 0 {
                                Text("\(workBookmarksCount)")
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .foregroundStyle(app.theme.filledAccentInkColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(app.theme.filledAccentColor, in: Capsule())
                            }
                        }
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)

                if chapters.count > 12 {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        TextField("Tìm chương…", text: $chapterSearchQuery)
                            .textFieldStyle(.plain)
                            .font(.subheadline)
                        if !chapterSearchQuery.isEmpty {
                            Button {
                                chapterSearchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, chapterSearchQuery.isEmpty ? 14 : 2)
                    .frame(minHeight: 44)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75)
                    )
                    .padding(.horizontal, 20)
                }
            }
            .padding(.bottom, 8)
        } content: {
            ScrollViewReader { proxy in
                List {
                    ForEach(volumes) { volume in
                        let filteredChapters = trimmedQuery.isEmpty
                            ? volume.chapters
                            : volume.chapters.filter { ch in
                                let idx = indexByID[ch.id] ?? 0
                                return ch.title.localizedCaseInsensitiveContains(trimmedQuery)
                                    || "\(idx + 1)".contains(trimmedQuery)
                            }
                        if !filteredChapters.isEmpty {
                            if volumes.count > 1 || volume.title != "Mục lục chính" {
                                Section {
                                    ForEach(filteredChapters) { chapter in
                                        novelChapterRow(chapter: chapter, idx: indexByID[chapter.id] ?? 0)
                                    }
                                } header: {
                                    Text(volume.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                        .textCase(nil)
                                }
                            } else {
                                ForEach(filteredChapters) { chapter in
                                    novelChapterRow(chapter: chapter, idx: indexByID[chapter.id] ?? 0)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .compatScrollContentBackground(.hidden)
                .meineCenterActiveItem(
                    proxy: proxy,
                    id: trimmedQuery.isEmpty ? activeChapterID : nil,
                    totalCount: chapters.count,
                    trigger: "\(activeChapterID ?? "")-\(trimmedQuery.isEmpty)",
                    reduceMotion: reduceMotion
                )
            }
        }
    }

    @ViewBuilder
    private func novelChapterRow(chapter: TextChapter, idx: Int) -> some View {
        let isCurrent = idx == chapterIndex
        let cached = app.translatedChapterIDs.contains(chapter.id)
        Button {
            HapticTap.light()
            activeDrawer = nil
            jumpToChapter(idx)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isCurrent ? "checkmark" : "circle")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isCurrent ? app.theme.filledAccentColor : .secondary)
                    .frame(width: 18)
                Text(chapter.title)
                    .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? app.theme.filledAccentColor : .primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if cached {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.caption)
                        .foregroundStyle(app.theme.filledAccentColor)
                        .accessibilityLabel("Đã dịch offline")
                }
            }
            .frame(height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 2, trailing: 20))
        .listRowBackground(
            isCurrent
                ? app.theme.filledAccentColor.opacity(0.14)
                : Color.clear
        )
        .id(chapter.id)
    }

    // MARK: - Drawer 2: Display, 12-Color HSB Matrix, Custom Fonts & Auto-Scroll

    private var displayDrawer: some View {
        @CompatBindable var theme = app.theme
        return VStack(alignment: .leading, spacing: 20) {
            Text("Hiển thị & Màu nền")
                .font(.headline)

            HSBColorMatrixView(color: $theme.background) {
                app.persistSoon()
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Cỡ chữ")
                    Spacer()
                    Text("\(Int(fontScale)) pt").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $fontScale, in: 14...30, step: 1)
                    .tint(app.theme.filledAccentColor)
                    .accessibilityLabel("Cỡ chữ")

                HStack {
                    Text("Giãn dòng")
                    Spacer()
                    Stepper("\(Int(lineSpacing)) pt", value: $lineSpacing, in: 2...22, step: 1)
                        .labelsHidden()
                    Text("\(Int(lineSpacing))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }

                HStack {
                    Text("Lề ngang")
                    Spacer()
                    Text("\(Int(horizontalMargin)) pt").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $horizontalMargin, in: 8...56, step: 2)
                    .tint(app.theme.filledAccentColor)
                    .accessibilityLabel("Lề ngang")

                HStack {
                    Text("Lề dọc")
                    Spacer()
                    Text("\(Int(verticalMargin)) pt").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $verticalMargin, in: 8...64, step: 2)
                    .tint(app.theme.filledAccentColor)
                    .accessibilityLabel("Lề dọc")

                Toggle("Màu chữ tùy chỉnh", isOn: $useCustomTextColor)
                    .tint(app.theme.filledAccentColor)
                if useCustomTextColor {
                    ColorPicker("Chọn màu chữ", selection: $customTextColor, supportsOpacity: false)
                }
                HStack {
                    Text("Độ đậm chữ")
                    Spacer()
                    Text("\(Int(textOpacity * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $textOpacity, in: 0.45...1.0)
                    .tint(app.theme.filledAccentColor)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Phông chữ")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        HapticTap.light()
                        showFontPicker = true
                    } label: {
                        Label("Thêm font", systemImage: "plus.circle")
                    }
                    .buttonStyle(MeineButtonStyle(.subtle, fullWidth: false, compact: true))
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        fontChip(id: "system-serif", title: "Serif", vnOK: true)
                        fontChip(id: "system-sans", title: "SF Pro", vnOK: true)
                        fontChip(id: "Georgia", title: "Georgia", vnOK: true)
                        fontChip(id: "Palatino", title: "Palatino", vnOK: true)
                        ForEach(app.customFonts) { record in
                            fontChip(id: record.postScriptName, title: record.displayName, vnOK: record.supportsVietnamese)
                        }
                    }
                }
            }

            Divider()

            Toggle(pageMode ? "Chế độ lật trang" : "Chế độ cuộn dọc", isOn: $pageMode)
                .tint(app.theme.filledAccentColor)

            if !pageMode {
                Toggle("Tự động cuộn", isOn: $autoScroll)
                    .tint(app.theme.filledAccentColor)
                if autoScroll {
                    HStack {
                        Text("Tốc độ cuộn")
                        Spacer()
                        Text("\(Int(autoScrollSpeed)) pt/s").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Slider(value: $autoScrollSpeed, in: 12...140, step: 4)
                        .tint(app.theme.filledAccentColor)
                }
            }
        }
        .sheet(isPresented: $showFontPicker) {
            DocumentPicker(contentTypes: [.font, .data, .item]) { url in
                importCustomFont(url)
            }
        }
    }

    private func fontChip(id: String, title: String, vnOK: Bool) -> some View {
        let selected = app.theme.customFontName == id
        return Button {
            HapticTap.selection()
            app.theme.customFontName = id
            app.persistSoon()
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.caption.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? app.theme.chipSelectedInk : app.theme.chipUnselectedInk)
                    .lineLimit(1)
                Image(systemName: vnOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(vnOK ? (selected ? app.theme.chipSelectedInk : app.theme.filledAccentColor) : app.theme.warningColor)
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
        .accessibilityLabel("\(title), \(vnOK ? "hỗ trợ tiếng Việt đầy đủ" : "thiếu một số dấu tiếng Việt")")
    }

    // MARK: - Drawer 3: Non-AI & 4-Layer AI Translation

    private var translateDrawer: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Dịch thay thế tại chỗ")
                .font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(NovelTranslateEngine.allCases) { mode in
                        MeineChoiceChip(
                            title: mode.shortTitle,
                            isSelected: translateMode == mode
                        ) {
                            translateMode = mode
                        }
                    }
                }
            }

            // Single chapter / Continue / All
            HStack(spacing: 10) {
                translateActionButton(symbol: "character.book.closed", title: "Dịch chương") {
                    translateCurrentChapter()
                }
                translateActionButton(symbol: "arrow.forward.circle", title: "Dịch tiếp") {
                    continueRemaining()
                }
                translateActionButton(symbol: "square.stack.3d.up", title: "Dịch tất cả") {
                    translateAll()
                }
            }
            .disabled(isTranslating)

            // Batch translate 5 / 10 / 15 chapters from current chapter
            VStack(alignment: .leading, spacing: 8) {
                Text("Dịch hàng loạt từ chương hiện tại")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach([5, 10, 15], id: \.self) { count in
                        let avail = max(0, chapters.count - chapterIndex)
                        let actual = min(count, avail)
                        Button {
                            HapticTap.medium()
                            translateNextChapters(count: count)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "bolt.horizontal.circle")
                                    .font(.caption.weight(.semibold))
                                Text("\(count) tập")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(app.theme.filledAccentColor)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(
                                app.theme.chipUnselectedFill,
                                in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    .strokeBorder(app.theme.chipBorderColor, lineWidth: 0.75)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isTranslating || actual == 0)
                    }
                }
            }

            // 1-tap send current chapter to background Ổ dịch thuật (translate while reading/watching elsewhere)
            Button {
                HapticTap.medium()
                TranslationHubManager.shared.registerGatewayConfigProvider { app.aiConfig }
                let units = paragraphs.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                let enginePref: TranslationHubEnginePreference = (translateMode == .quickTrans) ? .quickTransPure : .activeAI
                TranslationHubManager.shared.enqueueJob(
                    kind: .novel,
                    title: item.title,
                    subtitle: currentChapterTitle,
                    units: units.isEmpty ? [item.title] : units,
                    sourceID: sourceID,
                    itemID: item.id,
                    engine: enginePref
                )
                app.showHUD("Đã gửi vào Ổ dịch thuật chạy nền")
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "character.bubble.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Đẩy sang Ổ dịch thuật chạy nền")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Vừa dịch chương này vừa xem phim hoặc đọc truyện khác")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(app.theme.chipBorderColor, lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)
            .disabled(paragraphs.isEmpty)

            if isTranslating {
                if let batchProgressText {
                    Text(batchProgressText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                        .monospacedDigit()
                }
                Button(role: .destructive) {
                    batchTask?.cancel()
                    batchTask = nil
                    isTranslating = false
                    batchProgressText = nil
                    app.activeBackgroundStatus = nil
                } label: {
                    Label("Dừng dịch hàng loạt", systemImage: "stop.circle")
                }
                .buttonStyle(MeineButtonStyle(.destructive))
            }

            if translateMode == .quickTrans {
                Divider()
                quickTransSettingsSection
            }

            if translateMode == .aiGateway || (translateMode == .quickTrans && qtMode.usesAI) {
                Divider()
                let textProviders = app.textCapableAIProviders
                if !textProviders.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("AI dịch")
                            .font(.subheadline.weight(.semibold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(textProviders) { prov in
                                    let on = app.activeAIProviderID == prov.id
                                    MeineChoiceChip(
                                        title: prov.label,
                                        systemImage: prov.vendor.symbol,
                                        isSelected: on
                                    ) {
                                        app.selectActiveAIProvider(prov.id)
                                    }
                                }
                            }
                        }
                        if let activeProv = textProviders.first(where: { $0.id == app.activeAIProviderID }) ?? textProviders.first {
                            let uniqueTextModels = Self.deduplicatedPreservingOrder(activeProv.textModels)
                            if uniqueTextModels.count > 1 {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(uniqueTextModels, id: \.self) { modelID in
                                            MeineChoiceChip(
                                                title: modelID,
                                                isSelected: activeProv.effectiveTextModel == modelID
                                            ) {
                                                var updated = activeProv
                                                updated.selectedModel = modelID
                                                app.upsertAIProvider(updated, setActiveIfFirst: false)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Thể loại & Xưng hô")
                        .font(.subheadline.weight(.semibold))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(app.presets) { preset in
                                let active = app.context(for: item.id).genrePrompt == preset.genrePrompt && !preset.genrePrompt.isEmpty
                                Button {
                                    HapticTap.selection()
                                    applyPreset(preset)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: preset.symbol)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                                        Text(preset.name)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.chipUnselectedInk)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(
                                        active ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                        in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                            .strokeBorder(active ? Color.clear : app.theme.chipBorderColor, lineWidth: 0.75)
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(active ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    CompatMultilineTextField("Quy tắc xưng hô…", text: $pronounRulesDraft)
                        .compatLineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .compatOnChange(of: pronounRulesDraft) { _, _ in savePrompts() }

                    CompatMultilineTextField("Chỉ thị riêng…", text: $customPromptDraft)
                        .compatLineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .compatOnChange(of: customPromptDraft) { _, _ in savePrompts() }

                    HStack(spacing: 8) {
                        TextField("Tên mẫu mới…", text: $newPresetName)
                            .textFieldStyle(.roundedBorder)
                        Button("Lưu mẫu") { saveAsGlobalPreset() }
                            .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                            .disabled(newPresetName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Tự quét & nhớ ngữ cảnh truyện AI", isOn: Binding(
                        get: { app.novelReaderDefaults.autoStoryContextMemory },
                        set: {
                            app.novelReaderDefaults.autoStoryContextMemory = $0
                            app.persistSoon()
                        }
                    ))
                    .tint(app.theme.filledAccentColor)

                    HStack {
                        Text("Bối cảnh truyện")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button {
                            HapticTap.light()
                            summarizeCurrentChapterWithAI()
                        } label: {
                            HStack(spacing: 5) {
                                if isSummarizingChapter {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "sparkles")
                                        .font(.caption.weight(.semibold))
                                }
                                Text("Tóm tắt chương AI")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                        .disabled(isSummarizingChapter || chapters.isEmpty)
                    }
                    CompatMultilineTextField("Tóm tắt cốt truyện, quan hệ nhân vật…", text: $storySynopsisDraft)
                        .compatLineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .compatOnChange(of: storySynopsisDraft) { _, _ in savePrompts() }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Từ cần tránh")
                        .font(.subheadline.weight(.semibold))
                    CompatMultilineTextField("Ngăn cách bởi dấu phẩy…", text: $negativeDraft)
                        .compatLineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .compatOnChange(of: negativeDraft) { _, _ in savePrompts() }
                }
            }

            if translateMode == .aiGateway || translateMode == .quickTrans {
                Divider()
                glossarySection
            }
        }
        .onAppear {
            let ctx = app.context(for: item.id)
            pronounRulesDraft = ctx.pronounRules
            storySynopsisDraft = ctx.storySynopsis
            customPromptDraft = ctx.customPrompt
            negativeDraft = ctx.negative.joined(separator: ", ")
            qtProvider = QuickTransEngine.shared.preferredProvider
            qtCustomURL = QuickTransEngine.shared.customEndpointURL
        }
    }

    private var glossarySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Bảng tên & Xưng hô")
                .font(.subheadline.weight(.semibold))

            HStack(spacing: 6) {
                TextField("Tên gốc", text: $glossaryOriginal)
                    .textFieldStyle(.roundedBorder)
                TextField("Tên dịch", text: $glossaryTranslated)
                    .textFieldStyle(.roundedBorder)
                TextField("Ngôi xưng", text: $glossaryPronoun)
                    .textFieldStyle(.roundedBorder)
            }
            Button {
                HapticTap.light()
                addGlossaryEntry()
            } label: {
                Label("Thêm nhân vật", systemImage: "plus")
            }
            .buttonStyle(MeineButtonStyle(.secondary))

            let entries = app.context(for: item.id).allGlossaryEntries
            ForEach(entries) { entry in
                HStack {
                    Text(entry.original).font(.footnote.weight(.semibold))
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                    Text(entry.translated).font(.footnote)
                    if !entry.pronoun.isEmpty {
                        Text("· \(entry.pronoun)")
                            .font(.caption)
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        removeGlossary(entry)
                    } label: {
                        Image(systemName: "trash")
                            .font(.subheadline)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Xóa nhân vật \(entry.original)")
                }
            }
        }
    }

    private var quickTransSettingsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Chế độ QuickTrans")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(qtMode.badgeLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(QuickTransMode.allCases) { m in
                        MeineChoiceChip(
                            title: m.shortTitle,
                            isSelected: qtMode == m
                        ) {
                            qtMode = m
                        }
                    }
                }
            }

            if qtMode == .aiFreedom {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Mức độ AI chỉnh sửa trên nền QT")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(qtFreedomPercent)%")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { Double(qtFreedomPercent) },
                            set: { qtFreedomPercent = Int(($0 / 5.0).rounded()) * 5 }
                        ),
                        in: 0...100,
                        step: 5
                    )
                    .tint(app.theme.filledAccentColor)

                    HStack(spacing: 8) {
                        ForEach([0, 20, 50, 80, 100], id: \.self) { pct in
                            MeineChoiceChip(
                                title: "\(pct)%",
                                isSelected: qtFreedomPercent == pct
                            ) {
                                qtFreedomPercent = pct
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Máy chủ QuickTrans online")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(QuickTransProvider.allCases) { p in
                            MeineChoiceChip(
                                title: p.shortTitle,
                                isSelected: qtProvider == p
                            ) {
                                qtProvider = p
                                QuickTransEngine.shared.preferredProvider = p
                            }
                        }
                    }
                }

                if qtProvider == .custom {
                    TextField("https://example.com/translate", text: $qtCustomURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .textFieldStyle(.roundedBorder)
                        .compatOnChange(of: qtCustomURL) { _, newVal in
                            QuickTransEngine.shared.customEndpointURL = newVal
                        }
                }

                Text(
                    qtDictStats.hasImportedFiles
                        ? "Online · tự đổi Phồn → Giản · ưu tiên Names riêng đã nạp"
                        : "Online · tự đổi Phồn → Giản · không lưu từ điển nặng máy"
                )
                .font(.caption2)
                .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Button {
                        HapticTap.light()
                        showQTDictImporter = true
                    } label: {
                        Label("Nạp Names riêng (.txt / .zip)", systemImage: "folder.badge.plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(
                                app.theme.chipUnselectedFill,
                                in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    .strokeBorder(app.theme.chipBorderColor, lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(.plain)

                    if qtDictStats.hasImportedFiles {
                        Button("Xóa file", role: .destructive) {
                            HapticTap.light()
                            QuickTransEngine.shared.resetImportedDictionaries()
                            qtDictStats = QuickTransEngine.shared.stats()
                            app.showHUD("Đã xóa tệp Names/QT đã nạp")
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 38)
                        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .sheet(isPresented: $showQTDictImporter) {
            DocumentPicker(contentTypes: [.plainText, .zip, .data, .item]) { url in
                do {
                    let msg = try QuickTransEngine.shared.importDictionary(from: url)
                    qtDictStats = QuickTransEngine.shared.stats()
                    app.showHUD(msg)
                } catch {
                    app.showError("Không nạp được tệp QT: \(error.localizedDescription)")
                }
            }
        }
    }

    private func translateActionButton(symbol: String, title: String, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.light()
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(app.theme.filledAccentColor)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(app.theme.chipUnselectedInk)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                    .strokeBorder(app.theme.chipBorderColor, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    // MARK: - Drawer 4: AI & iOS Voice TTS, Procedural White Noise & Phonetic Middleware

    private var ttsDrawer: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Giọng đọc & Âm nền")
                    .font(.headline)
                Spacer()
                if ttsDriver.isSpeaking {
                    Text("Đoạn \(ttsDriver.activeParagraph + 1)/\(max(paragraphs.count, 1))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(app.theme.filledAccentColor)
                }
            }

            HStack(spacing: 14) {
                IconButton(systemName: "backward.frame", tooltip: "Đoạn trước") {
                    paragraphIndex = max(0, paragraphIndex - 1)
                    if ttsDriver.isSpeaking { startTTS(from: paragraphIndex) }
                }
                Button {
                    if suppressTTSTap {
                        suppressTTSTap = false
                        return
                    }
                    HapticTap.medium()
                    if ttsDriver.isSpeaking {
                        ttsDriver.stop()
                        if ttsMixMusic {
                            Task { await AudioSessionCoordinator.shared.request(.music) }
                        }
                    } else {
                        startTTS(from: paragraphIndex)
                    }
                } label: {
                    Image(systemName: ttsDriver.isSpeaking ? "stop.fill" : "play.fill")
                        .font(.title2)
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .offset(x: ttsDriver.isSpeaking ? 0 : 1.5)
                        .compatContentTransitionSymbolReplace()
                        .frame(width: 56, height: 56)
                        .background(app.theme.filledAccentColor, in: Circle())
                }
                .accessibilityLabel(ttsDriver.isSpeaking ? "Dừng đọc" : "Bắt đầu đọc")
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.42).onEnded { _ in
                        suppressTTSTap = true
                        HapticTap.selection()
                        showTTSTip = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            showTTSTip = false
                        }
                    }
                )
                .popover(isPresented: $showTTSTip, arrowEdge: .bottom) {
                    Text(ttsDriver.isSpeaking ? "Dừng đọc" : "Đọc từ đoạn hiện tại")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .compatPresentationCompactAdaptationPopover()
                        .meineSheetPresentation()
                }

                IconButton(systemName: "forward.frame", tooltip: "Đoạn sau") {
                    paragraphIndex = min(max(paragraphs.count - 1, 0), paragraphIndex + 1)
                    if ttsDriver.isSpeaking { startTTS(from: paragraphIndex) }
                }
                Spacer()
            }

            // Voice source selector: System iOS vs AI Models
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: ttsUseGateway ? "waveform.badge.mic" : "iphone")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ttsUseGateway ? app.theme.filledAccentColor : .secondary)
                    Text(
                        ttsUseGateway
                            ? "Đang dùng: \(app.activeTTSProviderInstance?.label ?? "Giọng AI")"
                            : "Đang dùng: Giọng mặc định iPhone (iOS)"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ttsUseGateway ? app.theme.filledAccentColor : .secondary)
                    .lineLimit(1)
                }

                Picker("Nguồn giọng đọc", selection: $ttsUseGateway) {
                    Text("Giọng máy").tag(false)
                    Text("Giọng AI").tag(true)
                }
                .pickerStyle(.segmented)
                .compatOnChange(of: ttsUseGateway) { _, next in
                    UserDefaults.standard.set(!next, forKey: "meine.tts.userForcedSystem")
                    if ttsDriver.isSpeaking { startTTS(from: paragraphIndex) }
                }

                if !ttsUseGateway {
                    HStack {
                        Text("Giọng iOS")
                            .font(.subheadline)
                        Spacer()
                        Picker("Giọng iOS", selection: Binding(
                            get: {
                                let cur = app.offlineTTSVoiceID.isEmpty ? app.novelSystemVoiceID : app.offlineTTSVoiceID
                                return cachedSystemVoices.contains(where: { $0.identifier == cur }) ? cur : ""
                            },
                            set: { next in
                                app.offlineTTSVoiceID = next
                                app.novelSystemVoiceID = next
                                app.persistSoon()
                                if ttsDriver.isSpeaking { startTTS(from: paragraphIndex) }
                            }
                        )) {
                            Text("Tự động (Tiếng Việt)").tag("")
                            ForEach(cachedSystemVoices, id: \.identifier) { voice in
                                Text(Self.systemVoiceDisplayLabel(voice)).tag(voice.identifier)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(app.theme.filledAccentColor)
                    }
                    .frame(minHeight: 44)
                } else {
                    let ttsProviders = app.ttsCapableAIProviders
                    if ttsProviders.isEmpty {
                        Text("Thêm AI có model giọng nói trong Cài đặt → AI & Giọng nói.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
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
                                        let validPresets = AIVoicePreset.presets(forInstance: prov)
                                        let validIDs = Set(validPresets.map { $0.id.lowercased() })
                                        let currentOverride = app.novelAIVoiceOverride.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if !currentOverride.isEmpty && !validIDs.contains(currentOverride.lowercased()) {
                                            app.novelAIVoiceOverride = validPresets.first?.id ?? ""
                                        }
                                        app.selectActiveTTSProvider(prov.id)
                                        if ttsDriver.isSpeaking { startTTS(from: paragraphIndex) }
                                    }
                                }
                            }
                        }

                        if let activeProv = app.activeTTSProviderInstance {
                            if !AppModel.isSyntheticBuiltInLocalProviderID(activeProv.id) {
                                let uniqueSpeechModels = Self.deduplicatedPreservingOrder(activeProv.speechModels)
                                if uniqueSpeechModels.count > 1 {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            ForEach(uniqueSpeechModels, id: \.self) { modelID in
                                                let selected = activeProv.effectiveSpeechModel == modelID
                                                MeineChoiceChip(title: modelID, isSelected: selected) {
                                                    var updated = activeProv
                                                    updated.selectedSpeechModel = modelID
                                                    app.upsertAIProvider(updated, setActiveIfFirst: false)
                                                    if ttsDriver.isSpeaking { startTTS(from: paragraphIndex) }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            if activeProv.vendor == .localOnDevice {
                                let localMgr = LocalAIModelManager.shared
                                let isMeineProvider = activeProv.id == AppModel.builtInLocalMeineVoicesProviderID
                                    || activeProv.selectedSpeechModel.lowercased().contains("meine")
                                let isStudio5Provider = activeProv.id == AppModel.builtInLocalStudio5ProviderID
                                    || activeProv.selectedSpeechModel.lowercased().contains("studio5")
                                let isKorvaProvider = activeProv.id == AppModel.builtInLocalKorvaProviderID
                                    || activeProv.selectedSpeechModel.lowercased().contains("korva")
                                let isVieNeuProvider = activeProv.id == AppModel.builtInLocalVieNeuProviderID
                                    || activeProv.selectedSpeechModel.lowercased().contains("vieneu")

                                let needsBanner: Bool = {
                                    if isMeineProvider { return !localMgr.hasAnyInstalledVoicePack }
                                    if isStudio5Provider { return !localMgr.installedPackIDs.contains("piper-vi-studio-5") }
                                    if isKorvaProvider { return !localMgr.installedPackIDs.contains("korva-tts-onnx") }
                                    if isVieNeuProvider { return !localMgr.installedPackIDs.contains("vieneu-tts-v3-nano") }
                                    return !localMgr.hasAnyInstalledLocalTTSModel
                                }()

                                if needsBanner {
                                    if isMeineProvider {
                                        let nangPack = LocalAIModelCatalog.downloadableVoicePacks.first(where: { $0.id == "voice-tiktok-vi" })
                                        let dlProg = localMgr.activeVoicePackDownloads["voice-tiktok-vi"]
                                        HStack(spacing: 10) {
                                            Image(systemName: "sparkles")
                                                .foregroundStyle(app.theme.filledAccentColor)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(dlProg != nil ? "Đang tải Giọng Meine — Nắng (\(Int((dlProg ?? 0) * 100))%)…" : "Chưa tải Giọng Meine (Nắng / Mưa)")
                                                    .font(.caption.weight(.semibold))
                                                Text("Mô hình TTS độc lập · Offline ngay lập tức")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            if dlProg == nil, let nangPack {
                                                Button("Tải Nắng") {
                                                    HapticTap.light()
                                                    localMgr.downloadVoicePack(nangPack)
                                                }
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(app.theme.filledAccentInkColor)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(app.theme.filledAccentColor, in: Capsule())
                                            } else {
                                                ProgressView()
                                                    .controlSize(.small)
                                            }
                                        }
                                        .padding(10)
                                        .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                    } else if isKorvaProvider {
                                        HStack(spacing: 10) {
                                            Image(systemName: "waveform.badge.mic")
                                                .foregroundStyle(app.theme.filledAccentColor)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("Chưa tải bộ mô hình KorvaTTS (44.1kHz)")
                                                    .font(.caption.weight(.semibold))
                                                Text("Vào Cài đặt → AI Cục bộ để tải KorvaTTS")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                        }
                                        .padding(10)
                                        .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                    } else {
                                        let dlProg = localMgr.activeVoiceDownloads["viet_thao"]
                                        HStack(spacing: 10) {
                                            Image(systemName: "arrow.down.circle.fill")
                                                .foregroundStyle(app.theme.filledAccentColor)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(dlProg != nil ? "Đang tải giọng Việt Thảo (\(Int((dlProg ?? 0) * 100))%)…" : "Chưa tải giọng đọc AI Cục bộ")
                                                    .font(.caption.weight(.semibold))
                                                Text("~64 MB · Offline hoàn toàn")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            if dlProg == nil {
                                                Button("Tải ngay") {
                                                    HapticTap.light()
                                                    localMgr.downloadTTSVNVoice(id: "viet_thao")
                                                }
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(app.theme.filledAccentInkColor)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(app.theme.filledAccentColor, in: Capsule())
                                            } else {
                                                ProgressView()
                                                    .controlSize(.small)
                                            }
                                        }
                                        .padding(10)
                                        .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                    }
                                }
                            }

                            let presets = AIVoicePreset.presets(forInstance: activeProv)
                            let effectiveVoice: String = {
                                let ov = app.novelAIVoiceOverride.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !ov.isEmpty && presets.contains(where: { $0.id.caseInsensitiveCompare(ov) == .orderedSame }) {
                                    return ov
                                }
                                if presets.contains(where: { $0.id.caseInsensitiveCompare(activeProv.ttsVoiceID) == .orderedSame }) {
                                    return activeProv.ttsVoiceID
                                }
                                return presets.first?.id ?? activeProv.ttsVoiceID
                            }()

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(presets) { preset in
                                        let selected = effectiveVoice.caseInsensitiveCompare(preset.id) == .orderedSame
                                        let localMgr = LocalAIModelManager.shared
                                        let voiceDownloading: Double? = {
                                            guard activeProv.vendor == .localOnDevice else { return nil }
                                            if let meineID = LocalAIModelCatalog.canonicalMeineVoicePackID(
                                                for: preset.id,
                                                extraPacks: localMgr.userImportedVoicePacks
                                            ) {
                                                return localMgr.activeVoicePackDownloads[meineID]
                                            }
                                            if let korvaID = LocalAIModelCatalog.canonicalKorvaVoiceID(for: preset.id) {
                                                return localMgr.activeKorvaVoiceDownloads[korvaID]
                                            }
                                            return localMgr.activeVoiceDownloads[preset.id]
                                        }()
                                        Button {
                                            HapticTap.selection()
                                            if activeProv.vendor == .localOnDevice {
                                                if let meineID = LocalAIModelCatalog.canonicalMeineVoicePackID(
                                                    for: preset.id,
                                                    extraPacks: localMgr.userImportedVoicePacks
                                                ) {
                                                    let token = LocalAIModelCatalog.meineVoiceToken(for: meineID)
                                                    if !LocalAIModelManager.isVoicePackInstalledOnDisk(meineID),
                                                       let pack = localMgr.allAvailableVoicePacks.first(where: { $0.id == meineID }) {
                                                        app.novelAIVoiceOverride = token
                                                        localMgr.preferredLocalTTSVoice = token
                                                        localMgr.downloadVoicePack(pack)
                                                        app.showHUD("Đang tải Giọng Meine — \(pack.displayName) (\(pack.formattedSize))…")
                                                        return
                                                    }
                                                    localMgr.selectedCustomVoicePackID = meineID
                                                } else if let korvaID = LocalAIModelCatalog.canonicalKorvaVoiceID(for: preset.id),
                                                          !LocalAIModelManager.isKorvaVoiceInstalledOnDisk(korvaID) {
                                                    app.novelAIVoiceOverride = "korva:\(korvaID)"
                                                    localMgr.preferredLocalTTSVoice = "korva:\(korvaID)"
                                                    localMgr.downloadKorvaVoice(id: korvaID)
                                                    app.showHUD("Đang tải giọng KorvaTTS — \(preset.name)…")
                                                    return
                                                } else if LocalAIModelCatalog.canonicalTTSVNVoiceID(for: preset.id) != nil,
                                                          !LocalAIModelManager.isTTSVNVoiceInstalledOnDisk(preset.id) {
                                                    app.novelAIVoiceOverride = preset.id
                                                    localMgr.preferredLocalTTSVoice = preset.id
                                                    localMgr.downloadTTSVNVoice(id: preset.id)
                                                    app.showHUD("Đang tải giọng \(preset.name) (~64 MB)…")
                                                    return
                                                }
                                            }
                                            app.novelAIVoiceOverride = preset.id
                                            if activeProv.vendor == .localOnDevice {
                                                localMgr.preferredLocalTTSVoice = preset.id
                                            }
                                            app.persistSoon()
                                            if ttsDriver.isSpeaking { startTTS(from: paragraphIndex) }
                                        } label: {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(preset.name)
                                                    .font(.caption.weight(.semibold))
                                                Text(voiceDownloading != nil ? "Đang tải \(Int((voiceDownloading ?? 0) * 100))%…" : preset.subtitle)
                                                    .font(.caption2)
                                                    .opacity(selected ? 0.9 : 0.70)
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .frame(minHeight: 44)
                                            .background(selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                                    .strokeBorder(selected ? Color.clear : app.theme.chipBorderColor, lineWidth: 0.75)
                                            )
                                            .foregroundStyle(selected ? app.theme.chipSelectedInk : app.theme.chipUnselectedInk)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityAddTraits(selected ? .isSelected : [])
                                    }
                                }
                            }

                            HStack(spacing: 8) {
                                TextField("Mã giọng tùy chỉnh…", text: Binding(
                                    get: {
                                        LocalAIModelCatalog.displayVoiceCode(
                                            for: app.novelAIVoiceOverride,
                                            extraPacks: LocalAIModelManager.shared.userImportedVoicePacks
                                        )
                                    },
                                    set: { next in
                                        app.novelAIVoiceOverride = LocalAIModelCatalog.normalizeVoiceInputToStorageToken(
                                            next,
                                            extraPacks: LocalAIModelManager.shared.userImportedVoicePacks
                                        )
                                        app.persistSoon()
                                    }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                if !app.novelAIVoiceOverride.isEmpty {
                                    Button {
                                        app.novelAIVoiceOverride = ""
                                        app.persistSoon()
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                            .frame(minWidth: 44, minHeight: 44)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Xóa mã giọng")
                                }
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Tốc độ đọc")
                    Spacer()
                    Text(String(format: "%.2fx", ttsSpeed)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $ttsSpeed, in: 0.5...2.2, step: 0.05)
                    .tint(app.theme.filledAccentColor)

                if !ttsUseGateway {
                    HStack {
                        Text("Cao độ giọng")
                        Spacer()
                        Text(String(format: "%.2f", ttsPitch)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Slider(value: $ttsPitch, in: 0.75...1.35, step: 0.05)
                        .tint(app.theme.filledAccentColor)
                }
            }

            if !ttsUseGateway {
                Toggle("Biến điệu lời thoại", isOn: $ttsDialogueModulation)
                    .tint(app.theme.filledAccentColor)
            }
            Toggle("Hòa cùng nhạc ứng dụng khác", isOn: $ttsMixMusic)
                .tint(app.theme.filledAccentColor)

            Divider()

            novelBGMControlsSection

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Sửa phát âm")
                    .font(.subheadline.weight(.semibold))
                HStack(spacing: 8) {
                    TextField("Từ gốc", text: $phoneticSource)
                        .textFieldStyle(.roundedBorder)
                    TextField("Đọc là…", text: $phoneticTarget)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        addPhoneticRule()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                    .accessibilityLabel("Thêm quy tắc phát âm")
                }
                ForEach(app.phoneticRules) { rule in
                    HStack {
                        Text(rule.source).font(.footnote.weight(.semibold))
                        Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                        Text(rule.replacement).font(.footnote)
                        Spacer()
                        Button(role: .destructive) {
                            app.phoneticRules.removeAll { $0.id == rule.id }
                            app.persistSoon()
                        } label: {
                            Image(systemName: "trash")
                                .font(.subheadline)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Xóa quy tắc \(rule.source)")
                    }
                }
            }
        }
    }

    private var novelBGMControlsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $bgmEngine.isEnabled) {
                HStack(spacing: 8) {
                    Image(systemName: "music.note.list")
                        .foregroundStyle(bgmEngine.selectedGenre.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Nhạc nền không lời")
                            .font(.subheadline.weight(.semibold))
                        Text(bgmEngine.isEnabled ? "\(bgmEngine.selectedGenre.displayName) · \(bgmEngine.currentTrack.title)" : "11 thể loại · Bật khi nghe TTS")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .tint(app.theme.filledAccentColor)

            if bgmEngine.isEnabled {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(NovelBGMGenre.allCases) { genre in
                            let selected = bgmEngine.selectedGenre == genre
                            Button {
                                HapticTap.selection()
                                bgmEngine.selectedGenre = genre
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: genre.symbolName)
                                        .font(.caption.weight(.semibold))
                                    Text(genre.displayName)
                                        .font(.caption.weight(.semibold))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .frame(minHeight: 36)
                                .background(
                                    selected ? genre.accentColor : app.theme.chipUnselectedFill,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(selected ? Color.clear : app.theme.chipBorderColor, lineWidth: 0.75)
                                )
                                .foregroundStyle(selected ? Color.white : app.theme.chipUnselectedInk)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(spacing: 6) {
                    ForEach(NovelBGMCatalog.tracks(for: bgmEngine.selectedGenre)) { track in
                        let isSelected = bgmEngine.selectedTrackID == track.id
                        let isPreviewingThis = bgmEngine.isPreviewing && isSelected && bgmEngine.isPlaying
                        let isDownloadingThis = bgmEngine.downloadingTrackID == track.id
                        let isCached = bgmEngine.cachedTrackIDs.contains(track.id)

                        HStack(spacing: 10) {
                            Button {
                                HapticTap.selection()
                                bgmEngine.selectedTrackID = track.id
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.subheadline)
                                        .foregroundStyle(isSelected ? bgmEngine.selectedGenre.accentColor : .secondary)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(track.title)
                                            .font(.caption.weight(isSelected ? .semibold : .regular))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(isCached ? "Sẵn offline" : "Tự lưu khi phát")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                HapticTap.light()
                                bgmEngine.togglePreview(for: track)
                            } label: {
                                if isDownloadingThis {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .frame(width: 32, height: 32)
                                } else {
                                    Image(systemName: isPreviewingThis ? "stop.circle.fill" : "play.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(isPreviewingThis ? bgmEngine.selectedGenre.accentColor : app.theme.filledAccentColor)
                                        .frame(width: 32, height: 32)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(isPreviewingThis ? "Dừng nghe thử \(track.title)" : "Nghe thử \(track.title)")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? bgmEngine.selectedGenre.accentColor.opacity(0.12) : app.theme.chipUnselectedFill,
                            in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Âm lượng nhạc nền")
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text("\(Int((bgmEngine.volume * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $bgmEngine.volume, in: 0.05...0.65, step: 0.02)
                        .tint(bgmEngine.selectedGenre.accentColor)
                }

                Toggle("Tự giảm nhạc khi giọng đang đọc", isOn: $bgmEngine.autoDuckUnderSpeech)
                    .font(.caption)
                    .tint(app.theme.filledAccentColor)
            }
        }
    }

    // MARK: - Drawer 5: Procedural White Noise & Ambient Reading Soundscapes

    private var ambientDrawer: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Âm thanh nền")
                    .font(.headline)
                Spacer()
                if ambientEngine.isRunning {
                    Text(app.novelAmbientSound.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
            }

            ambientSoundControls
        }
    }

    private var ambientSoundControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(
                get: { app.novelAmbientSound != .off && ambientEngine.isRunning },
                set: { enabled in
                    HapticTap.light()
                    if enabled {
                        let target = (app.novelAmbientSound == .off) ? lastSelectedAmbient : app.novelAmbientSound
                        applyAmbientSound(target)
                    } else {
                        applyAmbientSound(.off)
                    }
                }
            )) {
                Label("Âm thanh trắng", systemImage: ambientEngine.isRunning ? app.novelAmbientSound.symbol : "cloud.rain")
                    .font(.subheadline.weight(.semibold))
            }
            .tint(app.theme.filledAccentColor)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(NovelAmbientSound.allCases) { sound in
                        let selected = app.novelAmbientSound == sound
                        Button {
                            HapticTap.selection()
                            applyAmbientSound(sound)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: sound.symbol)
                                    .font(.caption)
                                Text(sound.title)
                                    .font(.caption.weight(selected ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 13)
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
                            .foregroundStyle(selected ? app.theme.chipSelectedInk : app.theme.chipUnselectedInk)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            if app.novelAmbientSound != .off {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Âm lượng âm nền")
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text("\(Int((app.novelAmbientVolume * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(
                        get: { app.novelAmbientVolume },
                        set: { next in
                            app.novelAmbientVolume = next
                            ambientEngine.updateVolume(next)
                            app.persistSoon()
                        }
                    ), in: 0.05...1.0, step: 0.05)
                    .tint(app.theme.filledAccentColor)
                }
            }
        }
    }

    private func applyAmbientSound(_ sound: NovelAmbientSound) {
        if sound != .off {
            lastSelectedAmbient = sound
        }
        app.novelAmbientSound = sound
        app.persistSoon()
        ambientEngine.configure(sound: sound, volume: app.novelAmbientVolume)
    }

    private static func systemVoiceDisplayLabel(_ voice: AVSpeechSynthesisVoice) -> String {
        let qualityTag: String
        switch voice.quality {
        case .premium: qualityTag = " · Cao cấp"
        case .enhanced: qualityTag = " · Nâng cao"
        default: qualityTag = ""
        }
        return "\(voice.name) (\(voice.language)\(qualityTag))"
    }

    // MARK: - Core Logic (Memoized Paragraphs, Off-MainActor EPUB Append & Continuous TTS)

    private func resolvedNovelFilePath() -> String? {
        if let cached = remoteCachedEPUBPath, !cached.isEmpty {
            return cached
        }
        if let local = item.localArchivePath, !local.isEmpty {
            return local
        }
        if let downloaded = app.downloads.localMediaURL(sourceID: sourceID, itemID: item.id) {
            return downloaded.path
        }
        return nil
    }

    private func paragraphsForChapter(_ index: Int) -> [String] {
        if let cached = paragraphsByChapter[index] {
            return cached
        }
        let body: String = {
            if bodies.indices.contains(index) { return bodies[index] }
            if chapters.indices.contains(index) { return chapters[index].body }
            return ""
        }()
        let parts = NovelParagraphs.split(body)
        return parts.isEmpty ? (body.isEmpty ? [] : [body]) : parts
    }

    private func updateMemoizedParagraphs(for index: Int) {
        guard bodies.indices.contains(index) else { return }
        let body = bodies[index]
        let parts = NovelParagraphs.split(body)
        paragraphsByChapter[index] = parts.isEmpty ? (body.isEmpty ? [] : [body]) : parts
    }

    private var paragraphs: [String] {
        paragraphsForChapter(chapterIndex)
    }

    private var currentBody: String {
        guard chapters.indices.contains(chapterIndex) else { return "" }
        if bodies.indices.contains(chapterIndex) { return bodies[chapterIndex] }
        return chapters[chapterIndex].body
    }

    private var currentWorkPercent: Double {
        guard !chapters.isEmpty else { return 0 }
        let chapFrac = Double(chapterIndex) / Double(chapters.count)
        let paraFrac = paragraphs.isEmpty ? 0 : (Double(paragraphIndex) / Double(max(paragraphs.count, 1))) / Double(chapters.count)
        return min(1, max(0, chapFrac + paraFrac))
    }

    private func updateViewportSize(_ size: CGSize) {
        if size.width > 0 && size.height > 0 {
            rawViewportSize = size
        }
        let next = CharacterAnchorLock.contentPageSize(
            viewportSize: rawViewportSize,
            horizontalMargin: horizontalMargin,
            verticalMargin: verticalMargin
        )
        if abs(next.width - readerViewportSize.width) > 1 || abs(next.height - readerViewportSize.height) > 1 {
            readerViewportSize = next
            rebuildTextKitPages(anchorParagraph: paragraphIndex)
        }
    }

    private func rebuildTextKitPages(anchorParagraph: Int) {
        let computed = CharacterAnchorLock.paginate(
            paragraphs: paragraphs,
            pageSize: readerViewportSize,
            fontSize: CGFloat(fontScale),
            lineSpacing: CGFloat(lineSpacing)
        )
        textKitPages = computed
        if !computed.isEmpty {
            pageIndex = CharacterAnchorLock.pageIndex(forParagraph: anchorParagraph, in: computed)
        } else {
            pageIndex = 0
        }
    }

    private func enqueueRemainingForBGTask() {
        var jobs: [PendingTranslationJob] = []
        for idx in remainingBatchIndices where chapters.indices.contains(idx) {
            inflateLazyChapterIfNeeded(index: idx)
            let ch = chapters[idx]
            if !ch.body.isEmpty {
                jobs.append(PendingTranslationJob(
                    storyID: item.id,
                    chapterID: ch.id,
                    originalText: ch.body,
                    engineModeRaw: translateMode.rawValue
                ))
            }
        }
        app.enqueueBackgroundTranslations(jobs)
    }

    private func applyNovelReaderDefaults() {
        let d = app.novelReaderDefaults
        fontScale = d.fontScale
        lineSpacing = d.lineSpacing
        horizontalMargin = d.horizontalMargin
        verticalMargin = d.verticalMargin
        textOpacity = d.textOpacity
        pageMode = d.pageMode
        autoScrollSpeed = d.autoScrollSpeed
        translateMode = NovelTranslateEngine(rawValue: d.translateEngineRaw) ?? .aiGateway
        qtMode = QuickTransMode(rawValue: d.qtModeRaw) ?? .pure
        qtFreedomPercent = min(max(d.qtAIFreedomPercent, 0), 100)
        ttsSpeed = d.ttsSpeed
        ttsPitch = d.ttsPitch
        ttsDialogueModulation = d.ttsDialogueModulation
        ttsMixMusic = d.ttsMixMusic
        let userForcedSystem = UserDefaults.standard.bool(forKey: "meine.tts.userForcedSystem")
        if !d.ttsUseGateway && !userForcedSystem && LocalAIModelManager.shared.hasAnyNeuralTTSBackbone {
            ttsUseGateway = true
        } else {
            ttsUseGateway = d.ttsUseGateway
        }
    }

    private func saveNovelReaderDefaults() {
        guard didRestore else { return }
        var d = app.novelReaderDefaults
        d.fontScale = fontScale
        d.lineSpacing = lineSpacing
        d.horizontalMargin = horizontalMargin
        d.verticalMargin = verticalMargin
        d.textOpacity = textOpacity
        d.pageMode = pageMode
        d.autoScrollSpeed = autoScrollSpeed
        d.translateEngineRaw = translateMode.rawValue
        d.qtModeRaw = qtMode.rawValue
        d.qtAIFreedomPercent = qtFreedomPercent
        d.ttsSpeed = ttsSpeed
        d.ttsPitch = ttsPitch
        d.ttsDialogueModulation = ttsDialogueModulation
        d.ttsMixMusic = ttsMixMusic
        d.ttsUseGateway = ttsUseGateway
        if app.novelReaderDefaults != d {
            app.novelReaderDefaults = d
            app.persistSoon()
        }
    }

    private func fetchDynamicChapterText(ref: String) async -> String? {
        let result = await fetchDynamicChapterTextDetailed(ref: ref)
        if !Task.isCancelled {
            lastPluginChapterError = result.error
        }
        return result.body
    }

    private func fetchDynamicChapterTextDetailed(ref: String) async -> (body: String?, error: String?) {
        let trimmed = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, nil) }
        if trimmed.hasPrefix("vbook://chap|") {
            let resolved = await VBookUpstreamEngine.resolveNovelChapterDetailed(detailSchemeURL: trimmed)
            if let body = resolved.body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (body, nil)
            }
            return (nil, resolved.error)
        }
        if trimmed.hasPrefix("hentaipark://novel|") {
            if let body = await HentaiParkUpstreamEngine.fetchNovelText(novelSchemeURL: trimmed),
               !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (body, nil)
            }
            return (nil, nil)
        }
        if VaxUpstreamEngine.isNovelScheme(trimmed) {
            if let body = await VaxUpstreamEngine.fetchNovelText(novelSchemeURL: trimmed),
               !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (body, nil)
            }
            return (nil, nil)
        }
        guard let url = URL(string: trimmed),
              url.scheme?.lowercased() == "http" || url.scheme?.lowercased() == "https" else {
            return (nil, nil)
        }
        let scraperConfig = app.source(byID: sourceID)?.upstreams.first(where: { $0.kind == .scraper })?.config
        if let cfg = scraperConfig,
           let scraped = await CSSWebScraperEngine.fetchWebChapterText(url: url, config: cfg),
           !scraped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (scraped, nil)
        }
        let fetched = await RemoteNovelTextLoader.load(from: url, fallbackTitle: item.title)
        let combined = fetched.chapters.map(\.body).filter { !$0.isEmpty }.joined(separator: "\n\n")
        return (combined.isEmpty ? nil : combined, nil)
    }

    private func restore() {
        cancelActiveInflation()
        remoteChapterError = nil
        lastPluginChapterError = nil
        requestedAppendChapterIndices.removeAll()
        if cachedSystemVoices.isEmpty {
            var seenVoiceIDs = Set<String>()
            cachedSystemVoices = AVSpeechSynthesisVoice.speechVoices()
                .filter { seenVoiceIDs.insert($0.identifier).inserted }
                .sorted { lhs, rhs in
                    let lVi = lhs.language.hasPrefix("vi")
                    let rVi = rhs.language.hasPrefix("vi")
                    if lVi != rVi { return lVi }
                    if lhs.quality.rawValue != rhs.quality.rawValue {
                        return lhs.quality.rawValue > rhs.quality.rawValue
                    }
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                }
        }
        if app.novelAmbientSound != .off {
            lastSelectedAmbient = app.novelAmbientSound
            ambientEngine.configure(sound: app.novelAmbientSound, volume: app.novelAmbientVolume)
        }
        guard !didRestore else { return }
        applyNovelReaderDefaults()
        readerViewportSize = CharacterAnchorLock.contentPageSize(
            viewportSize: rawViewportSize,
            horizontalMargin: horizontalMargin,
            verticalMargin: verticalMargin
        )
        let filePath = resolvedNovelFilePath()
        if let path = filePath, path.lowercased().hasSuffix(".epub") {
            epubEntries = try? ZIPStreamArchive.indexEntries(at: URL(fileURLWithPath: path))
        }
        var loaded: [TextChapter]
        if !item.chapters.isEmpty {
            loaded = item.chapters
        } else if let path = filePath {
            let fileURL = URL(fileURLWithPath: path)
            let ext = fileURL.pathExtension.lowercased()
            if ext == "epub" {
                loaded = (try? EPUBTOCParser.lazyIndexChapters(at: fileURL)) ?? []
            } else {
                loaded = DocumentTextExtractor.extractChapters(from: fileURL)
            }
        } else {
            // Check multi-chapter vBook / Hentai-Park / Meine / Web Scraper / Drive hydrated episodes for seamless Wattpad continuous scrolling!
            let seriesEpisodes = app.hydratedEpisodes(forSeriesID: item.seriesID ?? item.id, sourceID: sourceID)
            let remoteEpisodes = seriesEpisodes.filter { ep in
                let d = ep.detailURL ?? ""
                let s = ep.streamURL ?? ""
                return d.hasPrefix("vbook://chap|") || d.hasPrefix("hentaipark://novel|") || VaxUpstreamEngine.isNovelScheme(d) || d.hasPrefix("http://") || d.hasPrefix("https://")
                    || s.hasPrefix("http://") || s.hasPrefix("https://")
            }
            if !remoteEpisodes.isEmpty {
                let mapped = remoteEpisodes.map { ep in
                    let ref = (ep.detailURL?.isEmpty == false ? ep.detailURL : nil) ?? ep.streamURL
                    return TextChapter(id: ep.id, title: ep.title, body: "", archiveEntryPath: ref)
                }
                let startIdx = remoteEpisodes.firstIndex(where: { $0.id == item.id })
                    ?? (item.episode.flatMap { epNum in remoteEpisodes.firstIndex(where: { $0.episode == epNum }) })
                    ?? (item.detailURL.flatMap { d in remoteEpisodes.firstIndex(where: { $0.detailURL == d }) })
                    ?? 0
                applyRestoredChapters(mapped, overrideStartChapterIndex: startIdx)
                return
            }
            if let detail = item.detailURL, (detail.hasPrefix("vbook://chap|") || detail.hasPrefix("hentaipark://novel|") || VaxUpstreamEngine.isNovelScheme(detail)) {
                let single = [TextChapter(id: item.id, title: item.title, body: "", archiveEntryPath: detail)]
                applyRestoredChapters(single, overrideStartChapterIndex: nil)
                // Background-hydrate sibling chapters so opening a saved Vault / Continue Reading chapter unlocks the full TOC!
                Task { @MainActor in
                    let hydratedEps = await app.ensureSeriesEpisodesHydrated(for: item, sourceID: sourceID)
                    let remoteHydrated = hydratedEps.filter { ep in
                        let d = ep.detailURL ?? ""
                        let s = ep.streamURL ?? ""
                        return d.hasPrefix("vbook://chap|") || d.hasPrefix("hentaipark://novel|") || VaxUpstreamEngine.isNovelScheme(d) || d.hasPrefix("http://") || d.hasPrefix("https://")
                            || s.hasPrefix("http://") || s.hasPrefix("https://")
                    }
                    guard remoteHydrated.count > 1, chapters.count <= 1 else { return }
                    let mapped = remoteHydrated.map { ep in
                        let ref = (ep.detailURL?.isEmpty == false ? ep.detailURL : nil) ?? ep.streamURL
                        return TextChapter(id: ep.id, title: ep.title, body: "", archiveEntryPath: ref)
                    }
                    let matchedIdx = remoteHydrated.firstIndex(where: { $0.id == item.id })
                        ?? (item.episode.flatMap { epNum in remoteHydrated.firstIndex(where: { $0.episode == epNum }) })
                        ?? remoteHydrated.firstIndex(where: { $0.detailURL == detail })
                        ?? 0
                    let existingBody = bodies.first ?? ""
                    let existingParagraphs = paragraphsByChapter[0]
                    var nextBodies = mapped.map { ch -> String in
                        let key = TranslationContinue.cacheKey(chapterID: ch.id, original: ch.body)
                        if let hit = app.translatedChapterText(for: key) {
                            app.translatedChapterIDs.insert(ch.id)
                            return hit
                        }
                        return ch.body
                    }
                    if !existingBody.isEmpty, nextBodies.indices.contains(matchedIdx) {
                        nextBodies[matchedIdx] = existingBody
                    }
                    chapters = mapped
                    bodies = nextBodies
                    chapterIndex = matchedIdx
                    paragraphsByChapter.removeAll()
                    if let existingParagraphs {
                        paragraphsByChapter[matchedIdx] = existingParagraphs
                    }
                    loadedChapterIndices = [matchedIdx]
                    if bodies.indices.contains(matchedIdx) && bodies[matchedIdx].isEmpty {
                        inflateLazyChapterIfNeeded(index: matchedIdx)
                    }
                }
                return
            }
            if let detail = item.detailURL,
               (VaxUpstreamEngine.isDetailScheme(detail) || detail.hasPrefix("vbook://detail|") || detail.hasPrefix("hentaipark://detail|")),
               let src = app.source(byID: sourceID) {
                didRestore = true
                loadingRemoteNovel = true
                let tempWork = CatalogWorkGrouper.buildWork(from: [item], sourceID: sourceID)
                Task {
                    let hydrated: CatalogWork?
                    if detail.hasPrefix("vbook://detail|") {
                        hydrated = await VBookUpstreamEngine.fetchWorkDetail(work: tempWork, detailSchemeURL: detail, source: src)
                    } else if detail.hasPrefix("hentaipark://detail|") {
                        hydrated = await HentaiParkUpstreamEngine.fetchWorkDetail(work: tempWork, detailSchemeURL: detail, source: src)
                    } else {
                        hydrated = await VaxUpstreamEngine.fetchWorkDetail(work: tempWork, detailSchemeURL: detail, source: src)
                    }
                    if let hydrated, !hydrated.episodes.isEmpty {
                        app.registerHydratedEpisodes(hydrated.episodes, sourceID: sourceID, workID: hydrated.id, workDetailURL: hydrated.detailURL, aliasWorkID: item.id)
                        if hydrated.episodes.count == 1, !hydrated.primaryItem.chapters.isEmpty {
                            loadingRemoteNovel = false
                            applyRestoredChapters(hydrated.primaryItem.chapters, overrideStartChapterIndex: nil)
                            return
                        }
                        let mapped = hydrated.episodes.map { ep in
                            let ref = (ep.detailURL?.isEmpty == false ? ep.detailURL : nil) ?? ep.streamURL
                            return TextChapter(id: ep.id, title: ep.title, body: "", archiveEntryPath: ref)
                        }
                        loadingRemoteNovel = false
                        applyRestoredChapters(mapped, overrideStartChapterIndex: nil)
                    } else {
                        loadingRemoteNovel = false
                        remoteChapterError = "Không tải được danh sách chương từ nguồn truyện này."
                        applyRestoredChapters([])
                    }
                }
                return
            }
            if LazyZIPArchiveEngine.isLazyZIPURL(item.streamURL), let rawZip = item.streamURL {
                didRestore = true
                loadingRemoteNovel = true
                Task {
                    if let localURL = try? await LazyZIPArchiveEngine.resolveEntryIfNeeded(urlString: rawZip) {
                        let parsed = await Task.detached(priority: .userInitiated) { () -> ([TextChapter], [ZIPEntry]?, String?) in
                            let ext = localURL.pathExtension.lowercased()
                            if ext == "epub" {
                                let entries = try? ZIPStreamArchive.indexEntries(at: localURL)
                                let chaps = (try? EPUBTOCParser.lazyIndexChapters(at: localURL)) ?? []
                                return (chaps, entries, localURL.path)
                            } else {
                                let chaps = DocumentTextExtractor.extractChapters(from: localURL)
                                return (chaps, nil, nil)
                            }
                        }.value
                        if let pPath = parsed.2 {
                            remoteCachedEPUBPath = pPath
                            epubEntries = parsed.1
                        }
                        loadingRemoteNovel = false
                        if parsed.0.isEmpty {
                            remoteChapterError = "Không giải nén được nội dung truyện từ kho lưu trữ."
                        }
                        applyRestoredChapters(parsed.0)
                    } else {
                        loadingRemoteNovel = false
                        remoteChapterError = "Không tải được tệp truyện từ nguồn từ xa."
                        applyRestoredChapters([])
                    }
                }
                return
            }
            if let remoteStr = (item.streamURL ?? item.detailURL),
               let remoteURL = MediaLocator.url(for: remoteStr),
               !remoteURL.isFileURL {
                didRestore = true
                loadingRemoteNovel = true
                let fallbackTitle = item.title
                let scraperConfig = app.source(byID: sourceID)?.upstreams.first(where: { $0.kind == .scraper })?.config
                Task {
                    if let cfg = scraperConfig,
                       let scraped = await CSSWebScraperEngine.fetchWebChapterText(url: remoteURL, config: cfg),
                       !scraped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        loadingRemoteNovel = false
                        applyRestoredChapters([TextChapter(id: item.id, title: fallbackTitle, body: scraped)])
                        return
                    }
                    let fetched = await RemoteNovelTextLoader.load(from: remoteURL, fallbackTitle: fallbackTitle)
                    loadingRemoteNovel = false
                    if let epubPath = fetched.cachedEPUBPath {
                        remoteCachedEPUBPath = epubPath
                        epubEntries = try? ZIPStreamArchive.indexEntries(at: URL(fileURLWithPath: epubPath))
                    }
                    let remoteLoaded = fetched.chapters
                    if remoteLoaded.isEmpty {
                        remoteChapterError = "Không tải được nội dung chương từ nguồn này."
                    }
                    applyRestoredChapters(remoteLoaded)
                }
                return
            } else if !item.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                loaded = HeuristicChapterSplitter.split(item.subtitle)
            } else {
                loaded = []
            }
        }

        applyRestoredChapters(loaded)
    }

    private func applyRestoredChapters(_ loaded: [TextChapter], overrideStartChapterIndex: Int? = nil) {
        // Apply any previously cached offline translations (lazy-loaded on first novel open)
        app.ensureTranslatedChaptersLoaded()
        chapters = loaded
        paragraphsByChapter.removeAll()
        bodies = loaded.map { ch in
            let key = TranslationContinue.cacheKey(chapterID: ch.id, original: ch.body)
            if let hit = app.translatedChapterText(for: key) {
                app.translatedChapterIDs.insert(ch.id)
                return hit
            }
            return ch.body
        }

        let ref = app.mediaRef(sourceID: sourceID, item: item)
        var savedParagraphToRestore: Int? = nil
        if let requested = (overrideStartChapterIndex ?? initialChapterIndex), loaded.indices.contains(requested) {
            chapterIndex = requested
            if let snap = app.progress(for: ref),
               case .novel(let chapterID, let savedParagraph, _) = snap.payload,
               loaded[requested].id == chapterID,
               savedParagraph > 0 {
                savedParagraphToRestore = savedParagraph
                paragraphIndex = savedParagraph
            } else {
                paragraphIndex = 0
            }
        } else if let snap = app.progress(for: ref), case .novel(let chapterID, let savedParagraph, _) = snap.payload {
            if let found = loaded.firstIndex(where: { $0.id == chapterID }) {
                chapterIndex = found
                paragraphIndex = savedParagraph
                if savedParagraph > 0 {
                    savedParagraphToRestore = savedParagraph
                }
            }
        }

        let needsAsyncLazyFetch = loaded.indices.contains(chapterIndex)
            && bodies[chapterIndex].isEmpty
            && (loaded[chapterIndex].archiveEntryPath?.isEmpty == false)
        if needsAsyncLazyFetch, let savedP = savedParagraphToRestore, savedP > 0 {
            pendingRestoredParagraphIndex = savedP
        } else {
            pendingRestoredParagraphIndex = nil
        }

        cancelActiveInflation()
        inflateLazyChapterIfNeeded(index: chapterIndex)
        updateMemoizedParagraphs(for: chapterIndex)
        loadedChapterIndices = loaded.indices.contains(chapterIndex) ? [chapterIndex] : []
        let clamped = paragraphs.indices.contains(paragraphIndex) ? paragraphIndex : 0
        paragraphIndex = clamped
        let initialAnchor = NovelParagraphAnchor(chapterIndex: chapterIndex, paragraphIndex: clamped)
        rebuildTextKitPages(anchorParagraph: clamped)
        didRestore = true
        if !pageMode && clamped > 0 {
            suppressTrackingUntil = Date().addingTimeInterval(0.60)
            Task {
                try? await Task.sleep(nanoseconds: 120_000_000)
                pendingScrollAnchor = initialAnchor
            }
        }
    }

    private func cancelActiveInflation() {
        inflationTask?.cancel()
        inflationTask = nil
        inflatingChapterID = nil
        inflationGeneration &+= 1
        loadingRemoteNovel = false
    }

    private func inflateLazyChapterIfNeeded(index: Int) {
        guard chapters.indices.contains(index), bodies.indices.contains(index) else { return }
        if bodies[index].isEmpty, let entryPath = chapters[index].archiveEntryPath {
            if entryPath.hasPrefix("vbook://chap|") || entryPath.hasPrefix("hentaipark://novel|") || VaxUpstreamEngine.isNovelScheme(entryPath) || entryPath.hasPrefix("http://") || entryPath.hasPrefix("https://") {
                let targetChapID = chapters[index].id
                if inflationTask != nil && inflatingChapterID == targetChapID {
                    return
                }
                cancelActiveInflation()
                let myGen = inflationGeneration
                inflatingChapterID = targetChapID
                loadingRemoteNovel = true
                remoteChapterError = nil
                lastPluginChapterError = nil
                inflationTask = Task {
                    var result = await fetchDynamicChapterTextDetailed(ref: entryPath)
                    if (result.body?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
                       myGen == inflationGeneration,
                       !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 450_000_000)
                        if myGen == inflationGeneration && !Task.isCancelled {
                            result = await fetchDynamicChapterTextDetailed(ref: entryPath)
                        }
                    }
                    guard myGen == inflationGeneration, !Task.isCancelled else { return }
                    inflationTask = nil
                    inflatingChapterID = nil
                    loadingRemoteNovel = false
                    lastPluginChapterError = result.error
                    guard chapters.indices.contains(index),
                          bodies.indices.contains(index),
                          chapters[index].id == targetChapID else { return }
                    guard let body = result.body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        let cleanChapTitle = chapters[index].title
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                        if let detailErr = result.error?.trimmingCharacters(in: .whitespacesAndNewlines), !detailErr.isEmpty {
                            let cleanErr = detailErr.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                            remoteChapterError = "Không tải được nội dung \(cleanChapTitle) (\(cleanErr))."
                        } else {
                            remoteChapterError = "Không tải được nội dung \(cleanChapTitle)."
                        }
                        return
                    }
                    remoteChapterError = nil
                    chapters[index].body = body
                    let key = TranslationContinue.cacheKey(chapterID: targetChapID, original: body)
                    if let hit = app.translatedChapterText(for: key) {
                        app.translatedChapterIDs.insert(targetChapID)
                        bodies[index] = hit
                    } else {
                        bodies[index] = body
                    }
                    updateMemoizedParagraphs(for: index)
                    if index == chapterIndex, let restoredP = pendingRestoredParagraphIndex {
                        pendingRestoredParagraphIndex = nil
                        let clamped = paragraphs.indices.contains(restoredP)
                            ? restoredP
                            : max(0, paragraphs.count - 1)
                        paragraphIndex = clamped
                        if pageMode {
                            rebuildTextKitPages(anchorParagraph: clamped)
                        } else if clamped > 0 {
                            suppressTrackingUntil = Date().addingTimeInterval(0.60)
                            let anchor = NovelParagraphAnchor(chapterIndex: index, paragraphIndex: clamped)
                            Task {
                                try? await Task.sleep(nanoseconds: 90_000_000)
                                guard myGen == inflationGeneration, !Task.isCancelled else { return }
                                pendingScrollAnchor = anchor
                            }
                        }
                    } else if pageMode && index == chapterIndex {
                        rebuildTextKitPages(anchorParagraph: paragraphIndex)
                    }
                }
                return
            }
            if let archivePath = resolvedNovelFilePath() {
                let archiveURL = URL(fileURLWithPath: archivePath)
                if epubEntries == nil {
                    epubEntries = try? ZIPStreamArchive.indexEntries(at: archiveURL)
                }
                if let body = EPUBTOCParser.loadChapterBody(entryPath: entryPath, from: archiveURL, cachedEntries: epubEntries) {
                    chapters[index].body = body
                    let key = TranslationContinue.cacheKey(chapterID: chapters[index].id, original: body)
                    if let hit = app.translatedChapterText(for: key) {
                        app.translatedChapterIDs.insert(chapters[index].id)
                        bodies[index] = hit
                    } else {
                        bodies[index] = body
                    }
                }
            }
        }
        updateMemoizedParagraphs(for: index)
    }

    /// Off-MainActor EPUB / vBook / Web chapter inflation for zero-stutter Wattpad continuous scrolling into Chapter N+1.
    private func appendNextChapterIfNeeded() async {
        guard !appendingNextChapter, let lastIdx = loadedChapterIndices.last else { return }
        guard bodies.indices.contains(lastIdx),
              !bodies[lastIdx].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        let nextIdx = lastIdx + 1
        guard chapters.indices.contains(nextIdx), !loadedChapterIndices.contains(nextIdx) else { return }
        requestedAppendChapterIndices.insert(nextIdx)
        appendingNextChapter = true
        defer { appendingNextChapter = false }

        if bodies.indices.contains(nextIdx), bodies[nextIdx].isEmpty,
           let entryPath = chapters[nextIdx].archiveEntryPath {
            if entryPath.hasPrefix("vbook://chap|") || entryPath.hasPrefix("hentaipark://novel|") || VaxUpstreamEngine.isNovelScheme(entryPath) || entryPath.hasPrefix("http://") || entryPath.hasPrefix("https://") {
                if let body = await fetchDynamicChapterTextDetailed(ref: entryPath).body,
                   chapters.indices.contains(nextIdx), bodies.indices.contains(nextIdx) {
                    chapters[nextIdx].body = body
                    let key = TranslationContinue.cacheKey(chapterID: chapters[nextIdx].id, original: body)
                    if let hit = app.translatedChapterText(for: key) {
                        app.translatedChapterIDs.insert(chapters[nextIdx].id)
                        bodies[nextIdx] = hit
                    } else {
                        bodies[nextIdx] = body
                    }
                }
            } else if let archivePath = resolvedNovelFilePath() {
                let cachedEntries = epubEntries
                let inflated = await Task.detached(priority: .userInitiated) { () -> (String?, [ZIPEntry]?) in
                    let archiveURL = URL(fileURLWithPath: archivePath)
                    let entries = cachedEntries ?? (try? ZIPStreamArchive.indexEntries(at: archiveURL))
                    let body = EPUBTOCParser.loadChapterBody(entryPath: entryPath, from: archiveURL, cachedEntries: entries)
                    return (body, entries)
                }.value
                if epubEntries == nil { epubEntries = inflated.1 }
                if let body = inflated.0, chapters.indices.contains(nextIdx), bodies.indices.contains(nextIdx) {
                    chapters[nextIdx].body = body
                    let key = TranslationContinue.cacheKey(chapterID: chapters[nextIdx].id, original: body)
                    if let hit = app.translatedChapterText(for: key) {
                        app.translatedChapterIDs.insert(chapters[nextIdx].id)
                        bodies[nextIdx] = hit
                    } else {
                        bodies[nextIdx] = body
                    }
                }
            }
        }
        guard chapters.indices.contains(nextIdx),
              bodies.indices.contains(nextIdx),
              !bodies[nextIdx].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !loadedChapterIndices.contains(nextIdx) else { return }
        updateMemoizedParagraphs(for: nextIdx)
        loadedChapterIndices.append(nextIdx)
    }

    private func periodicAutosave() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            persist()
        }
    }

    private func runAutoScroll() async {
        // Continuous vertical scroll mode is driven directly by VSync `MeineContinuousAutoScrollBridge`
        // on `UIScrollView` with zero 16pt quantization deadlock and zero 30Hz `@State` body re-renders.
    }

    private func persist() {
        guard chapters.indices.contains(chapterIndex) else { return }
        let payload = ProgressPayload.novel(
            chapterID: chapters[chapterIndex].id,
            paragraphIndex: paragraphIndex,
            workPercent: currentWorkPercent
        )
        app.saveProgress(ProgressSnapshot(ref: app.mediaRef(sourceID: sourceID, item: item), updatedAt: Date(), payload: payload))
    }

    // MARK: - Translation Execution with TextKit 2 Character Anchor Lock

    private func translateCurrentChapter() {
        guard chapters.indices.contains(chapterIndex) else { return }
        inflateLazyChapterIfNeeded(index: chapterIndex)
        let chapter = chapters[chapterIndex]
        // Always translate from original source chapter.body (never re-translate an already-translated buffer)
        let source = chapter.body
        if translateMode == .appleOffline {
            let rawParts = NovelParagraphs.split(source)
            appleText = rawParts.indices.contains(paragraphIndex) ? rawParts[paragraphIndex] : source
            showAppleSheet = true
            return
        }
        let segments = NovelParagraphs.split(source)
        batchTask?.cancel()
        remainingBatchIndices = [chapterIndex]
        batchTask = Task {
            await translateSegmentsInPlace(
                segments: segments.isEmpty ? [source] : segments,
                chapterIndex: chapterIndex,
                chapterID: chapter.id,
                originalRaw: source
            )
            remainingBatchIndices = []
        }
    }

    private func continueRemaining() {
        guard chapters.indices.contains(chapterIndex) else { return }
        let slice = Array(chapterIndex..<chapters.count)
        batchTask?.cancel()
        batchTask = Task { await translateBatch(indices: slice, skipCached: true) }
    }

    private func translateNextChapters(count: Int) {
        guard chapters.indices.contains(chapterIndex) else { return }
        let end = min(chapters.count, chapterIndex + max(1, count))
        let slice = Array(chapterIndex..<end)
        batchTask?.cancel()
        batchTask = Task { await translateBatch(indices: slice, skipCached: true) }
    }

    private func translateAll() {
        let all = Array(chapters.indices)
        batchTask?.cancel()
        batchTask = Task { await translateBatch(indices: all, skipCached: false) }
    }

    private func ensureChapterBodyLoaded(index idx: Int) async {
        guard chapters.indices.contains(idx) else { return }
        if !chapters[idx].body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        inflateLazyChapterIfNeeded(index: idx)
        if !chapters[idx].body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        guard let entryPath = chapters[idx].archiveEntryPath else { return }
        if entryPath.hasPrefix("vbook://chap|") || entryPath.hasPrefix("hentaipark://novel|")
            || VaxUpstreamEngine.isNovelScheme(entryPath)
            || entryPath.hasPrefix("http://") || entryPath.hasPrefix("https://") {
            let result = await fetchDynamicChapterTextDetailed(ref: entryPath)
            if let fetched = result.body, !fetched.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               chapters.indices.contains(idx) {
                chapters[idx].body = fetched
                if bodies.indices.contains(idx) && bodies[idx].isEmpty {
                    bodies[idx] = fetched
                    updateMemoizedParagraphs(for: idx)
                }
            }
        }
    }

    private func summarizeCurrentChapterWithAI() {
        guard !isSummarizingChapter, chapters.indices.contains(chapterIndex) else { return }
        inflateLazyChapterIfNeeded(index: chapterIndex)
        let chapter = chapters[chapterIndex]
        let bodyText = bodies.indices.contains(chapterIndex) && !bodies[chapterIndex].isEmpty
            ? bodies[chapterIndex]
            : chapter.body
        let trimmed = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            app.showHUD("Chương hiện tại chưa có nội dung để tóm tắt")
            return
        }
        isSummarizingChapter = true
        chapterSummaryText = nil
        showChapterSummarySheet = true
        let excerpt = String(trimmed.prefix(9000))
        let bookTitle = item.title
        let chapTitle = chapter.title
        Task {
            defer { isSummarizingChapter = false }
            let cfg = await app.ensureFreshActiveAIConfig()
            do {
                let answer: String
                if cfg.provider == .localOnDevice {
                    answer = try await OnDeviceLocalTextAIEngine.shared.summarizeChapter(
                        text: excerpt,
                        chapterTitle: chapTitle
                    )
                } else {
                    let sys = "Bạn là biên tập viên truyện giàu kinh nghiệm. Hãy tóm tắt súc tích bằng tiếng Việt (3–6 gạch đầu dòng): sự kiện chính, nhân vật xuất hiện và quan hệ/xưng hô đáng chú ý để dùng làm bối cảnh dịch chương tiếp theo."
                    let usr = "Truyện: \(bookTitle)\nChương: \(chapTitle)\n\nNội dung:\n\(excerpt)"
                    answer = try await AIGatewayClient.shared.completePrompt(
                        system: sys,
                        user: usr,
                        using: cfg,
                        timeoutSeconds: 35
                    )
                }
                let cleaned = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                chapterSummaryText = cleaned.isEmpty ? "AI không trả về nội dung tóm tắt." : cleaned
            } catch {
                showChapterSummarySheet = false
                app.showError("Không tóm tắt được bằng AI: \(error.localizedDescription)")
            }
        }
    }

    private func translateBatch(indices: [Int], skipCached: Bool) async {
        if translateMode == .appleOffline {
            if let firstIdx = indices.first, chapters.indices.contains(firstIdx) {
                inflateLazyChapterIfNeeded(index: firstIdx)
                let rawParts = NovelParagraphs.split(chapters[firstIdx].body)
                appleText = rawParts.prefix(6).joined(separator: "\n\n")
                showAppleSheet = true
            }
            app.showHUD("Apple Offline chỉ dịch từng đoạn.")
            return
        }
        BackgroundTranslateScheduler.syncPolicy(enabled: app.allowBackgroundTranslate)
        let total = indices.count
        remainingBatchIndices = indices
        defer {
            batchProgressText = nil
            app.activeBackgroundStatus = nil
            remainingBatchIndices = []
        }
        var completedCount = 0
        for (pos, idx) in indices.enumerated() {
            guard !Task.isCancelled, chapters.indices.contains(idx) else { break }
            remainingBatchIndices = Array(indices.dropFirst(pos))
            batchProgressText = "Đang tải chương \(pos + 1)/\(total)…"
            app.activeBackgroundStatus = batchProgressText
            await ensureChapterBodyLoaded(index: idx)
            guard !Task.isCancelled, chapters.indices.contains(idx) else { break }
            let chapter = chapters[idx]
            guard !chapter.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let cacheKey = TranslationContinue.cacheKey(chapterID: chapter.id, original: chapter.body)
            if skipCached, let cached = app.translatedChapterText(for: cacheKey) {
                app.translatedChapterIDs.insert(chapter.id)
                if bodies.indices.contains(idx) && bodies[idx] != cached {
                    bodies[idx] = cached
                    updateMemoizedParagraphs(for: idx)
                }
                completedCount += 1
                continue
            }
            batchProgressText = "Đang dịch chương \(pos + 1)/\(total)…"
            app.activeBackgroundStatus = batchProgressText
            let segments = NovelParagraphs.split(chapter.body)
            let ok = await translateSegmentsInPlace(
                segments: segments.isEmpty ? [chapter.body] : segments,
                chapterIndex: idx,
                chapterID: chapter.id,
                originalRaw: chapter.body
            )
            if !ok { break }
            completedCount += 1
        }
        if !Task.isCancelled && total > 1 && completedCount > 0 {
            app.showHUD("Đã dịch xong \(completedCount)/\(total) chương")
        }
    }

    @discardableResult
    private func translateSegmentsInPlace(
        segments: [String],
        chapterIndex targetIdx: Int,
        chapterID: String,
        originalRaw: String
    ) async -> Bool {
        isTranslating = true
        defer { isTranslating = false }

        // Capture Character Anchor Lock before replacing text
        let anchorParagraph = paragraphIndex
        let oldOffset = CharacterAnchorLock.offsetFor(paragraphIndex: anchorParagraph, in: paragraphs)
        let rememberContext = app.novelReaderDefaults.autoStoryContextMemory
        let ctx = rememberContext ? app.context(for: item.id) : StoryAIContext.empty(storyID: item.id)
        let previousContext = rememberContext ? extractPreviousChapterContext(before: targetIdx) : nil

        do {
            let translated: [String]
            let usedAI: Bool
            switch translateMode {
            case .aiGateway:
                _ = await app.ensureFreshActiveAIConfig()
                translated = try await AIGatewayClient.shared.translate(
                    segments: segments,
                    context: ctx,
                    previousContext: previousContext
                )
                usedAI = true
            case .quickTrans:
                let qtNeedsAI = qtMode.usesAI && !(qtMode == .aiFreedom && qtFreedomPercent <= 0)
                if qtNeedsAI {
                    _ = await app.ensureFreshActiveAIConfig()
                }
                translated = try await QuickTransEngine.shared.translateWithMode(
                    segments: segments,
                    context: ctx,
                    mode: qtMode,
                    freedomPercent: qtFreedomPercent,
                    previousContext: previousContext
                )
                usedAI = qtNeedsAI
            case .googleWeb:
                translated = try await NonAITranslator.translateGoogleWeb(segments)
                usedAI = false
            case .deepLFree:
                translated = try await NonAITranslator.translateDeepLFree(segments, apiKey: app.aiConfig.deepLApiKey)
                usedAI = false
            case .appleOffline:
                appleText = segments.prefix(6).joined(separator: "\n\n")
                showAppleSheet = true
                return false
            }

            guard !Task.isCancelled else { return false }
            let joined = translated.joined(separator: "\n\n")
            guard !joined.isEmpty, bodies.indices.contains(targetIdx) else { return true }

            // Incremental AI Story Context Memory: scan translated chapter in background to enrich characters, pronouns & synopsis for subsequent chapters
            if usedAI && rememberContext {
                let storyID = item.id
                let seriesTitle = item.title
                let chapLabel = chapters.indices.contains(targetIdx) ? chapters[targetIdx].title : "Chương \(targetIdx + 1)"
                let aiCfg = app.aiConfig
                let appRef = app
                let origCopy = segments
                let transCopy = translated
                Task.detached(priority: .utility) {
                    let currentCtx = await MainActor.run { appRef.context(for: storyID) }
                    if let enriched = await StoryContextMemoryEngine.shared.scanAndUpdate(
                        storyID: storyID,
                        seriesTitle: seriesTitle,
                        chapterLabel: chapLabel,
                        originalExcerpts: origCopy,
                        translatedExcerpts: transCopy,
                        existingContext: currentCtx,
                        aiConfig: aiCfg,
                        isManga: false
                    ) {
                        await MainActor.run {
                            appRef.updateContext(enriched)
                        }
                    }
                }
            }

            // Scoped per-chapter cross-dissolve replacement (never dims sibling chapters in Wattpad scroll!)
            if loadedChapterIndices.contains(targetIdx) && !reduceMotion {
                withAnimation(.easeInOut(duration: 0.20)) {
                    for i in 0..<translated.count {
                        paragraphOpacities[NovelParagraphAnchor(chapterIndex: targetIdx, paragraphIndex: i)] = 0.18
                    }
                }
                try? await Task.sleep(nanoseconds: 140_000_000)
            }

            bodies[targetIdx] = joined
            updateMemoizedParagraphs(for: targetIdx)
            let key = TranslationContinue.cacheKey(chapterID: chapterID, original: originalRaw)
            app.markChapterTranslated(chapterID: chapterID, cacheKey: key, text: joined)

            // Restore exact paragraph & TextKit 2 page anchor even when translated text expands
            if targetIdx == chapterIndex {
                let lockedParagraph = min(anchorParagraph, max(translated.count - 1, 0))
                let newOffset = CharacterAnchorLock.offsetFor(paragraphIndex: lockedParagraph, in: translated)
                rebuildTextKitPages(anchorParagraph: lockedParagraph)
                if !textKitPages.isEmpty {
                    let resolved = CharacterAnchorLock.resolvedPageIndex(
                        anchorOffset: max(newOffset, oldOffset > 0 ? newOffset : 0),
                        fullText: joined,
                        pageSize: readerViewportSize,
                        fontSize: CGFloat(fontScale),
                        lineSpacing: CGFloat(lineSpacing)
                    )
                    let byParagraph = CharacterAnchorLock.pageIndex(forParagraph: lockedParagraph, in: textKitPages)
                    pageIndex = min(max(byParagraph, min(resolved, textKitPages.count - 1)), textKitPages.count - 1)
                }
                paragraphIndex = lockedParagraph
                let lockedAnchor = NovelParagraphAnchor(chapterIndex: targetIdx, paragraphIndex: lockedParagraph)
                pendingScrollAnchor = lockedAnchor
            }
            if loadedChapterIndices.contains(targetIdx) {
                withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeInOut(duration: 0.28)) {
                    for i in 0..<translated.count {
                        paragraphOpacities[NovelParagraphAnchor(chapterIndex: targetIdx, paragraphIndex: i)] = 1.0
                    }
                }
            }
            persist()
            app.persistSoon()
            return true
        } catch is CancellationError {
            return false
        } catch let error as AIGatewayError {
            app.showError(error.hudText)
            return false
        } catch {
            app.showError("Không dịch được: \(error.localizedDescription)")
            return false
        }
    }

    private func extractPreviousChapterContext(before targetIdx: Int) -> String? {
        let prevIdx = targetIdx - 1
        guard prevIdx >= 0, bodies.indices.contains(prevIdx) else { return nil }
        if bodies[prevIdx].isEmpty {
            inflateLazyChapterIfNeeded(index: prevIdx)
        }
        let raw = bodies[prevIdx].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let parts = NovelParagraphs.split(raw).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !parts.isEmpty else { return nil }
        let tail = parts.suffix(2).joined(separator: "\n")
        return String(tail.suffix(700))
    }

    // MARK: - Glossary, Presets, Fonts & TTS Helpers

    private func addGlossaryEntry() {
        let orig = glossaryOriginal.trimmingCharacters(in: .whitespacesAndNewlines)
        let trans = glossaryTranslated.trimmingCharacters(in: .whitespacesAndNewlines)
        let pron = glossaryPronoun.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !orig.isEmpty, !trans.isEmpty else { return }
        var ctx = app.context(for: item.id)
        ctx.glossary[orig] = trans
        ctx.glossaryEntries.removeAll { $0.original == orig }
        ctx.glossaryEntries.append(GlossaryEntry(original: orig, translated: trans, pronoun: pron))
        app.updateContext(ctx)
        glossaryOriginal = ""
        glossaryTranslated = ""
        glossaryPronoun = ""
    }

    private func removeGlossary(_ entry: GlossaryEntry) {
        var ctx = app.context(for: item.id)
        ctx.glossary.removeValue(forKey: entry.original)
        ctx.glossaryEntries.removeAll { $0.original == entry.original }
        app.updateContext(ctx)
    }

    private func applyPreset(_ preset: AIPresetTemplate) {
        var ctx = app.context(for: item.id)
        ctx.genrePrompt = preset.genrePrompt
        ctx.pronounRules = preset.pronounRules
        pronounRulesDraft = preset.pronounRules
        if !preset.customPrompt.isEmpty {
            ctx.customPrompt = preset.customPrompt
            customPromptDraft = preset.customPrompt
        }
        ctx.negative = preset.negative
        negativeDraft = preset.negative.joined(separator: ", ")
        app.updateContext(ctx)
        app.showHUD("Đã nạp mẫu \(preset.name)")
    }

    private func savePrompts() {
        var ctx = app.context(for: item.id)
        ctx.pronounRules = pronounRulesDraft
        ctx.storySynopsis = storySynopsisDraft
        ctx.customPrompt = customPromptDraft
        ctx.negative = negativeDraft
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        app.updateContext(ctx)
    }

    private func saveAsGlobalPreset() {
        let name = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let ctx = app.context(for: item.id)
        let preset = AIPresetTemplate(
            id: UUID().uuidString,
            name: name,
            symbol: "bookmark.circle",
            summary: ctx.pronounRules.isEmpty ? "Mẫu dịch văn học tùy chỉnh" : String(ctx.pronounRules.prefix(72)),
            genrePrompt: ctx.genrePrompt.isEmpty ? name : ctx.genrePrompt,
            pronounRules: ctx.pronounRules,
            customPrompt: ctx.customPrompt,
            negative: ctx.negative
        )
        app.presets.append(preset)
        app.persistSoon()
        newPresetName = ""
        app.showHUD("Đã lưu mẫu \(name)")
    }

    private func importCustomFont(_ url: URL) {
        do {
            let record = try CustomFontManager.importFont(from: url)
            app.customFonts.removeAll { $0.postScriptName == record.postScriptName }
            app.customFonts.append(record)
            app.theme.customFontName = record.postScriptName
            app.persistSoon()
            let pct = Int((record.vietnameseCoverage * 100).rounded())
            app.showHUD(record.supportsVietnamese
                ? "Đã nạp \(record.displayName) (Tiếng Việt \(pct)%)"
                : "Đã nạp \(record.displayName) · Cảnh báo thiếu dấu tiếng Việt (\(pct)%)")
        } catch {
            app.showError("Không đọc được tệp font .ttf/.otf.")
        }
    }

    private func addPhoneticRule() {
        let src = phoneticSource.trimmingCharacters(in: .whitespacesAndNewlines)
        let dst = phoneticTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !src.isEmpty, !dst.isEmpty else { return }
        app.phoneticRules.append(PhoneticRule(source: src, replacement: dst))
        app.persistSoon()
        phoneticSource = ""
        phoneticTarget = ""
    }

    private func startTTS(from startIndex: Int, inChapter targetChapter: Int? = nil) {
        let activeChap = targetChapter ?? chapterIndex
        guard chapters.indices.contains(activeChap) else { return }
        inflateLazyChapterIfNeeded(index: activeChap)
        let chapParas = paragraphsForChapter(activeChap)
        guard !chapParas.isEmpty else { return }
        ttsDriver.stop()
        startTTSGeneration &+= 1
        let expectedGen = startTTSGeneration
        let policy: AudioSessionPolicy = ttsMixMusic ? .ttsDuckedMusic : .ttsSolo
        let keepAmbient = ambientEngine.isRunning || app.novelAmbientSound != .off
        let voiceOverride = app.novelAIVoiceOverride
        let useAI = ttsUseGateway
        let speed = ttsSpeed
        let pitch = ttsPitch
        let dialogueMod = ttsDialogueModulation
        let mixMusic = ttsMixMusic
        let sysVoice = app.offlineTTSVoiceID.isEmpty ? app.novelSystemVoiceID : app.offlineTTSVoiceID
        let phoneticRules = app.phoneticRules
        let title = "\(item.title) · \(chapters[activeChap].title)"
        Task { @MainActor in
            await AudioSessionCoordinator.shared.request(policy)
            guard self.startTTSGeneration == expectedGen else { return }
            let gatewayCfg = useAI
                ? await app.ensureFreshActiveTTSConfig(voiceOverride: voiceOverride)
                : app.activeTTSGatewayConfig(voiceOverride: voiceOverride)
            guard self.startTTSGeneration == expectedGen else { return }
            ttsDriver.start(
                title: title,
                chapterIndex: activeChap,
                paragraphs: chapParas,
                startIndex: startIndex,
                speed: speed,
                pitch: pitch,
                dialogueModulation: dialogueMod,
                useGateway: useAI,
                gatewayConfig: gatewayCfg,
                systemVoiceID: sysVoice,
                duckBackground: mixMusic,
                keepAmbientMixed: keepAmbient,
                phoneticRules: phoneticRules,
                onParagraphChanged: { idx in
                    chapterIndex = activeChap
                    paragraphIndex = idx
                    if pageMode, !textKitPages.isEmpty {
                        pageIndex = CharacterAnchorLock.pageIndex(forParagraph: idx, in: textKitPages)
                    } else {
                        pendingScrollIsTTSFollow = true
                        pendingScrollAnchor = NovelParagraphAnchor(chapterIndex: activeChap, paragraphIndex: idx)
                    }
                },
                onChapterFinished: {
                    let nextChap = activeChap + 1
                    guard chapters.indices.contains(nextChap) else { return }
                    Task { @MainActor in
                        if !loadedChapterIndices.contains(nextChap) {
                            await appendNextChapterIfNeeded()
                        }
                        if !loadedChapterIndices.contains(nextChap) {
                            inflateLazyChapterIfNeeded(index: nextChap)
                            loadedChapterIndices.append(nextChap)
                        }
                        chapterIndex = nextChap
                        paragraphIndex = 0
                        startTTS(from: 0, inChapter: nextChap)
                    }
                },
                onError: { msg in
                    app.showError(msg)
                }
            )
            if keepAmbient {
                ambientEngine.resumeIfNeeded()
            }
        }
    }
}

// MARK: - Supporting Types & Lock-Screen TTS Driver

private enum NovelTranslateEngine: String, CaseIterable, Identifiable {
    case aiGateway
    case quickTrans
    case googleWeb
    case deepLFree
    case appleOffline

    var id: String { rawValue }
    var shortTitle: String {
        switch self {
        case .aiGateway: return "AI"
        case .quickTrans: return "QuickTrans"
        case .googleWeb: return "Google"
        case .deepLFree: return "DeepL"
        case .appleOffline: return "Apple"
        }
    }
}

private enum NovelParagraphs {
    static func split(_ body: String) -> [String] {
        body
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

struct NovelParagraphAnchor: Hashable, Comparable, Sendable {
    let chapterIndex: Int
    let paragraphIndex: Int

    var domID: String { "c\(chapterIndex)-p\(paragraphIndex)" }

    static func < (lhs: NovelParagraphAnchor, rhs: NovelParagraphAnchor) -> Bool {
        if lhs.chapterIndex != rhs.chapterIndex {
            return lhs.chapterIndex < rhs.chapterIndex
        }
        return lhs.paragraphIndex < rhs.paragraphIndex
    }
}

/// Non-observed scroll offset & visible anchor box preventing 120Hz SwiftUI body invalidation during continuous novel scroll.
@MainActor
private final class NovelScrollOffsetBox {
    var y: CGFloat = 0
    var visibleAnchors: Set<NovelParagraphAnchor> = []
    var lastPersistAt: Date = .distantPast
}

@MainActor
private final class NovelPositionTracker: ObservableObject {
    @Published var paragraphIndex: Int = 0
}

private struct NovelWorkProgressBar: View {
    var tracker: NovelPositionTracker
    var chapterIndex: Int
    var chapterCount: Int
    var paragraphCount: Int
    var tint: Color

    var body: some View {
        let percent: Double = {
            guard chapterCount > 0 else { return 0 }
            let chapFrac = Double(chapterIndex) / Double(chapterCount)
            let paraFrac = paragraphCount == 0
                ? 0
                : (Double(tracker.paragraphIndex) / Double(max(paragraphCount, 1))) / Double(chapterCount)
            return min(1, max(0, chapFrac + paraFrac))
        }()
        ProgressView(value: percent)
            .tint(tint)
    }
}

/// Fetches & caches remote novel files (EPUB, MOBI, AZW3/KF8, FB2, DOCX, RTF, PDF, TXT, HTML, JSON chapter payloads) off-MainActor for Gutendex, OPDS, REST, and Web novel sources.
enum RemoteNovelTextLoader {
    struct LoadResult: Sendable {
        var chapters: [TextChapter]
        var cachedEPUBPath: String?
    }

    private static let extendedDocumentExts: [String] = [
        "mobi", "azw3", "azw", "kf8", "fb2.zip", "fb2", "docx", "rtf", "pdf"
    ]

    private static let cacheDir: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("MeineRemoteNovels", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func load(from url: URL, fallbackTitle: String) async -> LoadResult {
        var effectiveURL = url
        let isDeferredCloud = CloudDriveResolver.isDeferredCloudURL(url)
        if isDeferredCloud {
            let resolvedDeferred = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(url)
            if resolvedDeferred.errorMessage != nil {
                return LoadResult(chapters: [], cachedEPUBPath: nil)
            }
            effectiveURL = resolvedDeferred.url
        }
        if DrivePublicResolver.isGoogleDriveDownloadURL(effectiveURL) {
            let resolved = await DrivePublicResolver.resolveDirectPlayableURL(for: effectiveURL, filenameHint: fallbackTitle)
            if resolved.errorMessage != nil {
                return LoadResult(chapters: [], cachedEPUBPath: nil)
            }
            effectiveURL = resolved.url
        }
        let useSignedInDrive = await DrivePublicResolver.shouldUseSignedInSession(for: effectiveURL)
        return await Task.detached(priority: .userInitiated) {
            let key = StableHash.sha256Hex(of: url.absoluteString)
            let epubCacheURL = cacheDir.appendingPathComponent("\(key).epub")
            if FileManager.default.fileExists(atPath: epubCacheURL.path),
               let chs = try? EPUBTOCParser.lazyIndexChapters(at: epubCacheURL), !chs.isEmpty {
                return LoadResult(chapters: chs, cachedEPUBPath: epubCacheURL.path)
            }
            for cachedExt in extendedDocumentExts {
                let docCacheURL = cacheDir.appendingPathComponent("\(key).\(cachedExt)")
                if FileManager.default.fileExists(atPath: docCacheURL.path) {
                    let chs = DocumentTextExtractor.extractChapters(from: docCacheURL)
                    if !chs.isEmpty {
                        return LoadResult(chapters: chs, cachedEPUBPath: nil)
                    }
                }
            }
            let textCacheURL = cacheDir.appendingPathComponent("\(key).txt")
            if FileManager.default.fileExists(atPath: textCacheURL.path),
               let cached = try? String(contentsOf: textCacheURL, encoding: .utf8),
               !cached.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               !isProbableErrorPageText(cached) {
                return LoadResult(chapters: HeuristicChapterSplitter.split(cached), cachedEPUBPath: nil)
            }

            let activeSession = useSignedInDrive ? GoogleDriveAuthSession.shared.dataSession : MeineNetwork.apiSession
            var req = URLRequest(url: effectiveURL)
            req.timeoutInterval = 25
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard var (data, resp) = try? await activeSession.data(for: req) else {
                return LoadResult(chapters: [], cachedEPUBPath: nil)
            }
            if isDeferredCloud,
               let http = resp as? HTTPURLResponse,
               (http.statusCode == 401 || http.statusCode == 403 || http.statusCode == 410) {
                let refreshed = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(url, forceRefresh: true)
                if refreshed.errorMessage == nil {
                    var retryReq = URLRequest(url: refreshed.url)
                    retryReq.timeoutInterval = 25
                    retryReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                    CloudHTTPAuthRegistry.shared.apply(to: &retryReq)
                    if let (retryData, retryResp) = try? await MeineNetwork.apiSession.data(for: retryReq) {
                        data = retryData
                        resp = retryResp
                    }
                }
            }
            guard (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  !data.isEmpty else {
                return LoadResult(chapters: [], cachedEPUBPath: nil)
            }

            let httpResp = resp as? HTTPURLResponse
            let contentType = (httpResp?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let contentDisposition = (httpResp?.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased()
            let isZipMagic = data.prefix(4) == Data([0x50, 0x4B, 0x03, 0x04])

            // Detect remote MOBI, AZW3/KF8, FB2/FB2.ZIP, DOCX, RTF, PDF before EPUB/HTML fallbacks
            if let detectedDocExt = detectExtendedDocumentExtension(
                originalURL: url,
                effectiveURL: effectiveURL,
                contentType: contentType,
                contentDisposition: contentDisposition,
                data: data,
                isZipMagic: isZipMagic
            ) {
                let docCacheURL = cacheDir.appendingPathComponent("\(key).\(detectedDocExt)")
                try? data.write(to: docCacheURL, options: .atomic)
                let extracted = DocumentTextExtractor.extractChapters(from: docCacheURL)
                if !extracted.isEmpty {
                    return LoadResult(chapters: extracted, cachedEPUBPath: nil)
                }
            }

            if isZipMagic || contentType.contains("epub") || effectiveURL.pathExtension.lowercased() == "epub" {
                try? data.write(to: epubCacheURL, options: .atomic)
                if let chs = try? EPUBTOCParser.lazyIndexChapters(at: epubCacheURL), !chs.isEmpty {
                    return LoadResult(chapters: chs, cachedEPUBPath: epubCacheURL.path)
                }
            }

            let decodedRaw = TextEncodingDecoder.decode(data)
            let trimmedPrefix = decodedRaw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let looksJSON = contentType.contains("json")
                || trimmedPrefix.hasPrefix("{")
                || trimmedPrefix.hasPrefix("[")

            // JSON API chapter response fallback (`body`/`content`/`text` or `chapters[]`) including text/plain JSON
            if looksJSON, let json = JSONValue.decodeFast(from: data) {
                if let chArr = json["chapters"]?.array ?? json["data"]?["chapters"]?.array, !chArr.isEmpty {
                    let mapped: [TextChapter] = chArr.enumerated().compactMap { idx, entry in
                        let title = entry["title"]?.string ?? entry["name"]?.string ?? "Chương \(idx + 1)"
                        let body = entry["body"]?.string ?? entry["content"]?.string ?? entry["text"]?.string ?? ""
                        guard !body.isEmpty else { return nil }
                        return TextChapter(id: "rm-ch-\(idx)", title: title, body: stripHTMLIfNeeded(body))
                    }
                    if !mapped.isEmpty { return LoadResult(chapters: mapped, cachedEPUBPath: nil) }
                }
                if let body = json["body"]?.string ?? json["content"]?.string ?? json["data"]?["content"]?.string ?? json["text"]?.string,
                   !body.isEmpty {
                    let clean = stripHTMLIfNeeded(body)
                    guard !clean.isEmpty else { return LoadResult(chapters: [], cachedEPUBPath: nil) }
                    try? clean.write(to: textCacheURL, atomically: true, encoding: .utf8)
                    return LoadResult(chapters: HeuristicChapterSplitter.split(clean), cachedEPUBPath: nil)
                }
            }

            guard let rawText = decodedRaw else {
                return LoadResult(chapters: [], cachedEPUBPath: nil)
            }
            let lowerHTML = rawText.lowercased()
            let looksHTML = contentType.contains("html") || lowerHTML.contains("<html") || lowerHTML.contains("<body") || lowerHTML.contains("<p>")
            if looksHTML && isProbableErrorOrChallengeHTML(lowerHTML) {
                return LoadResult(chapters: [], cachedEPUBPath: nil)
            }

            let cleaned: String
            if looksHTML {
                let doc = HTMLParser.parse(rawText, baseURL: effectiveURL)
                let domExtracted = CSSWebScraperEngine.extractChapterText(doc: doc, selector: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !domExtracted.isEmpty && !isProbableErrorPageText(domExtracted) {
                    cleaned = domExtracted
                } else {
                    cleaned = stripHTMLIfNeeded(rawText)
                }
            } else {
                cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard !cleaned.isEmpty, !isProbableErrorPageText(cleaned) else {
                return LoadResult(chapters: [], cachedEPUBPath: nil)
            }
            try? cleaned.write(to: textCacheURL, atomically: true, encoding: .utf8)
            let split = HeuristicChapterSplitter.split(cleaned)
            if split.count == 1, split[0].title == "Chương 1", !fallbackTitle.isEmpty {
                return LoadResult(chapters: [TextChapter(id: split[0].id, title: fallbackTitle, body: split[0].body)], cachedEPUBPath: nil)
            }
            return LoadResult(chapters: split, cachedEPUBPath: nil)
        }.value
    }

    private static func detectExtendedDocumentExtension(
        originalURL: URL,
        effectiveURL: URL,
        contentType: String,
        contentDisposition: String,
        data: Data,
        isZipMagic: Bool
    ) -> String? {
        let candidateNames = [
            effectiveURL.lastPathComponent.lowercased(),
            originalURL.lastPathComponent.lowercased(),
            contentDisposition
        ]
        for name in candidateNames {
            if name.contains(".fb2.zip") {
                return "fb2.zip"
            }
        }
        let directExts: [String] = ["mobi", "azw3", "azw", "kf8", "fb2", "docx", "rtf", "pdf"]
        for urlCandidate in [effectiveURL, originalURL] {
            let ext = urlCandidate.pathExtension.lowercased()
            if directExts.contains(ext) {
                return ext
            }
        }
        for ext in directExts where contentDisposition.contains(".\(ext)") {
            return ext
        }

        // Magic-byte inspection (handles extensionless cloud/Drive/OPDS URLs cleanly)
        if data.prefix(4) == Data("%PDF".utf8) || contentType.contains("application/pdf") {
            return "pdf"
        }
        if data.prefix(5) == Data("{\\rtf".utf8) || contentType.contains("rtf") {
            return "rtf"
        }
        if data.count >= 68 {
            let pdbSlice = data.subdata(in: (data.startIndex + 60)..<(data.startIndex + 68))
            if let ident = String(data: pdbSlice, encoding: .ascii),
               ident == "BOOKMOBI" || ident == "TEXtREAd" {
                return "mobi"
            }
        }
        if contentType.contains("x-mobipocket-ebook") || contentType.contains("vnd.amazon.ebook") {
            return "mobi"
        }
        if contentType.contains("fictionbook") {
            return isZipMagic ? "fb2.zip" : "fb2"
        }
        if contentType.contains("wordprocessingml") {
            return "docx"
        }
        if isZipMagic {
            if let entries = try? ZIPStreamArchive.indexEntries(in: data) {
                if entries.contains(where: { $0.name.lowercased() == "word/document.xml" }) {
                    return "docx"
                }
                if entries.contains(where: { !$0.isDirectory && !$0.isSystemJunk && $0.name.lowercased().hasSuffix(".fb2") }) {
                    return "fb2.zip"
                }
            }
        } else if let head = String(data: data.prefix(512), encoding: .utf8) ?? String(data: data.prefix(512), encoding: .isoLatin1),
                  head.lowercased().contains("<fictionbook") {
            return "fb2"
        }
        return nil
    }

    private static func isProbableErrorOrChallengeHTML(_ lowerHTML: String) -> Bool {
        let markers = [
            "cf-browser-verification",
            "just a moment...",
            "checking your browser",
            "enable javascript and cookies",
            "attention required! | cloudflare",
            "access denied",
            "403 forbidden",
            "404 not found",
            "google drive - quota exceeded",
            "can't scan this file for viruses"
        ]
        if markers.contains(where: { lowerHTML.contains($0) }) {
            return true
        }
        return false
    }

    private static func isProbableErrorPageText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let lower = trimmed.lowercased()
        if trimmed.count < 240 && (lower.contains("403 forbidden") || lower.contains("404 not found") || lower.contains("access denied") || lower.contains("just a moment") || lower.contains("checking your browser")) {
            return true
        }
        return false
    }

    private static func stripHTMLIfNeeded(_ raw: String) -> String {
        guard raw.contains("<") else { return raw }
        var s = raw
            .replacingOccurrences(of: #"(?is)<(script|style|nav|header|footer|aside|noscript)[^>]*>.*?</\1>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)</(p|div|h1|h2|h3|h4|li|blockquote|section|article)>"#, with: "\n\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        s = MediaFolderGrouper.decodeHTMLEntities(s)
        s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Heterogeneous gapless PCM clause streamer for Local On-Device TTS (`24,000 Hz` VieNeu & `22,050 Hz` TTSVN).
/// Plays Clause 0 immediately in ~0.5s while Clauses 1..K enqueue behind it, reconnecting `AVAudioPlayerNode` safely
/// whenever sample rate changes and using `.dataPlayedBack` + `playbackGeneration` so paragraph endings are never clipped.
/// Streaming per-paragraph prefetch buffer: chunks are persisted immediately as they arrive
/// (immune to outer lookahead cancellation!) and can be promoted mid-flight so Clause 0 plays
/// with 0 ms wait instead of blocking until the entire paragraph finishes synthesizing.
private final class AtomicPriorityBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int

    init(_ initial: Int) {
        self.value = initial
    }

    func get() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: Int) {
        lock.lock()
        value = newValue
        lock.unlock()
    }
}

@MainActor
private final class PrefetchedParagraphStream {
    let index: Int
    private(set) var chunks: [LocalTTSPCMClauseChunk] = []
    private(set) var isFinished = false
    private(set) var error: Error?
    var task: Task<Void, Never>?
    var onChunkArrived: ((LocalTTSPCMClauseChunk) -> Void)?
    var onFinished: ((Error?) -> Void)?
    private let priorityBox = AtomicPriorityBox(0)

    var priorityProvider: @Sendable () -> Int {
        let box = priorityBox
        return { box.get() }
    }

    init(index: Int) {
        self.index = index
    }

    func promoteToForeground() {
        priorityBox.set(2)
    }

    func append(_ chunk: LocalTTSPCMClauseChunk) {
        chunks.append(chunk)
        onChunkArrived?(chunk)
    }

    func finish(error: Error? = nil) {
        guard !isFinished else { return }
        isFinished = true
        self.error = error
        let cb = onFinished
        onChunkArrived = nil
        onFinished = nil
        cb?(error)
    }

    func cancel() {
        task?.cancel()
        task = nil
        onChunkArrived = nil
        onFinished = nil
    }
}

@MainActor
private final class LocalClauseStreamPlayer {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let timePitchNode = AVAudioUnitTimePitch()
    private var attached = false
    private var connectedSampleRate: Double = 0
    private var playbackRate: Double = 1.0
    private var playbackGeneration: UInt64 = 0
    private var scheduledBuffersInFlight: Int = 0
    private var nextBufferID: UInt64 = 0
    private var completionCallbacks: [UInt64: () -> Void] = [:]
    private var configObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?

    init() {
        timePitchNode.pitch = 0.0
        timePitchNode.overlap = 8.0
        timePitchNode.rate = 1.0
        timePitchNode.bypass = true

        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.connectedSampleRate = 0
            }
        }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated {
                if typeRaw == AVAudioSession.InterruptionType.ended.rawValue {
                    try? self?.engine.start()
                    if (self?.scheduledBuffersInFlight ?? 0) > 0 {
                        self?.playerNode.play()
                    }
                }
            }
        }
    }

    deinit {
        if let obs = configObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = interruptionObserver { NotificationCenter.default.removeObserver(obs) }
    }

    /// Updates live playback speed (`0.5x–2.0x`) instantaneously with 0 ms latency and preserved pitch.
    /// Automatically engages hardware bypass at `1.0x` for bit-perfect 0.000% THD neural output.
    func setPlaybackRate(_ rate: Double) {
        let clamped = max(0.5, min(2.2, rate))
        playbackRate = clamped
        if abs(clamped - 1.0) < 0.015 {
            timePitchNode.rate = 1.0
            timePitchNode.bypass = true
        } else {
            timePitchNode.rate = Float(clamped)
            timePitchNode.bypass = false
        }
    }

    /// Starts a fresh playback session, stopping any previously playing audio.
    func beginSession() -> UInt64 {
        playbackGeneration &+= 1
        scheduledBuffersInFlight = 0
        completionCallbacks.removeAll()
        if attached {
            if playerNode.isPlaying {
                playerNode.stop()
            }
            timePitchNode.reset()
        }
        return playbackGeneration
    }

    func currentGeneration() -> UInt64 {
        playbackGeneration
    }

    /// Schedules a PCM clause chunk directly onto `AVAudioPlayerNode`'s hardware FIFO queue.
    /// Multiple consecutive paragraphs can be pre-chained in the same `sessionGeneration` with 0.0 ms hardware gap;
    /// `onPlayedBack` fires strictly when this specific buffer finishes playing out of the speaker.
    func enqueue(
        chunk: LocalTTSPCMClauseChunk,
        generation: UInt64,
        onPlayedBack: (() -> Void)? = nil
    ) throws {
        guard generation == playbackGeneration, !chunk.pcmSamples.isEmpty else { return }
        let sr = Double(max(8_000, chunk.sampleRate))
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1) else { return }

        if !attached {
            engine.attach(playerNode)
            engine.attach(timePitchNode)
            attached = true
        }
        if abs(connectedSampleRate - sr) > 0.5 {
            if playerNode.isPlaying {
                playerNode.stop()
            }
            playerNode.reset()
            if engine.isRunning {
                engine.pause()
            }
            engine.disconnectNodeOutput(playerNode)
            engine.disconnectNodeOutput(timePitchNode)
            engine.connect(playerNode, to: timePitchNode, format: format)
            engine.connect(timePitchNode, to: engine.mainMixerNode, format: format)
            setPlaybackRate(playbackRate)
            connectedSampleRate = sr
        }
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }

        let frameCount = AVAudioFrameCount(chunk.pcmSamples.count)
        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return }
        pcmBuffer.frameLength = frameCount
        if let dst = pcmBuffer.floatChannelData?[0] {
            chunk.pcmSamples.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    dst.update(from: base, count: src.count)
                }
            }
        }

        scheduledBuffersInFlight += 1
        NovelBackgroundMusicEngine.shared.notifyTTSSpeechActivity(true)
        let capturedGen = generation
        let capturedCallbackID: UInt64
        if let onPlayedBack {
            nextBufferID &+= 1
            if nextBufferID == 0 { nextBufferID = 1 }
            capturedCallbackID = nextBufferID
            completionCallbacks[capturedCallbackID] = onPlayedBack
        } else {
            capturedCallbackID = 0
        }
        playerNode.scheduleBuffer(pcmBuffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.playbackGeneration == capturedGen else { return }
                self.scheduledBuffersInFlight = max(0, self.scheduledBuffersInFlight - 1)
                if self.scheduledBuffersInFlight == 0 {
                    NovelBackgroundMusicEngine.shared.notifyTTSSpeechActivity(false)
                }
                if capturedCallbackID != 0,
                   let cb = self.completionCallbacks.removeValue(forKey: capturedCallbackID) {
                    cb()
                }
            }
        }
        if !playerNode.isPlaying {
            playerNode.play()
        }
    }

    /// Enqueues a tiny 1 ms silent completion marker in exact FIFO order (fallback when a stream ends without matching `clauseIndex == totalClauses - 1`).
    func enqueueCompletionMarker(generation: UInt64, onPlayedBack: @escaping () -> Void) {
        guard generation == playbackGeneration else { return }
        let sr = connectedSampleRate > 0 ? connectedSampleRate : 24_000
        let tiny = LocalTTSPCMClauseChunk(
            pcmSamples: [Float](repeating: 0, count: max(16, Int(sr * 0.001))),
            sampleRate: Int(sr),
            clauseIndex: 0,
            totalClauses: 1
        )
        if (try? enqueue(chunk: tiny, generation: generation, onPlayedBack: onPlayedBack)) == nil {
            onPlayedBack()
        }
    }

    func stop() {
        playbackGeneration &+= 1
        scheduledBuffersInFlight = 0
        completionCallbacks.removeAll()
        if attached {
            playerNode.stop()
            playerNode.reset()
            timePitchNode.reset()
        }
        if engine.isRunning {
            engine.pause()
        }
    }
}

@MainActor
final class NovelTTSDriver: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate, ObservableObject {
    @Published var isSpeaking = false
    @Published var activeChapterIndex = 0
    @Published var activeParagraph = 0

    private let synthesizer = AVSpeechSynthesizer()
    private let localStreamPlayer = LocalClauseStreamPlayer()
    private var audioPlayer: AVAudioPlayer?
    private var keepAlivePlayer: AVAudioPlayer?
    private var bgTaskID: UIBackgroundTaskIdentifier = .invalid
    private var lookaheadTasks: [Int: Task<Data, Error>] = [:]
    private var cloudSynthesizedSpeeds: [Int: Double] = [:]
    private var cloudActiveAudioBaseSpeed: Double = 1.0
    private var localPCMCache: [Int: [LocalTTSPCMClauseChunk]] = [:]
    private var localPrefetchStreams: [Int: PrefetchedParagraphStream] = [:]
    private var localLookaheadTask: Task<Void, Never>?
    private var localSessionGen: UInt64 = 0
    private var preChainedParagraphIndices: Set<Int> = []
    private var highestScheduledParagraph: Int = -1
    private var currentParagraphStreamingIndex: Int? = nil
    private var holdsLocalRuntimeLease = false
    private var paragraphs: [String] = []
    private var speed: Double = 1.0
    private var pitch: Double = 1.0
    private var dialogueModulation = true
    private var useGateway = false
    private var gatewayConfig: AIGatewayConfig = .empty
    private var systemVoiceID: String = ""
    private var phoneticRules: [PhoneticRule] = []
    private var onParagraphChanged: ((Int) -> Void)?
    private var onChapterFinished: (() -> Void)?
    private var onError: ((String) -> Void)?
    private var gatewayTask: Task<Void, Never>?
    private var activeSegmentQueue: [TTSSegment] = []

    /// Tiny 0.4s 8kHz 16-bit mono silent PCM WAV used to hold the iOS `.playback` audio session alive across Cloud HTTP inter-paragraph gaps.
    private static let silentKeepAliveWAVData: Data = {
        let sampleRate: UInt32 = 8000
        let numSamples: UInt32 = 3200
        let dataBytes: UInt32 = numSamples * 2
        let riffChunkSize: UInt32 = 36 + dataBytes
        var out = Data(capacity: Int(44 + dataBytes))
        out.append(contentsOf: [0x52, 0x49, 0x46, 0x46])
        withUnsafeBytes(of: riffChunkSize.littleEndian) { out.append(contentsOf: $0) }
        out.append(contentsOf: [0x57, 0x41, 0x56, 0x45])
        out.append(contentsOf: [0x66, 0x6D, 0x74, 0x20])
        withUnsafeBytes(of: UInt32(16).littleEndian) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(1).littleEndian) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(1).littleEndian) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: sampleRate.littleEndian) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: (sampleRate * 2).littleEndian) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(2).littleEndian) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(16).littleEndian) { out.append(contentsOf: $0) }
        out.append(contentsOf: [0x64, 0x61, 0x74, 0x61])
        withUnsafeBytes(of: dataBytes.littleEndian) { out.append(contentsOf: $0) }
        out.append(Data(count: Int(dataBytes)))
        return out
    }()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    private static func isSpeakableParagraph(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("[MEINE_IMG]") else { return false }
        return VietnameseIPAEngine.hasSpeakableContent(trimmed)
    }

    func start(
        title: String,
        chapterIndex: Int = 0,
        paragraphs: [String],
        startIndex: Int,
        speed: Double,
        pitch: Double,
        dialogueModulation: Bool,
        useGateway: Bool,
        gatewayConfig: AIGatewayConfig = .empty,
        systemVoiceID: String = "",
        duckBackground: Bool,
        keepAmbientMixed: Bool = false,
        phoneticRules: [PhoneticRule],
        onParagraphChanged: @escaping (Int) -> Void,
        onChapterFinished: (() -> Void)? = nil,
        onError: @escaping (String) -> Void
    ) {
        stop()
        guard !paragraphs.isEmpty else { return }
        self.activeChapterIndex = chapterIndex
        self.paragraphs = paragraphs
        self.activeParagraph = min(max(startIndex, 0), paragraphs.count - 1)
        self.speed = max(0.5, min(2.2, speed))
        self.pitch = pitch
        self.localStreamPlayer.setPlaybackRate(self.speed)
        self.dialogueModulation = dialogueModulation
        self.useGateway = useGateway
        self.gatewayConfig = gatewayConfig
        self.systemVoiceID = systemVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.phoneticRules = phoneticRules
        self.onParagraphChanged = onParagraphChanged
        self.onChapterFinished = onChapterFinished
        self.onError = onError

        if useGateway && gatewayConfig.provider == .localOnDevice {
            holdsLocalRuntimeLease = true
            LocalAIRuntimeEngine.shared.acquireRuntimeLease(owner: "novel.tts")
        }

        let hasInternalBGM = NovelBackgroundMusicEngine.shared.isEnabled
        let options: AVAudioSession.CategoryOptions
        if duckBackground {
            options = [.duckOthers, .mixWithOthers]
        } else if keepAmbientMixed || hasInternalBGM {
            options = [.mixWithOthers]
        } else {
            options = []
        }
        let mode: AVAudioSession.Mode = (keepAmbientMixed || hasInternalBGM) ? .default : .spokenAudio
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: mode, options: options)
        try? AVAudioSession.sharedInstance().setActive(true)

        configureLockScreen(title: title)
        isSpeaking = true
        NovelBackgroundMusicEngine.shared.notifyTTSSessionStarted()
        speakCurrentParagraph(gaplessContinuation: false)
    }

    /// Applies reading speed changes instantaneously (0 ms latency) to active playback across Local Neural TTS, Cloud Audio, and System Speech.
    func updateLiveSpeed(_ newSpeed: Double) {
        let clamped = max(0.5, min(2.2, newSpeed))
        self.speed = clamped
        localStreamPlayer.setPlaybackRate(clamped)
        if let player = audioPlayer {
            player.enableRate = true
            let relRate = max(0.5, min(2.0, clamped / max(0.5, cloudActiveAudioBaseSpeed)))
            player.rate = Float(relRate)
        }
    }

    /// Updates target pitch live for upcoming utterances (manual pitch slider).
    func updateLivePitch(_ newPitch: Double) {
        self.pitch = max(0.65, min(1.5, newPitch))
    }

    func stop() {
        gatewayTask?.cancel()
        gatewayTask = nil
        localLookaheadTask?.cancel()
        localLookaheadTask = nil
        for (_, stream) in localPrefetchStreams { stream.cancel() }
        localPrefetchStreams.removeAll()
        localPCMCache.removeAll()
        preChainedParagraphIndices.removeAll()
        highestScheduledParagraph = -1
        currentParagraphStreamingIndex = nil
        localSessionGen = 0
        for (_, t) in lookaheadTasks { t.cancel() }
        lookaheadTasks.removeAll()
        cloudSynthesizedSpeeds.removeAll()
        cloudActiveAudioBaseSpeed = 1.0
        localStreamPlayer.stop()
        synthesizer.stopSpeaking(at: .immediate)
        audioPlayer?.stop()
        audioPlayer = nil
        stopKeepAliveAndBackgroundTask()
        activeSegmentQueue.removeAll()
        if holdsLocalRuntimeLease {
            holdsLocalRuntimeLease = false
            LocalAIRuntimeEngine.shared.releaseRuntimeLease(owner: "novel.tts")
        }
        isSpeaking = false
        NovelBackgroundMusicEngine.shared.notifyTTSSpeakingChanged(false)
    }

    private func startKeepAliveAndBackgroundTask(needsSilentWAV: Bool) {
        if needsSilentWAV {
            if keepAlivePlayer == nil, let kp = try? AVAudioPlayer(data: Self.silentKeepAliveWAVData) {
                kp.numberOfLoops = -1
                kp.volume = 0.0001
                kp.prepareToPlay()
                kp.play()
                keepAlivePlayer = kp
            } else if keepAlivePlayer?.isPlaying == false {
                keepAlivePlayer?.play()
            }
        }
        if bgTaskID == .invalid {
            bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "meine.novel.tts") { [weak self] in
                Task { @MainActor [weak self] in
                    self?.endBackgroundTaskOnly()
                }
            }
        }
    }

    private func endBackgroundTaskOnly() {
        if bgTaskID != .invalid {
            let old = bgTaskID
            bgTaskID = .invalid
            UIApplication.shared.endBackgroundTask(old)
        }
    }

    private func stopKeepAliveAndBackgroundTask() {
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
        endBackgroundTaskOnly()
    }

    private func cloudSynthesisTask(forParagraph index: Int) -> Task<Data, Error>? {
        guard paragraphs.indices.contains(index) else { return nil }
        if let existing = lookaheadTasks[index] {
            return existing
        }
        let raw = paragraphs[index]
        guard Self.isSpeakableParagraph(raw) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let spoken = PhoneticMiddleware.rewrite(trimmed, customRules: phoneticRules)
        let cfg = gatewayConfig
        let spd = speed
        let ptc = pitch
        let task = Task<Data, Error> {
            try await AIGatewayClient.shared.synthesizeSpeech(text: spoken, speed: spd, pitch: ptc, using: cfg)
        }
        lookaheadTasks[index] = task
        cloudSynthesizedSpeeds[index] = spd
        return task
    }

    private func scheduleCloudLookahead(after currentIdx: Int) {
        for k in Array(lookaheadTasks.keys) where k < currentIdx {
            lookaheadTasks.removeValue(forKey: k)?.cancel()
            cloudSynthesizedSpeeds.removeValue(forKey: k)
        }
        for offset in 1...2 {
            let nextIdx = currentIdx + offset
            if paragraphs.indices.contains(nextIdx) {
                _ = cloudSynthesisTask(forParagraph: nextIdx)
            }
        }
    }

    /// Computes crisp, natural Vietnamese audiobook pause at paragraph breaks (0ms on final paragraph).
    /// Calibrated with tight 14ms/20ms RMS edge trimming + 0.0ms sample-exact AVAudioPlayerNode ring pre-chaining
    /// so line/paragraph transitions match real Vietnamese narrators without sluggish dead air!
    static func paragraphTrailingPauseMs(for index: Int, in paragraphs: [String]) -> Int {
        guard paragraphs.indices.contains(index) else { return 0 }
        let hasNextSpoken = paragraphs[(index + 1)...].contains { isSpeakableParagraph($0) }
        guard hasNextSpoken else { return 0 }
        let trimmed = paragraphs[index].trimmingCharacters(in: .whitespacesAndNewlines)
        if VietnameseIPAEngine.isChapterOrSectionHeading(trimmed) {
            return 190
        }
        if trimmed.hasSuffix("...") || trimmed.hasSuffix("…") {
            return 195
        }
        let startsDialogue = trimmed.hasPrefix("—") || trimmed.hasPrefix("-") || trimmed.hasPrefix("–") || trimmed.hasPrefix("\"") || trimmed.hasPrefix("“")
        if startsDialogue && trimmed.count <= 90 {
            return 120
        }
        return 155
    }

    private func nextSpeakableParagraphIndex(after index: Int) -> Int? {
        var probe = max(0, index + 1)
        while probe < paragraphs.count {
            if Self.isSpeakableParagraph(paragraphs[probe]) {
                return probe
            }
            probe += 1
        }
        return nil
    }

    private func makeParagraphCompletion(idx: Int, sessionGen: UInt64) -> () -> Void {
        { [weak self] in
            self?.handleParagraphPlaybackCompleted(idx: idx, sessionGen: sessionGen)
        }
    }

    /// Pre-chains up to 3 already-synthesized upcoming paragraphs directly onto `AVAudioPlayerNode`'s hardware FIFO queue
    /// while the current paragraph is still playing — eliminating HAL drain stalls even across rapid short dialogue bursts!
    private func chainReadyNextParagraphs(sessionGen: UInt64) {
        guard isSpeaking,
              sessionGen != 0,
              sessionGen == localSessionGen,
              currentParagraphStreamingIndex == nil,
              highestScheduledParagraph >= 0 else { return }

        var chainedAny = false
        while preChainedParagraphIndices.count < 3 {
            guard let nextIdx = nextSpeakableParagraphIndex(after: highestScheduledParagraph) else { break }
            guard let cachedChunks = localPCMCache.removeValue(forKey: nextIdx), !cachedChunks.isEmpty else { break }
            do {
                let lastPos = cachedChunks.count - 1
                for (pos, chunk) in cachedChunks.enumerated() {
                    let cb: (() -> Void)?
                    if pos == lastPos {
                        cb = makeParagraphCompletion(idx: nextIdx, sessionGen: sessionGen)
                    } else {
                        cb = nil
                    }
                    try localStreamPlayer.enqueue(
                        chunk: chunk,
                        generation: sessionGen,
                        onPlayedBack: cb
                    )
                }
                preChainedParagraphIndices.insert(nextIdx)
                highestScheduledParagraph = nextIdx
                chainedAny = true
            } catch {
                localPCMCache[nextIdx] = cachedChunks
                break
            }
        }
        if chainedAny {
            scheduleLocalLookahead(after: max(activeParagraph, highestScheduledParagraph))
        }
    }

    private func handleParagraphPlaybackCompleted(idx: Int, sessionGen: UInt64) {
        guard isSpeaking, sessionGen == localSessionGen else { return }
        preChainedParagraphIndices.remove(idx)
        guard let nextSpeakable = nextSpeakableParagraphIndex(after: idx) else {
            let finishedCallback = onChapterFinished
            stop()
            finishedCallback?()
            return
        }
        if preChainedParagraphIndices.contains(nextSpeakable) {
            // Sample-exact 0.0 ms continuation: `nextSpeakable` is ALREADY playing out of AVAudioPlayerNode!
            activeParagraph = nextSpeakable
            onParagraphChanged?(nextSpeakable)
            chainReadyNextParagraphs(sessionGen: sessionGen)
            scheduleLocalLookahead(after: max(activeParagraph, highestScheduledParagraph))
        } else {
            activeParagraph = nextSpeakable
            speakCurrentParagraph(gaplessContinuation: true)
        }
    }

    /// Resilient streaming local lookahead (up to 6 paragraphs / 1,400 chars ahead):
    /// Every paragraph stores its arriving clauses independently inside a `PrefetchedParagraphStream`
    /// so transitioning `N -> N+1` NEVER discards `N+2`, immediately pre-chains finished paragraphs
    /// directly into `AVAudioPlayerNode`'s hardware queue, and NEVER steals the single WASM slot from an active paragraph!
    private func scheduleLocalLookahead(after anchorIdx: Int) {
        // Never start low-priority lookahead while the active foreground paragraph is still synthesizing clauses
        guard currentParagraphStreamingIndex == nil else { return }

        let effectiveAnchor = max(anchorIdx, highestScheduledParagraph)
        for k in Array(localPCMCache.keys) where k <= effectiveAnchor {
            localPCMCache.removeValue(forKey: k)
        }
        for k in Array(localPrefetchStreams.keys) where k <= effectiveAnchor {
            localPrefetchStreams.removeValue(forKey: k)?.cancel()
        }
        localLookaheadTask?.cancel()

        let cfg = gatewayConfig
        let lowerModel = cfg.model.lowercased()
        let lowerBase = cfg.baseURL.lowercased()
        let preferMeineClone = lowerModel.contains("meine-clone") || lowerModel.contains("meine-voices") || lowerBase.contains("meine-voices")
        let preferKorva = lowerModel.contains("korva") || lowerBase.contains("korva")
        let preferVieNeu = lowerModel.contains("vieneu") || lowerBase.contains("vieneu")
        let preferStudio = lowerModel.contains("studio5") || lowerModel.contains("piper-studio") || lowerBase.contains("studio5")
        let rawVoice = cfg.ttsVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
        let voiceArg: String? = rawVoice.isEmpty ? nil : rawVoice
        let ptc = pitch
        let dlgMod = dialogueModulation
        let rules = phoneticRules
        let allParas = paragraphs

        var targetIndices: [Int] = []
        var accumulatedChars = 0
        var probe = effectiveAnchor + 1
        while probe < allParas.count && targetIndices.count < 6 && accumulatedChars < 1_400 {
            if Self.isSpeakableParagraph(allParas[probe]) {
                targetIndices.append(probe)
                accumulatedChars += allParas[probe].count
            }
            probe += 1
        }
        guard !targetIndices.isEmpty else { return }

        localLookaheadTask = Task { @MainActor [weak self] in
            for idx in targetIndices {
                guard !Task.isCancelled, let self, self.isSpeaking else { return }
                if self.currentParagraphStreamingIndex != nil { return }
                if idx <= self.highestScheduledParagraph { continue }
                if self.localPCMCache[idx] != nil {
                    self.chainReadyNextParagraphs(sessionGen: self.localSessionGen)
                    continue
                }

                if let existing = self.localPrefetchStreams[idx] {
                    if let t = existing.task {
                        await t.value
                    }
                    self.chainReadyNextParagraphs(sessionGen: self.localSessionGen)
                    continue
                }

                guard Self.isSpeakableParagraph(allParas[idx]) else { continue }
                let trimmed = allParas[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                let spoken = PhoneticMiddleware.rewrite(trimmed, customRules: rules)
                let trailingPause = Self.paragraphTrailingPauseMs(for: idx, in: allParas)

                let prefetchStream = PrefetchedParagraphStream(index: idx)
                self.localPrefetchStreams[idx] = prefetchStream

                let worker = Task { @MainActor [weak self, weak prefetchStream] in
                    guard let self, let prefetchStream else { return }
                    do {
                        // Synthesize at native 1.0x so LocalClauseStreamPlayer's hardware AVAudioUnitTimePitch applies
                        // instant live speed (0.6x–2.0x) with zero dropped words and zero cache invalidation!
                        let stream = LocalAIRuntimeEngine.shared.synthesizeTTSClauseStream(
                            text: spoken,
                            voiceID: voiceArg,
                            preferVieNeu: preferVieNeu,
                            speed: 1.0,
                            pitch: ptc,
                            highPriority: false,
                            preferKorva: preferKorva,
                            preferMeineClone: preferMeineClone,
                            preferStudio: preferStudio,
                            dialogueModulation: dlgMod,
                            trailingParagraphPauseMs: trailingPause,
                            priorityProvider: prefetchStream.priorityProvider
                        )
                        for try await chunk in stream {
                            try Task.checkCancellation()
                            prefetchStream.append(chunk)
                        }
                        if self.isSpeaking && !prefetchStream.chunks.isEmpty && idx > self.highestScheduledParagraph && self.activeParagraph < idx {
                            self.localPCMCache[idx] = prefetchStream.chunks
                        }
                        self.localPrefetchStreams.removeValue(forKey: idx)
                        prefetchStream.finish(error: nil)
                        self.chainReadyNextParagraphs(sessionGen: self.localSessionGen)
                    } catch is CancellationError {
                        self.localPrefetchStreams.removeValue(forKey: idx)
                        prefetchStream.finish(error: CancellationError())
                    } catch {
                        self.localPrefetchStreams.removeValue(forKey: idx)
                        prefetchStream.finish(error: error)
                    }
                }
                prefetchStream.task = worker
                await worker.value
            }
        }
    }

    private func speakWithSystemSynthesizer(_ raw: String) {
        localStreamPlayer.stop()
        stopKeepAliveAndBackgroundTask()
        if dialogueModulation {
            activeSegmentQueue = SSMLDialogueParser.parse(raw, phoneticRules: phoneticRules)
        } else {
            let rewritten = PhoneticMiddleware.rewrite(raw, customRules: phoneticRules)
            activeSegmentQueue = [TTSSegment(text: rewritten, isDialogue: false, pitchMultiplier: 1.0, rateMultiplier: 1.0, postDelay: 0.08)]
        }
        speakNextSegment()
    }

    private func speakCurrentParagraph(gaplessContinuation: Bool = false) {
        guard isSpeaking, paragraphs.indices.contains(activeParagraph) else {
            stop()
            return
        }
        gatewayTask?.cancel()
        gatewayTask = nil
        synthesizer.stopSpeaking(at: .immediate)
        audioPlayer?.stop()
        audioPlayer = nil

        onParagraphChanged?(activeParagraph)
        let currentIdx = activeParagraph
        let raw = paragraphs[currentIdx]
        guard Self.isSpeakableParagraph(raw) else {
            advanceParagraph()
            return
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if useGateway {
            let cfg = gatewayConfig

            // PATH A: Local On-Device Neural TTS (Sample-Exact 0.0ms Multi-Paragraph Ring Scheduling + Zero WASM Starvation)
            if cfg.provider == .localOnDevice {
                startKeepAliveAndBackgroundTask(needsSilentWAV: false)
                localStreamPlayer.setPlaybackRate(speed)
                if !gaplessContinuation || localSessionGen == 0 {
                    localSessionGen = localStreamPlayer.beginSession()
                    preChainedParagraphIndices.removeAll()
                    highestScheduledParagraph = -1
                }
                let sessionGen = localSessionGen
                currentParagraphStreamingIndex = currentIdx

                // 1) Instant 0ms Prefetch Cache Hit!
                if let prefetched = localPCMCache.removeValue(forKey: currentIdx), !prefetched.isEmpty {
                    do {
                        let lastPos = prefetched.count - 1
                        for (pos, chunk) in prefetched.enumerated() {
                            let cb: (() -> Void)?
                            if pos == lastPos {
                                cb = makeParagraphCompletion(idx: currentIdx, sessionGen: sessionGen)
                            } else {
                                cb = nil
                            }
                            try localStreamPlayer.enqueue(
                                chunk: chunk,
                                generation: sessionGen,
                                onPlayedBack: cb
                            )
                        }
                        currentParagraphStreamingIndex = nil
                        highestScheduledParagraph = max(highestScheduledParagraph, currentIdx)
                        endBackgroundTaskOnly()
                        chainReadyNextParagraphs(sessionGen: sessionGen)
                        scheduleLocalLookahead(after: max(currentIdx, highestScheduledParagraph))
                        return
                    } catch {
                        // Fall through to live streaming if audio engine needed fresh start
                    }
                }

                // 2) Promote In-Flight Prefetch Stream IMMEDIATELY — upgrade its priority to 2 and pause lookahead
                //    until its final clause finishes so N+2 NEVER steals the single WASM slot from remaining clauses!
                if let inFlight = localPrefetchStreams.removeValue(forKey: currentIdx) {
                    inFlight.promoteToForeground()
                    localLookaheadTask?.cancel()
                    localLookaheadTask = nil

                    var enqueuedCount = 0
                    var attachedCompletion = false

                    for readyChunk in inFlight.chunks {
                        let isLast = (readyChunk.clauseIndex == readyChunk.totalClauses - 1)
                        let cb: (() -> Void)?
                        if isLast && !attachedCompletion {
                            cb = makeParagraphCompletion(idx: currentIdx, sessionGen: sessionGen)
                        } else {
                            cb = nil
                        }
                        if (try? localStreamPlayer.enqueue(chunk: readyChunk, generation: sessionGen, onPlayedBack: cb)) != nil {
                            enqueuedCount += 1
                            if cb != nil { attachedCompletion = true }
                        }
                    }
                    if inFlight.isFinished {
                        currentParagraphStreamingIndex = nil
                        if enqueuedCount == 0 {
                            advanceParagraph()
                        } else {
                            if !attachedCompletion {
                                localStreamPlayer.enqueueCompletionMarker(
                                    generation: sessionGen,
                                    onPlayedBack: makeParagraphCompletion(idx: currentIdx, sessionGen: sessionGen)
                                )
                            }
                            highestScheduledParagraph = max(highestScheduledParagraph, currentIdx)
                            endBackgroundTaskOnly()
                            chainReadyNextParagraphs(sessionGen: sessionGen)
                            scheduleLocalLookahead(after: max(currentIdx, highestScheduledParagraph))
                        }
                        return
                    }
                    inFlight.onChunkArrived = { [weak self] chunk in
                        guard let self, self.isSpeaking, self.localSessionGen == sessionGen, self.currentParagraphStreamingIndex == currentIdx else { return }
                        let isLast = (chunk.clauseIndex == chunk.totalClauses - 1)
                        let cb: (() -> Void)?
                        if isLast && !attachedCompletion {
                            cb = self.makeParagraphCompletion(idx: currentIdx, sessionGen: sessionGen)
                        } else {
                            cb = nil
                        }
                        if (try? self.localStreamPlayer.enqueue(chunk: chunk, generation: sessionGen, onPlayedBack: cb)) != nil {
                            enqueuedCount += 1
                            if cb != nil { attachedCompletion = true }
                        }
                    }
                    inFlight.onFinished = { [weak self] err in
                        guard let self, self.isSpeaking, self.localSessionGen == sessionGen, self.currentParagraphStreamingIndex == currentIdx else { return }
                        self.currentParagraphStreamingIndex = nil
                        if let err, !(err is CancellationError) {
                            self.onError?("AI giọng đọc cục bộ gặp lỗi: \(err.localizedDescription)")
                            self.stop()
                            return
                        }
                        if enqueuedCount == 0 {
                            self.advanceParagraph()
                        } else {
                            if !attachedCompletion {
                                self.localStreamPlayer.enqueueCompletionMarker(
                                    generation: sessionGen,
                                    onPlayedBack: self.makeParagraphCompletion(idx: currentIdx, sessionGen: sessionGen)
                                )
                            }
                            self.highestScheduledParagraph = max(self.highestScheduledParagraph, currentIdx)
                            self.endBackgroundTaskOnly()
                            self.chainReadyNextParagraphs(sessionGen: sessionGen)
                            self.scheduleLocalLookahead(after: max(currentIdx, self.highestScheduledParagraph))
                        }
                    }
                    return
                }

                // 3) Live Foreground Clause Streaming — all clauses run exclusively at Priority 2 with ZERO lookahead contention;
                //    lookahead begins the instant this paragraph's final clause finishes synthesizing!
                localLookaheadTask?.cancel()
                localLookaheadTask = nil

                let lowerModel = cfg.model.lowercased()
                let lowerBase = cfg.baseURL.lowercased()
                let preferMeineClone = lowerModel.contains("meine-clone") || lowerModel.contains("meine-voices") || lowerBase.contains("meine-voices")
                let preferKorva = lowerModel.contains("korva") || lowerBase.contains("korva")
                let preferVieNeu = lowerModel.contains("vieneu") || lowerBase.contains("vieneu")
                let preferStudio = lowerModel.contains("studio5") || lowerModel.contains("piper-studio") || lowerBase.contains("studio5")
                let rawVoice = cfg.ttsVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
                let voiceArg: String? = rawVoice.isEmpty ? nil : rawVoice
                let spoken = PhoneticMiddleware.rewrite(trimmed, customRules: phoneticRules)
                let ptc = pitch
                let dlgMod = dialogueModulation
                let trailingPause = Self.paragraphTrailingPauseMs(for: currentIdx, in: paragraphs)

                gatewayTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    if UIApplication.shared.applicationState == .background {
                        let alive = await LocalAIRuntimeEngine.shared.isRuntimeResponsive(timeoutMs: 320)
                        guard !Task.isCancelled, self.isSpeaking, self.localSessionGen == sessionGen else { return }
                        if !alive {
                            self.speakWithSystemSynthesizer(raw)
                            return
                        }
                    }

                    do {
                        var enqueuedCount = 0
                        var attachedCompletion = false
                        // Always synthesize at clean native 1.0x; LocalClauseStreamPlayer.AVAudioUnitTimePitch applies user speed live!
                        let stream = LocalAIRuntimeEngine.shared.synthesizeTTSClauseStream(
                            text: spoken,
                            voiceID: voiceArg,
                            preferVieNeu: preferVieNeu,
                            speed: 1.0,
                            pitch: ptc,
                            highPriority: true,
                            preferKorva: preferKorva,
                            preferMeineClone: preferMeineClone,
                            preferStudio: preferStudio,
                            dialogueModulation: dlgMod,
                            trailingParagraphPauseMs: trailingPause
                        )
                        for try await chunk in stream {
                            guard !Task.isCancelled, self.isSpeaking, self.localSessionGen == sessionGen else { return }
                            let isLast = (chunk.clauseIndex == chunk.totalClauses - 1)
                            let cb: (() -> Void)?
                            if isLast && !attachedCompletion {
                                cb = self.makeParagraphCompletion(idx: currentIdx, sessionGen: sessionGen)
                            } else {
                                cb = nil
                            }
                            try self.localStreamPlayer.enqueue(chunk: chunk, generation: sessionGen, onPlayedBack: cb)
                            enqueuedCount += 1
                            if cb != nil { attachedCompletion = true }
                        }
                        guard !Task.isCancelled, self.isSpeaking, self.localSessionGen == sessionGen else { return }
                        self.currentParagraphStreamingIndex = nil
                        if enqueuedCount == 0 {
                            self.advanceParagraph()
                            return
                        }
                        if !attachedCompletion {
                            self.localStreamPlayer.enqueueCompletionMarker(
                                generation: sessionGen,
                                onPlayedBack: self.makeParagraphCompletion(idx: currentIdx, sessionGen: sessionGen)
                            )
                        }
                        self.highestScheduledParagraph = max(self.highestScheduledParagraph, currentIdx)
                        self.endBackgroundTaskOnly()
                        self.chainReadyNextParagraphs(sessionGen: sessionGen)
                        self.scheduleLocalLookahead(after: max(currentIdx, self.highestScheduledParagraph))
                    } catch is CancellationError {
                        return
                    } catch {
                        guard !Task.isCancelled, self.isSpeaking, self.localSessionGen == sessionGen else { return }
                        self.currentParagraphStreamingIndex = nil
                        if UIApplication.shared.applicationState == .background {
                            self.speakWithSystemSynthesizer(raw)
                        } else {
                            self.onError?("AI giọng đọc cục bộ gặp lỗi: \(error.localizedDescription)")
                            self.stop()
                        }
                    }
                }
                return
            }

            // PATH B: Cloud AI TTS Gateway (Dual-Paragraph Prefetch + Pre-Prepared AVAudioPlayer)
            startKeepAliveAndBackgroundTask(needsSilentWAV: true)
            guard let synthTask = cloudSynthesisTask(forParagraph: currentIdx) else {
                advanceParagraph()
                return
            }
            scheduleCloudLookahead(after: currentIdx)

            gatewayTask = Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let data = try await synthTask.value
                    guard !Task.isCancelled, self.isSpeaking, self.activeParagraph == currentIdx else { return }
                    self.lookaheadTasks.removeValue(forKey: currentIdx)
                    let baseSpd = max(0.5, self.cloudSynthesizedSpeeds.removeValue(forKey: currentIdx) ?? self.speed)
                    self.cloudActiveAudioBaseSpeed = baseSpd
                    let player = try AVAudioPlayer(data: data)
                    player.delegate = self
                    player.enableRate = true
                    player.rate = Float(max(0.5, min(2.0, self.speed / baseSpd)))
                    player.prepareToPlay()
                    self.audioPlayer = player
                    self.keepAlivePlayer?.pause()
                    self.endBackgroundTaskOnly()
                    NovelBackgroundMusicEngine.shared.notifyTTSSpeechActivity(true)
                    player.play()
                } catch is CancellationError {
                    return
                } catch let err as AIGatewayError {
                    guard !Task.isCancelled, self.isSpeaking, self.activeParagraph == currentIdx else { return }
                    self.onError?(err.hudText)
                    self.stop()
                } catch {
                    guard !Task.isCancelled, self.isSpeaking, self.activeParagraph == currentIdx else { return }
                    self.onError?("Lỗi phát âm thanh TTS: \(error.localizedDescription)")
                    self.stop()
                }
            }
            return
        }

        speakWithSystemSynthesizer(raw)
    }

    private func speakNextSegment() {
        guard isSpeaking else { return }
        guard !activeSegmentQueue.isEmpty else {
            advanceParagraph()
            return
        }
        let seg = activeSegmentQueue.removeFirst()
        let utterance = AVSpeechUtterance(string: seg.text)
        if !systemVoiceID.isEmpty, let chosen = AVSpeechSynthesisVoice(identifier: systemVoiceID) {
            utterance.voice = chosen
        } else if let voice = AppModel.availableOfflineVoices(preferredLanguagePrefix: "vi").first {
            utterance.voice = voice
        }
        let baseRate = AVSpeechUtteranceDefaultSpeechRate * Float(speed) * seg.rateMultiplier
        utterance.rate = min(max(baseRate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        utterance.pitchMultiplier = min(max(Float(pitch) * seg.pitchMultiplier, 0.5), 2.0)
        utterance.postUtteranceDelay = seg.postDelay
        NovelBackgroundMusicEngine.shared.notifyTTSSpeechActivity(true)
        synthesizer.speak(utterance)
    }

    private func advanceParagraph() {
        guard isSpeaking else { return }
        if activeParagraph + 1 < paragraphs.count {
            activeParagraph += 1
            speakCurrentParagraph(gaplessContinuation: true)
        } else {
            let finishedCallback = onChapterFinished
            stop()
            finishedCallback?()
        }
    }

    private func configureLockScreen(title: String) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: "Meine TTS",
            MPNowPlayingInfoPropertyPlaybackRate: 1.0
        ]
        let commands = MPRemoteCommandCenter.shared()
        commands.pauseCommand.isEnabled = true
        commands.playCommand.isEnabled = true
        commands.pauseCommand.removeTarget(nil)
        commands.playCommand.removeTarget(nil)
        commands.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.stop() }
            return .success
        }
        commands.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.isSpeaking else { return }
                self.isSpeaking = true
                NovelBackgroundMusicEngine.shared.notifyTTSSessionStarted()
                self.speakCurrentParagraph(gaplessContinuation: false)
            }
            return .success
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.speakNextSegment()
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.audioPlayer === player else { return }
            self.advanceParagraph()
        }
    }
}
