import Combine
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum MangaReaderBackground: String, CaseIterable, Identifiable {
    case theme
    case black
    case darkGray
    case white
    case sepia

    var id: String { rawValue }

    var label: String {
        switch self {
        case .theme: return "Theo chủ đề"
        case .black: return "Đen tuyền"
        case .darkGray: return "Xám tối"
        case .white: return "Giấy trắng"
        case .sepia: return "Sepia"
        }
    }

    func color(fallback: Color) -> Color {
        switch self {
        case .theme: return fallback
        case .black: return Color(red: 0.02, green: 0.02, blue: 0.03)
        case .darkGray: return Color(red: 0.11, green: 0.12, blue: 0.14)
        case .white: return Color(red: 0.97, green: 0.97, blue: 0.98)
        case .sepia: return Color(red: 0.95, green: 0.91, blue: 0.83)
        }
    }

    var prefersDarkStatusBarText: Bool {
        self == .white || self == .sepia
    }
}

@MainActor
private final class MangaTurboUIState: ObservableObject {
    @Published var progress: MangaTurboBatchProgress? = nil
    @Published var revision: Int = 0
    @Published var activeRunID: UUID? = nil
}

struct MangaReaderView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    let sourceID: SourceID
    let item: CatalogItem

    private struct LoadedMangaChapter: Identifiable {
        let chapterIndex: Int
        let item: CatalogItem
        let cache: MangaRingBufferCache
        var resolvedPageCount: Int
        var loadErrorReason: String? = nil
        var id: String { item.id }
        var isRemoteChapter: Bool {
            item.detailURL != nil || (item.streamURL?.isEmpty == false) || !item.pageURLs.isEmpty || (item.localArchivePath?.isEmpty == false)
        }
        var loadFailed: Bool { resolvedPageCount == 0 && isRemoteChapter }
        var pageCount: Int {
            if resolvedPageCount > 0 { return resolvedPageCount }
            return isRemoteChapter ? 0 : MangaPageSynth.placeholderCount
        }
        var hasExternalMedia: Bool { resolvedPageCount > 0 }
    }

    private enum MangaModal: Identifiable {
        case mode, zone, filter, scroll, chapters, bookmarks, translate, fontStudio, glossary
        case webView(URL)
        case reverseImageSearch(UIImage)

        var id: String {
            switch self {
            case .mode: return "mode"
            case .zone: return "zone"
            case .filter: return "filter"
            case .scroll: return "scroll"
            case .chapters: return "chapters"
            case .bookmarks: return "bookmarks"
            case .translate: return "translate"
            case .fontStudio: return "fontStudio"
            case .glossary: return "glossary"
            case .webView(let url): return "web:\(url.absoluteString)"
            case .reverseImageSearch: return "reverseImageSearch"
            }
        }
    }

    // Tachimanga Continuous Multi-Chapter State
    @State private var seriesChapters: [CatalogItem] = []
    @State private var activeChapterIndex = 0
    @State private var loadedChapters: [LoadedMangaChapter] = []
    @State private var isLoadingChapter = false
    @State private var appendingNextChapter = false
    @State private var chapterStreamGeneration = 0
    @State private var chapterListDescending = false
    @State private var initialVisiblePageReady = true
    @State private var initialVisiblePageGateTask: Task<Void, Never>?
    @State private var cachedContextDigest = ""
    @State private var cachedContextDigestKey = ""

    @State private var mode: ReadingMode = .webtoon
    @State private var zonePreset: TapZonePreset = .outerEdges
    @State private var readerBackground: MangaReaderBackground = .black
    @StateObject private var pageTracker = MangaPageTracker()
    private var pageIndex: Int {
        get { pageTracker.pageIndex }
        nonmutating set { setPageIndex(newValue) }
    }
    private func setPageIndex(_ newIdx: Int) {
        let changed = (pageTracker.pageIndex != newIdx)
        pageTracker.pageIndex = newIdx
        guard changed, let chap = activeChapter else { return }
        if mode != .webtoon {
            Task { await chap.cache.updateWindow(around: newIdx, autoCrop: autoCrop) }
        }
        if bubbleTranslateEnabled && lookaheadTranslate {
            triggerLookaheadTranslation(in: chap, nextPageIndex: newIdx + 1)
        }
    }
    @State private var pageScrubPreview: Int?
    @State private var isScrubbing = false
    @State private var suppressWebtoonAppearUntil: Date = .distantPast
    @State private var webtoonJumpID: MangaChapterPageID?
    /// Non-observed scroll box eliminates 120Hz full-tree re-renders & repeated UIKit geometry arbitration while scrolling!
    @State private var scrollBox = MangaScrollOffsetBox()
    @State private var requestedScrollY: CGFloat? = nil
    @State private var webtoonGap: Double = 0
    @State private var horizontalPadding: Double = 0
    @State private var chromeVisible = true
    @State private var viewportWidth: CGFloat = max(UIScreen.main.bounds.width, 430)

    // Unified Modal Router (Zero sibling sheet collisions)
    @State private var activeModal: MangaModal?

    // Metal GPU Filters, Auto-Crop & Tachimanga Reader QoL
    @State private var smartInvert = false
    @State private var enhanceUnsharp = false
    @State private var autoCrop = false
    @State private var keepScreenAwake = false
    @State private var orientation: MangaOrientationLock = .sensor

    // Lightweight On-Device OCR + Color-Matched Bubble Mask AI Translator (synced to app.mangaTranslationSettings)
    @AppStorage("meine.manga.preferLocalOnDeviceAI") private var preferLocalOnDeviceAI = false
    @AppStorage(MangaOCREngineMode.userDefaultsKey) private var mangaOCREngineRaw: String = MangaOCREngineMode.autoHybrid.rawValue
    @State private var peekOriginal = false
    @State private var translateErrorBanner: String?
    @State private var lookaheadTask: Task<Void, Never>?
    @StateObject private var turboUI = MangaTurboUIState()
    @State private var turboTask: Task<Void, Never>? = nil
    @ObservedObject private var translationHub = TranslationHubManager.shared
    @State private var chapterBatchSelectionMode = false
    @State private var selectedBatchChapterIDs: Set<String> = []
    @State private var inspectedBubble: TranslatedBubble? = nil

    private var bubbleTranslateEnabled: Bool {
        get { app.mangaTranslationSettings.enabled }
        nonmutating set {
            app.mangaTranslationSettings.enabled = newValue
            app.persistSoon()
        }
    }
    private var translateBackend: MangaTranslateBackend {
        get { MangaTranslateBackend(rawValue: app.mangaTranslationSettings.backendRaw) ?? .aiGateway }
        nonmutating set {
            app.mangaTranslationSettings.backendRaw = newValue.rawValue
            app.persistSoon()
        }
    }
    private var ocrSpeed: MangaOCRSpeed {
        get { MangaOCRSpeed(rawValue: app.mangaTranslationSettings.ocrSpeedRaw) ?? .accurate }
        nonmutating set {
            app.mangaTranslationSettings.ocrSpeedRaw = newValue.rawValue
            app.persistSoon()
        }
    }
    private var targetLanguageCode: String {
        get { app.mangaTranslationSettings.targetLanguageCode }
        nonmutating set {
            app.mangaTranslationSettings.targetLanguageCode = newValue
            app.persistSoon()
        }
    }
    private var lookaheadTranslate: Bool {
        get { app.mangaTranslationSettings.lookaheadEnabled }
        nonmutating set {
            app.mangaTranslationSettings.lookaheadEnabled = newValue
            app.persistSoon()
        }
    }

    // Auto-scroll & Timer & Hold-to-fast-scroll
    @State private var autoscroll = false
    @State private var fastScrollActive = false
    @State private var scrollSpeed: Double = 56
    @State private var pagedFlipSeconds: Double = 7.0
    @State private var stopMinutes: Int?
    @State private var remainingSeconds: Int = 0
    @State private var showChapterPopover = false
    @State private var chapterSearchQuery = ""
    @State private var didBootstrap = false

    private var activeChapter: LoadedMangaChapter? {
        loadedChapters.first(where: { $0.chapterIndex == activeChapterIndex }) ?? loadedChapters.first
    }

    private var activeItem: CatalogItem {
        if seriesChapters.indices.contains(activeChapterIndex) {
            return seriesChapters[activeChapterIndex]
        }
        return activeChapter?.item ?? item
    }

    private var activeSource: SourceManifest? {
        app.sources.first(where: { $0.id == sourceID })
    }

    private var pageCount: Int {
        activeChapter?.pageCount ?? 0
    }

    private var hasPreviousChapter: Bool {
        activeChapterIndex > 0 && !seriesChapters.isEmpty
    }

    private var hasNextChapter: Bool {
        activeChapterIndex + 1 < seriesChapters.count
    }

    private var resolvedCanvasColor: Color {
        readerBackground.color(fallback: app.theme.backgroundColor)
    }

    private var resolvedColorScheme: ColorScheme {
        switch readerBackground {
        case .theme:
            return app.theme.hsbInk == .light ? .dark : .light
        case .white, .sepia:
            return .light
        case .black, .darkGray:
            return .dark
        }
    }

    private var activeMangaContextKey: String {
        app.mangaContextKey(for: activeItem)
    }

    private var mangaWorkKey: String {
        let workID: String
        if let sid = item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
            workID = sid
        } else if let activeSID = activeItem.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines), !activeSID.isEmpty {
            workID = activeSID
        } else {
            workID = item.id
        }
        return "\(sourceID.rawValue)::\(workID)"
    }

    private var mangaWorkTitle: String {
        if let st = activeItem.seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !st.isEmpty {
            return st
        }
        if let st = item.seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !st.isEmpty {
            return st
        }
        return item.title
    }

    private var activeMangaContext: StoryAIContext {
        app.mangaTranslationSettings.autoStoryContextMemory
            ? app.context(for: activeMangaContextKey)
            : StoryAIContext.empty(storyID: activeMangaContextKey)
    }

    private var resolvedTargetLanguage: MangaTargetLanguage {
        MangaTargetLanguage.forCode(targetLanguageCode)
    }

    var body: some View {
        GeometryReader { proxy in
            let rawInsets = proxy.safeAreaInsets
            let size = CGSize(
                width: proxy.size.width + rawInsets.leading + rawInsets.trailing,
                height: proxy.size.height + rawInsets.top + rawInsets.bottom
            )
            let insets = MeineSafeArea.resolved(rawInsets, size: size)
            ZStack {
                resolvedCanvasColor.ignoresSafeArea()

                stage(in: size, insets: insets)
                    .coordinateSpace(name: "mangaStage")

                // Floating Hold-to-Peek Original pill when Bubble Translation is active & HUD is hidden (hidden during auto-scroll for a spotless page)
                if bubbleTranslateEnabled && !chromeVisible && !autoscroll && !fastScrollActive {
                    VStack {
                        Spacer()
                        HStack {
                            Button {
                                HapticTap.light()
                                peekOriginal.toggle()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: peekOriginal ? "eye.slash.fill" : "eye.fill")
                                    Text(peekOriginal ? "Bản gốc" : "Bản dịch")
                                }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 38)
                                .meinePlayerGlassCapsule(tone: .pill, interactive: true)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, max(insets.leading, 14) + 6)
                            .padding(.bottom, max(insets.bottom, 12) + 6)
                            Spacer()
                        }
                    }
                    .transition(.opacity)
                }

                if let translateErrorBanner, chromeVisible {
                    VStack {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.yellow)
                            Text(translateErrorBanner)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                            Spacer(minLength: 4)
                            Button("Thử lại") {
                                HapticTap.light()
                                self.translateErrorBanner = nil
                                turboUI.revision &+= 1
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.white.opacity(0.18), in: Capsule())
                            .buttonStyle(.plain)
                            Button {
                                self.translateErrorBanner = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white.opacity(0.8))
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .meinePlayerGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous), cornerRadius: 16, tone: .hud)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.yellow.opacity(0.38), lineWidth: 0.85))
                        .padding(.horizontal, 16)
                        .padding(.top, max(insets.top, 12) + 70)
                        Spacer()
                    }
                }

                if chromeVisible {
                    chrome(safeInsets: insets)
                        .transition(.opacity)
                } else if !autoscroll && !fastScrollActive {
                    MangaMinimalPageBadge(
                        tracker: pageTracker,
                        mode: mode,
                        pageCount: pageCount,
                        hasNextChapter: hasNextChapter,
                        seriesChapterCount: seriesChapters.count,
                        activeChapterIndex: activeChapterIndex,
                        accentColor: app.theme.filledAccentColor,
                        accentInkColor: app.theme.filledAccentInkColor,
                        darkAccentColor: Color(hex: app.theme.darkFilledAccentHex),
                        safeTrailing: insets.trailing,
                        safeBottom: insets.bottom
                    ) {
                        HapticTap.medium()
                        Task { await switchToChapter(activeChapterIndex + 1, startAtLastPage: false) }
                    }
                    .transition(.opacity)
                }

                if let stopMinutes, autoscroll, chromeVisible {
                    timerBadge(minutes: stopMinutes, safeInsets: insets)
                }
            }
            .compatOnChange(of: size.width) { _, w in viewportWidth = w }
            .onAppear { viewportWidth = size.width }
        }
        .ignoresSafeArea()
        .preferredColorScheme(resolvedColorScheme)
        .background(resolvedCanvasColor.ignoresSafeArea())
        .background(MangaOrientationHost(lock: orientation))
        .enableInteractivePopBack()
        .statusBarHidden(!chromeVisible)
        .compatPersistentSystemOverlaysHidden(!(chromeVisible ))
        .compatToolbarHidden(true, forNavigationBar: true, forTabBar: false)
        .compatToolbarHidden(true, forNavigationBar: false, forTabBar: true)
        .sheet(item: $activeModal) { modal in
            activeModalSheet(for: modal)
        }
        .sheet(item: $inspectedBubble) { bubble in
            inspectedBubbleSheet(for: bubble)
        }
        .task {
            if viewportWidth <= 390 {
                viewportWidth = max(UIScreen.main.bounds.width, 430)
            }
            await bootstrap()
        }
        .task { await periodicAutosave() }
        .task(id: "\(autoscroll)-\(fastScrollActive)-\(mode.rawValue)-\(Int(pagedFlipSeconds))") {
            await runAutoScrollLoop()
        }
        .task(id: autoscroll && stopMinutes != nil) { await runCountdownTimer() }
        .compatOnChange(of: app.mangaTranslationSettings.enabled) { _, enabled in
            if enabled, lookaheadTranslate, let chap = activeChapter {
                triggerLookaheadTranslation(in: chap, nextPageIndex: pageIndex + 1)
            }
        }
        .compatOnChange(of: translationHub.mangaCacheRevision) { _, _ in
            turboUI.revision &+= 1
        }
        .compatOnChange(of: mode) { _, newMode in
            HapticTap.selection()
            if newMode != .webtoon {
                fastScrollActive = false
            }
            saveMangaReaderDefaults()
            persist()
        }
        .compatOnChange(of: zonePreset) { _, _ in saveMangaReaderDefaults() }
        .compatOnChange(of: readerBackground) { _, _ in saveMangaReaderDefaults() }
        .compatOnChange(of: orientation) { _, _ in saveMangaReaderDefaults() }
        .compatOnChange(of: webtoonGap) { _, _ in saveMangaReaderDefaults() }
        .compatOnChange(of: horizontalPadding) { _, _ in saveMangaReaderDefaults() }
        .compatOnChange(of: smartInvert) { _, _ in saveMangaReaderDefaults() }
        .compatOnChange(of: enhanceUnsharp) { _, _ in saveMangaReaderDefaults() }
        .compatOnChange(of: autoCrop) { _, _ in saveMangaReaderDefaults() }
        .compatOnChange(of: scrollSpeed) { _, _ in saveMangaReaderDefaults() }
        .compatOnChange(of: pagedFlipSeconds) { _, _ in saveMangaReaderDefaults() }
        .compatOnChange(of: keepScreenAwake) { _, awake in
            UIApplication.shared.isIdleTimerDisabled = awake
            saveMangaReaderDefaults()
        }
        .compatOnChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive {
                UIApplication.shared.isIdleTimerDisabled = false
                persist()
            } else if phase == .active {
                UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            evictDistantChapters(around: activeChapterIndex)
        }
        .onDisappear {
            lookaheadTask?.cancel()
            lookaheadTask = nil
            turboTask?.cancel()
            turboTask = nil
            turboUI.activeRunID = nil
            autoscroll = false
            fastScrollActive = false
            UIApplication.shared.isIdleTimerDisabled = false
            persist()
        }
    }

    private func activeModalSheet(for modal: MangaModal) -> AnyView {
        switch modal {
        case .mode:
            return AnyView(
                DrawerChrome { modeDrawerContent }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .zone:
            return AnyView(
                DrawerChrome { zoneDrawerContent }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .filter:
            return AnyView(
                DrawerChrome { filterDrawerContent }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .scroll:
            return AnyView(
                DrawerChrome { scrollDrawerContent }
                    .compatPresentationDetents([.height(310), .medium])
                    .compatPresentationBackgroundInteractionMedium()
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .translate:
            return AnyView(
                DrawerChrome { translateDrawerContent }
                    .compatPresentationDetents([.medium, .large])
                    .compatPresentationDragIndicator(.visible)
                    .meineSheetPresentation()
            )
        case .fontStudio:
            return AnyView(
                MangaFontRoleStudioSheet()
                    .injectMeineEnvironment(app)
            )
        case .glossary:
            return AnyView(
                MangaGlossaryContextSheet(
                    storyKey: activeMangaContextKey,
                    seriesTitle: activeItem.seriesTitle ?? activeItem.title
                ) {
                    Task {
                        if let chap = activeChapter {
                            let key = await chap.cache.pageCacheKey(at: pageIndex)
                            await MangaBubbleTranslationEngine.shared.invalidate(
                                pageKey: key,
                                targetLang: targetLanguageCode,
                                backend: translateBackend,
                                ocrSpeed: ocrSpeed,
                                sourceLanguage: app.mangaTranslationSettings.sourceLanguage,
                                autoCrop: autoCrop,
                                modelID: translateBackend == .aiGateway ? app.aiConfig.model : "",
                                storyContext: activeMangaContext
                            )
                        }
                        await MangaBubbleTranslationEngine.shared.clearSeriesHistory(seriesKey: activeMangaContextKey)
                        translateErrorBanner = nil
                        turboUI.revision &+= 1
                        app.showHUD("Đã lưu Bảng tên & dịch lại trang \(pageIndex + 1)")
                    }
                }
                .injectMeineEnvironment(app)
            )
        case .chapters:
            return AnyView(chapterListSheet)
        case .bookmarks:
            return AnyView(
                ReaderBookmarksManagerSheet(
                    workKey: mangaWorkKey,
                    workTitle: mangaWorkTitle,
                    currentChapterID: activeItem.id,
                    currentChapterTitle: activeItem.title,
                    currentPageIndex: pageIndex,
                    currentParagraphIndex: 0,
                    currentPreviewText: "Trang \(pageIndex + 1)/\(max(pageCount, 1)) · \(activeItem.title)",
                    onJump: { bookmark in
                        jumpToMangaBookmark(bookmark)
                    }
                )
                .meineSheetPresentation()
            )
        case .webView(let url):
            return AnyView(
                SourceWebViewSheet(
                    url: url,
                    title: activeItem.title,
                    chapters: seriesChapters,
                    activeChapterID: activeItem.id,
                    onSelectChapter: { selectedChap in
                        if let idx = seriesChapters.firstIndex(where: { $0.id == selectedChap.id }) {
                            Task { await switchToChapter(idx, startAtLastPage: false) }
                        }
                    }
                ) {
                    Task { await reloadActiveChapterAfterWebView() }
                }
            )
        case .reverseImageSearch(let img):
            return AnyView(
                ReverseImageSearchView(
                    initialImage: img,
                    initialTitle: "Tìm nguồn ảnh trang truyện"
                ) { _ in
                    persist()
                    dismiss()
                }
            )
        }
    }

    private func inspectedBubbleSheet(for bubble: TranslatedBubble) -> AnyView {
        let detectedSig = MangaSourceFontSignature.classify(
            profile: bubble.originalFontProfile,
            shape: bubble.shape,
            role: bubble.role,
            isEnclosedBalloon: bubble.isEnclosedBalloon
        )
        let allSelectable = CustomFontManager.allMangaSelectableFonts(userFonts: app.customFonts)
        let activeMappedPS = app.mangaTranslationSettings.assignedFontPSName(forSourceSignature: detectedSig.rawValue)
        let activeFontName: String = {
            if !app.mangaTranslationSettings.autoSelectRoleFonts {
                if let ps = app.mangaTranslationSettings.singleOverrideFontPSName, !ps.isEmpty,
                   let f = allSelectable.first(where: { $0.postScriptName == ps }) {
                    return f.displayName
                }
                return CustomFontManager.defaultBundledComicFont(for: .dialogue)?.displayName ?? "Mặc định"
            }
            if let ps = activeMappedPS, !ps.isEmpty,
               let f = allSelectable.first(where: { $0.postScriptName == ps }) {
                return f.displayName
            }
            if let cid = bubble.customFontID, !cid.isEmpty,
               let f = allSelectable.first(where: { $0.postScriptName == cid || $0.displayName.caseInsensitiveCompare(cid) == .orderedSame }) {
                return f.displayName
            }
            if let rolePS = app.mangaTranslationSettings.assignedFontPSName(for: bubble.role), !rolePS.isEmpty,
               let f = allSelectable.first(where: { $0.postScriptName == rolePS }) {
                return f.displayName
            }
            if let def = CustomFontManager.defaultFont(forSourceSignature: detectedSig) {
                return def.displayName
            }
            if let uf = app.customFonts.first(where: { $0.supportsVietnamese && $0.suggestedRole == bubble.role }) {
                return uf.displayName
            }
            return CustomFontManager.defaultBundledComicFont(for: bubble.role)?.displayName ?? "Mặc định"
        }()

        return AnyView(
            CompatNavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            Text(bubble.role.label)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(app.theme.chipSelectedFill, in: Capsule())
                                .foregroundStyle(app.theme.filledAccentInkColor)
                            Label(detectedSig.label, systemImage: detectedSig.symbol)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(app.theme.chipUnselectedFill, in: Capsule())
                                .foregroundStyle(app.theme.inkColor)
                                .lineLimit(1)
                            Spacer()
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Font cho kiểu chữ gốc này")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Menu {
                                    Button {
                                        app.mangaTranslationSettings.setAssignedFontPSName(nil, forSourceSignature: detectedSig.rawValue)
                                        app.persistSoon()
                                        app.showHUD("Đã đặt lại font mặc định cho \(detectedSig.label)")
                                    } label: {
                                        Label("Mặc định", systemImage: "arrow.counterclockwise")
                                    }
                                    ForEach(allSelectable) { fontRec in
                                        Button {
                                            app.mangaTranslationSettings.setAssignedFontPSName(fontRec.postScriptName, forSourceSignature: detectedSig.rawValue)
                                            app.persistSoon()
                                            app.showHUD("Đã nhớ \(fontRec.displayName) cho \(detectedSig.label)")
                                        } label: {
                                            if activeMappedPS == fontRec.postScriptName {
                                                Label(fontRec.displayName, systemImage: "checkmark")
                                            } else {
                                                Text(fontRec.displayName)
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(activeFontName)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.caption2)
                                    }
                                    .foregroundStyle(app.theme.filledAccentColor)
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Văn bản gốc (OCR)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    HapticTap.light()
                                    ClipboardAutoImportCoordinator.copyToPasteboard(bubble.originalText)
                                    app.showHUD("Đã chép chữ gốc")
                                } label: {
                                    Label("Chép", systemImage: "doc.on.doc")
                                        .font(.caption.weight(.medium))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(app.theme.filledAccentColor)
                            }
                            Text(bubble.originalText.isEmpty ? "(Trống)" : bubble.originalText)
                                .font(.callout)
                                .textSelection(.enabled)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    app.theme.chipUnselectedFill,
                                    in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                )
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Bản dịch")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    HapticTap.light()
                                    ClipboardAutoImportCoordinator.copyToPasteboard(bubble.translatedText)
                                    app.showHUD("Đã chép bản dịch")
                                } label: {
                                    Label("Chép", systemImage: "doc.on.doc")
                                        .font(.caption.weight(.medium))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(app.theme.filledAccentColor)
                            }
                            Text(bubble.translatedText.isEmpty ? "(Chưa dịch)" : bubble.translatedText)
                                .font(.body)
                                .textSelection(.enabled)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    app.theme.chipUnselectedFill,
                                    in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                )
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Kiểu che chữ")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                ForEach(MangaMaskStyle.uiChoices) { mStyle in
                                    let isSelected = app.mangaTranslationSettings.maskStyle == mStyle
                                    let title = (mStyle == .tightTextFit) ? "Chế độ 1: +1–2px" : "Chế độ 2: Lấp ô"
                                    Button {
                                        HapticTap.selection()
                                        app.mangaTranslationSettings.maskStyle = mStyle
                                        app.persistSoon()
                                    } label: {
                                        Text(title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(isSelected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                            .frame(maxWidth: .infinity, minHeight: 40)
                                            .background(
                                                isSelected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                                in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(16)
                }
                .navigationTitle("Soi khung thoại")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Đóng") { inspectedBubble = nil }
                    }
                }
            }
            .meineSheetPresentation()
        )
    }

    // MARK: - Reading Stages (Tachimanga Continuous Multi-Chapter Webtoon + Seamless Paged Modes)

    @ViewBuilder
    private func stage(in size: CGSize, insets: EdgeInsets) -> some View {
        let dual = mode == .dualPage && size.width > 640
        if isLoadingChapter || loadedChapters.isEmpty {
            VStack(spacing: 12) {
                ProgressView()
                    .tint(.white)
                Text("Đang tải trang truyện…")
                    .font(.subheadline)
                    .foregroundStyle(readerBackground.prefersDarkStatusBarText ? Color(hex: "#14161B").opacity(0.75) : Color.white.opacity(0.78))
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .onTapGesture {
                toggleChrome()
            }
        } else if let chap = activeChapter, chap.loadFailed, mode != .webtoon {
            remoteChapterErrorCard(for: chap, size: size)
        } else if mode == .webtoon {
            webtoonStage(size: size, insets: insets)
        } else if let chap = activeChapter {
            if dual {
                dualSpreadStage(chapter: chap, size: size)
            } else if mode == .singleVertical {
                singleVerticalStage(chapter: chap, size: size)
            } else {
                horizontalPagerStage(chapter: chap, size: size)
            }
        }
    }

    @ViewBuilder
    private func remoteChapterErrorCard(for chapter: LoadedMangaChapter, size: CGSize) -> some View {
        let inkPrimary: Color = readerBackground.prefersDarkStatusBarText ? Color(hex: "#14161B") : .white
        let inkSecondary: Color = inkPrimary.opacity(0.68)
        let activeCyan = Color(hex: app.theme.darkFilledAccentHex)
        let chapterWebURL = UpstreamRunner.webURL(forChapter: chapter.item, in: activeSource)
        let nextChapterIndex: Int? = (chapter.chapterIndex + 1 < seriesChapters.count) ? (chapter.chapterIndex + 1) : nil
        let diagnosticLine: String? = {
            let srcName = activeSource?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let reason = chapter.loadErrorReason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !srcName.isEmpty && !reason.isEmpty {
                return "Nguồn: \(srcName) · \(reason)"
            }
            if !reason.isEmpty {
                return reason
            }
            if !srcName.isEmpty {
                return "Nguồn: \(srcName)"
            }
            return nil
        }()

        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.orange)
            Text(chapter.item.title)
                .font(.headline)
                .foregroundStyle(inkPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text("Không thể tải trang chương này.")
                .font(.subheadline)
                .foregroundStyle(inkSecondary)
                .multilineTextAlignment(.center)
            if let diagnosticLine {
                Text(diagnosticLine)
                    .font(.caption)
                    .foregroundStyle(inkPrimary.opacity(0.56))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button {
                    HapticTap.selection()
                    Task { await reloadActiveChapter(forceRefresh: true) }
                } label: {
                    Label("Thử lại", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(activeCyan, in: Capsule())
                }
                .buttonStyle(.plain)

                if let chapterWebURL {
                    Button {
                        HapticTap.light()
                        activeModal = .webView(chapterWebURL)
                    } label: {
                        Label("Mở WebView", systemImage: "globe")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(inkPrimary)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(inkPrimary.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if let nextChapterIndex {
                Button {
                    HapticTap.medium()
                    Task { await switchToChapter(nextChapterIndex, startAtLastPage: false) }
                } label: {
                    Label("Chuyển chương tiếp", systemImage: "forward.end.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(inkPrimary)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(inkPrimary.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: max(320, size.height * 0.7))
        .contentShape(Rectangle())
        .onTapGesture {
            toggleChrome()
        }
    }

    private func webtoonStage(size: CGSize, insets: EdgeInsets) -> some View {
        let contentWidth = max(120, size.width - CGFloat(horizontalPadding * 2))
        let effectiveAutoSpeed = fastScrollActive ? max(scrollSpeed * 2.6, 180) : scrollSpeed
        let lastLoadedIdx = loadedChapters.last?.chapterIndex ?? activeChapterIndex
        let canStopAtBottom = (lastLoadedIdx + 1 >= seriesChapters.count) && !appendingNextChapter
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: webtoonGap) {
                    if let first = loadedChapters.first, first.chapterIndex > 0 {
                        let prevItem = seriesChapters[first.chapterIndex - 1]
                        Button {
                            HapticTap.medium()
                            Task { await switchToChapter(first.chapterIndex - 1, startAtLastPage: false) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(app.theme.filledAccentColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Chương trước")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.secondary)
                                    Text(prevItem.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(readerBackground.prefersDarkStatusBarText ? Color(hex: "#14161B") : .white)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text("Đọc")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(app.theme.filledAccentInkColor)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .background(app.theme.filledAccentColor, in: Capsule())
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 16)
                            .frame(maxWidth: .infinity, minHeight: 68)
                            .background(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(Color.white.opacity(readerBackground.prefersDarkStatusBarText ? 0.85 : 0.10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
                                    )
                            )
                            .padding(.horizontal, max(insets.leading, insets.trailing, 16))
                            .padding(.top, max(insets.top, 12) + 8)
                            .padding(.bottom, 12)
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(loadedChapters) { chapter in
                        if chapter.loadFailed {
                            remoteChapterErrorCard(for: chapter, size: size)
                        } else {
                            ForEach(0..<chapter.pageCount, id: \.self) { index in
                                let slotID = MangaChapterPageID(chapterID: chapter.item.id, pageIndex: index)
                                pageSlot(chapter: chapter, index: index, width: contentWidth, height: nil, stageSize: size)
                                    .id(slotID)
                                    .onAppear {
                                        handleWebtoonPageAppear(chapter: chapter, pageIndex: index)
                                    }
                            }

                            if chapter.pageCount > 0 {
                                tachimangaChapterDivider(after: chapter)
                            }
                        }
                    }
                }
                .padding(.horizontal, horizontalPadding)
                .frame(maxWidth: .infinity)
                .background(
                    MeineContinuousAutoScrollBridge(
                        isActive: (autoscroll || fastScrollActive) && mode == .webtoon && !isLoadingChapter,
                        pointsPerSecond: effectiveAutoSpeed,
                        reduceMotion: reduceMotion,
                        canStopAtEnd: canStopAtBottom
                    ) {
                        autoscroll = false
                        fastScrollActive = false
                        app.showHUD("Đã cuộn đến trang cuối")
                    }
                    .frame(width: 0, height: 0)
                )
            }
            .compatScrollOffsetYDriver(requestedY: $requestedScrollY)
            .compatOnScrollOffsetBucket(divisor: 16.0, clampNonNegative: true) { bucket in
                let clampedY = CGFloat(bucket) * 16.0
                scrollBox.offset = clampedY
                let autoRunning = autoscroll || fastScrollActive
                let gracePassed = !autoRunning || Date() >= scrollBox.chromeGraceUntil
                if chromeVisible && !isScrubbing && activeModal == nil && !showChapterPopover && Date() >= suppressWebtoonAppearUntil && gracePassed {
                    if clampedY - scrollBox.anchorAtChromeShow > 48 {
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                            chromeVisible = false
                        }
                    }
                }
            }
            .compatOnChange(of: webtoonJumpID) { _, target in
                guard let target else { return }
                withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeInOut(duration: 0.22)) {
                    proxy.scrollTo(target, anchor: .top)
                }
                webtoonJumpID = nil
            }
        }
    }

    private func tachimangaChapterDivider(after chapter: LoadedMangaChapter) -> some View {
        let nextIndex = chapter.chapterIndex + 1
        let nextChapter: CatalogItem? = seriesChapters.indices.contains(nextIndex) ? seriesChapters[nextIndex] : nil
        let isNextAlreadyLoaded = loadedChapters.contains(where: { $0.chapterIndex == nextIndex })
        let inkPrimary: Color = readerBackground.prefersDarkStatusBarText ? Color(hex: "#14161B") : .white
        let inkSecondary: Color = inkPrimary.opacity(0.66)

        return VStack(spacing: 14) {
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(app.theme.successColor)
                    Text("Đã đọc xong")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(inkSecondary)
                }
                Text(chapter.item.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(inkPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            if let nextChapter {
                Rectangle()
                    .fill(inkPrimary.opacity(0.14))
                    .frame(width: 120, height: 1)

                VStack(spacing: 6) {
                    Text("Chương tiếp theo")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                    Text(nextChapter.title)
                        .font(.callout.weight(.bold))
                        .foregroundStyle(inkPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)

                    if isNextAlreadyLoaded {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.down")
                            Text("Vuốt xuống để đọc tiếp")
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(inkSecondary)
                        .padding(.top, 2)
                    } else if appendingNextChapter {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Đang nạp \(nextChapter.title)…")
                                .font(.caption)
                                .foregroundStyle(inkSecondary)
                        }
                        .padding(.top, 4)
                    } else {
                        Button {
                            HapticTap.light()
                            Task { await appendNextChapterIfNeeded() }
                        } label: {
                            Label("Tải ngay chương tiếp", systemImage: "arrow.down.circle.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(app.theme.filledAccentInkColor)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(app.theme.filledAccentColor, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Text("Bạn đã đọc hết chương mới nhất (\(max(seriesChapters.count, 1)) chương)")
                        .font(.caption)
                        .foregroundStyle(inkSecondary)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 10) {
                        if seriesChapters.count > 1 {
                            Button {
                                HapticTap.light()
                                activeModal = .chapters
                            } label: {
                                Label("Danh sách chương", systemImage: "list.bullet.rectangle")
                            }
                            .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                        }
                        Button {
                            persist()
                            dismiss()
                        } label: {
                            Label("Quay về kệ truyện", systemImage: "chevron.backward")
                        }
                        .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 22)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(inkPrimary.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(inkPrimary.opacity(0.14), lineWidth: 0.9)
                )
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 20)
        .onAppear {
            if initialVisiblePageReady && nextChapter != nil && !isNextAlreadyLoaded {
                Task { await appendNextChapterIfNeeded() }
            }
        }
    }

    private func handleWebtoonPageAppear(chapter: LoadedMangaChapter, pageIndex idx: Int) {
        if pageScrubPreview == nil && Date() >= suppressWebtoonAppearUntil {
            if activeChapterIndex != chapter.chapterIndex {
                persist()
                activeChapterIndex = chapter.chapterIndex
                app.showHUD("Đang đọc: \(chapter.item.title)")
                evictDistantChapters(around: chapter.chapterIndex)
            }
            pageIndex = idx
        }
        if initialVisiblePageReady {
            Task { await chapter.cache.updateWindow(around: idx, autoCrop: autoCrop) }
        }

        // Preload & append next chapter earlier (`pageCount - 6`) once initial visible page is painted!
        if initialVisiblePageReady,
           let lastLoaded = loadedChapters.last,
           chapter.chapterIndex == lastLoaded.chapterIndex,
           idx >= max(0, chapter.pageCount - 6),
           chapter.chapterIndex + 1 < seriesChapters.count {
            Task { await appendNextChapterIfNeeded() }
        }
    }

    private func singleVerticalStage(chapter: LoadedMangaChapter, size: CGSize) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(0..<chapter.pageCount, id: \.self) { index in
                    pageSlot(chapter: chapter, index: index, width: max(120, size.width - CGFloat(horizontalPadding * 2)), height: size.height, stageSize: size)
                        .frame(width: size.width, height: size.height)
                        .id(index)
                }
            }
            .compatScrollTargetLayout()
        }
        .id(chapter.item.id)
        .compatScrollTargetBehaviorPaging()
        .compatScrollPositionID(Binding<Int?>(
            get: { pageIndex },
            set: { if let val = $0 { pageIndex = min(max(val, 0), max(chapter.pageCount - 1, 0)) } }
        ))
    }

    private func horizontalPagerStage(chapter: LoadedMangaChapter, size: CGSize) -> some View {
        TabView(selection: Binding(
            get: { min(max(pageIndex, 0), max(chapter.pageCount - 1, 0)) },
            set: { pageIndex = min(max($0, 0), max(chapter.pageCount - 1, 0)) }
        )) {
            ForEach(0..<chapter.pageCount, id: \.self) { index in
                pageSlot(chapter: chapter, index: index, width: max(120, size.width - CGFloat(horizontalPadding * 2)), height: size.height, stageSize: size)
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(width: size.width, height: size.height)
                    .tag(index)
            }
        }
        .id(chapter.item.id)
        .tabViewStyle(.page(indexDisplayMode: .never))
        .environment(\.layoutDirection, mode.reversesDirection ? .rightToLeft : .leftToRight)
    }

    private func dualSpreadStage(chapter: LoadedMangaChapter, size: CGSize) -> some View {
        let spreads = stride(from: 0, to: chapter.pageCount, by: 2).map { $0 }
        let halfW = max(100, (size.width - CGFloat(horizontalPadding * 2)) / 2)
        return TabView(selection: Binding(
            get: { min((pageIndex / 2) * 2, max(chapter.pageCount - 1, 0)) },
            set: { pageIndex = min(max($0, 0), max(chapter.pageCount - 1, 0)) }
        )) {
            ForEach(spreads, id: \.self) { start in
                HStack(spacing: 0) {
                    let left = mode.reversesDirection ? start + 1 : start
                    let right = mode.reversesDirection ? start : start + 1
                    dualSlot(chapter: chapter, index: left, width: halfW, height: size.height, stageSize: size)
                    dualSlot(chapter: chapter, index: right, width: halfW, height: size.height, stageSize: size)
                }
                .environment(\.layoutDirection, .leftToRight)
                .tag(start)
            }
        }
        .id(chapter.item.id)
        .tabViewStyle(.page(indexDisplayMode: .never))
    }

    @ViewBuilder
    private func dualSlot(chapter: LoadedMangaChapter, index: Int, width: CGFloat, height: CGFloat, stageSize: CGSize) -> some View {
        if index >= 0 && index < chapter.pageCount {
            pageSlot(chapter: chapter, index: index, width: width, height: height, stageSize: stageSize)
                .frame(width: width, height: height)
        } else {
            resolvedCanvasColor.frame(width: width, height: height)
        }
    }

    @ViewBuilder
    private func pageSlot(chapter: LoadedMangaChapter, index: Int, width: CGFloat, height: CGFloat?, stageSize: CGSize) -> some View {
        let ctx = activeMangaContext
        let ctxDigest = bubbleTranslateEnabled
            ? (cachedContextDigestKey == activeMangaContextKey && !cachedContextDigest.isEmpty
                ? cachedContextDigest
                : MangaBubbleTranslationEngine.contextDigest(for: ctx))
            : ""
        Group {
            if chapter.hasExternalMedia {
                MangaCachedPageView(
                    chapterID: chapter.item.id,
                    seriesTitle: chapter.item.seriesTitle ?? chapter.item.title,
                    cache: chapter.cache,
                    index: index,
                    autoCrop: autoCrop,
                    smartInvert: smartInvert,
                    enhance: enhanceUnsharp,
                    width: width,
                    height: height,
                    translateEnabled: bubbleTranslateEnabled,
                    translateBackend: translateBackend,
                    ocrSpeed: ocrSpeed,
                    targetLanguage: resolvedTargetLanguage,
                    translationSettings: app.mangaTranslationSettings,
                    customFonts: app.customFonts,
                    isRTLPage: mode == .singleHorizontalRTL,
                    peekOriginal: peekOriginal,
                    translateRevision: turboUI.revision,
                    storyContext: ctx,
                    contextDigest: ctxDigest,
                    aiConfig: effectiveMangaAIConfig,
                    onTranslateError: { msg in
                        translateErrorBanner = msg
                    },
                    refreshAIConfig: {
                        resolveEffectiveMangaAIConfig(base: await app.ensureFreshActiveAIConfig())
                    },
                    onLongPressBubble: { bubble in
                        inspectedBubble = bubble
                    }
                )
            } else {
                MangaSynthPage(index: index, total: chapter.pageCount, crop: autoCrop)
                    .modifier(MangaMetalFilterModifier(smartInvert: smartInvert, enhance: enhanceUnsharp))
                    .frame(width: width, height: height ?? (width * 1.48))
                    .clipped()
            }
        }
        .contentShape(Rectangle())
        .compatOnNamedTapGesture(coordinateSpaceName: "mangaStage") { location in
            handleStageTap(at: location, in: stageSize)
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.75).onEnded { _ in
                guard inspectedBubble == nil else { return }
                if bubbleTranslateEnabled {
                    HapticTap.selection()
                    peekOriginal.toggle()
                    app.showHUD(peekOriginal ? "Đang xem bản gốc" : "Đang xem bản dịch")
                } else {
                    HapticTap.medium()
                    fastScrollActive.toggle()
                }
            }
        )
    }

    private func handleStageTap(at location: CGPoint, in size: CGSize) {
        if fastScrollActive {
            fastScrollActive = false
            return
        }
        let x = location.x
        // Preserve 24pt left/right edge deadzones for iOS Back & Control Center
        guard x >= EdgeDeadzone.margin, x <= size.width - EdgeDeadzone.margin else { return }

        // In Webtoon continuous scroll mode, tapping ANYWHERE on the page toggles the reader menu cleanly!
        if mode == .webtoon {
            HapticTap.light()
            toggleChrome()
            return
        }

        let action = TapZoneMap.action(
            preset: zonePreset,
            x: x,
            y: location.y,
            width: size.width,
            height: size.height
        )
        HapticTap.light()
        handleTap(action, width: size.width)
    }

    private func toggleChrome() {
        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
            chromeVisible.toggle()
            if chromeVisible {
                scrollBox.anchorAtChromeShow = scrollBox.offset
                scrollBox.chromeGraceUntil = Date().addingTimeInterval(3.8)
            }
        }
    }

    private func handleTap(_ action: TapZoneAction, width: CGFloat) {
        switch action {
        case .menu:
            toggleChrome()
        case .next:
            step(forward: !mode.reversesDirection || mode == .webtoon || mode == .singleVertical, width: width)
        case .previous:
            step(forward: mode.reversesDirection && mode.isHorizontal, width: width)
        }
    }

    private func step(forward: Bool, width: CGFloat) {
        if mode == .webtoon {
            let delta: CGFloat = forward ? 520 : -520
            requestedScrollY = max(0, scrollBox.offset + delta)
            return
        }
        let delta = forward ? 1 : -1
        let strideStep = (mode == .dualPage && width > 640) ? 2 : 1
        let candidate = pageIndex + delta * strideStep
        if candidate >= pageCount {
            if hasNextChapter {
                Task { await switchToChapter(activeChapterIndex + 1, startAtLastPage: false) }
            } else if autoscroll {
                autoscroll = false
                app.showHUD("Đã đọc đến trang cuối")
            }
            return
        }
        if candidate < 0 {
            if hasPreviousChapter {
                Task { await switchToChapter(activeChapterIndex - 1, startAtLastPage: true) }
            }
            return
        }
        let clampedTarget = min(max(candidate, 0), max(pageCount - 1, 0))
        if autoscroll && !reduceMotion {
            withAnimation(.easeInOut(duration: 0.24)) {
                pageIndex = clampedTarget
            }
        } else {
            pageIndex = clampedTarget
        }
    }

    // MARK: - Tachimanga High-Contrast Safe-Area Aware Floating Reader HUD

    private var readingModeShortLabel: String {
        switch mode {
        case .webtoon: return "Webtoon"
        case .singleVertical: return "Cuộn dọc"
        case .singleHorizontalLTR: return "Trái → Phải"
        case .singleHorizontalRTL: return "Phải → Trái"
        case .dualPage: return "Trang đôi"
        }
    }

    private func jumpToPage(_ target: Int) {
        let clamped = min(max(target, 0), max(pageCount - 1, 0))
        pageIndex = clamped
        if mode == .webtoon, let chap = activeChapter {
            suppressWebtoonAppearUntil = Date().addingTimeInterval(0.38)
            webtoonJumpID = MangaChapterPageID(chapterID: chap.item.id, pageIndex: clamped)
        }
    }

    private func chrome(safeInsets: EdgeInsets) -> some View {
        let activeCyan = Color(hex: app.theme.darkFilledAccentHex)
        let hasActiveFilter = smartInvert || enhanceUnsharp || autoCrop
        let statusBarScrim = resolvedColorScheme == .dark ? Color.black.opacity(0.50) : Color.white.opacity(0.56)
        let chapterWebURL = UpstreamRunner.webURL(forChapter: activeItem, in: activeSource)

        return ZStack {
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [statusBarScrim, statusBarScrim.opacity(0.25), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: max(safeInsets.top, 20) + 18)

                Spacer()

                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.18), Color.black.opacity(0.42)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: max(safeInsets.bottom, 20) + 136)
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // TOP TACHIMANGA READER HUD BAR
                HStack(spacing: 4) {
                    IconButton(
                        systemName: "chevron.backward",
                        tooltip: "Quay lại",
                        hierarchical: false,
                        activeColor: activeCyan,
                        foregroundColor: .white
                    ) {
                        persist()
                        dismiss()
                    }

                    Button {
                        if seriesChapters.count > 1 {
                            HapticTap.light()
                            scrollBox.chromeGraceUntil = Date().addingTimeInterval(6.0)
                            showChapterPopover = true
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(activeItem.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                if seriesChapters.count > 1 {
                                    Image(systemName: "chevron.down")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(activeCyan)
                                }
                            }
                            MangaChromePageSubtitle(
                                tracker: pageTracker,
                                scrubPreview: pageScrubPreview,
                                seriesChapterCount: seriesChapters.count,
                                activeChapterIndex: activeChapterIndex,
                                pageCount: pageCount
                            )
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chương hiện tại: \(activeItem.title)")
                    .popover(isPresented: $showChapterPopover, arrowEdge: .top) {
                        mangaChapterPopover
                            .compatPresentationCompactAdaptationPopover()
                    }

                    MangaPageBookmarkButton(
                        tracker: pageTracker,
                        workKey: mangaWorkKey,
                        workTitle: mangaWorkTitle,
                        chapterID: activeItem.id,
                        chapterTitle: activeItem.title,
                        pageCount: pageCount,
                        activeCyan: activeCyan,
                        onOpenBookmarks: {
                            activeModal = .bookmarks
                        },
                        onFeedback: { msg in
                            app.showHUD(msg)
                        }
                    )

                    IconButton(
                        systemName: "camera.viewfinder",
                        tooltip: "Tìm nguồn ảnh trang này",
                        hierarchical: false,
                        activeColor: activeCyan,
                        foregroundColor: .white
                    ) {
                        HapticTap.light()
                        guard let chap = activeChapter else {
                            app.showHUD("Trang chưa sẵn sàng để tìm ảnh")
                            return
                        }
                        let targetIdx = min(max(pageTracker.pageIndex, 0), max(chap.pageCount - 1, 0))
                        Task {
                            if let page = await chap.cache.decodedPage(at: targetIdx, autoCrop: false),
                               let img = page.makeSearchThumbnail(maxPixelEdge: 1600) {
                                activeModal = .reverseImageSearch(img)
                            } else {
                                app.showHUD("Chưa tải xong ảnh trang \(targetIdx + 1)")
                            }
                        }
                    }

                    if let chapterWebURL {
                        IconButton(
                            systemName: "globe",
                            tooltip: "Mở trong WebView",
                            hierarchical: false,
                            activeColor: activeCyan,
                            foregroundColor: .white
                        ) {
                            activeModal = .webView(chapterWebURL)
                        }
                    }

                    IconButton(
                        systemName: orientation.symbol,
                        tooltip: "Khóa hướng: \(orientation.accessibilityName)",
                        isActive: orientation != .sensor,
                        hierarchical: false,
                        activeColor: activeCyan,
                        foregroundColor: .white
                    ) {
                        HapticTap.selection()
                        let all = MangaOrientationLock.allCases
                        if let idx = all.firstIndex(of: orientation) {
                            orientation = all[(idx + 1) % all.count]
                        }
                        app.showHUD("Hướng đọc: \(orientation.accessibilityName)")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .meinePlayerGlass(in: app.theme.uiTemplate.pillShape(), cornerRadius: 999, tone: .hud)
                .padding(.horizontal, max(safeInsets.leading, safeInsets.trailing, 14))
                .padding(.top, max(safeInsets.top, 12) + 6)

                Spacer()

                // BOTTOM TACHIMANGA READER HUD BAR
                VStack(spacing: 6) {
                    if pageCount > 1 || seriesChapters.count > 1 {
                        HStack(spacing: 6) {
                            if seriesChapters.count > 1 {
                                IconButton(
                                    systemName: "backward.end.fill",
                                    tooltip: "Chương trước",
                                    hierarchical: false,
                                    activeColor: activeCyan,
                                    foregroundColor: .white
                                ) {
                                    guard hasPreviousChapter else { return }
                                    Task { await switchToChapter(activeChapterIndex - 1, startAtLastPage: false) }
                                }
                                .opacity(hasPreviousChapter ? 1.0 : 0.32)
                                .disabled(!hasPreviousChapter)
                            }

                            MangaChromePageSlider(
                                tracker: pageTracker,
                                pageScrubPreview: $pageScrubPreview,
                                isScrubbing: $isScrubbing,
                                pageCount: pageCount,
                                activeCyan: activeCyan
                            ) { idx in
                                jumpToPage(idx)
                            }

                            if seriesChapters.count > 1 {
                                IconButton(
                                    systemName: "forward.end.fill",
                                    tooltip: "Chương tiếp theo",
                                    hierarchical: false,
                                    activeColor: activeCyan,
                                    foregroundColor: .white
                                ) {
                                    guard hasNextChapter else { return }
                                    Task { await switchToChapter(activeChapterIndex + 1, startAtLastPage: false) }
                                }
                                .opacity(hasNextChapter ? 1.0 : 0.32)
                                .disabled(!hasNextChapter)
                            }
                        }
                        .padding(.horizontal, seriesChapters.count > 1 ? 6 : 14)
                        .padding(.top, 8)
                    }

                    HStack(spacing: 4) {
                        IconButton(
                            systemName: "crop",
                            tooltip: "Bộ lọc trang",
                            isActive: hasActiveFilter,
                            hierarchical: false,
                            activeColor: activeCyan,
                            foregroundColor: .white
                        ) {
                            activeModal = .filter
                        }
                        IconButton(
                            systemName: bubbleTranslateEnabled ? "character.bubble.fill" : "character.bubble",
                            tooltip: "Dịch thoại OCR + Che màu",
                            isActive: bubbleTranslateEnabled,
                            hierarchical: false,
                            activeColor: activeCyan,
                            foregroundColor: .white
                        ) {
                            activeModal = .translate
                        }

                        Spacer(minLength: 4)

                        Button {
                            HapticTap.light()
                            activeModal = .mode
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: mode.symbol)
                                    .font(.caption.weight(.semibold))
                                Text(readingModeShortLabel)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(
                                app.theme.uiTemplate.pillShape()
                                    .fill(Color.white.opacity(0.14))
                                    .overlay(app.theme.uiTemplate.pillShape().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.7))
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Đổi chế độ đọc: \(mode.accessibilityName)")

                        Spacer(minLength: 4)

                        MangaBookmarksListButton(
                            workKey: mangaWorkKey,
                            activeCyan: activeCyan
                        ) {
                            activeModal = .bookmarks
                        }
                        IconButton(
                            systemName: "timer",
                            tooltip: "Tự cuộn & Hẹn giờ tắt",
                            isActive: autoscroll,
                            hierarchical: false,
                            activeColor: activeCyan,
                            foregroundColor: .white
                        ) {
                            activeModal = .scroll
                        }
                        IconButton(
                            systemName: app.inVault(sourceID: sourceID, item: activeItem) ? "bookmark.fill" : "bookmark",
                            tooltip: "Thư viện riêng",
                            isActive: app.inVault(sourceID: sourceID, item: activeItem),
                            hierarchical: false,
                            activeColor: activeCyan,
                            foregroundColor: .white
                        ) {
                            app.toggleVault(sourceID: sourceID, item: activeItem)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                    .padding(.top, (pageCount > 1 || seriesChapters.count > 1) ? 0 : 4)
                }
                .meinePlayerGlass(in: app.theme.uiTemplate.cardShape(), cornerRadius: app.theme.cardCornerRadius, tone: .hud)
                .padding(.horizontal, max(safeInsets.leading, safeInsets.trailing, 14))
                .padding(.bottom, max(safeInsets.bottom, 12) + 4)
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    private func timerBadge(minutes: Int, safeInsets: EdgeInsets) -> some View {
        let activeCyan = Color(hex: app.theme.darkFilledAccentHex)
        return VStack {
            HStack {
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "timer")
                        .foregroundStyle(activeCyan)
                    Text(TimeCodes.format(Double(remainingSeconds)))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .meinePlayerGlass(in: app.theme.uiTemplate.pillShape(), cornerRadius: 999, tone: .pill)
                .padding(.trailing, max(safeInsets.trailing, 14) + 6)
                .padding(.top, max(safeInsets.top, 12) + (chromeVisible ? 64 : 8))
                .accessibilityLabel("Tự dừng sau \(TimeCodes.format(Double(remainingSeconds))), hẹn \(minutes) phút")
            }
            Spacer()
        }
        .allowsHitTesting(false)
    }

    // MARK: - Tachimanga Centered Liquid Glass Chapter Popover & Full Chapter Drawer

    private var mangaChapterPopover: some View {
        let indexed = Array(seriesChapters.enumerated())
        let ordered = chapterListDescending ? Array(indexed.reversed()) : indexed
        let currentID = activeItem.id
        let popWidth = min(max(276, viewportWidth - 40), 320)

        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Chương \(activeChapterIndex + 1) / \(seriesChapters.count)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                Button {
                    HapticTap.selection()
                    chapterListDescending.toggle()
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(chapterListDescending ? "Sắp xếp từ chương 1" : "Sắp xếp từ mới nhất")

                Button {
                    HapticTap.light()
                    showChapterPopover = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                        activeModal = .chapters
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tìm kiếm chương")
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .padding(.top, 4)

            Divider().opacity(0.32)

            ScrollViewReader { proxy in
                List(ordered, id: \.element.id) { idx, chap in
                    let isCurrent = idx == activeChapterIndex
                    let snap = app.progress(for: app.mediaRef(sourceID: sourceID, item: chap))
                    let isFinished: Bool = {
                        guard let snap else { return false }
                        if case .mangaPaged(let p, let t) = snap.payload { return t > 0 && p + 1 >= t }
                        return (snap.completionFraction ?? 0) >= 0.99
                    }()

                    Button {
                        HapticTap.selection()
                        showChapterPopover = false
                        Task { await switchToChapter(idx, startAtLastPage: false) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isCurrent ? "checkmark" : "circle")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(
                                    isCurrent
                                        ? app.theme.filledAccentColor
                                        : (isFinished ? Color.secondary.opacity(0.45) : Color.secondary)
                                )
                                .frame(width: 18)

                            Text(chap.title)
                                .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                                .foregroundStyle(
                                    isCurrent
                                        ? app.theme.filledAccentColor
                                        : (isFinished ? Color.secondary : Color.primary)
                                )
                                .lineLimit(1)

                            Spacer(minLength: 4)
                        }
                        .frame(height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 2, leading: 14, bottom: 2, trailing: 14))
                    .listRowBackground(
                        isCurrent
                            ? app.theme.filledAccentColor.opacity(0.15)
                            : Color.clear
                    )
                    .id(chap.id)
                }
                .listStyle(.plain)
                .compatScrollContentBackground(.hidden)
                .meineCenterActiveItem(
                    proxy: proxy,
                    id: currentID,
                    totalCount: ordered.count,
                    trigger: "\(currentID)-\(chapterListDescending)",
                    reduceMotion: reduceMotion
                )
            }
        }
        .frame(width: popWidth, height: min(428, CGFloat(max(ordered.count, 3)) * 50 + 56))
        .background(.ultraThinMaterial)
    }

    private var chapterListSheet: some View {
        let indexed = Array(seriesChapters.enumerated())
        let ordered = chapterListDescending ? Array(indexed.reversed()) : indexed
        let trimmedQuery = chapterSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayed = trimmedQuery.isEmpty
            ? ordered
            : ordered.filter { idx, chap in
                chap.title.localizedCaseInsensitiveContains(trimmedQuery)
                    || "\(chap.episode ?? (idx + 1))".contains(trimmedQuery)
            }
        let currentID = activeItem.id

        return CompatNavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    List(displayed, id: \.element.id) { idx, chap in
                        let isCurrent = idx == activeChapterIndex
                        let isSelectedForBatch = selectedBatchChapterIDs.contains(chap.id)
                        let isTranslated = translationHub.isMangaChapterTranslated(chap.id)
                        let isTranslating = translationHub.activeMangaJob(forChapterID: chap.id) != nil
                        let snap = app.progress(for: app.mediaRef(sourceID: sourceID, item: chap))
                        let progressLabel: String? = {
                            guard let snap else { return nil }
                            switch snap.payload {
                            case .mangaPaged(let p, let t):
                                return p + 1 >= t ? "Đã đọc" : "Trang \(p + 1)/\(t)"
                            case .mangaWebtoon(let y):
                                return y > 120 ? "Đang đọc dở" : nil
                            default:
                                return nil
                            }
                        }()

                        Button {
                            HapticTap.selection()
                            if chapterBatchSelectionMode {
                                if isSelectedForBatch {
                                    selectedBatchChapterIDs.remove(chap.id)
                                } else {
                                    selectedBatchChapterIDs.insert(chap.id)
                                }
                            } else {
                                activeModal = nil
                                Task { await switchToChapter(idx, startAtLastPage: false) }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                if chapterBatchSelectionMode {
                                    Image(systemName: isSelectedForBatch ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(isSelectedForBatch ? app.theme.filledAccentColor : .secondary)
                                }

                                Text("\(chap.episode ?? (idx + 1))")
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .foregroundStyle(isCurrent ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                                    .frame(width: 34, height: 34)
                                    .background(
                                        isCurrent ? app.theme.filledAccentColor : app.theme.filledAccentColor.opacity(0.16),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(chap.title)
                                        .font(.subheadline.weight(isCurrent ? .bold : .medium))
                                        .foregroundStyle(isCurrent ? app.theme.filledAccentColor : .primary)
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        if isCurrent {
                                            Text("Đang đọc")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(app.theme.filledAccentColor)
                                        } else if let progressLabel {
                                            Text(progressLabel)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        if !chap.pageURLs.isEmpty {
                                            Text("\(chap.pageURLs.count) trang")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        if isTranslating {
                                            Text("Đang dịch…")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.orange)
                                        } else if isTranslated {
                                            Text("Đã dịch")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.green)
                                        }
                                    }
                                }
                                Spacer()
                                if !chapterBatchSelectionMode && isCurrent {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                            }
                            .frame(minHeight: 46)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(chap.id)
                    }
                    .listStyle(.insetGrouped)
                    .searchable(text: $chapterSearchQuery, prompt: "Tìm chương…")
                    .meineCenterActiveItem(
                        proxy: proxy,
                        id: trimmedQuery.isEmpty ? currentID : nil,
                        totalCount: displayed.count,
                        trigger: "\(currentID)-\(chapterListDescending)-\(trimmedQuery.isEmpty)",
                        reduceMotion: reduceMotion
                    )
                }

                if chapterBatchSelectionMode {
                    VStack(spacing: 8) {
                        Divider()
                        HStack(spacing: 10) {
                            Button(selectedBatchChapterIDs.count == seriesChapters.count ? "Bỏ chọn hết" : "Chọn tất cả") {
                                HapticTap.selection()
                                if selectedBatchChapterIDs.count == seriesChapters.count {
                                    selectedBatchChapterIDs.removeAll()
                                } else {
                                    selectedBatchChapterIDs = Set(seriesChapters.map(\.id))
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)

                            Spacer()

                            Button {
                                HapticTap.medium()
                                let chosen = seriesChapters.enumerated().filter { selectedBatchChapterIDs.contains($0.element.id) }
                                if !chosen.isEmpty {
                                    enqueueMangaChaptersInHub(
                                        chapters: chosen.map { ($0.offset, $0.element) },
                                        sendToBackgroundHUD: true
                                    )
                                    chapterBatchSelectionMode = false
                                    selectedBatchChapterIDs.removeAll()
                                    activeModal = nil
                                }
                            } label: {
                                Label(
                                    "Dịch \(selectedBatchChapterIDs.count) chương (Chạy nền)",
                                    systemImage: "character.bubble.fill"
                                )
                                .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(MeineButtonStyle(.primary, compact: true))
                            .disabled(selectedBatchChapterIDs.isEmpty)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                    }
                    .background(.ultraThinMaterial)
                }
            }
            .navigationTitle(chapterBatchSelectionMode ? "Chọn chương dịch nền" : "Danh sách chương (\(seriesChapters.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(chapterBatchSelectionMode ? "Hủy" : "Đóng") {
                        if chapterBatchSelectionMode {
                            chapterBatchSelectionMode = false
                            selectedBatchChapterIDs.removeAll()
                        } else {
                            activeModal = nil
                        }
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if seriesChapters.count > 1 {
                        Button(chapterBatchSelectionMode ? "Xong" : "Dịch loạt") {
                            HapticTap.selection()
                            chapterBatchSelectionMode.toggle()
                            if !chapterBatchSelectionMode {
                                selectedBatchChapterIDs.removeAll()
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    Button {
                        HapticTap.selection()
                        chapterListDescending.toggle()
                    } label: {
                        Image(systemName: chapterListDescending ? "arrow.down.to.line" : "arrow.up.to.line")
                    }
                    .accessibilityLabel(chapterListDescending ? "Sắp xếp từ mới nhất" : "Sắp xếp từ chương 1")
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
        .compatPresentationCornerRadius(28)
        .meineSheetPresentation()
    }

    // MARK: - In-Context Drawers

    private var translateDrawerContent: some View {
        @CompatBindable var model = app
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dịch thoại truyện tranh").font(.headline)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { model.mangaTranslationSettings.enabled },
                    set: { model.mangaTranslationSettings.enabled = $0; model.persistSoon() }
                ))
                .labelsHidden()
                .tint(app.theme.filledAccentColor)
            }

            if bubbleTranslateEnabled {
                Toggle("Xem bản gốc", isOn: $peekOriginal)
                    .tint(app.theme.filledAccentColor)
            }

            // Comic Font Role Studio CTA (17 bundled VN comic fonts + unlimited .ttf/.otf/.zip import)
            Button {
                HapticTap.light()
                activeModal = .fontStudio
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "textformat.abc.dottedunderline")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                        .frame(width: 36, height: 36)
                        .background(app.theme.filledAccentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kho Font & AI chọn chữ theo ngữ cảnh")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(model.mangaTranslationSettings.autoSelectRoleFonts
                             ? "\(CustomFontManager.bundledComicFonts().count + model.customFonts.count) font"
                             : "1 font cố định")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            // Character Glossary & Fix Rules CTA (per-series context + Bảng tên + Bảng sửa lỗi nhân vật)
            Button {
                HapticTap.light()
                activeModal = .glossary
            } label: {
                let ctx = activeMangaContext
                let nameCount = ctx.glossaryEntries.count
                let fixCount = ctx.negative.count
                HStack(spacing: 12) {
                    Image(systemName: "person.text.rectangle.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                        .frame(width: 36, height: 36)
                        .background(app.theme.filledAccentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bối cảnh · Bảng tên & Sửa lỗi nhân vật")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(
                            (nameCount > 0 || fixCount > 0)
                                ? "\(nameCount) tên nhân vật · \(fixCount) quy tắc sửa lỗi · Giữ mạch 8 câu thoại trước"
                                : "Tên nhân vật & xưng hô"
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            // Whole-Chapter & Background Turbo Translator Card (Backed by persistent TranslationHubManager)
            let activeSeriesTitle = activeItem.seriesTitle ?? activeItem.title
            let activeHubJob = activeChapter.flatMap { translationHub.activeMangaJob(forChapterID: $0.item.id) }
                ?? translationHub.activeMangaJob(forSeriesTitle: activeSeriesTitle, sourceID: sourceID)
            let liveHubProg = activeHubJob.flatMap { translationHub.activeMangaProgressByJobID[$0.id] }
            let chapterAlreadyDone = translationHub.isMangaChapterTranslated(activeItem.id)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "bolt.circle.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dịch cả chương & Chạy nền")
                            .font(.subheadline.weight(.semibold))
                        if let job = activeHubJob {
                            Text(job.subtitle)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else if chapterAlreadyDone {
                            Text("Chương này đã dịch sẵn trong bộ nhớ đệm")
                                .font(.caption2)
                                .foregroundStyle(.green)
                        }
                    }
                    Spacer()
                }

                if let job = activeHubJob {
                    ProgressView(value: job.progress)
                        .tint(app.theme.filledAccentColor)
                    if let p = liveHubProg {
                        Text("\(p.completedPages)/\(p.totalPages) trang · \(String(format: "%.1fs", p.elapsedSeconds)) · \(p.cacheHits) cache")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if let err = p.lastErrorMessage, !err.isEmpty {
                            Text(err)
                                .font(.caption2)
                                .foregroundStyle(.red)
                                .lineLimit(2)
                        }
                    }
                    HStack(spacing: 8) {
                        Button {
                            HapticTap.light()
                            activeModal = nil
                            app.showHUD("Đang dịch nền trong Ổ dịch thuật — bạn có thể thoát truyện tự do")
                        } label: {
                            Label("Chạy nền", systemImage: "arrow.down.right.circle.fill")
                        }
                        .buttonStyle(MeineButtonStyle(.primary, compact: true))

                        Button {
                            HapticTap.light()
                            translationHub.cancelJob(id: job.id)
                        } label: {
                            Label("Dừng", systemImage: "stop.circle.fill")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                        .foregroundStyle(.red)
                    }
                } else {
                    Button {
                        HapticTap.medium()
                        bubbleTranslateEnabled = true
                        startTurboChapterTranslation()
                    } label: {
                        Label(
                            chapterAlreadyDone ? "Dịch lại chương này (\(pageCount) trang)" : "Dịch cả chương (\(pageCount) trang)",
                            systemImage: "bolt.fill"
                        )
                    }
                    .buttonStyle(MeineButtonStyle(.primary, compact: true))
                    .disabled(activeChapter == nil)

                    Button {
                        HapticTap.medium()
                        bubbleTranslateEnabled = true
                        if let chap = activeChapter {
                            enqueueMangaChaptersInHub(
                                chapters: [(activeChapterIndex, chap.item)],
                                sendToBackgroundHUD: true
                            )
                            activeModal = nil
                        }
                    } label: {
                        Label("Dịch cả chương chạy nền ngay", systemImage: "character.bubble.fill")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                    .disabled(activeChapter == nil)
                }
            }
            .padding(12)
            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            // Multi-Chapter Batch Background Translation Card
            if seriesChapters.count > 1 {
                let remainingSlices = Array(seriesChapters.enumerated().dropFirst(max(0, activeChapterIndex)))
                let remainingCount = remainingSlices.count

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "rectangle.stack.fill")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Dịch cả một loạt chương (Chạy nền)")
                                .font(.subheadline.weight(.semibold))
                            Text("Từ chương hiện tại còn \(remainingCount) chương · Tự lưu vào cache")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    let quickBatchCounts = [5, 10, 15].filter { $0 < remainingCount }
                    HStack(spacing: 8) {
                        ForEach(quickBatchCounts, id: \.self) { take in
                            Button {
                                HapticTap.medium()
                                bubbleTranslateEnabled = true
                                let chosen = Array(remainingSlices.prefix(take)).map { ($0.offset, $0.element) }
                                enqueueMangaChaptersInHub(chapters: chosen, sendToBackgroundHUD: true)
                                activeModal = nil
                            } label: {
                                Text("+\(take) ch.")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(app.theme.filledAccentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                            .buttonStyle(.plain)
                        }

                        if remainingCount > 0 {
                            Button {
                                HapticTap.medium()
                                bubbleTranslateEnabled = true
                                let chosen = remainingSlices.map { ($0.offset, $0.element) }
                                enqueueMangaChaptersInHub(chapters: chosen, sendToBackgroundHUD: true)
                                activeModal = nil
                            } label: {
                                Text("Tất cả (\(remainingCount))")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(app.theme.filledAccentColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(app.theme.filledAccentInkColor)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        HapticTap.selection()
                        chapterBatchSelectionMode = true
                        selectedBatchChapterIDs = Set(remainingSlices.prefix(5).map(\.element.id))
                        activeModal = .chapters
                    } label: {
                        Label("Chọn chương cụ thể để dịch nền…", systemImage: "checklist")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                }
                .padding(12)
                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Bộ dịch văn bản").font(.subheadline.weight(.semibold))
                ForEach(MangaTranslateBackend.allCases) { backend in
                    let active = translateBackend == backend
                    Button {
                        HapticTap.selection()
                        translateBackend = backend
                        translateErrorBanner = nil
                    } label: {
                        HStack {
                            Image(systemName: backend == .aiGateway ? "sparkles" : "globe")
                                .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                            Text(backend.label)
                                .font(.subheadline.weight(active ? .semibold : .regular))
                                .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.inkColor)
                            Spacer()
                            Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.secondaryInkColor)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(
                            active ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                            in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
                if translateBackend == .aiGateway {
                    let hasLocalProviderInList = app.textCapableAIProviders.contains { $0.vendor == .localOnDevice }
                    let localActive = preferLocalOnDeviceAI || app.aiConfig.provider == .localOnDevice
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(app.textCapableAIProviders) { prov in
                                let isProvLocal = prov.vendor == .localOnDevice
                                let on = isProvLocal
                                    ? localActive
                                    : (!preferLocalOnDeviceAI && app.activeAIProviderID == prov.id)
                                let chipTitle = isProvLocal ? "AI Cục bộ (Dịch Offline)" : prov.label
                                MeineChoiceChip(
                                    title: chipTitle,
                                    systemImage: prov.vendor.symbol,
                                    isSelected: on
                                ) {
                                    HapticTap.selection()
                                    preferLocalOnDeviceAI = isProvLocal
                                    app.selectActiveAIProvider(prov.id)
                                    app.syncActiveAIProviderToGateway()
                                    translateErrorBanner = nil
                                    turboUI.revision &+= 1
                                }
                            }
                            if !hasLocalProviderInList {
                                MeineChoiceChip(
                                    title: "AI Cục bộ (Dịch Offline)",
                                    systemImage: "cpu.fill",
                                    isSelected: localActive
                                ) {
                                    HapticTap.selection()
                                    preferLocalOnDeviceAI = true
                                    if let localInst = app.aiProviders.first(where: { $0.vendor == .localOnDevice }) {
                                        app.selectActiveAIProvider(localInst.id)
                                        app.syncActiveAIProviderToGateway()
                                    }
                                    translateErrorBanner = nil
                                    turboUI.revision &+= 1
                                }
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                let localMgr = LocalAIModelManager.shared
                let ppInstalled = localMgr.installedPackIDs.contains("pp-ocrv6-onnx")
                let ctdInstalled = localMgr.installedPackIDs.contains("comic-text-detector-onnx")
                let anyLocalOCRReady = ppInstalled || ctdInstalled
                let selectedOCRMode = MangaOCREngineMode(rawValue: mangaOCREngineRaw) ?? .autoHybrid
                let ocrBadgeText: String = {
                    if ppInstalled && ctdInstalled { return "PP-OCRv6 + CTD" }
                    if ppInstalled { return "PP-OCRv6 Sẵn sàng" }
                    if ctdInstalled { return "CTD + Vision" }
                    return selectedOCRMode.shortBadge
                }()
                HStack(spacing: 8) {
                    Text("Bộ nhận diện chữ (OCR)")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: anyLocalOCRReady ? "checkmark.seal.fill" : "cpu")
                            .font(.caption2)
                        Text(ocrBadgeText)
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(anyLocalOCRReady ? app.theme.successColor : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        (anyLocalOCRReady ? app.theme.successColor : Color.secondary).opacity(0.14),
                        in: Capsule()
                    )
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(MangaOCREngineMode.allCases) { eng in
                            let selected = selectedOCRMode == eng
                            Button {
                                HapticTap.selection()
                                mangaOCREngineRaw = eng.rawValue
                                translateErrorBanner = nil
                                turboUI.revision &+= 1
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: eng.symbol)
                                        .font(.caption2)
                                    Text(eng.title)
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                .padding(.horizontal, 13)
                                .frame(minHeight: 38)
                                .background(selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill, in: app.theme.pillShape())
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !ppInstalled {
                    if let dlProg = localMgr.activeDownloads["pp-ocrv6-onnx"] {
                        VStack(alignment: .leading, spacing: 4) {
                            ProgressView(value: dlProg)
                                .tint(app.theme.filledAccentColor)
                            Text(localMgr.activeStatusText["pp-ocrv6-onnx"] ?? "Đang tải PP-OCRv6 Compact…")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 2)
                    } else {
                        Button {
                            HapticTap.medium()
                            if let pack = LocalAIModelCatalog.allPacks.first(where: { $0.id == "pp-ocrv6-onnx" }) {
                                localMgr.downloadPack(pack)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.down.circle.fill")
                                Text("Tải gói PP-OCRv6 Cục bộ (14.5 MB ONNX)")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                            }
                            .foregroundStyle(app.theme.filledAccentColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(app.theme.filledAccentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        if let err = localMgr.lastErrorByPack["pp-ocrv6-onnx"], !err.isEmpty {
                            Text(err)
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }
                    }
                }

                if ctdInstalled {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(app.theme.successColor)
                        Text("Comic Text Detector (CTD · 93.8 MB ONNX) đã sẵn sàng")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.successColor)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(app.theme.successColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else if let dlProg = localMgr.activeDownloads["comic-text-detector-onnx"] {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: dlProg)
                            .tint(app.theme.filledAccentColor)
                        Text(localMgr.activeStatusText["comic-text-detector-onnx"] ?? "Đang tải Comic Text Detector…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)
                } else {
                    Button {
                        HapticTap.medium()
                        if let pack = LocalAIModelCatalog.allPacks.first(where: { $0.id == "comic-text-detector-onnx" }) {
                            localMgr.downloadPack(pack)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.circle.fill")
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Tải gói Comic Text Detector (93.8 MB ONNX)")
                                    .font(.caption.weight(.semibold))
                                Text("Phát hiện khung thoại 1024px bổ trợ Vision & PP-OCRv6")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .foregroundStyle(app.theme.filledAccentColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(app.theme.filledAccentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    if let err = localMgr.lastErrorByPack["comic-text-detector-onnx"], !err.isEmpty {
                        Text(err)
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Ngôn ngữ truyện gốc (OCR)").font(.subheadline.weight(.semibold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(MangaSourceLanguage.allCases) { srcLang in
                            let selected = model.mangaTranslationSettings.sourceLanguage == srcLang
                            Button {
                                HapticTap.selection()
                                model.mangaTranslationSettings.sourceLanguage = srcLang
                                model.persistSoon()
                                translateErrorBanner = nil
                            } label: {
                                Text(srcLang.shortLabel)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                    .padding(.horizontal, 13)
                                    .frame(minHeight: 38)
                                    .background(selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill, in: app.theme.pillShape())
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Ngôn ngữ đích").font(.subheadline.weight(.semibold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(MangaTargetLanguage.presets) { lang in
                            let selected = targetLanguageCode == lang.code
                            Button {
                                HapticTap.selection()
                                targetLanguageCode = lang.code
                                translateErrorBanner = nil
                            } label: {
                                Text(lang.label)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 38)
                                    .background(
                                        selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                        in: app.theme.pillShape()
                                    )
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Kiểu che chữ gốc (OCR)").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(MangaMaskStyle.uiChoices) { mStyle in
                        let selected = model.mangaTranslationSettings.maskStyle == mStyle
                        let shortTitle: String = {
                            switch mStyle {
                            case .tightTextFit: return "Chế độ 1: Che chữ +1–2px"
                            case .adaptive: return "Chế độ 2: Lấp ô thoại"
                            case .cleanWhite: return "Che kín trắng sạch"
                            case .translucent: return "Chế độ 2: Lấp ô thoại"
                            }
                        }()
                        Button {
                            HapticTap.selection()
                            model.mangaTranslationSettings.maskStyle = mStyle
                            model.persistSoon()
                        } label: {
                            Text(shortTitle)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(
                                    selected ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                    in: app.theme.controlShape()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                if model.mangaTranslationSettings.maskStyle == .tightTextFit {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Viền mở rộng đè chữ")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text(String(format: "+%.1f px", model.mangaTranslationSettings.maskBorderPaddingPx))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { model.mangaTranslationSettings.maskBorderPaddingPx },
                                set: { model.mangaTranslationSettings.maskBorderPaddingPx = $0; model.persistSoon() }
                            ),
                            in: 1.0...4.0,
                            step: 0.5
                        )
                        .tint(app.theme.filledAccentColor)
                    }
                    .padding(.top, 4)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Cỡ chữ thoại").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(Int((model.mangaTranslationSettings.fontSizeScale * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { model.mangaTranslationSettings.fontSizeScale },
                        set: { model.mangaTranslationSettings.fontSizeScale = $0; model.persistSoon() }
                    ),
                    in: 0.75...1.30,
                    step: 0.05
                )
                .tint(app.theme.filledAccentColor)
            }

            HStack(spacing: 8) {
                Image(systemName: "waveform.slash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Bỏ qua SFX")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 6) {
                Text("Máy chủ OCR Colab / LAN (tuỳ chọn)")
                    .font(.subheadline.weight(.semibold))
                TextField(
                    "URL máy chủ OCR Colab / LAN (tuỳ chọn)",
                    text: Binding(
                        get: { model.mangaTranslationSettings.colabOCRServerURL },
                        set: { model.mangaTranslationSettings.colabOCRServerURL = $0; model.persistSoon() }
                    )
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)
                .font(.caption.monospaced())
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    app.theme.chipUnselectedFill,
                    in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                )
            }

            Toggle("Tự quét & nhớ ngữ cảnh truyện AI", isOn: Binding(
                get: { model.mangaTranslationSettings.autoStoryContextMemory },
                set: {
                    model.mangaTranslationSettings.autoStoryContextMemory = $0
                    model.persistSoon()
                    refreshCachedContextDigest()
                }
            ))
            .tint(app.theme.filledAccentColor)

            if model.mangaTranslationSettings.autoStoryContextMemory {
                let storedCtx = app.context(for: activeMangaContextKey)
                let charCount = storedCtx.allGlossaryEntries.count
                let hasSynopsis = !storedCtx.storySynopsis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                HStack(spacing: 8) {
                    Text(charCount > 0 || hasSynopsis ? "Đã nhớ \(charCount) tên\(hasSynopsis ? " · có tóm tắt" : "")" : "Tự quét nhân vật & xưng hô khi dịch AI")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("Xem") {
                        HapticTap.light()
                        activeModal = .glossary
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .buttonStyle(.plain)
                }
            }

            Toggle("Dịch trước 2 trang tiếp theo", isOn: Binding(
                get: { model.mangaTranslationSettings.lookaheadEnabled },
                set: { model.mangaTranslationSettings.lookaheadEnabled = $0; model.persistSoon() }
            ))
            .tint(app.theme.filledAccentColor)

            if let chap = activeChapter {
                Button {
                    HapticTap.light()
                    Task {
                        let key = await chap.cache.pageCacheKey(at: pageIndex)
                        await MangaBubbleTranslationEngine.shared.invalidate(
                            pageKey: key,
                            targetLang: targetLanguageCode,
                            backend: translateBackend,
                            ocrSpeed: ocrSpeed,
                            sourceLanguage: app.mangaTranslationSettings.sourceLanguage,
                            autoCrop: autoCrop,
                            modelID: translateBackend == .aiGateway ? effectiveMangaAIConfig.model : "",
                            storyContext: activeMangaContext
                        )
                        translateErrorBanner = nil
                        turboUI.revision &+= 1
                        app.showHUD("Đang dịch lại trang \(pageIndex + 1)…")
                    }
                } label: {
                    Label("Dịch lại trang hiện tại", systemImage: "arrow.clockwise")
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
            }
        }
    }

    private var modeDrawerContent: some View {
        @CompatBindable var theme = app.theme
        return VStack(alignment: .leading, spacing: 18) {
            Text("Chế độ đọc & Hiển thị").font(.headline)

            ForEach(ReadingMode.allCases, id: \.self) { reading in
                let active = reading == mode
                Button {
                    HapticTap.selection()
                    mode = reading
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: reading.symbol)
                            .frame(width: 24)
                            .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                        Text(reading.accessibilityName)
                            .font(.subheadline.weight(active ? .semibold : .regular))
                            .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.inkColor)
                        Spacer()
                        Image(systemName: active ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.secondaryInkColor)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(
                        active ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                        in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            .strokeBorder(active ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: active ? 1 : 0.65)
                    )
                }
                .buttonStyle(.plain)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Màu nền trình đọc").font(.subheadline.weight(.semibold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(MangaReaderBackground.allCases) { bg in
                            let selected = readerBackground == bg
                            Button {
                                HapticTap.selection()
                                readerBackground = bg
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(bg.color(fallback: app.theme.backgroundColor))
                                        .frame(width: 14, height: 14)
                                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.28), lineWidth: 0.7))
                                    Text(bg.label)
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 36)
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

            Toggle("Giữ màn hình luôn sáng khi đọc", isOn: $keepScreenAwake)
                .tint(app.theme.filledAccentColor)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Lề ngang")
                    Spacer()
                    Text("\(Int(horizontalPadding)) pt").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $horizontalPadding, in: 0...48, step: 2).tint(app.theme.filledAccentColor)

                if mode == .webtoon {
                    HStack {
                        Text("Khoảng cách trang")
                        Spacer()
                        Text("\(Int(webtoonGap)) pt").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Slider(value: $webtoonGap, in: 0...24, step: 1).tint(app.theme.filledAccentColor)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Khóa hướng màn hình").font(.subheadline.weight(.semibold))
                HStack(spacing: 8) {
                    ForEach(MangaOrientationLock.allCases) { lock in
                        let selected = orientation == lock
                        Button {
                            HapticTap.selection()
                            orientation = lock
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: lock.symbol)
                                Text(lock.accessibilityName).font(.caption2).lineLimit(1)
                            }
                            .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                            .frame(maxWidth: .infinity, minHeight: 50)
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

            Button {
                HapticTap.light()
                activeModal = .zone
            } label: {
                Label("Bản đồ vùng chạm", systemImage: "hand.tap")
            }
            .buttonStyle(MeineButtonStyle(.secondary, compact: true))

            if readerBackground == .theme {
                Divider()
                Text("Màu nền chủ đề").font(.subheadline.weight(.semibold))
                HSBColorMatrixView(color: $theme.background) { app.persistSoon() }
            }
        }
    }

    private var zoneDrawerContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Bản đồ vùng chạm").font(.headline)
            Text("Áp dụng cho chế độ lật trang.")
                .font(.caption)
                .foregroundStyle(.secondary)

            TapZonePreviewCard(
                preset: zonePreset,
                accent: app.theme.filledAccentColor,
                accentInk: app.theme.filledAccentInkColor,
                primary: app.theme.chipUnselectedFill
            )
            .frame(height: 150)

            ForEach(TapZonePreset.allCases, id: \.self) { preset in
                let selected = preset == zonePreset
                Button {
                    HapticTap.selection()
                    zonePreset = preset
                } label: {
                    HStack {
                        Text(preset.accessibilityName)
                            .font(.subheadline.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.secondaryInkColor)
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
        }
    }

    private var filterDrawerContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Bộ lọc trang").font(.headline)

            Toggle("Đảo màu đọc đêm", isOn: $smartInvert).tint(app.theme.filledAccentColor)
            Toggle("Tăng độ nét", isOn: $enhanceUnsharp).tint(app.theme.filledAccentColor)
            Toggle("Cắt viền trắng", isOn: $autoCrop).tint(app.theme.filledAccentColor)
        }
    }

    private var scrollDrawerContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tự cuộn & Hẹn giờ").font(.headline)
            Toggle(mode == .webtoon ? "Tự cuộn" : "Tự lật trang", isOn: $autoscroll)
                .tint(app.theme.filledAccentColor)

            if mode == .webtoon {
                HStack {
                    Text("Tốc độ cuộn")
                    Spacer()
                    Text("\(Int(scrollSpeed)) pt/s")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $scrollSpeed, in: 16...200, step: 4)
                    .tint(app.theme.filledAccentColor)
            } else {
                HStack {
                    Text("Tự lật trang mỗi")
                    Spacer()
                    Text("\(Int(pagedFlipSeconds)) giây")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $pagedFlipSeconds, in: 2...25, step: 1)
                    .tint(app.theme.filledAccentColor)
            }

            Text("Hẹn giờ dừng").font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                ForEach(MangaAutoscrollStop.allCases) { chip in
                    let active = stopMinutes == chip.minutes
                    Button {
                        HapticTap.selection()
                        stopMinutes = chip.minutes
                        remainingSeconds = chip.minutes * 60
                        autoscroll = true
                    } label: {
                        Text("\(chip.minutes)p")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(
                                active ? app.theme.chipSelectedFill : app.theme.chipUnselectedFill,
                                in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    .strokeBorder(active ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: active ? 1 : 0.65)
                            )
                            .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.inkColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dừng tự cuộn sau \(chip.minutes) phút")
                }
            }

            if stopMinutes != nil {
                Button("Hủy hẹn giờ", role: .destructive) {
                    stopMinutes = nil
                    remainingSeconds = 0
                }
                .buttonStyle(MeineButtonStyle(.destructive))
            }
        }
    }

    // MARK: - Continuous Multi-Chapter Lifecycle & Persistence

    private func applySavedReaderDefaults() {
        let d = app.mangaReaderDefaults
        mode = d.readingMode
        zonePreset = d.tapZonePreset
        readerBackground = MangaReaderBackground(rawValue: d.backgroundRaw) ?? .black
        orientation = d.orientationLock
        webtoonGap = d.webtoonGap
        horizontalPadding = d.horizontalPadding
        smartInvert = d.smartInvert
        enhanceUnsharp = d.enhanceUnsharp
        autoCrop = d.autoCrop
        keepScreenAwake = d.keepScreenAwake
        scrollSpeed = d.autoScrollSpeed
        pagedFlipSeconds = d.pagedAutoFlipSeconds
        UIApplication.shared.isIdleTimerDisabled = d.keepScreenAwake
    }

    private func saveMangaReaderDefaults() {
        guard didBootstrap else { return }
        var d = app.mangaReaderDefaults
        d.readingMode = mode
        d.tapZonePreset = zonePreset
        d.backgroundRaw = readerBackground.rawValue
        d.orientationLock = orientation
        d.webtoonGap = webtoonGap
        d.horizontalPadding = horizontalPadding
        d.smartInvert = smartInvert
        d.enhanceUnsharp = enhanceUnsharp
        d.autoCrop = autoCrop
        d.keepScreenAwake = keepScreenAwake
        d.autoScrollSpeed = scrollSpeed
        d.pagedAutoFlipSeconds = pagedFlipSeconds
        if app.mangaReaderDefaults != d {
            app.mangaReaderDefaults = d
            app.persistSoon()
        }
    }

    private func bootstrap() async {
        guard !didBootstrap else { return }
        applySavedReaderDefaults()
        didBootstrap = true
        chapterStreamGeneration &+= 1
        let gen = chapterStreamGeneration

        let hydrated = app.hydratedEpisodes(forSeriesID: item.seriesID ?? item.id, sourceID: sourceID)
        var resolved: [CatalogItem]
        if hydrated.count > 1,
           (hydrated.contains(where: { $0.id == item.id })
            || (item.episode != nil && hydrated.contains(where: { $0.episode == item.episode }))) {
            resolved = hydrated
        } else {
            let catalog = app.sources.first(where: { $0.id == sourceID })?.catalog ?? [item]
            resolved = MangaSeriesResolver.resolveChapters(for: item, in: catalog)
        }

        // If the reader was opened with a manga-level work placeholder OR a single saved chapter from Vault / Continue Reading,
        // hydrate the full series chapter list so the user can freely switch chapters!
        let startCandidate = resolved.first(where: { $0.id == item.id }) ?? item
        if resolved.count <= 1 && startCandidate.localArchivePath == nil {
            let fetchedEpisodes = await app.ensureSeriesEpisodesHydrated(for: startCandidate, sourceID: sourceID)
            if fetchedEpisodes.count > 1 {
                resolved = fetchedEpisodes
            } else if fetchedEpisodes.count == 1,
                      let only = fetchedEpisodes.first,
                      startCandidate.pageURLs.isEmpty,
                      (!only.pageURLs.isEmpty || only.detailURL != startCandidate.detailURL) {
                resolved = fetchedEpisodes
            }
        }

        guard chapterStreamGeneration == gen else { return }
        seriesChapters = resolved
        let startIdx = resolved.firstIndex(where: { $0.id == item.id })
            ?? (item.episode.flatMap { epNum in resolved.firstIndex(where: { $0.episode == epNum }) })
            ?? (item.detailURL.flatMap { d in resolved.firstIndex(where: { $0.detailURL == d }) })
            ?? 0
        activeChapterIndex = startIdx

        let firstChap = await loadChapterModel(at: startIdx)
        guard chapterStreamGeneration == gen else { return }
        loadedChapters = [firstChap]
        restore(for: firstChap)
        refreshCachedContextDigest()
        armInitialVisiblePageGate(for: firstChap, startPage: pageIndex, generation: gen)
    }

    private func refreshCachedContextDigest() {
        let key = activeMangaContextKey
        cachedContextDigestKey = key
        cachedContextDigest = MangaBubbleTranslationEngine.contextDigest(for: activeMangaContext)
    }

    /// Loads the initially visible page FIRST (whether Page 0, resumed Page 17, or last page),
    /// then unlocks background prefetch & next-chapter append immediately (or after a 2.5s safety timeout).
    private func armInitialVisiblePageGate(for chapter: LoadedMangaChapter, startPage: Int, generation gen: Int) {
        initialVisiblePageGateTask?.cancel()
        initialVisiblePageGateTask = nil
        let targetPage = min(max(startPage, 0), max(chapter.pageCount - 1, 0))
        guard chapter.hasExternalMedia else {
            initialVisiblePageReady = true
            return
        }
        if chapter.cache.syncCachedPage(at: targetPage, autoCrop: autoCrop) != nil {
            initialVisiblePageReady = true
            Task { await chapter.cache.updateWindow(around: targetPage, autoCrop: autoCrop) }
            return
        }
        initialVisiblePageReady = false
        let crop = autoCrop
        initialVisiblePageGateTask = Task { @MainActor in
            _ = await UpstreamRunner.withHardTimeout(seconds: 2.5, fallback: false) {
                _ = await chapter.cache.decodedPage(at: targetPage, autoCrop: crop)
                return true
            }
            guard !Task.isCancelled, chapterStreamGeneration == gen else { return }
            initialVisiblePageReady = true
            await chapter.cache.updateWindow(around: targetPage, autoCrop: crop)
        }
    }

    private func downloadRemoteComicArchiveIfNeeded(rawStream: String) async -> String? {
        guard let initialURL = MediaLocator.url(for: rawStream) else { return nil }
        if initialURL.isFileURL {
            return initialURL.path
        }
        let supportedExts = ["cbz", "zip", "pdf", "cbr", "cb7", "cbt", "rar", "7z", "tar"]
        let lowerExt = initialURL.pathExtension.lowercased()
        let isArchiveOrPDF = supportedExts.contains(lowerExt)
        let isDrive = DrivePublicResolver.isGoogleDriveDownloadURL(initialURL)
        let isDeferredCloud = CloudDriveResolver.isDeferredCloudURL(initialURL)
        guard isArchiveOrPDF || isDrive || isDeferredCloud else { return nil }

        let fallbackExt = isArchiveOrPDF ? lowerExt : "cbz"
        let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = cachesDir.appendingPathComponent("MeineMangaArchives", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        for candidateExt in (isArchiveOrPDF ? [lowerExt] : ["pdf", "cbz", "cbr", "cb7", "cbt", "rar", "7z", "tar"]) {
            let existing = dir.appendingPathComponent("\(StableHash.sha256Hex(of: rawStream)).\(candidateExt)")
            if let attrs = try? FileManager.default.attributesOfItem(atPath: existing.path),
               let sz = attrs[.size] as? Int64, sz > 512 {
                return existing.path
            }
        }

        var fetchURL = initialURL
        if isDeferredCloud {
            let resolvedDeferred = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(initialURL)
            guard resolvedDeferred.errorMessage == nil else { return nil }
            fetchURL = resolvedDeferred.url
        }
        if DrivePublicResolver.isGoogleDriveDownloadURL(fetchURL) {
            let resolved = await DrivePublicResolver.resolveDirectPlayableURL(for: fetchURL)
            guard resolved.errorMessage == nil else { return nil }
            fetchURL = resolved.url
        }

        let useSignedInDrive = await DrivePublicResolver.shouldUseSignedInSession(for: fetchURL)
        let activeSession = useSignedInDrive ? GoogleDriveAuthSession.shared.dataSession : MeineNetwork.apiSession

        var req = URLRequest(url: fetchURL)
        req.timeoutInterval = 35
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        }
        guard var (data, resp) = try? await activeSession.data(for: req),
              var http = resp as? HTTPURLResponse else {
            return nil
        }
        if isDeferredCloud && (http.statusCode == 401 || http.statusCode == 403 || http.statusCode == 410) {
            let refreshed = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(initialURL, forceRefresh: true)
            if refreshed.errorMessage == nil {
                var retryReq = URLRequest(url: refreshed.url)
                retryReq.timeoutInterval = 35
                CloudHTTPAuthRegistry.shared.apply(to: &retryReq)
                if retryReq.value(forHTTPHeaderField: "User-Agent") == nil {
                    retryReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                }
                if let (retryData, retryResp) = try? await MeineNetwork.apiSession.data(for: retryReq),
                   let retryHTTP = retryResp as? HTTPURLResponse {
                    data = retryData
                    http = retryHTTP
                }
            }
        }
        guard (200..<300).contains(http.statusCode),
              data.count > 256 else {
            return nil
        }

        let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        if ct.contains("text/html") { return nil }
        let isPDF = ct.contains("pdf") || data.prefix(4) == Data("%PDF".utf8)
        let isRAR = ct.contains("rar") || ct.contains("cbr") || data.prefix(6) == Data([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07])
        let is7z = ct.contains("7z") || ct.contains("cb7") || data.prefix(6) == Data([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C])
        let isTAR = ct.contains("tar") || ct.contains("cbt")
            || (data.count >= 262 && data.subdata(in: (data.startIndex + 257)..<(data.startIndex + 262)) == Data("ustar".utf8))
        let isZIP = ct.contains("zip") || ct.contains("cbz") || data.prefix(2) == Data([0x50, 0x4B])
        let finalExt: String
        if isPDF {
            finalExt = "pdf"
        } else if isRAR {
            finalExt = "cbr"
        } else if is7z {
            finalExt = "cb7"
        } else if isTAR {
            finalExt = "cbt"
        } else if isZIP {
            finalExt = "cbz"
        } else {
            finalExt = fallbackExt
        }
        let dest = dir.appendingPathComponent("\(StableHash.sha256Hex(of: rawStream)).\(finalExt)")
        do {
            try data.write(to: dest, options: .atomic)
            return dest.path
        } catch {
            return nil
        }
    }

    private func loadChapterModel(at index: Int, forceRefresh: Bool = false) async -> LoadedMangaChapter {
        var target = seriesChapters[index]
        // Prefer offline downloaded `.cbz` archive if available!
        if target.localArchivePath == nil,
           let offlineURL = app.downloads.localMediaURL(sourceID: sourceID, itemID: target.id) {
            target.localArchivePath = offlineURL.path
        }
        if target.localArchivePath == nil,
           LazyZIPArchiveEngine.isLazyZIPURL(target.streamURL),
           let rawZip = target.streamURL,
           let extractedArchive = try? await LazyZIPArchiveEngine.resolveEntryIfNeeded(urlString: rawZip) {
            target.localArchivePath = extractedArchive.path
        }
        if target.localArchivePath == nil,
           target.pageURLs.isEmpty,
           let rawStream = target.streamURL, !rawStream.isEmpty,
           let remoteArchivePath = await downloadRemoteComicArchiveIfNeeded(rawStream: rawStream) {
            target.localArchivePath = remoteArchivePath
            if seriesChapters.indices.contains(index) {
                seriesChapters[index] = target
            }
        }
        var loadErrorReason: String? = nil
        if (forceRefresh || target.pageURLs.isEmpty) && target.localArchivePath == nil && target.detailURL != nil {
            if forceRefresh, let detail = target.detailURL {
                await MangaChapterPageCache.shared.invalidate(detail)
                target.pageURLs = []
            }
            MangaChapterPageResolver.clearDiagnostic()
            let chapSnapshot = target
            let srcSnapshot = app.source(byID: sourceID)
            let doRefresh = forceRefresh
            let resolvedPages = await UpstreamRunner.withHardTimeout(seconds: 18.0, fallback: []) {
                await MangaChapterPageResolver.resolvePages(
                    for: chapSnapshot,
                    source: srcSnapshot,
                    forceRefresh: doRefresh
                )
            }
            if !resolvedPages.isEmpty {
                target.pageURLs = resolvedPages
                if seriesChapters.indices.contains(index) {
                    seriesChapters[index] = target
                }
            } else {
                loadErrorReason = MangaChapterPageResolver.takeLastDiagnostic()
            }
        }
        let cache = MangaRingBufferCache()
        let fallbackViewport = max(UIScreen.main.bounds.width, 430)
        let pixelW = Int(max(viewportWidth, fallbackViewport) * max(displayScale, 2.0))
        let count = await cache.configure(
            archivePath: target.localArchivePath,
            pageURLs: target.pageURLs,
            screenPixelWidth: pixelW,
            prefetchAhead: app.mangaReaderDefaults.preloadPagesAhead
        )
        return LoadedMangaChapter(
            chapterIndex: index,
            item: target,
            cache: cache,
            resolvedPageCount: count,
            loadErrorReason: loadErrorReason
        )
    }

    private func reloadActiveChapter(forceRefresh: Bool = true) async {
        guard seriesChapters.indices.contains(activeChapterIndex) else { return }
        if forceRefresh, let d = seriesChapters[activeChapterIndex].detailURL {
            await MangaChapterPageCache.shared.invalidate(d)
        }
        if forceRefresh {
            for u in seriesChapters[activeChapterIndex].pageURLs {
                let (clean, _) = CuuTruyenDRMDescrambler.splitURLAndDRM(u)
                MangaPageDiskCache.remove(for: clean)
                MangaPageDiskCache.remove(for: clean + "#unscrambled")
            }
        }
        if seriesChapters[activeChapterIndex].detailURL != nil {
            seriesChapters[activeChapterIndex].pageURLs = []
        }
        await switchToChapter(activeChapterIndex, startAtLastPage: false, forceRefresh: forceRefresh)
    }

    private func reloadActiveChapterAfterWebView() async {
        await MangaChapterPageCache.shared.clearAll()
        await reloadActiveChapter(forceRefresh: true)
    }

    private func resolveEffectiveMangaAIConfig(base: AIGatewayConfig) -> AIGatewayConfig {
        if preferLocalOnDeviceAI || base.provider == .localOnDevice {
            return AIGatewayConfig(
                provider: .localOnDevice,
                baseURL: ProviderKind.localOnDevice.defaultBaseURL,
                model: ProviderKind.localOnDevice.defaultModel,
                apiKey: "",
                deepLApiKey: base.deepLApiKey,
                ttsVoiceID: base.ttsVoiceID,
                useBearerAuth: false,
                appendV1Suffix: false
            )
        }
        return base
    }

    private var effectiveMangaAIConfig: AIGatewayConfig {
        resolveEffectiveMangaAIConfig(base: app.aiConfig)
    }

    private func triggerLookaheadTranslation(in chapter: LoadedMangaChapter, nextPageIndex: Int) {
        guard nextPageIndex >= 0, nextPageIndex < chapter.pageCount else { return }
        lookaheadTask?.cancel()
        let cache = chapter.cache
        let title = chapter.item.seriesTitle ?? chapter.item.title
        let lang = resolvedTargetLanguage
        let backend = translateBackend
        let speed = ocrSpeed
        let srcLang = app.mangaTranslationSettings.sourceLanguage
        let isRTL = mode == .singleHorizontalRTL
        let appModel = app
        let forceLocalAI = preferLocalOnDeviceAI
        let crop = autoCrop
        let ctx = activeMangaContext
        let colabURL = app.mangaTranslationSettings.colabOCRServerURL
        let maskStyle = app.mangaTranslationSettings.maskStyle
        let maskPadPx = app.mangaTranslationSettings.maskBorderPaddingPx
        let pageCount = chapter.pageCount
        let fontHints: [(id: String, role: String, name: String)] = app.customFonts
            .filter { $0.supportsVietnamese }
            .prefix(12)
            .map { (id: $0.postScriptName, role: ($0.suggestedRole ?? .dialogue).rawValue, name: $0.displayName) }

        lookaheadTask = Task(priority: .userInitiated) {
            let rawAICfg = await appModel.ensureFreshActiveAIConfig()
            let freshAICfg: AIGatewayConfig = forceLocalAI
                ? AIGatewayConfig(
                    provider: .localOnDevice,
                    baseURL: ProviderKind.localOnDevice.defaultBaseURL,
                    model: ProviderKind.localOnDevice.defaultModel,
                    apiKey: "",
                    deepLApiKey: rawAICfg.deepLApiKey,
                    ttsVoiceID: rawAICfg.ttsVoiceID,
                    useBearerAuth: false,
                    appendV1Suffix: false
                )
                : rawAICfg
            guard !Task.isCancelled else { return }
            await Task.detached(priority: .userInitiated) {
                let targets = (0..<3).map { nextPageIndex + $0 }.filter { $0 >= 0 && $0 < pageCount }
                guard !targets.isEmpty else { return }
                var batchPages: [(index: Int, pageKey: String, page: DecodedMangaPage)] = []
                batchPages.reserveCapacity(targets.count)
                await withTaskGroup(of: (Int, String, DecodedMangaPage)?.self) { group in
                    for targetIdx in targets {
                        group.addTask {
                            guard !Task.isCancelled else { return nil }
                            guard let nextPage = await cache.decodedPage(at: targetIdx, autoCrop: crop) else { return nil }
                            guard !Task.isCancelled else { return nil }
                            let key = await cache.pageCacheKey(at: targetIdx)
                            return (targetIdx, key, nextPage)
                        }
                    }
                    for await entry in group {
                        if let entry { batchPages.append(entry) }
                    }
                }
                batchPages.sort { $0.index < $1.index }
                guard !Task.isCancelled, !batchPages.isEmpty else { return }
                _ = await MangaBubbleTranslationEngine.shared.translateDecodedPagesTurboBatch(
                    pages: batchPages,
                    startIndex: nextPageIndex,
                    seriesTitle: title,
                    targetLanguage: lang,
                    backend: backend,
                    ocrSpeed: speed,
                    sourceLanguage: srcLang,
                    autoCrop: crop,
                    isRTLPage: isRTL,
                    storyContext: ctx,
                    customFontHints: fontHints,
                    aiConfig: freshAICfg,
                    colabOCRServerURL: colabURL,
                    maskStyle: maskStyle,
                    maskBorderPaddingPx: maskPadPx,
                    onProgress: { _ in }
                )
            }.value
        }
    }

    private func startTurboChapterTranslation() {
        guard let chap = activeChapter else { return }
        enqueueMangaChaptersInHub(
            chapters: [(activeChapterIndex, chap.item)],
            sendToBackgroundHUD: false
        )
    }

    private func enqueueMangaChaptersInHub(
        chapters: [(index: Int, item: CatalogItem)],
        sendToBackgroundHUD: Bool
    ) {
        guard !chapters.isEmpty else { return }
        let appModel = app
        let seriesTitle = activeItem.seriesTitle ?? activeItem.title
        let fontHints: [MangaFontHintDTO] = app.customFonts
            .filter { $0.supportsVietnamese }
            .prefix(12)
            .map { MangaFontHintDTO(id: $0.postScriptName, role: ($0.suggestedRole ?? .dialogue).rawValue, name: $0.displayName) }

        let specs = chapters.map { entry in
            MangaTranslationChapterSpec(
                chapterIndex: entry.index,
                item: entry.item,
                seriesTitle: entry.item.seriesTitle ?? seriesTitle
            )
        }

        let firstMatchesActive = activeChapter?.item.id == specs.first?.item.id
        let liveCache = firstMatchesActive ? activeChapter?.cache : nil
        let initialPages = firstMatchesActive ? (activeChapter?.pageCount ?? 0) : (specs.first?.item.pageURLs.count ?? 0)
        let startPage = firstMatchesActive ? pageIndex : 0

        translationHub.registerGatewayConfigProvider { [weak appModel] in
            appModel?.aiConfig ?? .empty
        }
        translationHub.registerAsyncAIConfigProvider { [weak appModel] in
            await appModel?.ensureFreshActiveAIConfig() ?? .empty
        }
        translationHub.registerSourceProvider { [weak appModel] sid in
            appModel?.source(byID: sid)
        }

        _ = translationHub.enqueueMangaChapters(
            sourceID: sourceID,
            seriesTitle: seriesTitle,
            chapters: specs,
            initialPageCount: initialPages,
            startPageIndex: startPage,
            targetLanguage: resolvedTargetLanguage,
            backend: translateBackend,
            ocrSpeed: ocrSpeed,
            sourceLanguage: app.mangaTranslationSettings.sourceLanguage,
            autoCrop: autoCrop,
            isRTLPage: mode == .singleHorizontalRTL,
            preferLocalOnDeviceAI: preferLocalOnDeviceAI,
            storyContext: activeMangaContext,
            customFontHints: fontHints,
            colabOCRServerURL: app.mangaTranslationSettings.colabOCRServerURL,
            maskStyle: app.mangaTranslationSettings.maskStyle,
            maskBorderPaddingPx: app.mangaTranslationSettings.maskBorderPaddingPx,
            liveFirstChapterCache: liveCache
        )

        if sendToBackgroundHUD {
            if specs.count == 1 {
                app.showHUD("Đang dịch nền cả chương trong Ổ dịch thuật")
            } else {
                app.showHUD("Đang dịch nền \(specs.count) chương trong Ổ dịch thuật")
            }
        }
    }

    private func appendNextChapterIfNeeded() async {
        guard !appendingNextChapter,
              let last = loadedChapters.last else { return }
        let nextIdx = last.chapterIndex + 1
        guard seriesChapters.indices.contains(nextIdx),
              !loadedChapters.contains(where: { $0.chapterIndex == nextIdx }) else { return }

        appendingNextChapter = true
        let gen = chapterStreamGeneration
        defer {
            if chapterStreamGeneration == gen {
                appendingNextChapter = false
            }
        }

        let nextChap = await loadChapterModel(at: nextIdx)
        guard chapterStreamGeneration == gen,
              loadedChapters.last?.chapterIndex == nextIdx - 1,
              !loadedChapters.contains(where: { $0.chapterIndex == nextIdx }) else {
            await nextChap.cache.clearDecodedImages()
            return
        }
        loadedChapters.append(nextChap)
        await nextChap.cache.updateWindow(around: 0, autoCrop: autoCrop)
    }

    private func jumpToMangaBookmark(_ bookmark: ReaderBookmark) {
        let targetPage = max(0, bookmark.pageIndex)
        if activeItem.id == bookmark.chapterID {
            jumpToPage(targetPage)
            app.showHUD("Đã nhảy tới Trang \(targetPage + 1)")
            return
        }
        if let targetChapIdx = seriesChapters.firstIndex(where: { $0.id == bookmark.chapterID }) {
            Task {
                await switchToChapter(targetChapIdx, startAtLastPage: false, targetPageIndex: targetPage)
            }
        } else {
            jumpToPage(targetPage)
            app.showHUD("Đã nhảy tới Trang \(targetPage + 1)")
        }
    }

    private func switchToChapter(
        _ targetIndex: Int,
        startAtLastPage: Bool,
        forceRefresh: Bool = false,
        targetPageIndex: Int? = nil
    ) async {
        guard seriesChapters.indices.contains(targetIndex) else { return }
        persist()
        lookaheadTask?.cancel()
        lookaheadTask = nil
        chapterStreamGeneration &+= 1
        let gen = chapterStreamGeneration
        suppressWebtoonAppearUntil = Date().addingTimeInterval(0.45)
        isLoadingChapter = true
        defer {
            if chapterStreamGeneration == gen {
                isLoadingChapter = false
            }
        }

        for chap in loadedChapters {
            await chap.cache.clearDecodedImages()
        }

        let targetChap = await loadChapterModel(at: targetIndex, forceRefresh: forceRefresh)
        guard chapterStreamGeneration == gen else {
            await targetChap.cache.clearDecodedImages()
            return
        }
        activeChapterIndex = targetIndex
        loadedChapters = [targetChap]
        let startPage: Int
        if let requestedPage = targetPageIndex {
            startPage = min(max(requestedPage, 0), max(0, targetChap.pageCount - 1))
        } else {
            startPage = startAtLastPage ? max(0, targetChap.pageCount - 1) : 0
        }
        pageIndex = startPage
        scrollBox.offset = 0
        scrollBox.anchorAtChromeShow = 0
        refreshCachedContextDigest()
        armInitialVisiblePageGate(for: targetChap, startPage: startPage, generation: gen)
        if mode == .webtoon && targetChap.pageCount > 0 {
            let jumpID = MangaChapterPageID(chapterID: targetChap.item.id, pageIndex: startPage)
            if startPage > 0 {
                suppressWebtoonAppearUntil = Date().addingTimeInterval(0.65)
            }
            webtoonJumpID = jumpID
            if startPage > 0 {
                Task {
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    guard chapterStreamGeneration == gen else { return }
                    webtoonJumpID = jumpID
                }
            }
        }
        if let requestedPage = targetPageIndex {
            app.showHUD("\(targetChap.item.title) · Trang \(requestedPage + 1)")
        } else {
            app.showHUD(targetChap.item.title)
        }
    }

    private func evictDistantChapters(around currentIdx: Int) {
        for chap in loadedChapters where abs(chap.chapterIndex - currentIdx) > 1 {
            Task { await chap.cache.clearDecodedImages() }
        }
    }

    private func restore(for chap: LoadedMangaChapter) {
        let ref = app.mediaRef(sourceID: sourceID, item: chap.item)
        guard let snapshot = app.progress(for: ref) else { return }
        switch snapshot.payload {
        case .mangaPaged(let page, _):
            let clamped = min(max(page, 0), max(chap.pageCount - 1, 0))
            pageIndex = clamped
            if mode == .webtoon && clamped > 0 {
                suppressWebtoonAppearUntil = Date().addingTimeInterval(0.65)
                let targetID = MangaChapterPageID(chapterID: chap.item.id, pageIndex: clamped)
                Task {
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    webtoonJumpID = targetID
                }
            }
        case .mangaWebtoon(let yOffset):
            mode = .webtoon
            scrollBox.offset = CGFloat(yOffset)
            scrollBox.anchorAtChromeShow = CGFloat(yOffset)
            Task {
                try? await Task.sleep(nanoseconds: 120_000_000)
                requestedScrollY = CGFloat(yOffset)
            }
        default:
            break
        }
    }

    private func periodicAutosave() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            persist()
        }
    }

    private func runAutoScrollLoop() async {
        // Webtoon mode is driven directly by VSync `MeineContinuousAutoScrollBridge` (CADisplayLink on UIScrollView)
        // with zero 30Hz `@State` body invalidations and zero 16pt integer bucket deadlock.
        guard mode != .webtoon else { return }
        while (autoscroll || fastScrollActive) && mode != .webtoon && !Task.isCancelled {
            let secPerPage = min(max(pagedFlipSeconds, 2.0), 25.0)
            try? await Task.sleep(nanoseconds: UInt64(secPerPage * 1_000_000_000))
            guard !Task.isCancelled, (autoscroll || fastScrollActive), mode != .webtoon else { return }
            if activeModal == nil && !showChapterPopover && !isScrubbing {
                step(forward: true, width: viewportWidth)
            }
        }
    }

    private func runCountdownTimer() async {
        while autoscroll, stopMinutes != nil, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            remainingSeconds = max(0, remainingSeconds - 1)
            if remainingSeconds == 0 {
                autoscroll = false
                stopMinutes = nil
                app.showHUD("Đã dừng tự động cuộn theo hẹn giờ")
                return
            }
        }
    }

    private func persist() {
        let targetItem = activeItem
        let payload: ProgressPayload = (mode == .webtoon && loadedChapters.count <= 1)
            ? .mangaWebtoon(yOffset: Double(scrollBox.offset))
            : .mangaPaged(page: pageIndex, total: pageCount)
        app.saveProgress(ProgressSnapshot(ref: app.mediaRef(sourceID: sourceID, item: targetItem), updatedAt: Date(), payload: payload))
    }
}

// MARK: - GPU Metal Filters Applied Strictly to Page Artwork

private struct MangaMetalFilterModifier: ViewModifier {
    var smartInvert: Bool
    var enhance: Bool

    func body(content: Content) -> some View {
        content
            .modifier(OptionalSmartInvert(enabled: smartInvert))
            .modifier(OptionalSharpen(enabled: enhance))
    }
}

private struct OptionalSmartInvert: ViewModifier {
    var enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            if #available(iOS 17.0, *) {
                content.colorEffect(ShaderLibrary.meineSmartInvert(.float(1.0)))
            } else {
                content.colorInvert()
            }
        } else {
            content
        }
    }
}

private struct OptionalSharpen: ViewModifier {
    var enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            if #available(iOS 17.0, *) {
                content.layerEffect(ShaderLibrary.meineEnhanceSharpen(.float(1.25)), maxSampleOffset: CGSize(width: 1, height: 1))
            } else {
                content.contrast(1.08)
            }
        } else {
            content
        }
    }
}

// MARK: - Async Ring-Buffer Page View with Tap-to-Retry & On-Device OCR Color-Matched Bubble Overlay

@MainActor
private final class MangaPageTracker: ObservableObject {
    @Published var pageIndex: Int = 0
}

private struct MangaMinimalPageBadge: View {
    var tracker: MangaPageTracker
    var mode: ReadingMode
    var pageCount: Int
    var hasNextChapter: Bool
    var seriesChapterCount: Int
    var activeChapterIndex: Int
    var accentColor: Color
    var accentInkColor: Color
    var darkAccentColor: Color
    var safeTrailing: CGFloat
    var safeBottom: CGFloat
    var onNextChapter: () -> Void

    var body: some View {
        let currentIdx = tracker.pageIndex
        VStack {
            Spacer()
            HStack(spacing: 8) {
                Spacer()
                if mode != .webtoon && currentIdx >= max(pageCount - 1, 0) && hasNextChapter {
                    Button(action: onNextChapter) {
                        HStack(spacing: 5) {
                            Text("Chương tiếp")
                                .font(.caption2.weight(.bold))
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(accentInkColor)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(accentColor.opacity(0.95), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 6) {
                    if seriesChapterCount > 1 {
                        Text("Ch.\(activeChapterIndex + 1)")
                            .foregroundStyle(darkAccentColor)
                        Text("·")
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    Text("\(min(currentIdx + 1, pageCount)) / \(pageCount)")
                        .foregroundStyle(.white.opacity(0.94))
                }
                .font(.caption2.monospacedDigit().weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .meinePlayerGlassCapsule(tone: .pill)
                .allowsHitTesting(false)
            }
            .padding(.trailing, max(safeTrailing, 14) + 6)
            .padding(.bottom, max(safeBottom, 12) + 6)
        }
    }
}

private struct MangaPageBookmarkButton: View {
    var tracker: MangaPageTracker
    var workKey: String
    var workTitle: String
    var chapterID: String
    var chapterTitle: String
    var pageCount: Int
    var activeCyan: Color
    var onOpenBookmarks: () -> Void
    var onFeedback: (String) -> Void

    var body: some View {
        let store = ReaderAnnotationsStore.shared
        let currentPage = min(max(tracker.pageIndex, 0), max(pageCount - 1, 0))
        let isBookmarked = store.isPageBookmarked(
            workKey: workKey,
            chapterID: chapterID,
            pageIndex: currentPage,
            paragraphIndex: 0
        )
        IconButton(
            systemName: isBookmarked ? "bookmark.fill" : "bookmark.badge.plus",
            tooltip: isBookmarked
                ? "Bỏ dấu trang Trang \(currentPage + 1) (Nhấn giữ để mở danh sách)"
                : "Đánh dấu Trang \(currentPage + 1) (Nhấn giữ để mở danh sách)",
            isActive: isBookmarked,
            hierarchical: false,
            activeColor: activeCyan,
            foregroundColor: .white,
            onLongPress: {
                onOpenBookmarks()
            }
        ) {
            let added = store.togglePageBookmark(
                workKey: workKey,
                workTitle: workTitle,
                chapterID: chapterID,
                chapterTitle: chapterTitle,
                pageIndex: currentPage,
                paragraphIndex: 0,
                previewText: "Trang \(currentPage + 1)/\(max(pageCount, 1)) · \(chapterTitle)",
                label: "Trang \(currentPage + 1)"
            )
            if added {
                HapticTap.success()
                onFeedback("Đã đánh dấu Trang \(currentPage + 1)")
            } else {
                HapticTap.light()
                onFeedback("Đã bỏ dấu trang Trang \(currentPage + 1)")
            }
        }
    }
}

private struct MangaBookmarksListButton: View {
    var workKey: String
    var activeCyan: Color
    var action: () -> Void

    var body: some View {
        let count = ReaderAnnotationsStore.shared.bookmarks(for: workKey).count
        IconButton(
            systemName: count > 0 ? "bookmark.circle.fill" : "bookmark.circle",
            tooltip: "Dấu trang theo trang (\(count))",
            isActive: count > 0,
            hierarchical: false,
            activeColor: activeCyan,
            foregroundColor: .white,
            action: action
        )
        .overlay(alignment: .topTrailing) {
            if count > 0 {
                Text(count > 99 ? "99+" : "\(count)")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.black)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1.5)
                    .background(activeCyan, in: Capsule())
                    .offset(x: -2, y: 4)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct MangaChromePageSubtitle: View {
    var tracker: MangaPageTracker
    var scrubPreview: Int?
    var seriesChapterCount: Int
    var activeChapterIndex: Int
    var pageCount: Int

    var body: some View {
        let shownPage = scrubPreview ?? min(tracker.pageIndex, max(pageCount - 1, 0))
        Text(
            seriesChapterCount > 1
                ? "Ch. \(activeChapterIndex + 1)/\(seriesChapterCount) · Trang \(min(shownPage + 1, pageCount))/\(pageCount)"
                : "Trang \(min(shownPage + 1, pageCount)) / \(pageCount)"
        )
        .font(.caption2.monospacedDigit().weight(.semibold))
        .foregroundStyle(Color.white.opacity(0.82))
    }
}

private struct MangaChromePageSlider: View {
    var tracker: MangaPageTracker
    @Binding var pageScrubPreview: Int?
    @Binding var isScrubbing: Bool
    var pageCount: Int
    var activeCyan: Color
    var onJumpToPage: (Int) -> Void

    var body: some View {
        let shownPage = pageScrubPreview ?? min(tracker.pageIndex, max(pageCount - 1, 0))
        HStack(spacing: 6) {
            Text("\(min(shownPage + 1, pageCount))")
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundStyle(.white)
                .frame(minWidth: 24, alignment: .leading)

            Slider(
                value: Binding(
                    get: { Double(shownPage) },
                    set: { val in
                        let idx = Int(val.rounded())
                        if isScrubbing {
                            if idx != pageScrubPreview {
                                pageScrubPreview = idx
                            }
                        } else {
                            pageScrubPreview = nil
                            if idx != tracker.pageIndex {
                                HapticTap.selection()
                                onJumpToPage(idx)
                            }
                        }
                    }
                ),
                in: 0...Double(max(pageCount - 1, 1)),
                step: 1,
                onEditingChanged: { editing in
                    isScrubbing = editing
                    if editing {
                        pageScrubPreview = min(tracker.pageIndex, max(pageCount - 1, 0))
                    } else if let target = pageScrubPreview {
                        HapticTap.selection()
                        onJumpToPage(target)
                        pageScrubPreview = nil
                    }
                }
            )
            .tint(activeCyan)
            .disabled(pageCount <= 1)
            .accessibilityLabel("Thanh chuyển nhanh trang truyện")

            Text("\(pageCount)")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(Color.white.opacity(0.74))
                .frame(minWidth: 24, alignment: .trailing)
        }
    }
}

private struct MangaCachedPageView: View {
    var chapterID: String
    var seriesTitle: String
    var cache: MangaRingBufferCache
    var index: Int
    var autoCrop: Bool
    var smartInvert: Bool
    var enhance: Bool
    var width: CGFloat
    var height: CGFloat?
    var translateEnabled: Bool
    var translateBackend: MangaTranslateBackend
    var ocrSpeed: MangaOCRSpeed
    var targetLanguage: MangaTargetLanguage
    var translationSettings: MangaTranslationSettings
    var customFonts: [CustomFontRecord]
    var isRTLPage: Bool
    var peekOriginal: Bool
    var translateRevision: Int
    var storyContext: StoryAIContext
    var contextDigest: String
    var aiConfig: AIGatewayConfig
    var onTranslateError: (String) -> Void
    var refreshAIConfig: (@MainActor @Sendable () async -> AIGatewayConfig)? = nil
    var onLongPressBubble: ((TranslatedBubble) -> Void)? = nil

    @EnvironmentObject private var app: AppModel
    @AppStorage(MangaOCREngineMode.userDefaultsKey) private var ocrEngineModeRaw: String = MangaOCREngineMode.autoHybrid.rawValue
    @State private var decodedPage: DecodedMangaPage?
    @State private var aspectHint: CGFloat = 1.42
    @State private var failed = false
    @State private var retryNonce = 0
    @State private var bubbles: [TranslatedBubble] = []
    @State private var isTranslating = false
    @State private var cachedPageKey: String = ""
    @State private var lastTranslatedRevision: Int = -1
    @State private var lastTranslatedBackend: MangaTranslateBackend? = nil
    @State private var lastTranslatedLang: String = ""
    @State private var lastTranslatedPageKey: String = ""

    private func buildTranslateTaskID(modelID: String, hasDisplayedPage: Bool) -> String {
        guard translateEnabled else { return "off" }
        let parts: [String] = [
            chapterID,
            String(index),
            String(autoCrop),
            translateBackend.rawValue,
            targetLanguage.code,
            ocrSpeed.rawValue,
            ocrEngineModeRaw,
            translationSettings.sourceLanguage.rawValue,
            modelID,
            String(translateRevision),
            String(hasDisplayedPage)
        ]
        return parts.joined(separator: "-")
    }

    var body: some View {
        let displayedPage = decodedPage ?? (retryNonce == 0 ? cache.syncCachedPage(at: index, autoCrop: autoCrop) : nil)
        let effectiveAspect = cache.syncCachedAspectRatio(at: index) ?? aspectHint
        let modelID = (translateEnabled && translateBackend == .aiGateway) ? aiConfig.model : ""
        let loadTaskID = [chapterID, String(index), String(autoCrop), String(retryNonce)].joined(separator: "-")
        let translateTaskID = buildTranslateTaskID(modelID: modelID, hasDisplayedPage: displayedPage != nil)

        pageVisualContent(displayedPage: displayedPage, effectiveAspect: effectiveAspect)
            .compatOnChange(of: autoCrop) { _, _ in
                bubbles = []
            }
            .onDisappear {
                // Release SwiftUI-retained tile bitmaps off-screen while preserving exact aspectHint so scroll offset stays rock-solid.
                decodedPage = nil
            }
            .task(id: loadTaskID) {
                await runPageLoadTask()
            }
            .task(id: translateTaskID) {
                await runTranslateTask(displayedPage: displayedPage, modelID: modelID)
            }
    }

    @ViewBuilder
    private func pageVisualContent(displayedPage: DecodedMangaPage?, effectiveAspect: CGFloat) -> some View {
        if let displayedPage {
            renderedTiledPageView(displayedPage)
        } else if failed {
            failedPagePlaceholder(effectiveAspect: effectiveAspect)
        } else {
            ProgressView()
                .frame(width: width, height: height ?? (width * effectiveAspect))
        }
    }

    private func renderedTiledPageView(_ displayedPage: DecodedMangaPage) -> some View {
        let pxW = CGFloat(max(1, displayedPage.pixelWidth))
        let pxH = CGFloat(max(1, displayedPage.pixelHeight))
        let ptPerPx: CGFloat = {
            if let maxH = height, maxH > 1 {
                return min(width / pxW, maxH / pxH)
            }
            return width / pxW
        }()
        let renderW = (height != nil) ? (pxW * ptPerPx) : width
        let renderH = pxH * ptPerPx
        let outerH = height ?? renderH

        return ZStack {
            VStack(spacing: 0) {
                ForEach(Array(displayedPage.tiles.enumerated()), id: \.offset) { tileIdx, tileImg in
                    let tilePixelH = displayedPage.tilePixelHeights.indices.contains(tileIdx)
                        ? displayedPage.tilePixelHeights[tileIdx]
                        : Int((tileImg.size.height * tileImg.scale).rounded())
                    Image(uiImage: tileImg)
                        .resizable()
                        .interpolation(.high)
                        .modifier(MangaMetalFilterModifier(smartInvert: smartInvert, enhance: enhance))
                        .frame(width: renderW, height: CGFloat(max(1, tilePixelH)) * ptPerPx)
                }
            }
            .frame(width: renderW, height: renderH)
            .overlay {
                if translateEnabled && !bubbles.isEmpty {
                    MangaBubbleOverlayView(
                        bubbles: bubbles,
                        peekOriginal: peekOriginal,
                        smartInvert: smartInvert,
                        settings: translationSettings,
                        customFonts: customFonts,
                        pageImage: displayedPage.singleImage,
                        decodedPage: displayedPage,
                        pageKey: cachedPageKey,
                        onLongPressBubble: onLongPressBubble
                    )
                }
            }

            if translateEnabled && isTranslating && bubbles.isEmpty {
                translatingStatusBadge
            }
        }
        .frame(width: width, height: outerH)
    }

    private var translatingStatusBadge: some View {
        VStack {
            HStack {
                Spacer()
                HStack(spacing: 5) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white)
                    Text("Đang dịch…")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .meinePlayerGlassCapsule(tone: .pill)
                .padding(10)
            }
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private func failedPagePlaceholder(effectiveAspect: CGFloat) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.badge.exclamationmark")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("Không tải được trang \(index + 1)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                HapticTap.light()
                retryNonce &+= 1
            } label: {
                Label("Thử lại", systemImage: "arrow.clockwise")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(Color.accentColor.opacity(0.18), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(width: width, height: height ?? (width * effectiveAspect))
    }

    private func runPageLoadTask() async {
        failed = false
        if retryNonce == 0, let syncHit = cache.syncCachedPage(at: index, autoCrop: autoCrop) {
            decodedPage = syncHit
            if syncHit.pixelWidth > 0 {
                aspectHint = syncHit.aspectRatio
            }
            return
        }
        if let cachedAspect = await cache.cachedAspectRatio(at: index), cachedAspect > 0.2 {
            aspectHint = cachedAspect
        }
        let page = await cache.decodedPage(at: index, autoCrop: autoCrop, forceReload: retryNonce > 0)
        guard !Task.isCancelled else { return }
        decodedPage = page
        if let page, page.pixelWidth > 0 {
            aspectHint = page.aspectRatio
        } else {
            failed = true
        }
    }

    private func runTranslateTask(displayedPage: DecodedMangaPage?, modelID: String) async {
        guard translateEnabled, let page = displayedPage else {
            if !translateEnabled { bubbles = [] }
            isTranslating = false
            return
        }
        let pageKey = await cache.pageCacheKey(at: index)
        self.cachedPageKey = pageKey
        let srcLang = translationSettings.sourceLanguage

        // Resolve effective AI config BEFORE cache lookup so modelID is 100% consistent across cache reads & writes
        let effectiveAIConfig: AIGatewayConfig
        if translateBackend == .aiGateway, let refreshAIConfig {
            effectiveAIConfig = await refreshAIConfig()
        } else {
            effectiveAIConfig = aiConfig
        }
        let resolvedModelID = (translateBackend == .aiGateway) ? effectiveAIConfig.model : modelID

        if let hit = await MangaBubbleTranslationEngine.shared.cachedBubbles(
            pageKey: pageKey,
            targetLang: targetLanguage.code,
            backend: translateBackend,
            ocrSpeed: ocrSpeed,
            sourceLanguage: srcLang,
            autoCrop: autoCrop,
            modelID: resolvedModelID,
            storyContext: storyContext
        ) {
            bubbles = hit
            isTranslating = false
            return
        }
        // If this exact page already has rendered translations (e.g., background story-context enrichment
        // changed contextDigest mid-chapter), keep them intact without flashing "Đang dịch…" again!
        if !bubbles.isEmpty && lastTranslatedRevision == translateRevision
            && lastTranslatedBackend == translateBackend
            && lastTranslatedLang == targetLanguage.code
            && lastTranslatedPageKey == pageKey {
            isTranslating = false
            return
        }

        isTranslating = true
        defer { isTranslating = false }
        let fontHints: [(id: String, role: String, name: String)] = customFonts
            .filter { $0.supportsVietnamese }
            .prefix(12)
            .map { (id: $0.postScriptName, role: ($0.suggestedRole ?? .dialogue).rawValue, name: $0.displayName) }
        do {
            let translated = try await MangaBubbleTranslationEngine.shared.translatePage(
                image: page.singleImage,
                decodedPage: page,
                pageKey: pageKey,
                seriesTitle: seriesTitle,
                targetLanguage: targetLanguage,
                backend: translateBackend,
                ocrSpeed: ocrSpeed,
                sourceLanguage: srcLang,
                autoCrop: autoCrop,
                isRTLPage: isRTLPage,
                storyContext: storyContext,
                customFontHints: fontHints,
                aiConfig: effectiveAIConfig,
                colabOCRServerURL: translationSettings.colabOCRServerURL,
                maskStyle: translationSettings.maskStyle,
                maskBorderPaddingPx: translationSettings.maskBorderPaddingPx
            )
            guard !Task.isCancelled else { return }
            bubbles = translated
            lastTranslatedRevision = translateRevision
            lastTranslatedBackend = translateBackend
            lastTranslatedLang = targetLanguage.code
            lastTranslatedPageKey = pageKey
            isTranslating = false
            if translateBackend == .aiGateway,
               translationSettings.autoStoryContextMemory,
               translated.count >= 3 {
                let storyKey = storyContext.storyID
                let sTitle = seriesTitle
                let chapTag = "\(chapterID)#p\(index + 1)"
                let origLines = translated.filter { $0.role != .sfx }.map(\.originalText)
                let transLines = translated.filter { $0.role != .sfx }.map(\.translatedText)
                let appRef = app
                let cfgCopy = effectiveAIConfig
                Task.detached(priority: .utility) {
                    let latestCtx = await MainActor.run { appRef.context(for: storyKey) }
                    if let enriched = await StoryContextMemoryEngine.shared.scanAndUpdate(
                        storyID: storyKey,
                        seriesTitle: sTitle,
                        chapterLabel: chapTag,
                        originalExcerpts: origLines,
                        translatedExcerpts: transLines,
                        existingContext: latestCtx,
                        aiConfig: cfgCopy,
                        isManga: true
                    ) {
                        await MainActor.run {
                            appRef.updateContext(enriched)
                        }
                    }
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            isTranslating = false
            onTranslateError("Dịch trang \(index + 1): \(error.localizedDescription)")
        }
    }
}

// MARK: - Accurate Tap Zone Visual Preview

private struct TapZonePreviewCard: View {
    var preset: TapZonePreset
    var accent: Color
    var accentInk: Color
    var primary: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(primary)
                switch preset {
                case .leftRight:
                    HStack(spacing: 2) {
                        zoneCell("Trước", color: primary, ink: Color.primary).frame(width: w * 0.35)
                        zoneCell("Menu", color: Color.gray.opacity(0.22), ink: Color.primary).frame(width: w * 0.30)
                        zoneCell("Tiếp", color: accent, ink: accentInk).frame(width: w * 0.35)
                    }
                case .outerEdges:
                    HStack(spacing: 2) {
                        zoneCell("Trước", color: primary, ink: Color.primary).frame(width: w * 0.20)
                        zoneCell("Menu", color: Color.gray.opacity(0.22), ink: Color.primary).frame(width: w * 0.60)
                        zoneCell("Tiếp", color: accent, ink: accentInk).frame(width: w * 0.20)
                    }
                case .kindle:
                    HStack(spacing: 2) {
                        zoneCell("Trước", color: primary, ink: Color.primary).frame(width: w * 0.20)
                        VStack(spacing: 2) {
                            zoneCell("Menu", color: Color.gray.opacity(0.24), ink: Color.primary).frame(height: h * 0.22)
                            zoneCell("Tiếp", color: accent, ink: accentInk)
                        }
                    }
                case .lShape:
                    VStack(spacing: 2) {
                        HStack(spacing: 2) {
                            zoneCell("Trước", color: primary, ink: Color.primary).frame(width: w * 0.30)
                            zoneCell("Menu", color: Color.gray.opacity(0.22), ink: Color.primary).frame(width: w * 0.40)
                            zoneCell("Tiếp", color: accent, ink: accentInk).frame(width: w * 0.30)
                        }
                        .frame(height: h * 0.75)
                        zoneCell("Tiếp", color: accent, ink: accentInk)
                            .frame(height: h * 0.25)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func zoneCell(_ title: String, color: Color, ink: Color) -> some View {
        ZStack {
            Rectangle().fill(color)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ink)
        }
    }
}

// MARK: - Authored Sample Illustrated Manga Page

private struct MangaSynthPage: View {
    var index: Int
    var total: Int
    var crop: Bool

    var body: some View {
        let paper = MangaPageSynth.ink(for: index)
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(rect), with: .color(Color(red: paper.red, green: paper.green, blue: paper.blue)))

            let margin = crop ? size.width * 0.025 : size.width * 0.085
            let gutter: CGFloat = 10
            let inner = rect.insetBy(dx: margin, dy: margin * 1.15)
            let topH = inner.height * 0.44
            let topPanel = CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: topH)
            let leftBot = CGRect(x: inner.minX, y: topPanel.maxY + gutter, width: inner.width * 0.48 - gutter / 2, height: inner.height - topH - gutter)
            let rightBot = CGRect(x: leftBot.maxX + gutter, y: topPanel.maxY + gutter, width: inner.width * 0.52 - gutter / 2, height: inner.height - topH - gutter)

            context.fill(Path(roundedRect: topPanel, cornerRadius: 4), with: .color(Color(red: 0.56, green: 0.79, blue: 0.90).opacity(0.45)))
            let face = CGRect(x: leftBot.midX - 30, y: leftBot.midY - 38, width: 60, height: 72)
            context.fill(Path(ellipseIn: face), with: .color(Color(red: 0.93, green: 0.75, blue: 0.64)))

            for frame in [topPanel, leftBot, rightBot] {
                context.stroke(Path(roundedRect: frame, cornerRadius: 4), with: .color(Color(white: 0.12)), lineWidth: 2.0)
            }

            var rain = Path()
            for i in 0..<14 {
                let x = topPanel.minX + topPanel.width * CGFloat(i + 1) / 15.0
                rain.move(to: CGPoint(x: x, y: topPanel.minY + 12))
                rain.addLine(to: CGPoint(x: x - 18, y: topPanel.maxY - 12))
            }
            context.stroke(rain, with: .color(Color(white: 0.18).opacity(0.32)), lineWidth: 1)

            let bubble = CGRect(x: rightBot.minX + 14, y: rightBot.minY + 18, width: rightBot.width - 28, height: 64)
            context.fill(Path(ellipseIn: bubble), with: .color(.white))
            context.stroke(Path(ellipseIn: bubble), with: .color(Color(white: 0.12)), lineWidth: 1.5)
        }
        .overlay(alignment: .bottomTrailing) {
            Text("\(index + 1)")
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(Color(white: 0.22))
                .padding(10)
                .accessibilityHidden(true)
        }
        .accessibilityLabel("Trang truyện \(index + 1) trên \(total)")
    }
}

// MARK: - Non-Observed Scroll Offset Box (Zero 120Hz SwiftUI Re-renders)

@MainActor
private final class MangaScrollOffsetBox {
    var offset: CGFloat = 0
    var anchorAtChromeShow: CGFloat = 0
    var chromeGraceUntil: Date = .distantPast
}

// MARK: - Comic Font Role Studio Sheet (17 Bundled + Unlimited User .ttf/.otf/.zip)

struct MangaFontRoleStudioSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showFontPicker = false
    @State private var importMessage: String?

    private var allFonts: [CustomFontRecord] {
        CustomFontManager.allMangaSelectableFonts(userFonts: app.customFonts)
    }

    private func activeSourceFont(for sig: MangaSourceFontSignature) -> CustomFontRecord? {
        if let mapped = app.mangaTranslationSettings.assignedFontPSName(forSourceSignature: sig.rawValue),
           let hit = allFonts.first(where: { $0.postScriptName == mapped }) {
            return hit
        }
        return CustomFontManager.defaultFont(forSourceSignature: sig)
            ?? CustomFontManager.defaultBundledComicFont(for: sig.fallbackRole)
    }

    private func samplePhrase(for role: MangaFontRole) -> String {
        switch role {
        case .dialogue: return "Cậu đã sẵn sàng đi chưa? Đừng quay lại nhé!"
        case .shout: return "CHẠY NGAY ĐI!! NGUY HIỂM ĐẤY!"
        case .thought: return "Không thể nào… sao mình lại quên mất chuyện đó?"
        case .narration: return "Đêm hôm ấy, tuyết rơi phủ kín cả con phố cũ."
        case .horror: return "Đừng nhìn ra sau lưng… nó đang ở ngay đây…"
        case .cute: return "Oa~ dễ thương quá đi mất! Cho tớ xem với~"
        case .system: return "[HỆ THỐNG] Cấp độ tăng +1 · Mở khóa kỹ năng mới"
        case .sfx: return "ẦM!! XOẸT!! VÙ!!"
        }
    }

    private func activeFont(for role: MangaFontRole) -> CustomFontRecord? {
        if let mapped = app.mangaTranslationSettings.roleFontMap[role.rawValue], !mapped.isEmpty {
            if let hit = allFonts.first(where: { $0.postScriptName == mapped }) {
                return hit
            }
        }
        return CustomFontManager.defaultBundledComicFont(for: role)
    }

    var body: some View {
        CompatNavigationStack {
            List {
                Section {
                    Toggle(
                        "Tự nhận diện & ghi nhớ theo font gốc",
                        isOn: Binding(
                            get: { app.mangaTranslationSettings.autoSelectRoleFonts },
                            set: {
                                app.mangaTranslationSettings.autoSelectRoleFonts = $0
                                app.persistSoon()
                            }
                        )
                    )
                    .tint(app.theme.filledAccentColor)

                    if !app.mangaTranslationSettings.autoSelectRoleFonts {
                        let currentSingle = allFonts.first(where: { $0.postScriptName == app.mangaTranslationSettings.singleOverrideFontPSName })
                            ?? CustomFontManager.defaultBundledComicFont(for: .dialogue)
                        HStack {
                            Text("Font cố định cho tất cả ô thoại")
                                .font(.subheadline)
                            Spacer()
                            Menu {
                                Button("Mặc định (Pulp Fiction)") {
                                    app.mangaTranslationSettings.singleOverrideFontPSName = nil
                                    app.persistSoon()
                                }
                                ForEach(allFonts) { fontRec in
                                    Button(fontRec.displayName) {
                                        app.mangaTranslationSettings.singleOverrideFontPSName = fontRec.postScriptName
                                        app.persistSoon()
                                    }
                                }
                            } label: {
                                Text(currentSingle?.displayName ?? "Mặc định")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                        }
                    }

                    Button {
                        HapticTap.light()
                        showFontPicker = true
                    } label: {
                        Label("Thêm font truyện (.ttf, .otf, .zip)", systemImage: "square.and.arrow.down.on.square")
                            .font(.subheadline.weight(.semibold))
                    }

                    if let importMessage {
                        Text(importMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Tự động chọn & Nhập font")
                } footer: {
                    Text("Hỗ trợ .ttf, .otf, .zip.")
                }

                Section {
                    ForEach(MangaSourceFontSignature.allCases) { sig in
                        let current = activeSourceFont(for: sig)
                        let isCustomMapped = app.mangaTranslationSettings.assignedFontPSName(forSourceSignature: sig.rawValue) != nil
                        HStack(spacing: 8) {
                            Image(systemName: sig.symbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isCustomMapped ? app.theme.filledAccentColor : .secondary)
                                .frame(width: 22)
                            Text(sig.label)
                                .font(.subheadline)
                                .lineLimit(1)
                            Spacer()
                            Menu {
                                Button {
                                    app.mangaTranslationSettings.setAssignedFontPSName(nil, forSourceSignature: sig.rawValue)
                                    app.persistSoon()
                                } label: {
                                    Label("Mặc định", systemImage: "arrow.counterclockwise")
                                }
                                ForEach(allFonts) { fontRec in
                                    Button {
                                        app.mangaTranslationSettings.setAssignedFontPSName(fontRec.postScriptName, forSourceSignature: sig.rawValue)
                                        app.persistSoon()
                                    } label: {
                                        if current?.postScriptName == fontRec.postScriptName {
                                            Label(fontRec.displayName, systemImage: "checkmark")
                                        } else {
                                            Text(fontRec.displayName)
                                        }
                                    }
                                }
                            } label: {
                                Text(current?.displayName ?? "Mặc định")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .lineLimit(1)
                            }
                        }
                    }
                    if !app.mangaTranslationSettings.sourceFontMap.isEmpty {
                        Button("Đặt lại toàn bộ ghi nhớ font gốc", role: .destructive) {
                            app.mangaTranslationSettings.sourceFontMap.removeAll()
                            app.persistSoon()
                        }
                        .font(.caption.weight(.semibold))
                    }
                } header: {
                    Text("Ghi nhớ theo font gốc nhận diện")
                }

                Section("Phân bổ font theo 8 loại lời thoại") {
                    ForEach(MangaFontRole.allCases) { role in
                        let current = activeFont(for: role)
                        let roleFonts = allFonts.filter { ($0.suggestedRole ?? .dialogue) == role }
                        let otherFonts = allFonts.filter { ($0.suggestedRole ?? .dialogue) != role }

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: role.symbol)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .frame(width: 22)
                                Text(role.label)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Menu {
                                    Button {
                                        app.mangaTranslationSettings.roleFontMap.removeValue(forKey: role.rawValue)
                                        app.persistSoon()
                                    } label: {
                                        Label("Mặc định của vai trò", systemImage: "arrow.counterclockwise")
                                    }
                                    if !roleFonts.isEmpty {
                                        Section("Gợi ý cho \(role.label)") {
                                            ForEach(roleFonts) { font in
                                                Button {
                                                    app.mangaTranslationSettings.roleFontMap[role.rawValue] = font.postScriptName
                                                    app.persistSoon()
                                                } label: {
                                                    if current?.postScriptName == font.postScriptName {
                                                        Label(font.displayName, systemImage: "checkmark")
                                                    } else {
                                                        Text(font.displayName)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    if !otherFonts.isEmpty {
                                        Section("Tất cả font khác") {
                                            ForEach(otherFonts) { font in
                                                Button {
                                                    app.mangaTranslationSettings.roleFontMap[role.rawValue] = font.postScriptName
                                                    app.persistSoon()
                                                } label: {
                                                    if current?.postScriptName == font.postScriptName {
                                                        Label(font.displayName, systemImage: "checkmark")
                                                    } else {
                                                        Text(font.displayName)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(current?.displayName ?? "Hệ thống")
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.caption2)
                                    }
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(app.theme.chipUnselectedFill, in: Capsule())
                                }
                            }

                            Text(samplePhrase(for: role))
                                .font(
                                    CustomFontManager.fixedComicFont(
                                        postScriptName: current?.postScriptName,
                                        size: role == .sfx ? 18 : 15,
                                        emphasis: role == .shout ? .boldUppercase : (role == .thought ? .italic : .normal),
                                        role: role
                                    )
                                )
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.primary.opacity(0.05))
                                )
                        }
                        .padding(.vertical, 4)
                    }
                }

                if !app.customFonts.isEmpty {
                    Section("Font người dùng đã thêm (\(app.customFonts.count))") {
                        ForEach(app.customFonts) { font in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(font.displayName)
                                        .font(CustomFontManager.fixedComicFont(postScriptName: font.postScriptName, size: 15, role: font.suggestedRole ?? .dialogue))
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        if let role = font.suggestedRole {
                                            Text(role.label)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(app.theme.filledAccentColor)
                                        }
                                        Text(font.supportsVietnamese ? "Việt hóa \(Int(font.vietnameseCoverage * 100))%" : "Thiếu dấu TV (\(Int(font.vietnameseCoverage * 100))%)")
                                            .font(.caption2)
                                            .foregroundStyle(font.supportsVietnamese ? .green : .orange)
                                    }
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    HapticTap.light()
                                    app.deleteCustomFont(font)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.subheadline)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }

                Section {
                    Button("Khôi phục phân bổ font mặc định", role: .destructive) {
                        HapticTap.selection()
                        app.mangaTranslationSettings.roleFontMap.removeAll()
                        app.persistSoon()
                    }
                }
            }
            .navigationTitle("Font dịch truyện")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Xong") { dismiss() }
                        .compatFontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showFontPicker) {
                MultiDocumentPicker(contentTypes: [.font, .zip, .data, .item], asCopy: true) { urls in
                    showFontPicker = false
                    guard !urls.isEmpty else { return }
                    Task {
                        let added = await app.importCustomFonts(from: urls)
                        importMessage = added > 0
                            ? "Đã nhập thành công \(added) font truyện tranh mới."
                            : "Không tìm thấy file .ttf/.otf hợp lệ hoặc font đã tồn tại."
                    }
                }
            }
        }
    }
}

// MARK: - Orientation Controller

private struct MangaOrientationHost: UIViewControllerRepresentable {
    var lock: MangaOrientationLock

    func makeUIViewController(context: Context) -> MangaOrientationController {
        let controller = MangaOrientationController()
        controller.lock = lock
        return controller
    }

    func updateUIViewController(_ controller: MangaOrientationController, context: Context) {
        guard controller.lock != lock else { return }
        controller.lock = lock
        controller.applyLock()
    }
}

private final class MangaOrientationController: UIViewController {
    var lock: MangaOrientationLock = .sensor

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        switch lock {
        case .portrait: return .portrait
        case .landscape: return .landscape
        case .sensor: return .all
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        applyLock()
    }

    func applyLock() {
        if #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
        } else {
            UIViewController.attemptRotationToDeviceOrientation()
        }
        guard let scene = view.window?.windowScene else { return }
        let mask: UIInterfaceOrientationMask
        switch lock {
        case .portrait: mask = .portrait
        case .landscape: mask = .landscapeRight
        case .sensor: mask = .all
        }
        scene.compatRequestOrientation(mask)
    }
}

// MARK: - Per-Series Manga Context, Character Glossary (Bảng tên) & Fix Rules (Bảng sửa lỗi)

struct MangaGlossaryContextSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    let storyKey: String
    let seriesTitle: String
    var onSaveAndRetranslate: () -> Void

    @State private var draft = StoryAIContext.empty(storyID: "")
    @State private var didLoad = false

    // Single character glossary entry fields
    @State private var newOrigName = ""
    @State private var newTransName = ""
    @State private var newPronounHint = ""
    @State private var bulkImportText = ""
    @State private var showBulkImport = false

    // Character fix / negative rule fields
    @State private var wrongTerm = ""
    @State private var rightTerm = ""
    @State private var freeNegativeRule = ""

    private let mangaTonePresets: [(title: String, genre: String, pronoun: String)] = [
        ("Shonen / Hành động", "Manga hành động kịch tính, câu thoại gọn, dứt khoát, giàu năng lượng.", "Bạn bè gọi cậu-tớ hoặc mày-tao thân thiết; kẻ thù gọi ngươi-ta; đàn anh gọi anh/tiền bối."),
        ("Manhwa Hệ thống", "Manhwa hiện đại + hệ thống RPG, giữ nguyên thuật ngữ kỹ năng, hạng thợ săn, thông báo ngắn gọn.", "Đồng đội dùng anh/em/cậu/tôi tự nhiên; khung hệ thống dùng văn phong máy móc ngắn gọn."),
        ("Tu tiên / Cổ trang", "Manhua tiên hiệp/kiếm hiệp, dùng từ Hán-Việt chuẩn, khí phách nhưng dễ đọc.", "Bậc trên-dưới dùng ta-ngươi / tại hạ-các hạ / sư huynh-sư muội / tiền bối-vãn bối."),
        ("Học đường / Rom-Com", "Đời thường học đường tự nhiên, trẻ trung, biểu cảm hài hước hoặc ngọt ngào.", "Học sinh cùng lớp dùng cậu-tớ hoặc tên riêng; người lớn dùng cháu/em - anh/chị/thầy/cô.")
    ]

    var body: some View {
        CompatNavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(seriesTitle)
                            .font(.subheadline.weight(.bold))
                        Text("Lưu riêng cho từng bộ truyện.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(mangaTonePresets, id: \.title) { preset in
                                Button {
                                    HapticTap.selection()
                                    draft.genrePrompt = preset.genre
                                    if draft.pronounRules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        draft.pronounRules = preset.pronoun
                                    }
                                } label: {
                                    Text(preset.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 7)
                                        .background(app.theme.filledAccentColor.opacity(0.13), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } header: {
                    Text("Bộ truyện & Văn phong nhanh")
                }

                Section {
                    CompatMultilineTextField("Tóm tắt bối cảnh (VD: Thế giới hầm ngục, main là thợ săn hạng E…)", text: $draft.storySynopsis)
                        .compatLineLimit(2...5)
                    CompatMultilineTextField("Thể loại / Giọng dịch (VD: Hài hước, sắc bén, thoại gọn)", text: $draft.genrePrompt)
                        .compatLineLimit(1...3)
                    CompatMultilineTextField("Quy tắc xưng hô chung (VD: Jinwoo gọi Cha Hae-In là cô/anh…)", text: $draft.pronounRules)
                        .compatLineLimit(2...4)
                } header: {
                    Text("Bối cảnh & Xưng hô chung")
                }

                Section {
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            TextField("Tên gốc (VD: ソン・ジヌ / Gojo)", text: $newOrigName)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Image(systemName: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("Tên dịch chuẩn", text: $newTransName)
                        }
                        HStack(spacing: 8) {
                            TextField("Xưng hô / Vai vế (tuỳ chọn, VD: nam, gọi 'tôi/cậu')", text: $newPronounHint)
                                .font(.caption)
                            Button {
                                addGlossaryEntry()
                            } label: {
                                Label("Thêm", systemImage: "plus.circle.fill")
                                    .font(.caption.weight(.bold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(app.theme.filledAccentColor)
                            .disabled(newOrigName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || newTransName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(.vertical, 2)

                    DisclosureGroup("Nhập nhanh nhiều tên (mỗi dòng: Gốc = Dịch | Xưng hô)", isExpanded: $showBulkImport) {
                        VStack(alignment: .leading, spacing: 8) {
                            TextEditor(text: $bulkImportText)
                                .frame(minHeight: 84)
                                .font(.caption.monospaced())
                            Button("Nhập danh sách vào Bảng tên") {
                                importBulkGlossary()
                            }
                            .font(.caption.weight(.bold))
                            .disabled(bulkImportText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }

                    if draft.glossaryEntries.isEmpty {
                        Text("Chưa có nhân vật hoặc thuật ngữ nào.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(draft.glossaryEntries) { entry in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(entry.original)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.secondary)
                                        Image(systemName: "arrow.right")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                        Text(entry.translated)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                    }
                                    if !entry.pronoun.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        Text(entry.pronoun)
                                            .font(.caption2)
                                            .foregroundStyle(app.theme.filledAccentColor)
                                    }
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    draft.glossaryEntries.removeAll { $0.id == entry.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                } header: {
                    Text("Bảng tên nhân vật & Thuật ngữ (\(draft.glossaryEntries.count))")
                }

                Section {
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            TextField("Từ hay dịch sai (VD: Cố Du)", text: $wrongTerm)
                            Image(systemName: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("Sửa thành (VD: Gojo)", text: $rightTerm)
                        }
                        HStack {
                            Text("Tự động sửa cho cả AI và Google Dịch")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                addReplacementFixRule()
                            } label: {
                                Label("Thêm sửa lỗi", systemImage: "wrench.and.screwdriver.fill")
                                    .font(.caption.weight(.bold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(app.theme.filledAccentColor)
                            .disabled(wrongTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || rightTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(.vertical, 2)

                    HStack(spacing: 8) {
                        TextField("Hoặc ghi quy tắc cấm AI (VD: Không gọi sư phụ là ông chủ)", text: $freeNegativeRule)
                            .font(.caption)
                        Button("Thêm") {
                            addFreeNegativeRule()
                        }
                        .font(.caption.weight(.bold))
                        .disabled(freeNegativeRule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if draft.negative.isEmpty {
                        Text("Chưa có quy tắc sửa lỗi nhân vật nào.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(draft.negative.enumerated()), id: \.offset) { idx, rule in
                            HStack(spacing: 8) {
                                Image(systemName: rule.contains("=>") ? "wand.and.stars" : "nosign")
                                    .font(.caption)
                                    .foregroundStyle(rule.contains("=>") ? app.theme.filledAccentColor : .orange)
                                Text(rule)
                                    .font(.subheadline)
                                Spacer()
                                Button(role: .destructive) {
                                    if draft.negative.indices.contains(idx) {
                                        draft.negative.remove(at: idx)
                                    }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                } header: {
                    Text("Bảng sửa lỗi nhân vật & Quy tắc cấm (\(draft.negative.count))")
                }

                Section {
                    Button {
                        HapticTap.medium()
                        saveDraft()
                        dismiss()
                        onSaveAndRetranslate()
                    } label: {
                        HStack {
                            Spacer()
                            Label("Lưu & Dịch lại trang này", systemImage: "sparkles")
                                .font(.subheadline.weight(.bold))
                            Spacer()
                        }
                    }
                    .foregroundStyle(app.theme.filledAccentColor)
                }
            }
            .navigationTitle("Bảng tên & Sửa lỗi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        HapticTap.selection()
                        saveDraft()
                        dismiss()
                    }
                    .compatFontWeight(.semibold)
                }
            }
            .onAppear {
                guard !didLoad else { return }
                didLoad = true
                draft = app.context(for: storyKey)
            }
        }
    }

    private func addGlossaryEntry() {
        let orig = newOrigName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trans = newTransName.trimmingCharacters(in: .whitespacesAndNewlines)
        let hint = newPronounHint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !orig.isEmpty, !trans.isEmpty else { return }
        HapticTap.selection()
        if let idx = draft.glossaryEntries.firstIndex(where: { $0.original.caseInsensitiveCompare(orig) == .orderedSame }) {
            draft.glossaryEntries[idx].translated = trans
            draft.glossaryEntries[idx].pronoun = hint
        } else {
            draft.glossaryEntries.insert(GlossaryEntry(original: orig, translated: trans, pronoun: hint), at: 0)
        }
        newOrigName = ""
        newTransName = ""
        newPronounHint = ""
    }

    private func importBulkGlossary() {
        let lines = bulkImportText.components(separatedBy: .newlines)
        var added = 0
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.components(separatedBy: "|")
            let pairPart = parts[0]
            let hint = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            var orig = ""
            var trans = ""
            for sep in ["=>", "->", "=", ":"] {
                if let r = pairPart.range(of: sep) {
                    orig = pairPart[..<r.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                    trans = pairPart[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                    break
                }
            }
            guard !orig.isEmpty, !trans.isEmpty else { continue }
            if let idx = draft.glossaryEntries.firstIndex(where: { $0.original.caseInsensitiveCompare(orig) == .orderedSame }) {
                draft.glossaryEntries[idx].translated = trans
                if !hint.isEmpty { draft.glossaryEntries[idx].pronoun = hint }
            } else {
                draft.glossaryEntries.append(GlossaryEntry(original: orig, translated: trans, pronoun: hint))
            }
            added += 1
        }
        if added > 0 {
            HapticTap.selection()
            bulkImportText = ""
            showBulkImport = false
        }
    }

    private func addReplacementFixRule() {
        let w = wrongTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = rightTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, !r.isEmpty else { return }
        HapticTap.selection()
        let rule = "\(w) => \(r)"
        if !draft.negative.contains(rule) {
            draft.negative.insert(rule, at: 0)
        }
        wrongTerm = ""
        rightTerm = ""
    }

    private func addFreeNegativeRule() {
        let rule = freeNegativeRule.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rule.isEmpty else { return }
        HapticTap.selection()
        if !draft.negative.contains(rule) {
            draft.negative.insert(rule, at: 0)
        }
        freeNegativeRule = ""
    }

    private func saveDraft() {
        var cleaned = draft
        cleaned.storyID = storyKey
        app.updateContext(cleaned)
        app.persistSoon()
    }
}

