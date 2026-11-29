import SwiftUI
import UIKit

@main
struct MeineApp: App {
    @State private var app = AppModel()

    init() {
        BackgroundTranslateScheduler.registerIfNeeded { task in
            task.expirationHandler = { task.setTaskCompleted(success: false) }
            task.setTaskCompleted(success: true)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(app)
                .preferredColorScheme(app.theme.ink == .light ? .dark : .light)
                .tint(app.theme.activeColor)
                .onAppear { app.loadPersisted() }
        }
    }
}

// MARK: - Root 4-Tab Native iOS Shell

struct RootTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Image(systemName: "square.grid.2x2") }
                .tag(0)
                .accessibilityLabel("Trang chủ nguồn")
            VaultView()
                .tabItem { Image(systemName: "books.vertical") }
                .tag(1)
                .accessibilityLabel("Thư viện riêng")
            RecentsView()
                .tabItem { Image(systemName: "play.circle") }
                .tag(2)
                .accessibilityLabel("Tiến trình")
            SettingsRootView()
                .tabItem { Image(systemName: "gearshape") }
                .tag(3)
                .accessibilityLabel("Cài đặt")
        }
        .overlay(alignment: .top) { topBanners }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { detectClipboard() }
            if phase == .background || phase == .inactive { app.persistSoon() }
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
        VStack(spacing: 8) {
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
                .transition(.move(edge: .top).combined(with: .opacity))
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
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, 8)
        .allowsHitTesting(false)
    }

    private func detectClipboard() {
        guard let text = UIPasteboard.general.string,
              let manifest = ClipboardSourceDetector.detect(text) else { return }
        if app.sources.contains(where: { $0.id == manifest.id && $0.version == manifest.version }) { return }
        app.pendingClipboard = manifest
    }
}

// MARK: - Home Surface (Progressive Reveal + SDUI v2)

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var query = ""
    @State private var searchExpanded = false
    @State private var showAddSource = false
    @State private var showThemeDrawer = false
    @State private var selectedCategory = "Tất cả"
    @State private var activeFilterTags: Set<String> = []
    @State private var filterTagsOffered: [String] = []
    @State private var showFilterSheet = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    topHeader
                        .progressiveReveal(index: 0)

                    if searchExpanded {
                        expandedSearchBar
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    if query.isEmpty {
                        if !recentItems.isEmpty {
                            continueRibbon
                                .progressiveReveal(index: 1)
                        }

                        ForEach(Array(app.visibleSources.enumerated()), id: \.element.id) { idx, source in
                            sourceSection(source)
                                .progressiveReveal(index: idx + 2)
                        }
                    } else {
                        searchResults
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .background(app.theme.backgroundColor.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { routeDestination($0) }
            .sheet(isPresented: $showAddSource) { SourceImportSheet() }
            .contextualDrawer(isPresented: $showThemeDrawer) { homeThemeDrawer }
            .contextualDrawer(isPresented: $showFilterSheet) { filterDrawer }
            .task { await app.refreshSourceETags() }
        }
    }

    private var topHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("Meine")
                .font(.system(.largeTitle, design: .serif, weight: .bold))
                .foregroundStyle(app.theme.inkColor)

            Spacer()

            HStack(spacing: 2) {
                IconButton(
                    systemName: searchExpanded ? "xmark" : "magnifyingglass",
                    tooltip: searchExpanded ? "Đóng tìm kiếm" : "Tìm kiếm nhanh",
                    isActive: searchExpanded
                ) {
                    withAnimation(MeineMotion.drawerSpring) {
                        searchExpanded.toggle()
                        if !searchExpanded { query = "" }
                    }
                }
                IconButton(systemName: "paintpalette", tooltip: "Ma trận 12 màu HSB") {
                    showThemeDrawer = true
                }
                IconButton(systemName: "plus", tooltip: "Nạp nguồn JSON / QR / Thư mục") {
                    showAddSource = true
                }
            }
            .foregroundStyle(app.theme.inkColor)
            .padding(.horizontal, 4)
            .liquidGlassCapsule(border: app.theme.hairlineBorderColor)
        }
    }

    private var expandedSearchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(app.theme.secondaryInkColor)
            TextField("Tìm phim, truyện, nhạc trong nguồn đang mở…", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(app.theme.inkColor)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)
    }

    private var recentItems: [(SourceID, CatalogItem, ProgressSnapshot)] {
        app.progressByKey.values
            .sorted { $0.updatedAt > $1.updatedAt }
            .compactMap { snap in
                guard let item = app.item(sourceID: snap.ref.sourceID, itemID: snap.ref.itemID.rawValue) else { return nil }
                return (snap.ref.sourceID, item, snap)
            }
            .prefix(8)
            .map { $0 }
    }

    private var continueRibbon: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(app.theme.activeColor)
                Text("Tiếp tục")
                    .font(.headline)
                    .foregroundStyle(app.theme.inkColor)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(recentItems, id: \.1.id) { pair in
                        NavigationLink(value: Route.item(pair.0.rawValue, pair.1.id)) {
                            HStack(spacing: 10) {
                                Image(systemName: pair.1.symbol)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(app.theme.activeColor)
                                    .frame(width: 38, height: 38)
                                    .background(app.theme.primaryColor.opacity(0.24), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(pair.1.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(app.theme.inkColor)
                                        .lineLimit(1)
                                    if let frac = pair.2.completionFraction {
                                        ProgressView(value: frac)
                                            .tint(app.theme.activeColor)
                                            .frame(width: 96)
                                    } else {
                                        Text(pair.1.kind.accessibilityName)
                                            .font(.caption2)
                                            .foregroundStyle(app.theme.secondaryInkColor)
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

    private func sourceSection(_ source: SourceManifest) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(source.name)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
                Spacer()
                if source.passwordProtected {
                    Image(systemName: "lock.open.fill")
                        .font(.caption)
                        .foregroundStyle(app.theme.activeColor)
                        .accessibilityLabel("Nguồn riêng đã mở khóa")
                }
            }

            if let home = source.home {
                SDUIView(
                    node: home,
                    source: source,
                    selectedCategory: $selectedCategory,
                    activeFilterTags: $activeFilterTags,
                    onOpenFilter: { tags in
                        filterTagsOffered = tags
                        showFilterSheet = true
                    }
                )
            } else {
                let cols = sizeClass == .regular ? 4 : 2
                let filtered = filteredCatalog(in: source)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: cols), spacing: 14) {
                    ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, item in
                        NavigationLink(value: Route.item(source.id.rawValue, item.id)) {
                            MediaCard(sourceID: source.id, item: item)
                        }
                        .buttonStyle(.plain)
                        .progressiveReveal(index: idx)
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
        let hits = app.search(query)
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
                ForEach(hits, id: \.1.id) { pair in
                    NavigationLink(value: Route.item(pair.0.rawValue, pair.1.id)) {
                        HStack(spacing: 12) {
                            Image(systemName: pair.1.symbol)
                                .font(.title3)
                                .foregroundStyle(app.theme.activeColor)
                                .frame(width: 44, height: 44)
                                .background(app.theme.primaryColor.opacity(0.24), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pair.1.title)
                                    .font(.headline)
                                    .foregroundStyle(app.theme.inkColor)
                                    .lineLimit(1)
                                Text(pair.1.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(app.theme.secondaryInkColor)
                                    .lineLimit(1)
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

    private var homeThemeDrawer: some View {
        @Bindable var theme = app.theme
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Màu nền toàn cục (12 màu HSB)")
                    .font(.headline)
                Spacer()
                Button("Mặc định") {
                    HapticTap.selection()
                    theme.background = .snowWhite
                    app.persistSoon()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(app.theme.activeColor)
            }
            HSBColorMatrixView(color: $theme.background) {
                app.persistSoon()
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
                    .foregroundStyle(app.theme.activeColor)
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
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(on ? app.theme.activeColor : app.theme.primaryColor.opacity(0.18), in: Capsule())
                            .foregroundStyle(on ? .white : app.theme.inkColor)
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
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(on ? app.theme.activeColor : app.theme.elevatedSurfaceColor, in: Capsule())
                                .foregroundStyle(on ? .white : app.theme.inkColor)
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
        }
    }
}

enum Route: Hashable {
    case item(String, String)
}

// MARK: - MediaCard (Badges, Rating, Cover Artwork & Live Progress)

struct MediaCard: View {
    @Environment(AppModel.self) private var app
    var sourceID: SourceID
    var item: CatalogItem

    var body: some View {
        let progress = app.progress(for: app.mediaRef(sourceID: sourceID, item: item))?.completionFraction
        let palette = ArtworkColorExtractor.deterministicPalette(for: item.title + item.id)

        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                palette.first ?? app.theme.primaryColor,
                                (palette.dropFirst().first ?? app.theme.activeColor).opacity(0.82)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                if let cover = item.coverURL, let url = MediaLocator.url(for: cover) {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                } else {
                    Image(systemName: item.symbol)
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.white.opacity(0.90))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // Top badges & rating pill
                HStack {
                    if let badge = item.badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.36), in: Capsule())
                    }
                    Spacer()
                    if let rating = item.rating {
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill").font(.system(size: 9))
                            Text(String(format: "%.1f", rating)).font(.system(size: 10, weight: .bold).monospacedDigit())
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.36), in: Capsule())
                    }
                }
                .padding(10)

                // Subtle bottom progress track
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
            .frame(height: 126)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .lineLimit(2)
            }
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 24, border: app.theme.hairlineBorderColor)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title), \(item.kind.accessibilityName)")
    }
}

// MARK: - Complete SDUI v2 Renderer (11 Native Block Types)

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

    var body: some View {
        switch node {
        case .vStack(let children, let spacing):
            VStack(alignment: .leading, spacing: spacing ?? 14) {
                ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                    SDUIBlock(node: child, source: source, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter)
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
        case .symbol(let name):
            Image(systemName: name)
                .font(.title2)
                .foregroundStyle(app.theme.activeColor)
                .accessibilityLabel(name)
        case .mediaCard(let itemID):
            if let item = source.catalog.first(where: { $0.id == itemID }), matchesActiveFilter(item) {
                NavigationLink(value: Route.item(source.id.rawValue, item.id)) {
                    MediaCard(sourceID: source.id, item: item)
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
        case .parallaxBanner(let itemID, let height):
            if let item = source.catalog.first(where: { $0.id == itemID }) {
                NavigationLink(value: Route.item(source.id.rawValue, item.id)) {
                    SDUIParallaxBanner(item: item, height: CGFloat(height ?? 126))
                }
                .buttonStyle(.plain)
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
                                .foregroundStyle(selected ? .white : app.theme.inkColor)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .frame(minHeight: 38)
                                .background(
                                    selected ? app.theme.activeColor : app.theme.elevatedSurfaceColor,
                                    in: Capsule()
                                )
                                .overlay(Capsule().strokeBorder(app.theme.hairlineBorderColor, lineWidth: selected ? 0 : 0.75))
                        }
                        .buttonStyle(.plain)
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
                    .foregroundStyle(activeFilterTags.isEmpty ? app.theme.inkColor : app.theme.activeColor)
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
                ForEach(Array(visibleChildren.enumerated()), id: \.offset) { idx, child in
                    SDUIBlock(node: child, source: source, selectedCategory: $selectedCategory, activeFilterTags: $activeFilterTags, onOpenFilter: onOpenFilter)
                        .progressiveReveal(index: idx)
                }
            }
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
    var item: CatalogItem
    var aspectRatio: Double

    var body: some View {
        let width: CGFloat = 292
        let height = width / CGFloat(aspectRatio)
        let palette = ArtworkColorExtractor.deterministicPalette(for: item.title)

        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            palette.first ?? app.theme.primaryColor,
                            app.theme.activeColor.opacity(0.92)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if let cover = item.coverURL, let url = MediaLocator.url(for: cover) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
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
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(.caption)
                    .opacity(0.88)
                    .lineLimit(2)
            }
            .foregroundStyle(.white)
            .padding(20)
        }
        .frame(width: width, height: height)
        .shadow(color: app.theme.activeColor.opacity(0.16), radius: 14, y: 8)
    }
}

private struct SDUIParallaxBanner: View {
    @Environment(AppModel.self) private var app
    var item: CatalogItem
    var height: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [app.theme.primaryColor.opacity(0.32), app.theme.activeColor.opacity(0.22)],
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
                    .foregroundStyle(app.theme.activeColor)
                    .frame(width: 60, height: 60)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.headline.weight(.bold))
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
                    .foregroundStyle(app.theme.activeColor)
            }
            .padding(18)
        }
        .frame(height: height)
        .visualEffect { content, proxy in
            let minY = proxy.frame(in: .scrollView).minY
            return content.offset(y: minY > 0 ? -minY * 0.14 : 0)
        }
    }
}

// MARK: - Player Router

struct PlayerHost: View {
    var sourceID: SourceID
    var item: CatalogItem
    @Environment(AppModel.self) private var app

    var body: some View {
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

struct VaultView: View {
    @Environment(AppModel.self) private var app
    @State private var filterKind: MediaKind? = nil
    @State private var showCreateCollection = false
    @State private var showImportPlaylist = false
    @State private var showQRScanner = false
    @State private var shareCollection: VaultCollection?
    @State private var showPINAlert = false
    @State private var pinInput = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    vaultHeader
                        .progressiveReveal(index: 0)

                    kindFilterBar
                        .progressiveReveal(index: 1)

                    collectionsSection
                        .progressiveReveal(index: 2)

                    savedItemsSection
                        .progressiveReveal(index: 3)
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .background(app.theme.backgroundColor.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                if case .item(let source, let id) = route,
                   let sid = app.sources.first(where: { $0.id.rawValue == source })?.id,
                   let item = app.item(sourceID: sid, itemID: id) {
                    PlayerHost(sourceID: sid, item: item)
                }
            }
            .sheet(isPresented: $showCreateCollection) { CreateCollectionSheet() }
            .sheet(item: $shareCollection) { col in PublicPlaylistShareSheet(collection: col) }
            .sheet(isPresented: $showQRScanner) {
                QRScannerSheet { code in
                    if !app.importPublicPlaylistPayload(code) {
                        app.showHUD("Mã QR không phải Playlist Meine")
                    }
                }
            }
            .sheet(isPresented: $showImportPlaylist) {
                DocumentPicker(contentTypes: [.json, .data]) { url in
                    if let text = try? String(contentsOf: url, encoding: .utf8),
                       app.importPublicPlaylistPayload(text) {
                        return
                    }
                    app.showHUD("Tệp JSON không phải danh sách Meine")
                }
            }
            .alert("Mở khóa Kho Riêng Tư", isPresented: $showPINAlert) {
                SecureField("Nhập mã PIN", text: $pinInput)
                Button("Mở khóa") {
                    Task {
                        let ok = await app.unlockPrivateVault(pin: pinInput)
                        pinInput = ""
                        if !ok { app.showHUD("Mã PIN không đúng") }
                    }
                }
                Button("Hủy", role: .cancel) { pinInput = "" }
            }
        }
    }

    private var vaultHeader: some View {
        HStack {
            Text("Thư viện")
                .font(.system(.largeTitle, design: .serif, weight: .bold))
                .foregroundStyle(app.theme.inkColor)
            Spacer()
            HStack(spacing: 2) {
                IconButton(
                    systemName: app.privateVaultUnlocked ? "lock.open.fill" : BiometricAuth.symbolName,
                    tooltip: app.privateVaultUnlocked ? "Khóa Kho Riêng Tư" : "Mở Kho Riêng Tư (Face ID / PIN)",
                    isActive: app.privateVaultUnlocked
                ) {
                    if app.privateVaultUnlocked {
                        app.lockPrivateVault()
                        app.showHUD("Đã khóa Kho Riêng Tư")
                    } else {
                        Task {
                            let ok = await app.unlockPrivateVault(pin: nil)
                            if !ok && app.privateVaultPINHash != nil {
                                showPINAlert = true
                            }
                        }
                    }
                }
                IconButton(systemName: "qrcode.viewfinder", tooltip: "Quét QR nạp Playlist Public") {
                    showQRScanner = true
                }
                IconButton(systemName: "folder.badge.plus", tooltip: "Tạo Danh sách / Album") {
                    showCreateCollection = true
                }
            }
            .foregroundStyle(app.theme.inkColor)
            .padding(.horizontal, 4)
            .liquidGlassCapsule(border: app.theme.hairlineBorderColor)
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
                .foregroundStyle(on ? .white : app.theme.inkColor)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frame(minHeight: 38)
                .background(on ? app.theme.activeColor : app.theme.elevatedSurfaceColor, in: Capsule())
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
                    showImportPlaylist = true
                } label: {
                    Image(systemName: "square.and.arrow.down")
                        .font(.subheadline)
                        .foregroundStyle(app.theme.activeColor)
                }
                .accessibilityLabel("Nhập tệp Playlist JSON")
            }

            if cols.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "rectangle.stack.badge.plus")
                        .font(.title3)
                        .foregroundStyle(app.theme.activeColor)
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
                        Image(systemName: col.collectionKind.symbol)
                            .font(.title3)
                            .foregroundStyle(col.isPrivate ? .orange : app.theme.activeColor)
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
                            Text("\(col.collectionKind.title) · \(col.items.count) mục")
                                .font(.caption)
                                .foregroundStyle(app.theme.secondaryInkColor)
                        }
                        Spacer()
                        if !col.isPrivate {
                            IconButton(systemName: "qrcode", tooltip: "Chia sẻ Public QR / JSON") {
                                shareCollection = col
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
                                .foregroundStyle(app.theme.activeColor)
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

private struct CreateCollectionSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var collectionKind: VaultCollectionKind = .playlist
    @State private var mediaKind: MediaKind = .music
    @State private var isPrivate = false
    @State private var selectedRefs: Set<MediaRef> = []

    var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin danh sách") {
                    TextField("Tên danh sách / Album…", text: $title)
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
                        .tint(app.theme.activeColor)
                }

                Section("Chọn nội dung từ Thư viện") {
                    if app.vault.isEmpty {
                        Text("Chưa có mục nào trong Thư viện riêng.").foregroundStyle(.secondary)
                    } else {
                        ForEach(app.vault) { rec in
                            let ref = MediaRef(sourceID: rec.sourceID, itemID: ItemID(rawValue: rec.itemID), kind: rec.kind)
                            let picked = selectedRefs.contains(ref)
                            Button {
                                if picked { selectedRefs.remove(ref) } else { selectedRefs.insert(ref) }
                            } label: {
                                HStack {
                                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(picked ? app.theme.activeColor : .secondary)
                                    Text(rec.title)
                                    Spacer()
                                }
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
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(app.theme.activeColor)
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
                ForEach(recent, id: \.updatedAt) { snapshot in
                    if let item = app.item(sourceID: snapshot.ref.sourceID, itemID: snapshot.ref.itemID.rawValue) {
                        NavigationLink(value: Route.item(snapshot.ref.sourceID.rawValue, item.id)) {
                            HStack(spacing: 12) {
                                Image(systemName: item.symbol)
                                    .font(.title3)
                                    .foregroundStyle(app.theme.activeColor)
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
                                            .tint(app.theme.activeColor)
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
            .background(app.theme.backgroundColor.ignoresSafeArea())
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
