import BackgroundTasks
import SwiftUI
import UIKit

private final class BGTaskCompletionOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false
    private let task: BGProcessingTask

    init(_ task: BGProcessingTask) {
        self.task = task
    }

    func complete(success: Bool) {
        lock.lock()
        let shouldFinish = !completed
        completed = true
        lock.unlock()
        if shouldFinish {
            task.setTaskCompleted(success: success)
        }
    }
}

@main
struct MeineApp: App {
    @State private var app = AppModel()

    init() {
        BackgroundTranslateScheduler.registerIfNeeded { task in
            let once = BGTaskCompletionOnce(task)
            let work = Task {
                let handler = await MainActor.run { BackgroundTranslateScheduler.resumeHandler }
                let ok = await (handler?() ?? true)
                once.complete(success: ok)
            }
            task.expirationHandler = {
                work.cancel()
                once.complete(success: false)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(app)
                .preferredColorScheme(app.theme.ink == .light ? .dark : .light)
                .tint(app.theme.filledAccentColor)
                .onAppear { app.loadPersisted() }
        }
    }
}

// MARK: - Root 4-Tab Native iOS Shell

struct RootTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab = 0

    var body: some View {
        @Bindable var app = app
        TabView(selection: $tab) {
            HomeView()
                .tabItem {
                    Image(systemName: "square.grid.2x2")
                        .accessibilityLabel("Trang chủ nguồn")
                }
                .tag(0)
            VaultView()
                .tabItem {
                    Image(systemName: "books.vertical")
                        .accessibilityLabel("Thư viện riêng")
                }
                .tag(1)
            RecentsView()
                .tabItem {
                    Image(systemName: "play.circle")
                        .accessibilityLabel("Tiến trình")
                }
                .tag(2)
            SettingsRootView()
                .tabItem {
                    Image(systemName: "gearshape")
                        .accessibilityLabel("Cài đặt")
                }
                .tag(3)
        }
        .overlay(alignment: .top) { topBanners }
        .task(id: app.audioEngine.playing && !app.isAudioPlayerVisible) {
            guard app.audioEngine.playing && !app.isAudioPlayerVisible else { return }
            while !Task.isCancelled && app.audioEngine.playing && !app.isAudioPlayerVisible {
                app.tickBackgroundAudio(now: Date())
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { detectClipboard() }
            if phase == .background || phase == .inactive { app.persistSoon() }
        }
        .fullScreenCover(isPresented: $app.presentMiniPlayer) {
            if let sid = app.activeAudioSourceID, let track = app.activeAudioItem {
                NavigationStack {
                    AudioPlayerView(sourceID: sid, item: track)
                }
            }
        }
        .alert("Nạp nguồn từ Clipboard?", isPresented: clipboardPresented) {
            Button("Nạp ngay") {
                if let pending = app.pendingClipboard { app.importManifest(pending) }
                app.pendingClipboard = nil
            }
            Button("Bỏ qua", role: .cancel) { app.pendingClipboard = nil }
        } message: {
            Text(app.pendingClipboard?.name ?? "")
        }
    }

    private var clipboardPresented: Binding<Bool> {
        Binding(get: { app.pendingClipboard != nil }, set: { if !$0 { app.pendingClipboard = nil } })
    }

    @ViewBuilder
    private var topBanners: some View {
        let slide: AnyTransition = reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
        VStack(spacing: 8) {
            if let errorText = app.persistentErrorBanner {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(errorText)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(app.theme.inkColor)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Button {
                        app.persistentErrorBanner = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Đóng thông báo lỗi")
                }
                .padding(.leading, 16)
                .padding(.trailing, 6)
                .padding(.vertical, 8)
                .liquidGlassCard(cornerRadius: 20, border: Color.orange.opacity(0.55))
                .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
                .padding(.horizontal, 16)
                .transition(slide)
            }

            if let status = app.activeBackgroundStatus {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.mini)
                    Text(status)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .liquidGlassCapsule(border: app.theme.hairlineBorderColor)
                .allowsHitTesting(false)
                .transition(slide)
            }

            if let message = app.hudMessage {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(app.theme.inkColor)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)
                    .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
                    .padding(.horizontal, 28)
                    .allowsHitTesting(false)
                    .transition(slide)
            }
        }
        .padding(.top, 8)
    }

    private func detectClipboard() {
        guard let text = UIPasteboard.general.string,
              let manifest = ClipboardSourceDetector.detect(text) else { return }
        if app.sources.contains(where: { $0.id == manifest.id && $0.version == manifest.version }) { return }
        app.pendingClipboard = manifest
    }
}

// MARK: - Safe-Area Inset Now Playing Mini-Bar (Clears iOS 18 & iOS 26 Floating Liquid Glass TabBar)

struct NowPlayingMiniBarSlot: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !app.isInMediaPlayer, !app.presentMiniPlayer,
           let track = app.activeAudioItem,
           (app.audioEngine.playing || app.audioEngine.seconds > 0) {
            HStack(spacing: 12) {
                Button {
                    HapticTap.light()
                    app.presentMiniPlayer = true
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(app.theme.primaryColor.opacity(0.24))
                                .frame(width: 34, height: 34)
                            if app.audioEngine.isBuffering {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(app.theme.filledAccentColor)
                            } else {
                                Image(systemName: app.audioEngine.playing ? "waveform" : "music.note")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(track.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(app.theme.inkColor)
                                .lineLimit(1)
                            Text(app.audioEngine.isBuffering ? "Đang đệm luồng…" : (track.artist ?? track.subtitle))
                                .font(.caption2)
                                .foregroundStyle(app.theme.secondaryInkColor)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mở trình phát nhạc \(track.title)")

                IconButton(
                    systemName: app.audioEngine.playing ? "pause.fill" : "play.fill",
                    tooltip: app.audioEngine.playing ? "Tạm dừng nhạc nền" : "Tiếp tục nhạc nền"
                ) {
                    app.audioEngine.toggle()
                }
                IconButton(systemName: "xmark", tooltip: "Tắt nhạc nền") {
                    app.audioEngine.stop()
                    app.activeAudioItem = nil
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .padding(.vertical, 6)
            .liquidGlassCapsule(border: app.theme.hairlineBorderColor)
            .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - Home Surface (Isolated Per-Source Free Design + Optional Fixed-Template Merged Hub)

private enum HomeSheet: Identifiable {
    case addSource
    case designStudio(SourceManifest)
    case mergedConfig
    case createPlaylist
    case addToPlaylist(SourceID, CatalogItem)
    case theme
    case filter

    var id: String {
        switch self {
        case .addSource: return "addSource"
        case .designStudio(let s): return "design-\(s.id.rawValue)"
        case .mergedConfig: return "mergedConfig"
        case .createPlaylist: return "createPlaylist"
        case .addToPlaylist(let sid, let item): return "pl-\(sid.rawValue)-\(item.id)"
        case .theme: return "theme"
        case .filter: return "filter"
        }
    }
}

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var searchExpanded = false
    @State private var activeSheet: HomeSheet?
    @State private var selectedCategory = "Tất cả"
    @State private var activeFilterTags: Set<String> = []
    @State private var filterTagsOffered: [String] = []
    @State private var mergedKindFilter: MediaKind? = nil
    @State private var refreshingSourceID: SourceID?
    @State private var homePath = NavigationPath()

    private var navTitleText: String {
        if app.isMergedHome {
            return "Gộp nguồn"
        }
        return app.selectedHomeSource?.name ?? "Meine"
    }

    var body: some View {
        NavigationStack(path: $homePath) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    sourceSwitcherStrip
                        .progressiveReveal(index: 0)

                    if searchExpanded {
                        expandedSearchBar
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                    }

                    if !query.isEmpty {
                        searchResults
                    } else if app.isMergedHome {
                        mergedHubBody
                    } else if let activeSource = app.selectedHomeSource {
                        if activeSource.catalog.contains(where: { $0.kind == .music }) {
                            MusicPlaylistShelfView {
                                activeSheet = .createPlaylist
                            }
                            .progressiveReveal(index: 1)
                        }
                        isolatedSourceBody(activeSource)
                            .id(activeSource.id.rawValue)
                    } else {
                        emptyHomeState
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
            .background(MetallicCanvasBackground())
            .safeAreaInset(edge: .bottom) { NowPlayingMiniBarSlot() }
            .navigationTitle(navTitleText)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    IconButton(
                        systemName: searchExpanded ? "xmark" : "magnifyingglass",
                        tooltip: searchExpanded ? "Đóng tìm kiếm" : "Tìm kiếm nhanh",
                        isActive: searchExpanded
                    ) {
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
                            searchExpanded.toggle()
                            if !searchExpanded { query = "" }
                        }
                    }
                    IconButton(systemName: "paintpalette", tooltip: "Ánh Kim & Ma trận 12 màu HSB") {
                        activeSheet = .theme
                    }
                    IconButton(systemName: "plus", tooltip: "Tạo nguồn Local / Hướng dẫn .md / Nạp nguồn") {
                        activeSheet = .addSource
                    }
                }
            }
            .navigationDestination(for: Route.self) { routeDestination($0) }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .addSource:
                    SourceImportSheet()
                case .designStudio(let src):
                    SourceDesignStudioSheet(source: src)
                case .mergedConfig:
                    MergedHubConfigSheet()
                case .createPlaylist:
                    CreateCollectionSheet()
                case .addToPlaylist(let sid, let item):
                    AddToPlaylistSheet(sourceID: sid, item: item)
                case .theme:
                    DrawerChrome { homeThemeDrawer }
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                        .presentationCornerRadius(28)
                        .presentationBackground(.ultraThinMaterial)
                case .filter:
                    DrawerChrome { filterDrawer }
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                        .presentationCornerRadius(28)
                        .presentationBackground(.ultraThinMaterial)
                }
            }
            .task { await app.refreshSourceETags() }
            .task(id: app.selectedHomeSource?.id) {
                if let active = app.selectedHomeSource, active.catalog.contains(where: { $0.kind == .music }) {
                    app.harvestMetadataForSource(active.id)
                }
            }
        }
    }

    // MARK: - Independent Source Switcher vs User-Opted Merged Mode

    private var sourceSwitcherStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(app.visibleSources, id: \.id) { src in
                    let isSelected = !app.isMergedHome && app.selectedHomeSource?.id == src.id
                    let accent = src.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
                    let selectedInk = Color.contrastingInk(forHex: src.design?.accentHex)
                    let sym = src.design?.iconSymbol ?? (src.catalog.first?.symbol ?? "antenna.radiowaves.left.and.right")
                    Button {
                        HapticTap.selection()
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                            app.isMergedHome = false
                            app.activeHomeSourceID = src.id.rawValue
                            selectedCategory = "Tất cả"
                            activeFilterTags.removeAll()
                        }
                        app.persistSoon()
                        if src.catalog.contains(where: { $0.kind == .music }) {
                            app.harvestMetadataForSource(src.id)
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: sym)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isSelected ? selectedInk : accent)
                            Text(src.name)
                                .font(.caption.weight(isSelected ? .semibold : .medium))
                                .lineLimit(1)
                            Text("\(src.catalog.count)")
                                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                                .opacity(isSelected ? 0.85 : 0.60)
                        }
                        .foregroundStyle(isSelected ? selectedInk : app.theme.inkColor)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .background(isSelected ? accent : app.theme.elevatedSurfaceColor, in: Capsule())
                        .overlay(Capsule().strokeBorder(isSelected ? Color.clear : app.theme.hairlineBorderColor, lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mở không gian riêng của nguồn \(src.name)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }

                // Opt-in Merged Hub pill (fixed templates for easy cross-source discovery)
                if app.visibleSources.count >= 2 || app.isMergedHome {
                    let on = app.isMergedHome
                    Button {
                        HapticTap.selection()
                        withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                            app.isMergedHome = true
                        }
                        app.persistSoon()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.caption.weight(.semibold))
                            Text("Gộp nguồn")
                                .font(.caption.weight(on ? .semibold : .medium))
                        }
                        .foregroundStyle(on ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .background(
                            on ? app.theme.filledAccentColor : app.theme.primaryColor.opacity(0.18),
                            in: Capsule()
                        )
                        .overlay(Capsule().strokeBorder(app.theme.filledAccentColor.opacity(on ? 0 : 0.30), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chế độ gộp nhiều nguồn theo template cố định")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Isolated Per-Source Space (Honors Creator's Free Design & Smart Auto-Layout)

    @ViewBuilder
    private func isolatedSourceBody(_ source: SourceManifest) -> some View {
        let accent = source.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
        let preferredLayout = source.design?.defaultLayout ?? "auto"
        let musicItems = source.catalog.filter { $0.kind == .music }
        let isMusicFocused = !musicItems.isEmpty && Double(musicItems.count) / Double(max(source.catalog.count, 1)) >= 0.6

        VStack(alignment: .leading, spacing: 18) {
            if !recentItems(in: [source.id]).isEmpty {
                continueRibbon(items: recentItems(in: [source.id]), accent: accent)
                    .progressiveReveal(index: 0)
            }

            // Creator-owned SDUI layout takes full control when provided and layout is auto/sdui
            if let home = source.home, (preferredLayout == "auto" || preferredLayout == "sdui") {
                HStack(spacing: 10) {
                    Image("MeineLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 26, height: 26)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .shadow(color: accent.opacity(0.22), radius: 6, y: 2)
                    Text(source.name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor.opacity(0.75))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        HapticTap.light()
                        activeSheet = .designStudio(source)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "paintbrush.pointed")
                                .font(.caption2.weight(.semibold))
                            Text("Thiết kế")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                        .background(accent.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tùy biến thiết kế nguồn \(source.name)")
                }
                .progressiveReveal(index: 1)

                SDUIView(
                    node: home,
                    source: source,
                    selectedCategory: $selectedCategory,
                    activeFilterTags: $activeFilterTags,
                    onOpenFilter: { tags in
                        filterTagsOffered = tags
                        activeSheet = .filter
                    }
                )
            } else {
                // Dedicated source cover page with extracted album-art mosaic, artist & duration stats, and ambient Xyris glow
                isolatedSourceHeader(source, accent: accent, musicItems: musicItems)
                    .progressiveReveal(index: 1)

                let filtered = filteredCatalog(in: source)
                if filtered.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "tray")
                            .font(.system(size: 34, weight: .ultraLight))
                            .foregroundStyle(app.theme.secondaryInkColor)
                        Text("Nguồn chưa có mục nào khớp bộ lọc.")
                            .font(.subheadline)
                            .foregroundStyle(app.theme.secondaryInkColor)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else if preferredLayout == "trackList" || (preferredLayout == "auto" && isMusicFocused) {
                    LazyVStack(spacing: 10) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, item in
                            NavigationLink(value: Route.item(source.id.rawValue, item.id)) {
                                TrackRowView(
                                    index: idx + 1,
                                    sourceID: source.id,
                                    item: item,
                                    accent: accent,
                                    sourceNameBadge: nil
                                )
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if item.kind == .music {
                                    Button {
                                        activeSheet = .addToPlaylist(source.id, item)
                                    } label: {
                                        Label("Thêm vào Playlist", systemImage: "text.badge.plus")
                                    }
                                }
                                Button {
                                    app.toggleVault(sourceID: source.id, item: item)
                                } label: {
                                    Label(
                                        app.inVault(sourceID: source.id, item: item) ? "Bỏ khỏi Thư viện" : "Lưu vào Thư viện",
                                        systemImage: app.inVault(sourceID: source.id, item: item) ? "bookmark.slash" : "bookmark"
                                    )
                                }
                            }
                            .catalogReveal(index: idx, aboveFold: 6)
                        }
                    }
                } else if preferredLayout == "editorial" {
                    VStack(alignment: .leading, spacing: 18) {
                        XyrisCardDeck(
                            entries: Array(filtered.prefix(6)).map { (source, $0) },
                            showSourceBadge: false
                        )
                        .progressiveReveal(index: 2)
                        XyrisSectionHeader(
                            indexLabel: "[01]",
                            title: "Toàn bộ danh mục",
                            subtitle: "\(filtered.count) mục trong \(source.name)",
                            accent: accent,
                            ink: app.theme.inkColor,
                            secondaryInk: app.theme.secondaryInkColor
                        )
                        .progressiveReveal(index: 3)
                        sourceMediaGrid(source: source, items: filtered, columns: sizeClass == .regular ? 4 : 2)
                    }
                } else {
                    let baseCols = preferredLayout == "grid3" ? 3 : 2
                    let cols = sizeClass == .regular ? max(baseCols, 4) : baseCols
                    sourceMediaGrid(source: source, items: filtered, columns: cols)
                }
            }
        }
    }

    private func isolatedSourceHeader(_ source: SourceManifest, accent: Color, musicItems: [CatalogItem]) -> some View {
        let lyricTags: Set<String> = ["LRC", "ELRC", "TTML", "YRC", "KRC", "QRC", "LYRIC"]
        let lrcCount = musicItems.filter { item in
            item.lyrics != nil || item.lyricsURL != nil || item.tags.contains { lyricTags.contains($0.uppercased()) }
        }.count
        let totalSeconds = musicItems.compactMap(\.duration).reduce(0, +)
        let durationMinutes = Int((totalSeconds / 60.0).rounded())
        let harvestedCovers: [String] = {
            var seen: Set<String> = []
            var out: [String] = []
            for c in source.catalog.compactMap(\.coverURL) where !c.isEmpty && seen.insert(c).inserted {
                out.append(c)
                if out.count >= 4 { break }
            }
            return out
        }()
        let distinctArtists: [String] = {
            var seen: Set<String> = []
            var out: [String] = []
            for a in musicItems.compactMap(\.artist).map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            where !a.isEmpty && seen.insert(a.lowercased()).inserted {
                out.append(a)
                if out.count >= 4 { break }
            }
            return out
        }()
        let eyebrowText = source.design?.eyebrow
            ?? (musicItems.isEmpty
                ? "\(source.catalog.count) MỤC · NGUỒN RIÊNG"
                : "\(musicItems.count) BÀI HÁT\(lrcCount > 0 ? " · \(lrcCount) CÓ LỜI" : "")\(durationMinutes > 0 ? " · \(durationMinutes) PHÚT" : "")")
        let titleFont: Font = {
            switch source.design?.fontStyle {
            case "cleanSans": return .title3.weight(.bold)
            case "rounded": return .system(.title3, design: .rounded).weight(.bold)
            case "monoTech": return .system(.headline, design: .monospaced).weight(.semibold)
            default: return .system(.title3, design: .serif).weight(.medium)
            }
        }()
        let accentInk = Color.contrastingInk(forHex: source.design?.accentHex)
        let corner = CGFloat(source.design?.cornerRadius ?? 24)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 6) {
                XyrisEyebrowPill(text: eyebrowText, isLive: true, accent: accent)
                Spacer()
                if !source.upstreams.isEmpty {
                    Button {
                        HapticTap.light()
                        refreshingSourceID = source.id
                        Task {
                            await app.rehydrateSource(source.id)
                            refreshingSourceID = nil
                            app.showHUD("Đã làm mới \(source.name)")
                        }
                    } label: {
                        Group {
                            if refreshingSourceID == source.id {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(accent)
                            }
                        }
                        .frame(width: 36, height: 36)
                        .background(accent.opacity(0.14), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Làm mới dữ liệu nguồn")
                }
                Button {
                    HapticTap.light()
                    activeSheet = .designStudio(source)
                } label: {
                    Image(systemName: "paintbrush.pointed")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                        .frame(width: 36, height: 36)
                        .background(accent.opacity(0.14), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tùy biến thiết kế nguồn")
            }

            // Cover Art Mosaic + Harvested Metadata Summary on the Source Cover Page
            HStack(alignment: .center, spacing: 14) {
                sourceCoverMosaic(covers: harvestedCovers, accent: accent, fallbackSymbol: source.design?.iconSymbol ?? (musicItems.isEmpty ? "square.stack.3d.up" : "music.note"))

                VStack(alignment: .leading, spacing: 4) {
                    Text(source.design?.tagline?.isEmpty == false ? (source.design?.tagline ?? source.name) : source.name)
                        .font(titleFont)
                        .foregroundStyle(app.theme.inkColor)
                        .lineLimit(2)

                    if !distinctArtists.isEmpty {
                        Text(distinctArtists.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .lineLimit(1)
                    }

                    let metaLine: String = {
                        var parts: [String] = ["\(source.catalog.count) mục"]
                        if lrcCount > 0 { parts.append("\(lrcCount) có lời") }
                        if durationMinutes > 0 { parts.append("\(durationMinutes) phút") }
                        return parts.joined(separator: " · ")
                    }()
                    Text(metaLine)
                        .font(.system(.caption2, design: .monospaced).weight(.medium))
                        .foregroundStyle(accent)
                }
                Spacer(minLength: 0)
            }

            if let firstSong = musicItems.first {
                HStack(spacing: 8) {
                    Button {
                        HapticTap.light()
                        app.activeAudioShuffle = false
                        homePath.append(Route.item(source.id.rawValue, firstSong.id))
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                            Text("Phát tất cả")
                                .fontWeight(.semibold)
                        }
                        .font(.footnote)
                        .foregroundStyle(accentInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(accent, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        HapticTap.light()
                        app.activeAudioShuffle = true
                        if let pick = musicItems.randomElement() {
                            homePath.append(Route.item(source.id.rawValue, pick.id))
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "shuffle")
                            Text("Ngẫu nhiên")
                                .fontWeight(.semibold)
                        }
                        .font(.footnote)
                        .foregroundStyle(app.theme.inkColor)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .liquidGlassCapsule(border: app.theme.hairlineBorderColor)
                    }
                    .buttonStyle(.plain)

                    Button {
                        HapticTap.medium()
                        app.audioAutomixEnabled = true
                        app.activeAudioShuffle = false
                        app.persistSoon()
                        homePath.append(Route.item(source.id.rawValue, firstSong.id))
                    } label: {
                        Image(systemName: "infinity")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(app.audioAutomixEnabled ? accentInk : accent)
                            .frame(width: 44, height: 44)
                            .background(
                                app.audioAutomixEnabled ? accent : accent.opacity(0.14),
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Phát tất cả với DJ Automix")
                }
            }
        }
        .padding(16)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [accent.opacity(0.20), accent.opacity(0.04), Color.clear],
                            center: .topLeading,
                            startRadius: 10,
                            endRadius: 240
                        )
                    )
            }
        }
        .liquidGlassCard(cornerRadius: corner, border: accent.opacity(0.22))
    }

    @ViewBuilder
    private func sourceCoverMosaic(covers: [String], accent: Color, fallbackSymbol: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [accent.opacity(0.85), accent.opacity(0.45)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if covers.count >= 4 {
                VStack(spacing: 1.5) {
                    HStack(spacing: 1.5) {
                        CachedCoverImage(urlString: covers[0], fallbackSymbol: fallbackSymbol)
                            .frame(width: 31, height: 31).clipped()
                        CachedCoverImage(urlString: covers[1], fallbackSymbol: fallbackSymbol)
                            .frame(width: 31, height: 31).clipped()
                    }
                    HStack(spacing: 1.5) {
                        CachedCoverImage(urlString: covers[2], fallbackSymbol: fallbackSymbol)
                            .frame(width: 31, height: 31).clipped()
                        CachedCoverImage(urlString: covers[3], fallbackSymbol: fallbackSymbol)
                            .frame(width: 31, height: 31).clipped()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else if let first = covers.first {
                CachedCoverImage(urlString: first, fallbackSymbol: fallbackSymbol)
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.title2.weight(.light))
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
        .frame(width: 64, height: 64)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
        )
        .shadow(color: accent.opacity(0.22), radius: 10, y: 4)
    }

    private func sourceMediaGrid(source: SourceManifest, items: [CatalogItem], columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: columns), spacing: 14) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                NavigationLink(value: Route.item(source.id.rawValue, item.id)) {
                    MediaCard(sourceID: source.id, item: item, design: source.design, sourceNameBadge: nil)
                }
                .buttonStyle(.plain)
                .catalogReveal(index: idx, aboveFold: 6)
            }
        }
    }

    // MARK: - Opt-In Merged Hub with 4 Fixed Templates (Easy Cross-Source Search & Discovery)

    @ViewBuilder
    private var mergedHubBody: some View {
        let sources = app.effectiveMergedSources
        let mergedPairs: [(SourceManifest, CatalogItem)] = sources.flatMap { src in
            src.catalog
                .filter { mergedKindFilter == nil || $0.kind == mergedKindFilter }
                .map { (src, $0) }
        }

        VStack(alignment: .leading, spacing: 18) {
            // Fixed Template Switcher Strip + Merge Scope trigger
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    XyrisEyebrowPill(
                        text: "GỘP \(sources.count) NGUỒN · \(mergedPairs.count) MỤC",
                        isLive: true,
                        accent: app.theme.filledAccentColor
                    )
                    Spacer()
                    Button {
                        HapticTap.light()
                        activeSheet = .mergedConfig
                    } label: {
                        Label("Nguồn gộp", systemImage: "checklist")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(minHeight: 44)
                            .background(app.theme.primaryColor.opacity(0.18), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(MergedHomeTemplate.allCases) { tpl in
                            let picked = app.mergedTemplate == tpl
                            Button {
                                HapticTap.selection()
                                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                                    app.mergedTemplate = tpl
                                }
                                app.persistSoon()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: tpl.symbol)
                                        .font(.caption.weight(.semibold))
                                    Text(tpl.title)
                                        .font(.caption.weight(picked ? .semibold : .medium))
                                }
                                .foregroundStyle(picked ? app.theme.filledAccentInkColor : app.theme.inkColor)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .frame(minHeight: 44)
                                .background(picked ? app.theme.filledAccentColor : app.theme.elevatedSurfaceColor, in: Capsule())
                                .overlay(Capsule().strokeBorder(picked ? Color.clear : app.theme.hairlineBorderColor, lineWidth: 0.75))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(picked ? .isSelected : [])
                        }
                    }
                }

                // MediaKind quick filter inside Merged Hub
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        mergedKindPill(nil, "Tất cả")
                        ForEach(MediaKind.allCases) { k in
                            mergedKindPill(k, k.accessibilityName)
                        }
                    }
                }
            }

            switch app.mergedTemplate {
            case .shelf:
                // Template 1: Source Shelves — clear horizontal lanes per source
                ForEach(Array(sources.enumerated()), id: \.element.id) { idx, src in
                    let items = src.catalog.filter { mergedKindFilter == nil || $0.kind == mergedKindFilter }
                    if !items.isEmpty {
                        let accent = src.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .bottom) {
                                XyrisSectionHeader(
                                    indexLabel: String(format: "[%02d]", idx + 1),
                                    title: src.name,
                                    subtitle: "\(items.count) mục",
                                    accent: accent,
                                    ink: app.theme.inkColor,
                                    secondaryInk: app.theme.secondaryInkColor
                                )
                                Spacer()
                                Button("Mở riêng") {
                                    HapticTap.selection()
                                    withAnimation(MeineMotion.quickState) {
                                        app.activeHomeSourceID = src.id.rawValue
                                        app.isMergedHome = false
                                    }
                                    app.persistSoon()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent)
                                .frame(minHeight: 44)
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(items.prefix(20), id: \.id) { item in
                                        NavigationLink(value: Route.item(src.id.rawValue, item.id)) {
                                            MediaCard(sourceID: src.id, item: item, design: nil, sourceNameBadge: nil)
                                                .frame(width: 162)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .catalogReveal(index: idx, aboveFold: 4)
                    }
                }

            case .catalog:
                // Template 2: Compact Fast Index — ideal for scanning hundreds of tracks/books across sources
                LazyVStack(spacing: 9) {
                    ForEach(Array(mergedPairs.enumerated()), id: \.offset) { idx, pair in
                        NavigationLink(value: Route.item(pair.0.id.rawValue, pair.1.id)) {
                            TrackRowView(
                                index: idx + 1,
                                sourceID: pair.0.id,
                                item: pair.1,
                                accent: pair.0.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor,
                                sourceNameBadge: pair.0.name
                            )
                        }
                        .buttonStyle(.plain)
                        .catalogReveal(index: idx, aboveFold: 6)
                    }
                }
                .id("catalog-\(mergedKindFilter?.rawValue ?? "all")")

            case .gallery:
                // Template 3: Unified Visual Grid with source badges
                let cols = sizeClass == .regular ? 4 : 2
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: cols), spacing: 14) {
                    ForEach(Array(mergedPairs.enumerated()), id: \.offset) { idx, pair in
                        NavigationLink(value: Route.item(pair.0.id.rawValue, pair.1.id)) {
                            MediaCard(sourceID: pair.0.id, item: pair.1, design: nil, sourceNameBadge: pair.0.name)
                        }
                        .buttonStyle(.plain)
                        .catalogReveal(index: idx, aboveFold: 6)
                    }
                }
                .id("gallery-\(mergedKindFilter?.rawValue ?? "all")")

            case .editorial:
                // Template 4: Xyris Editorial Showcase (3D Card Deck + grouped MediaKind sections)
                VStack(alignment: .leading, spacing: 20) {
                    if !mergedPairs.isEmpty {
                        XyrisCardDeck(entries: Array(mergedPairs.prefix(8)), showSourceBadge: true)
                            .progressiveReveal(index: 1)
                    }
                    ForEach(Array(MediaKind.allCases.enumerated()), id: \.element.id) { idx, kind in
                        let rows = mergedPairs.filter { $0.1.kind == kind }
                        if !rows.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                XyrisSectionHeader(
                                    indexLabel: String(format: "[%02d]", idx + 1),
                                    title: kind.accessibilityName,
                                    subtitle: "\(rows.count) mục từ các nguồn đã gộp",
                                    accent: app.theme.filledAccentColor,
                                    ink: app.theme.inkColor,
                                    secondaryInk: app.theme.secondaryInkColor
                                )
                                if kind == .music {
                                    LazyVStack(spacing: 8) {
                                        ForEach(Array(rows.prefix(12).enumerated()), id: \.offset) { rIdx, pair in
                                            NavigationLink(value: Route.item(pair.0.id.rawValue, pair.1.id)) {
                                                TrackRowView(
                                                    index: rIdx + 1,
                                                    sourceID: pair.0.id,
                                                    item: pair.1,
                                                    accent: app.theme.filledAccentColor,
                                                    sourceNameBadge: pair.0.name
                                                )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                } else {
                                    let cols = sizeClass == .regular ? 4 : 2
                                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: cols), spacing: 14) {
                                        ForEach(Array(rows.prefix(8).enumerated()), id: \.offset) { _, pair in
                                            NavigationLink(value: Route.item(pair.0.id.rawValue, pair.1.id)) {
                                                MediaCard(sourceID: pair.0.id, item: pair.1, design: nil, sourceNameBadge: pair.0.name)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .catalogReveal(index: idx + 1, aboveFold: 3)
                        }
                    }
                }
                .id("editorial-\(mergedKindFilter?.rawValue ?? "all")")
            }
        }
    }

    private func mergedKindPill(_ kind: MediaKind?, _ title: String) -> some View {
        let on = mergedKindFilter == kind
        return Button {
            HapticTap.selection()
            withAnimation(MeineMotion.quickState) { mergedKindFilter = kind }
        } label: {
            Text(title)
                .font(.caption2.weight(on ? .semibold : .medium))
                .foregroundStyle(on ? app.theme.filledAccentInkColor : app.theme.secondaryInkColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .background(on ? app.theme.filledAccentColor : app.theme.elevatedSurfaceColor, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var emptyHomeState: some View {
        VStack(spacing: 14) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 42, weight: .ultraLight))
                .foregroundStyle(app.theme.secondaryInkColor)
            Text("Chưa có nguồn nào đang mở")
                .font(.headline)
                .foregroundStyle(app.theme.inkColor)
            Button {
                activeSheet = .addSource
            } label: {
                Label("Tạo hoặc nạp nguồn mới", systemImage: "plus")
                    .foregroundStyle(app.theme.filledAccentInkColor)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(app.theme.filledAccentColor)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private var expandedSearchBar: some View {
        let placeholder = app.isMergedHome
            ? "Tìm xuyên \(app.effectiveMergedSources.count) nguồn đã gộp…"
            : "Tìm trong \(app.selectedHomeSource?.name ?? "nguồn này")…"
        return HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(app.theme.secondaryInkColor)
            TextField(placeholder, text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(app.theme.inkColor)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Xóa từ khóa tìm kiếm")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, query.isEmpty ? 16 : 4)
        .padding(.vertical, query.isEmpty ? 12 : 4)
        .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)
    }

    private func recentItems(in allowedIDs: [SourceID]) -> [(SourceID, CatalogItem, ProgressSnapshot)] {
        let set = Set(allowedIDs)
        return app.progressByKey.values
            .sorted { $0.updatedAt > $1.updatedAt }
            .compactMap { snap in
                guard set.contains(snap.ref.sourceID),
                      let item = app.item(sourceID: snap.ref.sourceID, itemID: snap.ref.itemID.rawValue) else { return nil }
                return (snap.ref.sourceID, item, snap)
            }
            .prefix(6)
            .map { $0 }
    }

    private func continueRibbon(items: [(SourceID, CatalogItem, ProgressSnapshot)], accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                Text("Tiếp tục")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items, id: \.2.ref) { pair in
                        NavigationLink(value: Route.item(pair.0.rawValue, pair.1.id)) {
                            HStack(spacing: 10) {
                                Image(systemName: pair.1.symbol)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(accent)
                                    .frame(width: 38, height: 38)
                                    .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(pair.1.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(app.theme.inkColor)
                                        .lineLimit(1)
                                    if let frac = pair.2.completionFraction {
                                        ProgressView(value: frac)
                                            .tint(accent)
                                            .frame(width: 96)
                                    } else {
                                        Text(pair.1.artist ?? pair.1.kind.accessibilityName)
                                            .font(.caption2)
                                            .foregroundStyle(app.theme.secondaryInkColor)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func filteredCatalog(in source: SourceManifest) -> [CatalogItem] {
        source.catalog.filter { item in
            let catMatch = selectedCategory == "Tất cả" || item.kind.accessibilityName == selectedCategory
            let tagMatch = activeFilterTags.isEmpty || !activeFilterTags.isDisjoint(with: Set(item.tags))
            return catMatch && tagMatch
        }
    }

    private var searchResults: some View {
        let scope: Set<String>? = app.isMergedHome
            ? Set(app.effectiveMergedSources.map(\.id.rawValue))
            : app.selectedHomeSource.map { Set([$0.id.rawValue]) }
        let hits = app.search(query, scopeSourceIDs: scope)
        return VStack(spacing: 10) {
            if hits.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 36, weight: .ultraLight))
                        .foregroundStyle(app.theme.secondaryInkColor)
                    Text("Không thấy kết quả phù hợp")
                        .font(.subheadline)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 44)
            } else {
                ForEach(Array(hits.enumerated()), id: \.offset) { idx, pair in
                    let srcName = app.sources.first(where: { $0.id == pair.0 })?.name
                    NavigationLink(value: Route.item(pair.0.rawValue, pair.1.id)) {
                        TrackRowView(
                            index: idx + 1,
                            sourceID: pair.0,
                            item: pair.1,
                            accent: app.theme.filledAccentColor,
                            sourceNameBadge: app.isMergedHome ? srcName : nil
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var homeThemeDrawer: some View {
        @Bindable var theme = app.theme
        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Chất liệu Ánh Kim & Màu nền")
                    .font(.headline)
                Spacer()
                Button("Mặc định") {
                    HapticTap.selection()
                    theme.background = .snowWhite
                    theme.metallicFinish = .pearlOpal
                    app.persistSoon()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(app.theme.filledAccentColor)
                .frame(minHeight: 44)
            }

            MetallicFinishPickerView(selection: $theme.metallicFinish) {
                app.persistSoon()
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Ma trận 12 màu HSB (độ sáng / nền tối)")
                    .font(.subheadline.weight(.semibold))
                HSBColorMatrixView(color: $theme.background) {
                    app.persistSoon()
                }
            }
        }
    }

    private var filterDrawer: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Lọc đa tiêu chí")
                    .font(.headline)
                Spacer()
                if !activeFilterTags.isEmpty || selectedCategory != "Tất cả" {
                    Button("Xóa lọc") {
                        activeFilterTags.removeAll()
                        selectedCategory = "Tất cả"
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(minHeight: 44)
                }
            }

            Text("Thể loại").font(.subheadline.weight(.semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 8) {
                ForEach(["Tất cả"] + MediaKind.allCases.map(\.accessibilityName), id: \.self) { cat in
                    let on = selectedCategory == cat
                    Button {
                        HapticTap.selection()
                        selectedCategory = cat
                    } label: {
                        Text(cat)
                            .font(.caption.weight(on ? .semibold : .regular))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(on ? app.theme.filledAccentColor : app.theme.primaryColor.opacity(0.18), in: Capsule())
                            .foregroundStyle(on ? app.theme.filledAccentInkColor : app.theme.inkColor)
                    }
                    .buttonStyle(.plain)
                }
            }

            if !filterTagsOffered.isEmpty {
                Divider()
                Text("Thẻ nội dung").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 8) {
                    ForEach(filterTagsOffered, id: \.self) { tag in
                        let on = activeFilterTags.contains(tag)
                        Button {
                            HapticTap.selection()
                            if on { activeFilterTags.remove(tag) } else { activeFilterTags.insert(tag) }
                        } label: {
                            Text(tag)
                                .font(.caption.weight(on ? .semibold : .regular))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(on ? app.theme.filledAccentColor : app.theme.elevatedSurfaceColor, in: Capsule())
                                .foregroundStyle(on ? app.theme.filledAccentInkColor : app.theme.inkColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func routeDestination(_ route: Route) -> some View {
        switch route {
        case .item(let source, let item):
            if let sid = app.sources.first(where: { $0.id.rawValue == source })?.id,
               let found = app.item(sourceID: sid, itemID: item) {
                PlayerHost(sourceID: sid, item: found)
            } else {
                MissingView()
            }
        case .collection(let collectionID):
            if let col = app.visibleCollections.first(where: { $0.id == collectionID }) {
                CollectionDetailView(collection: col)
            } else {
                MissingView()
            }
        }
    }
}

enum Route: Hashable {
    case item(String, String)
    case collection(String)
}

// MARK: - Compact Track / Catalog Row (Clean Apple Music / Xyris Index Style)

struct TrackRowView: View {
    @Environment(AppModel.self) private var app
    var index: Int
    var sourceID: SourceID
    var item: CatalogItem
    var accent: Color
    var sourceNameBadge: String?

    private var lyricBadge: String? {
        let known: [String] = ["TTML", "YRC", "KRC", "QRC", "ELRC", "LRC", "ASS", "SRT", "LYRIC"]
        if let found = item.tags.first(where: { known.contains($0.uppercased()) }) {
            return found.uppercased()
        }
        if let rawURL = item.lyricsURL, let fmt = LyricParser.formatFromFilename(rawURL) {
            return fmt.badge
        }
        if item.lyrics != nil || item.lyricsURL != nil {
            return "LRC"
        }
        return nil
    }

    private var subtitleLine: String {
        switch (item.artist, item.album) {
        case let (a?, al?) where !a.isEmpty && !al.isEmpty && a.lowercased() != al.lowercased():
            return "\(a) · \(al)"
        case let (a?, _) where !a.isEmpty:
            return a
        case let (_, al?) where !al.isEmpty:
            return al
        default:
            return item.subtitle
        }
    }

    var body: some View {
        let isNowPlaying = app.activeAudioSourceID == sourceID && app.activeAudioItem?.id == item.id
        let palette = ArtworkColorExtractor.deterministicPalette(for: item.title + item.id)

        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [palette.first ?? accent, (palette.dropFirst().first ?? accent).opacity(0.75)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                if item.coverURL != nil {
                    CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol)
                        .frame(width: 50, height: 50)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    if isNowPlaying {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(.black.opacity(0.36))
                        Image(systemName: "waveform")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                    }
                } else {
                    Image(systemName: isNowPlaying ? "waveform" : item.symbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 50, height: 50)
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.subheadline.weight(isNowPlaying ? .bold : .semibold))
                    .foregroundStyle(isNowPlaying ? accent : app.theme.inkColor)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if let sourceNameBadge, !sourceNameBadge.isEmpty {
                        Text(sourceNameBadge)
                            .font(.system(.caption2, design: .monospaced).weight(.semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accent.opacity(0.14), in: Capsule())
                    }
                    Text(subtitleLine)
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 4) {
                    if let lTag = lyricBadge {
                        Text(lTag)
                            .font(.system(.caption2, design: .monospaced).weight(.bold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(accent.opacity(0.14), in: Capsule())
                    }
                    if let badge = item.badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(.caption2, design: .monospaced).weight(.medium))
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(app.theme.elevatedSurfaceColor, in: Capsule())
                    }
                }
                if let dur = item.duration, dur > 1 {
                    Text(TimeCodes.format(dur))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(app.theme.secondaryInkColor.opacity(0.85))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .liquidGlassCard(cornerRadius: 18, border: isNowPlaying ? accent.opacity(0.45) : app.theme.hairlineBorderColor)
        .accessibilityElement(children: .combine)
        .task(id: item.id) {
            if item.kind == .music && (item.coverURL == nil || !AudioMetadataHarvester.artworkFileExists(for: item.coverURL) || item.duration == nil) {
                await app.harvestMetadataForItem(sourceID: sourceID, itemID: item.id)
            }
        }
    }
}

// MARK: - Xyris-Inspired 3D Fanned Card Deck Carousel

struct XyrisCardDeck: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var entries: [(SourceManifest, CatalogItem)]
    var showSourceBadge: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(Array(entries.enumerated()), id: \.offset) { idx, pair in
                    let src = pair.0
                    let item = pair.1
                    let accent = src.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
                    let palette = ArtworkColorExtractor.deterministicPalette(for: item.title + item.id)
                    let isAccentSurface = idx % 3 == 1

                    NavigationLink(value: Route.item(src.id.rawValue, item.id)) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 6) {
                                Text((showSourceBadge ? src.name : item.kind.accessibilityName).uppercased())
                                    .font(.system(.caption2, design: .monospaced).weight(.bold))
                                    .tracking(0.8)
                                    .lineLimit(1)
                                Spacer()
                                HStack(spacing: 4) {
                                    Circle().fill(Color.green).frame(width: 5, height: 5)
                                    Text(item.badge ?? "READY")
                                        .font(.system(.caption2, design: .monospaced).weight(.semibold))
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    (isAccentSurface ? Color.white : Color.primary).opacity(0.12),
                                    in: Capsule()
                                )
                            }
                            .foregroundStyle(isAccentSurface ? Color.white.opacity(0.85) : app.theme.secondaryInkColor)

                            Spacer(minLength: 4)

                            Text(item.title)
                                .font(.system(.title3, design: .serif).weight(.medium))
                                .foregroundStyle(isAccentSurface ? .white : app.theme.inkColor)
                                .lineLimit(2)

                            Text(item.artist ?? item.subtitle)
                                .font(.caption)
                                .foregroundStyle(isAccentSurface ? Color.white.opacity(0.82) : app.theme.secondaryInkColor)
                                .lineLimit(2)

                            HStack(spacing: 6) {
                                Image(systemName: item.symbol)
                                    .font(.caption2.weight(.semibold))
                                if item.lyrics != nil || item.lyricsURL != nil {
                                    Text("Lyrics Synced")
                                        .font(.system(.caption2, design: .monospaced))
                                } else if let r = item.rating {
                                    Text(String(format: "★ %.1f", r))
                                        .font(.system(.caption2, design: .monospaced))
                                } else {
                                    Text(item.kind.accessibilityName)
                                        .font(.system(.caption2, design: .monospaced))
                                }
                            }
                            .foregroundStyle(isAccentSurface ? Color.white.opacity(0.90) : accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                (isAccentSurface ? Color.white.opacity(0.18) : accent.opacity(0.12)),
                                in: Capsule()
                            )
                        }
                        .padding(16)
                        .frame(width: 224, height: 214, alignment: .leading)
                        .background {
                            if isAccentSurface {
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [palette.first ?? accent, accent.opacity(0.92)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                            } else {
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .fill(.ultraThinMaterial)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                                            .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75)
                                    )
                            }
                        }
                        .shadow(color: .black.opacity(isAccentSurface ? 0.18 : 0.08), radius: 14, y: 8)
                    }
                    .buttonStyle(.plain)
                    .scrollTransition(.interactive, axis: .horizontal) { [reduced = reduceMotion] content, phase in
                        let scale: CGFloat = (reduced || phase.isIdentity) ? 1.0 : 0.93
                        let angle: Double = reduced ? 0.0 : phase.value * -10.0
                        let alpha: Double = (reduced || phase.isIdentity) ? 1.0 : 0.84
                        return content
                            .scaleEffect(scale)
                            .rotation3DEffect(
                                .degrees(angle),
                                axis: (x: 0, y: 1, z: 0),
                                perspective: 0.65
                            )
                            .opacity(alpha)
                    }
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 2)
        }
    }
}

// MARK: - MediaCard (Honors Creator SourceDesignTheme, Cached Cover Artwork & Live Progress)

struct MediaCard: View {
    @Environment(AppModel.self) private var app
    var sourceID: SourceID
    var item: CatalogItem
    var design: SourceDesignTheme? = nil
    var sourceNameBadge: String? = nil

    private var lyricBadge: String? {
        let known: [String] = ["TTML", "YRC", "KRC", "QRC", "ELRC", "LRC", "ASS", "SRT", "LYRIC"]
        if let found = item.tags.first(where: { known.contains($0.uppercased()) }) {
            return found.uppercased()
        }
        if let rawURL = item.lyricsURL, let fmt = LyricParser.formatFromFilename(rawURL) {
            return fmt.badge
        }
        if item.lyrics != nil || item.lyricsURL != nil {
            return "LRC"
        }
        return nil
    }

    var body: some View {
        let progress = app.progress(for: app.mediaRef(sourceID: sourceID, item: item))?.completionFraction
        let palette = ArtworkColorExtractor.deterministicPalette(for: item.title + item.id)
        let accent = design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
        let radius = CGFloat(design?.cornerRadius ?? 22)
        let isMinimal = design?.cardStyle == "minimal"
        let titleFont: Font = {
            switch design?.fontStyle {
            case "editorialSerif": return .system(.subheadline, design: .serif).weight(.semibold)
            case "rounded": return .system(.subheadline, design: .rounded).weight(.semibold)
            case "monoTech": return .system(.footnote, design: .monospaced).weight(.semibold)
            default: return .subheadline.weight(.semibold)
            }
        }()

        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: max(12, radius - 4), style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                palette.first ?? app.theme.primaryColor,
                                (palette.dropFirst().first ?? accent).opacity(0.86)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol)
                    .clipShape(RoundedRectangle(cornerRadius: max(12, radius - 4), style: .continuous))

                HStack(spacing: 4) {
                    if let badge = item.badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(.caption2, design: .monospaced).weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.48), in: Capsule())
                    }
                    if let lTag = lyricBadge {
                        Text(lTag)
                            .font(.system(.caption2, design: .monospaced).weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(accent.opacity(0.85), in: Capsule())
                    }
                    Spacer()
                    if let rating = item.rating {
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill").font(.caption2)
                            Text(String(format: "%.1f", rating)).font(.caption2.weight(.bold).monospacedDigit())
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.45), in: Capsule())
                    } else if let dur = item.duration, dur > 1 {
                        Text(TimeCodes.format(dur))
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.48), in: Capsule())
                    }
                }
                .padding(9)

                if let progress {
                    VStack {
                        Spacer()
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.28))
                                Capsule().fill(Color(hex: "#8ECAE6")).frame(width: max(4, g.size.width * progress))
                            }
                        }
                        .frame(height: 3.5)
                        .padding(10)
                    }
                }
            }
            .frame(height: 124)

            VStack(alignment: .leading, spacing: 3) {
                if let sourceNameBadge, !sourceNameBadge.isEmpty {
                    Text(sourceNameBadge.uppercased())
                        .font(.system(.caption2, design: .monospaced).weight(.semibold))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                }
                Text(item.title)
                    .font(titleFont)
                    .foregroundStyle(app.theme.inkColor)
                    .lineLimit(1)
                Text(item.artist ?? item.subtitle)
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .lineLimit(2)
            }
        }
        .padding(isMinimal ? 4 : 11)
        .background {
            if !isMinimal {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75)
                    )
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title), \(item.kind.accessibilityName)")
        .task(id: item.id) {
            if item.kind == .music && (item.coverURL == nil || !AudioMetadataHarvester.artworkFileExists(for: item.coverURL) || item.duration == nil) {
                await app.harvestMetadataForItem(sourceID: sourceID, itemID: item.id)
            }
        }
    }
}

// MARK: - Complete SDUI v2.1 Renderer (Full Creator Design Freedom + Xyris Editorial Blocks)

struct SDUIView: View {
    @Environment(AppModel.self) private var app
    var node: SDUINode
    var source: SourceManifest
    @Binding var selectedCategory: String
    @Binding var activeFilterTags: Set<String>
    var onOpenFilter: ([String]) -> Void

    var body: some View {
        SDUIBlock(
            node: node,
            source: source,
            selectedCategory: $selectedCategory,
            activeFilterTags: $activeFilterTags,
            onOpenFilter: onOpenFilter
        )
    }
}

private struct SDUIBlock: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    var node: SDUINode
    var source: SourceManifest
    @Binding var selectedCategory: String
    @Binding var activeFilterTags: Set<String>
    var onOpenFilter: ([String]) -> Void

    private var sourceAccent: Color {
        source.design?.accentHex.map(Color.init(hex:)) ?? app.theme.filledAccentColor
    }

    var body: some View {
        switch node {
        case .vStack(let children, let spacing):
            VStack(alignment: .leading, spacing: spacing ?? 14) {
                ForEach(Array(children.enumerated()), id: \.offset) { idx, child in
                    SDUIBlock(node: child, source: source, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter)
                        .progressiveReveal(index: idx)
                }
            }
        case .hStack(let children, let spacing):
            HStack(spacing: spacing ?? 10) {
                ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                    SDUIBlock(node: child, source: source, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter)
                }
            }
        case .zStack(let children):
            ZStack {
                ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                    SDUIBlock(node: child, source: source, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter)
                }
            }
        case .scroll(let axis, let child):
            ScrollView(axis == "vertical" ? .vertical : .horizontal, showsIndicators: false) {
                SDUIBlock(node: child, source: source, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter)
            }
        case .glassCard(let children, let cornerRadius):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                    SDUIBlock(node: child, source: source, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter)
                }
            }
            .padding(16)
            .liquidGlassCard(cornerRadius: CGFloat(cornerRadius ?? 24), border: app.theme.hairlineBorderColor)
        case .text(let value):
            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(app.theme.inkColor)
        case .styledText(let value, let style, let colorHex):
            let font: Font = {
                switch style {
                case "displaySerif": return .system(.title, design: .serif).weight(.medium)
                case "eyebrowMono": return .system(.caption2, design: .monospaced).weight(.semibold)
                case "headline": return .headline
                case "caption": return .caption
                default: return .body
                }
            }()
            Text(value)
                .font(font)
                .foregroundStyle(colorHex.map(Color.init(hex:)) ?? app.theme.inkColor)
        case .symbol(let name):
            Image(systemName: name)
                .font(.title2)
                .foregroundStyle(sourceAccent)
                .accessibilityLabel(name)
        case .mediaCard(let itemID):
            if let item = source.catalog.first(where: { $0.id == itemID }), matchesActiveFilter(item) {
                NavigationLink(value: Route.item(source.id.rawValue, item.id)) {
                    MediaCard(sourceID: source.id, item: item, design: source.design)
                }
                .buttonStyle(.plain)
            }
        case .hero(let itemIDs, let aspectRatio):
            let ratio = max(1.1, min(2.4, aspectRatio ?? 1.72))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(itemIDs, id: \.self) { id in
                        if let item = source.catalog.first(where: { $0.id == id }) {
                            NavigationLink(value: Route.item(source.id.rawValue, item.id)) {
                                SDUIHero(item: item, aspectRatio: ratio)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        case .deckCarousel(let itemIDs):
            let resolved: [(SourceManifest, CatalogItem)] = itemIDs.compactMap { id in
                source.catalog.first(where: { $0.id == id }).map { (source, $0) }
            }
            if !resolved.isEmpty {
                XyrisCardDeck(entries: resolved, showSourceBadge: false)
            }
        case .editorialHeader(let eyebrow, let title, let subtitle, let align):
            let centered = align == "center"
            VStack(alignment: centered ? .center : .leading, spacing: 10) {
                if let eyebrow, !eyebrow.isEmpty {
                    XyrisEyebrowPill(text: eyebrow, isLive: true, accent: sourceAccent)
                }
                Text(title)
                    .font(.system(.largeTitle, design: .serif).weight(.regular))
                    .foregroundStyle(app.theme.inkColor)
                    .multilineTextAlignment(centered ? .center : .leading)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .multilineTextAlignment(centered ? .center : .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
            .padding(.vertical, 4)
        case .sectionHeader(let indexLabel, let title, let subtitle):
            XyrisSectionHeader(
                indexLabel: indexLabel,
                title: title,
                subtitle: subtitle,
                accent: sourceAccent,
                ink: app.theme.inkColor,
                secondaryInk: app.theme.secondaryInkColor
            )
            .scrollReveal()
        case .trackList(let itemIDs, _):
            let resolved = itemIDs.compactMap { id in source.catalog.first(where: { $0.id == id && matchesActiveFilter($0) }) }
            LazyVStack(spacing: 9) {
                ForEach(Array(resolved.enumerated()), id: \.element.id) { idx, item in
                    NavigationLink(value: Route.item(source.id.rawValue, item.id)) {
                        TrackRowView(index: idx + 1, sourceID: source.id, item: item, accent: sourceAccent, sourceNameBadge: nil)
                    }
                    .buttonStyle(.plain)
                    .scrollReveal()
                }
            }
        case .statBar(let items):
            HStack(spacing: 10) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, stat in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(stat.label.uppercased())
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .lineLimit(1)
                        Text(stat.value)
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(app.theme.inkColor)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .liquidGlassCard(cornerRadius: 16, border: app.theme.hairlineBorderColor)
                }
            }
        case .bannerCard(let title, let subtitle, let imageURL, let badge, let itemID):
            let content = ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [sourceAccent.opacity(0.85), Color(hex: "#0D131A")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                if let imageURL {
                    CachedCoverImage(urlString: imageURL, fallbackSymbol: "sparkles")
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    LinearGradient(colors: [.clear, .black.opacity(0.70)], startPoint: .center, endPoint: .bottom)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 6) {
                    if let badge, !badge.isEmpty {
                        Text(badge.uppercased())
                            .font(.system(.caption2, design: .monospaced).weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.white.opacity(0.20), in: Capsule())
                    }
                    Text(title)
                        .font(.system(.title3, design: .serif).weight(.medium))
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .opacity(0.88)
                    }
                }
                .foregroundStyle(.white)
                .padding(18)
            }
            .frame(height: 148)
            .scrollReveal()

            if let itemID, source.catalog.contains(where: { $0.id == itemID }) {
                NavigationLink(value: Route.item(source.id.rawValue, itemID)) {
                    content
                }
                .buttonStyle(.plain)
            } else {
                content
            }
        case .parallaxBanner(let itemID, let height):
            if let item = source.catalog.first(where: { $0.id == itemID }) {
                NavigationLink(value: Route.item(source.id.rawValue, item.id)) {
                    SDUIParallaxBanner(item: item, height: CGFloat(height ?? 126))
                }
                .buttonStyle(.plain)
                .scrollReveal()
            }
        case .segmentedPills(let categories):
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(categories, id: \.self) { cat in
                        let selected = selectedCategory == cat
                        Button {
                            HapticTap.selection()
                            withAnimation(MeineMotion.quickState) { selectedCategory = cat }
                        } label: {
                            Text(cat)
                                .font(.caption.weight(selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Color.contrastingInk(forHex: source.design?.accentHex) : app.theme.inkColor)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .frame(minHeight: 44)
                                .background(
                                    selected ? sourceAccent : app.theme.elevatedSurfaceColor,
                                    in: Capsule()
                                )
                                .overlay(Capsule().strokeBorder(app.theme.hairlineBorderColor, lineWidth: selected ? 0 : 0.75))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        case .filterSheetTrigger(let label, let tags):
            Button {
                HapticTap.light()
                onOpenFilter(tags)
            } label: {
                Image(systemName: activeFilterTags.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    .font(.title3)
                    .foregroundStyle(activeFilterTags.isEmpty ? app.theme.inkColor : sourceAccent)
                    .frame(width: 44, height: 44)
                    .liquidGlassCapsule(border: app.theme.hairlineBorderColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        case .grid(let columns, let children):
            let adaptiveCols = sizeClass == .regular ? min(6, max(columns, 3)) : min(6, max(1, columns))
            let visibleChildren = children.filter { child in
                if case .mediaCard(let itemID) = child,
                   let item = source.catalog.first(where: { $0.id == itemID }) {
                    return matchesActiveFilter(item)
                }
                return true
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: adaptiveCols), spacing: 14) {
                ForEach(Array(visibleChildren.enumerated()), id: \.offset) { _, child in
                    SDUIBlock(node: child, source: source, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter)
                        .scrollReveal()
                }
            }
        case .divider:
            Divider().overlay(app.theme.hairlineBorderColor)
        case .spacer:
            Spacer(minLength: 8)
        case .unknown:
            EmptyView()
        }
    }

    private func matchesActiveFilter(_ item: CatalogItem) -> Bool {
        let catMatch = selectedCategory == "Tất cả" || item.kind.accessibilityName == selectedCategory
        let tagMatch = activeFilterTags.isEmpty || !activeFilterTags.isDisjoint(with: Set(item.tags))
        return catMatch && tagMatch
    }
}

private struct SDUIHero: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    var item: CatalogItem
    var aspectRatio: Double

    var body: some View {
        let width: CGFloat = sizeClass == .regular ? 380 : 292
        let height = width / CGFloat(aspectRatio)
        let palette = ArtworkColorExtractor.deterministicPalette(for: item.title)

        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            palette.first ?? app.theme.primaryColor,
                            app.theme.filledAccentColor.opacity(0.95)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if item.coverURL != nil {
                CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                LinearGradient(colors: [.clear, .black.opacity(0.68)], startPoint: .center, endPoint: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: item.symbol).font(.callout.weight(.semibold))
                    if let badge = item.badge {
                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.white.opacity(0.22), in: Capsule())
                    }
                }
                Text(item.title)
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(.caption)
                    .opacity(0.90)
                    .lineLimit(2)
            }
            .foregroundStyle(.white)
            .padding(20)
        }
        .frame(width: width, height: height)
        .shadow(color: app.theme.filledAccentColor.opacity(0.16), radius: 14, y: 8)
    }
}

private struct SDUIParallaxBanner: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var item: CatalogItem
    var height: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [app.theme.primaryColor.opacity(0.32), app.theme.filledAccentColor.opacity(0.22)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75)
                )

            HStack(spacing: 16) {
                Image(systemName: item.symbol)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(width: 60, height: 60)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.system(.headline, design: .serif).weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                        .lineLimit(1)
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .lineLimit(2)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
            }
            .padding(18)
        }
        .frame(height: height)
        .visualEffect { [reduce = reduceMotion] content, proxy in
            if reduce { return content.offset(y: 0) }
            let minY = proxy.frame(in: .scrollView).minY
            return content.offset(y: minY > 0 ? -minY * 0.14 : 0)
        }
    }
}

// MARK: - Player Router (Always Hides TabBar on All 5 Native Players)

struct PlayerHost: View {
    var sourceID: SourceID
    var item: CatalogItem
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            switch item.kind {
            case .novel:
                NovelReaderView(sourceID: sourceID, item: item)
            case .manga:
                MangaReaderView(sourceID: sourceID, item: item)
            case .music:
                AudioPlayerView(sourceID: sourceID, item: item)
            case .cinema, .shortFilm:
                CinemaPlayerView(sourceID: sourceID, item: item)
            case .shorts:
                ShortsFeedView(sourceID: sourceID, items: shorts, startID: item.id)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .onAppear { app.isInMediaPlayer = true }
        .onDisappear { app.isInMediaPlayer = false }
    }

    private var shorts: [CatalogItem] {
        if let series = item.seriesID {
            let rows = app.itemsForSeries(series, sourceID: sourceID)
            if !rows.isEmpty { return rows }
        }
        return [item]
    }
}

struct MissingView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "questionmark.circle")
                .font(.largeTitle)
            Text("Không tìm thấy nội dung")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Personal Vault Library (Public JSON/QR & Private AES-GCM-256 Collections)

private enum VaultSheet: Identifiable {
    case createCollection
    case shareCollection(VaultCollection)
    case qrScanner
    case importPlaylist

    var id: String {
        switch self {
        case .createCollection: return "createCollection"
        case .shareCollection(let c): return "share-\(c.id)"
        case .qrScanner: return "qrScanner"
        case .importPlaylist: return "importPlaylist"
        }
    }
}

struct VaultView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var filterKind: MediaKind? = nil
    @State private var activeVaultSheet: VaultSheet?
    @State private var showPINAlert = false
    @State private var showSetPINAlert = false
    @State private var pinInput = ""
    @State private var newPINInput = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    kindFilterBar
                        .progressiveReveal(index: 0)

                    if filterKind == nil || filterKind == .music {
                        MusicPlaylistShelfView {
                            activeVaultSheet = .createCollection
                        }
                        .progressiveReveal(index: 1)
                    }

                    collectionsSection
                        .progressiveReveal(index: 2)

                    savedItemsSection
                        .progressiveReveal(index: 3)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: sizeClass == .regular ? 820 : .infinity)
                .frame(maxWidth: .infinity)
            }
            .background(MetallicCanvasBackground())
            .safeAreaInset(edge: .bottom) { NowPlayingMiniBarSlot() }
            .navigationTitle("Thư viện")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    IconButton(
                        systemName: app.privateVaultUnlocked ? "lock.open.fill" : BiometricAuth.symbolName,
                        tooltip: app.privateVaultUnlocked ? "Khóa Kho Riêng Tư" : "Mở Kho Riêng Tư (Face ID / PIN)",
                        isActive: app.privateVaultUnlocked
                    ) {
                        handlePrivateVaultToggle()
                    }
                    IconButton(systemName: "key", tooltip: "Đặt / Đổi mã PIN Kho Riêng Tư") {
                        newPINInput = ""
                        showSetPINAlert = true
                    }
                    IconButton(systemName: "qrcode.viewfinder", tooltip: "Quét QR nạp Playlist Public") {
                        activeVaultSheet = .qrScanner
                    }
                    IconButton(systemName: "folder.badge.plus", tooltip: "Tạo Playlist / Danh sách / Album") {
                        activeVaultSheet = .createCollection
                    }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .item(let source, let id):
                    if let sid = app.sources.first(where: { $0.id.rawValue == source })?.id,
                       let item = app.item(sourceID: sid, itemID: id) {
                        PlayerHost(sourceID: sid, item: item)
                    } else {
                        MissingView()
                    }
                case .collection(let cid):
                    if let col = app.visibleCollections.first(where: { $0.id == cid }) {
                        CollectionDetailView(collection: col)
                    } else {
                        MissingView()
                    }
                }
            }
            .sheet(item: $activeVaultSheet) { sheet in
                switch sheet {
                case .createCollection:
                    CreateCollectionSheet()
                case .shareCollection(let col):
                    PublicPlaylistShareSheet(collection: col)
                case .qrScanner:
                    QRScannerSheet { code in
                        if !app.importPublicPlaylistPayload(code) {
                            app.showHUD("Mã QR không phải Playlist Meine")
                        }
                    }
                case .importPlaylist:
                    DocumentPicker(contentTypes: [.json, .data]) { url in
                        if let text = try? String(contentsOf: url, encoding: .utf8),
                           app.importPublicPlaylistPayload(text) {
                            return
                        }
                        app.showHUD("Tệp JSON không phải danh sách Meine")
                    }
                }
            }
            .alert("Mở khóa Kho Riêng Tư", isPresented: $showPINAlert) {
                SecureField("Nhập mã PIN", text: $pinInput)
                Button("Mở khóa") {
                    Task {
                        let ok = await app.unlockPrivateVault(pin: pinInput)
                        pinInput = ""
                        if !ok { app.showError("Mã PIN Kho Riêng Tư không đúng.") }
                    }
                }
                Button("Hủy", role: .cancel) { pinInput = "" }
            }
            .alert("Đặt mã PIN Kho Riêng Tư", isPresented: $showSetPINAlert) {
                SecureField("Mã PIN tối thiểu 4 ký tự", text: $newPINInput)
                Button("Lưu PIN") {
                    let clean = newPINInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    newPINInput = ""
                    if clean.count >= 4 {
                        app.setPrivateVaultPIN(clean)
                    } else {
                        app.showError("Mã PIN Kho Riêng Tư cần tối thiểu 4 ký tự.")
                    }
                }
                Button("Hủy", role: .cancel) { newPINInput = "" }
            }
        }
    }

    private func handlePrivateVaultToggle() {
        if app.privateVaultUnlocked {
            app.lockPrivateVault()
            app.showHUD("Đã khóa Kho Riêng Tư")
        } else {
            Task {
                if BiometricAuth.isAvailable {
                    let ok = await app.unlockPrivateVault(pin: nil)
                    if !ok {
                        if app.privateVaultPINHash != nil {
                            showPINAlert = true
                        } else {
                            app.showHUD("Xác thực sinh trắc học không thành công. Bạn có thể đặt mã PIN dự phòng.")
                        }
                    }
                } else if app.privateVaultPINHash != nil {
                    showPINAlert = true
                } else {
                    newPINInput = ""
                    showSetPINAlert = true
                }
            }
        }
    }

    private var kindFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                kindPill(nil, "Tất cả")
                ForEach(MediaKind.allCases) { kind in
                    kindPill(kind, kind.accessibilityName)
                }
            }
        }
    }

    private func kindPill(_ kind: MediaKind?, _ title: String) -> some View {
        let on = filterKind == kind
        return Button {
            HapticTap.selection()
            withAnimation(MeineMotion.quickState) { filterKind = kind }
        } label: {
            Text(title)
                .font(.caption.weight(on ? .semibold : .medium))
                .foregroundStyle(on ? app.theme.filledAccentInkColor : app.theme.inkColor)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(on ? app.theme.filledAccentColor : app.theme.elevatedSurfaceColor, in: Capsule())
                .overlay(Capsule().strokeBorder(app.theme.hairlineBorderColor, lineWidth: on ? 0 : 0.75))
        }
        .buttonStyle(.plain)
    }

    private var collectionsSection: some View {
        let cols = app.visibleCollections.filter { filterKind == nil || $0.kind == filterKind }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Danh sách & Album")
                    .font(.headline)
                    .foregroundStyle(app.theme.inkColor)
                Spacer()
                Button {
                    activeVaultSheet = .importPlaylist
                } label: {
                    Image(systemName: "square.and.arrow.down")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Nhập tệp Playlist JSON")
            }

            if cols.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "rectangle.stack.badge.plus")
                        .font(.title3)
                        .foregroundStyle(app.theme.filledAccentColor)
                    Text("Tạo Danh sách đọc, Playlist nhạc hoặc Album phim ngắn (Công khai QR/JSON hoặc Riêng tư AES-256).")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)
            } else {
                ForEach(cols) { col in
                    HStack(spacing: 12) {
                        NavigationLink(value: Route.collection(col.id)) {
                            HStack(spacing: 12) {
                                Image(systemName: col.collectionKind.symbol)
                                    .font(.title3)
                                    .foregroundStyle(col.isPrivate ? .orange : app.theme.filledAccentColor)
                                    .frame(width: 44, height: 44)
                                    .background(app.theme.primaryColor.opacity(0.20), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        Text(col.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(app.theme.inkColor)
                                        if col.isPrivate {
                                            Image(systemName: "lock.fill")
                                                .font(.caption2)
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                    Text(collectionSummary(col))
                                        .font(.caption)
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                }
                                Spacer(minLength: 4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if col.kind == .music && !col.items.isEmpty {
                            IconButton(systemName: "play.fill", tooltip: "Phát Playlist") {
                                app.playPlaylist(col, startIndex: 0, automix: false)
                            }
                        }

                        if !col.isPrivate {
                            IconButton(systemName: "qrcode", tooltip: "Chia sẻ Public QR / JSON") {
                                activeVaultSheet = .shareCollection(col)
                            }
                        }
                        IconButton(systemName: "trash", tooltip: "Xóa danh sách") {
                            app.deleteCollection(col)
                        }
                    }
                    .padding(12)
                    .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)
                }
            }
        }
    }

    private func collectionSummary(_ col: VaultCollection) -> String {
        if col.childCollectionIDs.isEmpty {
            return "\(col.collectionKind.title) · \(col.items.count) mục"
        }
        return "\(col.collectionKind.title) · \(col.items.count) mục · \(col.childCollectionIDs.count) danh sách con"
    }

    private var savedItemsSection: some View {
        let filtered = app.vault.filter { filterKind == nil || $0.kind == filterKind }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Nội dung đã lưu (\(filtered.count))")
                .font(.headline)
                .foregroundStyle(app.theme.inkColor)

            if filtered.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 40, weight: .ultraLight))
                        .foregroundStyle(app.theme.secondaryInkColor)
                    Text("Chạm biểu tượng đánh dấu trong bất kỳ trình đọc/phát nào để lưu về Kho.")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
            } else {
                ForEach(filtered) { record in
                    NavigationLink(value: Route.item(record.sourceID.rawValue, record.itemID)) {
                        HStack(spacing: 12) {
                            Image(systemName: record.symbol)
                                .font(.title3)
                                .foregroundStyle(app.theme.filledAccentColor)
                                .frame(width: 44, height: 44)
                                .background(app.theme.primaryColor.opacity(0.22), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(record.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(app.theme.inkColor)
                                Text(record.kind.accessibilityName)
                                    .font(.caption)
                                    .foregroundStyle(app.theme.secondaryInkColor)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.secondaryInkColor)
                        }
                        .padding(12)
                        .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct CollectionDetailView: View {
    @Environment(AppModel.self) private var app
    var collection: VaultCollection
    @State private var showShare = false

    private var liveCollection: VaultCollection {
        app.visibleCollections.first(where: { $0.id == collection.id }) ?? collection
    }

    var body: some View {
        let col = liveCollection
        let nested = col.childCollectionIDs.compactMap { cid in
            app.visibleCollections.first(where: { $0.id == cid })
        }
        let musicResolved = col.kind == .music ? app.playlistItems(for: col) : []

        List {
            if col.kind == .music && !musicResolved.isEmpty {
                Section {
                    HStack(spacing: 10) {
                        Button {
                            HapticTap.medium()
                            app.playPlaylist(col, startIndex: 0, automix: false)
                        } label: {
                            Label("Phát tất cả", systemImage: "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentInkColor)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(app.theme.filledAccentColor)

                        Button {
                            HapticTap.medium()
                            app.playPlaylist(col, startIndex: 0, automix: true)
                        } label: {
                            Label("Automix", systemImage: "infinity")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .tint(app.theme.filledAccentColor)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }
            }

            if !nested.isEmpty {
                Section("Danh sách lồng trong Album (\(nested.count))") {
                    ForEach(nested) { sub in
                        NavigationLink(value: Route.collection(sub.id)) {
                            Label("\(sub.title) (\(sub.items.count))", systemImage: sub.collectionKind.symbol)
                        }
                    }
                }
            }

            Section("Nội dung (\(col.items.count))") {
                if col.items.isEmpty {
                    Text("Danh sách chưa có mục nào.").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(col.items.enumerated()), id: \.element) { idx, ref in
                        if let item = app.item(sourceID: ref.sourceID, itemID: ref.itemID.rawValue) {
                            if col.kind == .music {
                                Button {
                                    HapticTap.light()
                                    if let startIdx = musicResolved.firstIndex(where: { $0.item.id == item.id && $0.sourceID == ref.sourceID }) {
                                        app.playPlaylist(col, startIndex: startIdx, automix: app.audioAutomixEnabled)
                                    } else {
                                        app.playPlaylist(col, startIndex: min(idx, max(0, musicResolved.count - 1)), automix: app.audioAutomixEnabled)
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol)
                                            .frame(width: 40, height: 40)
                                            .background(app.theme.filledAccentColor.opacity(0.18))
                                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(app.theme.inkColor)
                                                .lineLimit(1)
                                            Text(item.artist ?? item.subtitle)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Image(systemName: "play.circle.fill")
                                            .foregroundStyle(app.theme.filledAccentColor)
                                    }
                                    .frame(minHeight: 44)
                                }
                                .buttonStyle(.plain)
                            } else {
                                NavigationLink(value: Route.item(ref.sourceID.rawValue, item.id)) {
                                    HStack(spacing: 12) {
                                        Image(systemName: item.symbol)
                                            .foregroundStyle(app.theme.filledAccentColor)
                                            .frame(width: 32)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title).font(.subheadline.weight(.semibold))
                                            Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                }
                            }
                        } else {
                            HStack(spacing: 10) {
                                Image(systemName: "questionmark.folder").foregroundStyle(.secondary)
                                Text("\(ref.itemID.rawValue) (nguồn đang ẩn hoặc chưa nạp)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets where col.items.indices.contains(idx) {
                            app.removeItem(col.items[idx], fromCollectionID: col.id)
                        }
                    }
                    .onMove { from, to in
                        app.moveItem(inCollectionID: col.id, fromOffsets: from, toOffset: to)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(MetallicCanvasBackground())
        .safeAreaInset(edge: .bottom) { NowPlayingMiniBarSlot() }
        .navigationTitle(col.title)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !col.items.isEmpty {
                    EditButton()
                }
                if !col.isPrivate {
                    IconButton(systemName: "qrcode", tooltip: "Chia sẻ Public QR / JSON") {
                        showShare = true
                    }
                }
            }
        }
        .sheet(isPresented: $showShare) {
            PublicPlaylistShareSheet(collection: col)
        }
    }
}

private struct CreateCollectionSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var collectionKind: VaultCollectionKind = .playlist
    @State private var mediaKind: MediaKind = .music
    @State private var isPrivate = false
    @State private var selectedRefs: Set<MediaRef> = []
    @State private var selectedChildIDs: Set<String> = []

    private var catalogCandidates: [(sourceID: SourceID, item: CatalogItem)] {
        var seen = Set<MediaRef>()
        var result: [(SourceID, CatalogItem)] = []
        for src in app.visibleSources {
            for item in src.catalog where item.kind == mediaKind {
                let ref = app.mediaRef(sourceID: src.id, item: item)
                if seen.insert(ref).inserted {
                    result.append((src.id, item))
                }
            }
        }
        return result
    }

    var body: some View {
        let candidateChildren = app.visibleCollections.filter { $0.isPrivate == isPrivate && $0.collectionKind != .album }
        let itemsToPick = catalogCandidates

        NavigationStack {
            Form {
                Section("Thông tin danh sách") {
                    TextField("Tên Playlist / Danh sách / Album…", text: $title)
                    Picker("Phân loại", selection: $collectionKind) {
                        ForEach(VaultCollectionKind.allCases) { ck in
                            Text(ck.title).tag(ck)
                        }
                    }
                    Picker("Thể loại media", selection: $mediaKind) {
                        ForEach(MediaKind.allCases) { mk in
                            Text(mk.accessibilityName).tag(mk)
                        }
                    }
                    Toggle("Chế độ Riêng tư (Mã hóa AES-GCM-256 + Face ID)", isOn: $isPrivate)
                        .tint(app.theme.filledAccentColor)
                }

                if collectionKind == .album && !candidateChildren.isEmpty {
                    Section("Gom các Danh sách con vào Album") {
                        ForEach(candidateChildren) { sub in
                            let picked = selectedChildIDs.contains(sub.id)
                            Button {
                                if picked { selectedChildIDs.remove(sub.id) } else { selectedChildIDs.insert(sub.id) }
                            } label: {
                                HStack {
                                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(picked ? app.theme.filledAccentColor : .secondary)
                                    Text(sub.title)
                                    Spacer()
                                    Text("\(sub.items.count) mục").font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section("Chọn từ tất cả nguồn (\(itemsToPick.count))") {
                    if itemsToPick.isEmpty {
                        Text("Chưa có mục \(mediaKind.accessibilityName) nào trong các nguồn đang mở.").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(itemsToPick.prefix(80).enumerated()), id: \.offset) { _, pair in
                            let ref = app.mediaRef(sourceID: pair.sourceID, item: pair.item)
                            let picked = selectedRefs.contains(ref)
                            Button {
                                HapticTap.selection()
                                if picked { selectedRefs.remove(ref) } else { selectedRefs.insert(ref) }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(picked ? app.theme.filledAccentColor : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(pair.item.title)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if let artist = pair.item.artist, !artist.isEmpty {
                                            Text(artist)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                                .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Tạo Danh sách / Album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tạo") {
                        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        app.createCollection(
                            title: clean,
                            kind: mediaKind,
                            collectionKind: collectionKind,
                            items: Array(selectedRefs),
                            childCollectionIDs: collectionKind == .album ? Array(selectedChildIDs) : [],
                            isPrivate: isPrivate
                        )
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct PublicPlaylistShareSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var collection: VaultCollection
    @State private var showShareFile = false
    @State private var exportFileURL: URL?

    var body: some View {
        let json = app.exportPublicPlaylistJSON(collection) ?? "{}"
        let b64 = Data(json.utf8).base64EncodedString()
        let qr = QRCodeRenderer.image(from: b64)

        NavigationStack {
            VStack(spacing: 18) {
                SheetFeedbackBanner()
                if let qr {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 220, height: 220)
                        .padding(14)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .shadow(color: .black.opacity(0.1), radius: 12, y: 4)
                }
                Text(collection.title)
                    .font(.headline)
                Text("Bạn bè chỉ cần quét mã QR này hoặc nạp tệp .json trong Meine để nhận toàn bộ danh sách công khai — không qua máy chủ trung gian.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = json
                        app.showHUD("Đã sao chép JSON danh sách")
                    } label: {
                        Label("Chép JSON", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(collection.title).json")
                        try? json.write(to: url, atomically: true, encoding: .utf8)
                        exportFileURL = url
                        showShareFile = true
                    } label: {
                        Label("Xuất .json", systemImage: "square.and.arrow.up")
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(app.theme.filledAccentColor)
                }
                Spacer()
            }
            .padding(24)
            .navigationTitle("Chia sẻ Công khai")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { dismiss() }
                }
            }
            .sheet(isPresented: $showShareFile) {
                if let exportFileURL { ShareSheet(items: [exportFileURL]) }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Recents & Universal Progress Timeline

struct RecentsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            List {
                ForEach(recent, id: \.ref) { snapshot in
                    if let item = app.item(sourceID: snapshot.ref.sourceID, itemID: snapshot.ref.itemID.rawValue) {
                        NavigationLink(value: Route.item(snapshot.ref.sourceID.rawValue, item.id)) {
                            HStack(spacing: 12) {
                                Image(systemName: item.symbol)
                                    .font(.title3)
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .frame(width: 44, height: 44)
                                    .background(app.theme.primaryColor.opacity(0.20), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(app.theme.inkColor)
                                    Text("\(progressSummary(snapshot)) · \(relative(snapshot.updatedAt))")
                                        .font(.caption)
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                    if let frac = snapshot.completionFraction {
                                        ProgressView(value: frac)
                                            .tint(app.theme.filledAccentColor)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Xóa", role: .destructive) {
                                app.removeProgress(for: snapshot.ref)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(MetallicCanvasBackground())
            .safeAreaInset(edge: .bottom) { NowPlayingMiniBarSlot() }
            .navigationTitle("Tiến trình")
            .overlay {
                if recent.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "play.circle")
                            .font(.system(size: 46, weight: .ultraLight))
                            .foregroundStyle(app.theme.secondaryInkColor)
                        Text("Tiến trình đọc, nghe và xem sẽ tự lưu tại đây mỗi 5 giây.")
                            .font(.caption)
                            .foregroundStyle(app.theme.secondaryInkColor)
                    }
                    .padding(32)
                }
            }
            .navigationDestination(for: Route.self) { route in
                if case .item(let source, let id) = route,
                   let sid = app.sources.first(where: { $0.id.rawValue == source })?.id,
                   let item = app.item(sourceID: sid, itemID: id) {
                    PlayerHost(sourceID: sid, item: item)
                }
            }
        }
    }

    private var recent: [ProgressSnapshot] {
        app.progressByKey.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func progressSummary(_ snap: ProgressSnapshot) -> String {
        switch snap.payload {
        case .cinema(let current, let duration, let completed):
            return completed ? "Đã xem xong" : "\(TimeCodes.format(current)) / \(TimeCodes.format(duration))"
        case .music(let seconds, _, _, _):
            return "Đang nghe tại \(TimeCodes.format(seconds))"
        case .mangaPaged(let page, let total):
            return "Trang \(page + 1)/\(total)"
        case .mangaWebtoon(let yOffset):
            return "Webtoon · Y \(Int(yOffset))px"
        case .novel(_, _, let pct):
            return "Đã đọc \(Int((pct * 100).rounded()))%"
        }
    }

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "vi")
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
