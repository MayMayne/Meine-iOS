import SwiftUI
import UIKit

struct MangaReaderView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let sourceID: SourceID
    let item: CatalogItem

    @State private var ringCache = MangaRingBufferCache()
    @State private var resolvedPageCount = 0
    @State private var mode: ReadingMode = .webtoon
    @State private var zonePreset: TapZonePreset = .kindle
    @State private var pageIndex = 0
    @State private var pageScrubPreview: Int?
    @State private var isScrubbing = false
    @State private var suppressWebtoonAppearUntil: Date = .distantPast
    @State private var webtoonJumpID: Int?
    @State private var webtoonOffset: CGFloat = 0
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var webtoonGap: Double = 0
    @State private var horizontalPadding: Double = 0
    @State private var chromeVisible = true
    @State private var viewportWidth: CGFloat = 390

    // Contextual drawers
    @State private var modeDrawer = false
    @State private var zoneDrawer = false
    @State private var filterDrawer = false
    @State private var scrollDrawer = false

    // Metal GPU Filters & Auto-Crop
    @State private var smartInvert = false
    @State private var enhanceUnsharp = false
    @State private var autoCrop = false
    @State private var orientation: MangaOrientationLock = .sensor

    // Auto-scroll & Timer & Hold-to-fast-scroll
    @State private var autoscroll = false
    @State private var fastScrollActive = false
    @State private var scrollSpeed: Double = 56
    @State private var stopMinutes: Int?
    @State private var remainingSeconds: Int = 0
    @State private var didRestore = false

    private var pageCount: Int {
        resolvedPageCount > 0 ? resolvedPageCount : MangaPageSynth.placeholderCount
    }

    private var hasExternalMedia: Bool {
        resolvedPageCount > 0
    }

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let size = CGSize(
                width: proxy.size.width + insets.leading + insets.trailing,
                height: proxy.size.height + insets.top + insets.bottom
            )
            ZStack {
                app.theme.backgroundColor.ignoresSafeArea()

                stage(in: size)
                    .coordinateSpace(name: "mangaStage")
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.42).onEnded { _ in
                            HapticTap.medium()
                            fastScrollActive.toggle()
                        }
                    )
                    .simultaneousGesture(
                        SpatialTapGesture(coordinateSpace: .named("mangaStage")).onEnded { value in
                            if fastScrollActive {
                                fastScrollActive = false
                                return
                            }
                            let x = value.location.x
                            // Preserve 24pt left/right edge deadzones for iOS Back & Control Center
                            guard x >= EdgeDeadzone.margin, x <= size.width - EdgeDeadzone.margin else { return }
                            let action = TapZoneMap.action(
                                preset: zonePreset,
                                x: x,
                                y: value.location.y,
                                width: size.width,
                                height: size.height
                            )
                            HapticTap.light()
                            handleTap(action, width: size.width)
                        }
                    )

                if fastScrollActive {
                    VStack {
                        Spacer()
                        Button {
                            fastScrollActive = false
                        } label: {
                            Label("Đang cuộn nhanh · Chạm để dừng", systemImage: "bolt.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(app.theme.filledAccentColor, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, max(insets.bottom, 20) + 64)
                    }
                }

                if chromeVisible {
                    chrome(safeInsets: insets)
                        .transition(.opacity)
                } else {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Text("\(min(pageIndex + 1, pageCount)) / \(pageCount)")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .fill(Color.black.opacity(0.62))
                                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7))
                                )
                                .padding(.trailing, 14)
                                .padding(.bottom, max(insets.bottom, 10) + 6)
                        }
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                if let stopMinutes, autoscroll {
                    timerBadge(minutes: stopMinutes, safeTop: insets.top)
                }
            }
            .ignoresSafeArea()
            .onChange(of: size.width) { _, w in viewportWidth = w }
            .onAppear { viewportWidth = size.width }
        }
        .preferredColorScheme(app.theme.hsbInk == .light ? .dark : .light)
        .background(app.theme.backgroundColor.ignoresSafeArea())
        .background(MangaOrientationHost(lock: orientation))
        .enableInteractivePopBack()
        .statusBarHidden(!chromeVisible)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .contextualDrawer(isPresented: $modeDrawer) { modeDrawerContent }
        .contextualDrawer(isPresented: $zoneDrawer) { zoneDrawerContent }
        .contextualDrawer(isPresented: $filterDrawer) { filterDrawerContent }
        .contextualDrawer(isPresented: $scrollDrawer) { scrollDrawerContent }
        .task { await bootstrap() }
        .task { await periodicAutosave() }
        .task(id: autoscroll || fastScrollActive) { await runAutoScrollLoop() }
        .task(id: autoscroll && stopMinutes != nil) { await runCountdownTimer() }
        .onChange(of: pageIndex) { _, newIdx in
            Task { await ringCache.updateWindow(around: newIdx, autoCrop: autoCrop) }
            persist()
        }
        .onChange(of: mode) { _, newMode in
            HapticTap.selection()
            if newMode != .webtoon {
                autoscroll = false
                fastScrollActive = false
            }
            persist()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive { persist() }
        }
        .onDisappear {
            autoscroll = false
            fastScrollActive = false
            persist()
        }
    }

    // MARK: - Reading Stages

    @ViewBuilder
    private func stage(in size: CGSize) -> some View {
        let dual = mode == .dualPage && size.width > 640
        if mode == .webtoon {
            webtoonStage(size: size)
        } else if dual {
            dualSpreadStage(size: size)
        } else if mode == .singleVertical {
            singleVerticalStage(size: size)
        } else {
            horizontalPagerStage(size: size)
        }
    }

    private func webtoonStage(size: CGSize) -> some View {
        let contentWidth = max(120, size.width - CGFloat(horizontalPadding * 2))
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: webtoonGap) {
                    ForEach(0..<pageCount, id: \.self) { index in
                        pageSlot(index: index, width: contentWidth, height: nil)
                            .id(index)
                            .onAppear {
                                if pageScrubPreview == nil && Date() >= suppressWebtoonAppearUntil {
                                    pageIndex = index
                                }
                                Task { await ringCache.updateWindow(around: index, autoCrop: autoCrop) }
                            }
                    }
                }
                .padding(.horizontal, horizontalPadding)
                .frame(maxWidth: .infinity)
            }
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y
            } action: { _, newY in
                webtoonOffset = max(0, newY)
            }
            .onChange(of: webtoonJumpID) { _, target in
                guard let target else { return }
                withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeInOut(duration: 0.22)) {
                    proxy.scrollTo(target, anchor: .top)
                }
                webtoonJumpID = nil
            }
        }
    }

    private func singleVerticalStage(size: CGSize) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(0..<pageCount, id: \.self) { index in
                    pageSlot(index: index, width: max(120, size.width - CGFloat(horizontalPadding * 2)), height: size.height)
                        .frame(width: size.width, height: size.height)
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: Binding<Int?>(
            get: { pageIndex },
            set: { if let val = $0 { pageIndex = min(max(val, 0), max(pageCount - 1, 0)) } }
        ))
    }

    /// Horizontal LTR & RTL pager (keeps indices 0..<pageCount unreversed and uses layoutDirection for true RTL).
    private func horizontalPagerStage(size: CGSize) -> some View {
        TabView(selection: Binding(
            get: { min(max(pageIndex, 0), max(pageCount - 1, 0)) },
            set: { pageIndex = min(max($0, 0), max(pageCount - 1, 0)) }
        )) {
            ForEach(0..<pageCount, id: \.self) { index in
                pageSlot(index: index, width: max(120, size.width - CGFloat(horizontalPadding * 2)), height: size.height)
                    .frame(width: size.width, height: size.height)
                    .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .environment(\.layoutDirection, mode.reversesDirection ? .rightToLeft : .leftToRight)
    }

    private func dualSpreadStage(size: CGSize) -> some View {
        let spreads = stride(from: 0, to: pageCount, by: 2).map { $0 }
        let halfW = max(100, (size.width - CGFloat(horizontalPadding * 2)) / 2)
        return TabView(selection: Binding(
            get: { min((pageIndex / 2) * 2, max(pageCount - 1, 0)) },
            set: { pageIndex = min(max($0, 0), max(pageCount - 1, 0)) }
        )) {
            ForEach(spreads, id: \.self) { start in
                HStack(spacing: 0) {
                    let left = mode.reversesDirection ? start + 1 : start
                    let right = mode.reversesDirection ? start : start + 1
                    dualSlot(index: left, width: halfW, height: size.height)
                    dualSlot(index: right, width: halfW, height: size.height)
                }
                .environment(\.layoutDirection, .leftToRight)
                .tag(start)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }

    @ViewBuilder
    private func dualSlot(index: Int, width: CGFloat, height: CGFloat) -> some View {
        if index >= 0 && index < pageCount {
            pageSlot(index: index, width: width, height: height)
                .frame(width: width, height: height)
        } else {
            app.theme.backgroundColor.frame(width: width, height: height)
        }
    }

    @ViewBuilder
    private func pageSlot(index: Int, width: CGFloat, height: CGFloat?) -> some View {
        if hasExternalMedia {
            MangaCachedPageView(
                cache: ringCache,
                index: index,
                autoCrop: autoCrop,
                smartInvert: smartInvert,
                enhance: enhanceUnsharp,
                width: width,
                height: height
            )
        } else {
            MangaSynthPage(index: index, total: pageCount, crop: autoCrop)
                .modifier(MangaMetalFilterModifier(smartInvert: smartInvert, enhance: enhanceUnsharp))
                .frame(width: width, height: height ?? (width * 1.48))
                .clipped()
        }
    }

    private func handleTap(_ action: TapZoneAction, width: CGFloat) {
        switch action {
        case .menu:
            withAnimation(MeineMotion.quickState) { chromeVisible.toggle() }
        case .next:
            step(forward: !mode.reversesDirection || mode == .webtoon || mode == .singleVertical, width: width)
        case .previous:
            step(forward: mode.reversesDirection && mode.isHorizontal, width: width)
        }
    }

    private func step(forward: Bool, width: CGFloat) {
        if mode == .webtoon {
            let delta: CGFloat = forward ? 520 : -520
            scrollPosition.scrollTo(y: max(0, webtoonOffset + delta))
            return
        }
        let delta = forward ? 1 : -1
        let strideStep = (mode == .dualPage && width > 640) ? 2 : 1
        pageIndex = min(max(pageIndex + delta * strideStep, 0), max(pageCount - 1, 0))
    }

    // MARK: - High-Contrast Safe-Area Aware Floating Reader HUD

    private var readingModeShortLabel: String {
        switch mode {
        case .webtoon: return "Webtoon"
        case .singleVertical: return "Cuộn dọc"
        case .singleHorizontalLTR: return "Trái → Phải"
        case .singleHorizontalRTL: return "Manga RTL"
        case .dualPage: return "Trang đôi"
        }
    }

    private func jumpToPage(_ target: Int) {
        let clamped = min(max(target, 0), max(pageCount - 1, 0))
        pageIndex = clamped
        if mode == .webtoon {
            suppressWebtoonAppearUntil = Date().addingTimeInterval(0.38)
            webtoonJumpID = clamped
        }
    }

    private func chrome(safeInsets: EdgeInsets) -> some View {
        let activeCyan = Color(hex: "#7DD3FC")
        let hudSurface = Color(hex: "#0D1018").opacity(0.88)
        let hudStroke = Color.white.opacity(0.24)
        let shownPage = pageScrubPreview ?? min(pageIndex, max(pageCount - 1, 0))
        let hasActiveFilter = smartInvert || enhanceUnsharp || autoCrop
        let statusBarScrim = app.theme.hsbInk == .light ? Color.black.opacity(0.50) : Color.white.opacity(0.56)

        return ZStack {
            // Polarity-aware subtle status bar scrim + bottom depth scrim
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
                .frame(height: max(safeInsets.bottom, 20) + 128)
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // TOP READER HUD BAR
                HStack(spacing: 6) {
                    IconButton(
                        systemName: "chevron.backward",
                        tooltip: "Quay lại",
                        hierarchical: false,
                        activeColor: activeCyan
                    ) {
                        persist()
                        dismiss()
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("Trang \(min(shownPage + 1, pageCount)) / \(pageCount)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.80))
                            .accessibilityLabel("Trang \(min(shownPage + 1, pageCount)) trên \(pageCount)")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    IconButton(
                        systemName: "rectangle.split.2x1",
                        tooltip: "Chế độ đọc & Màu HSB",
                        hierarchical: false,
                        activeColor: activeCyan
                    ) {
                        modeDrawer = true
                    }
                    IconButton(
                        systemName: "hand.tap",
                        tooltip: "Bản đồ vùng chạm",
                        hierarchical: false,
                        activeColor: activeCyan
                    ) {
                        zoneDrawer = true
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(hudSurface)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(hudStroke, lineWidth: 0.9))
                )
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                .padding(.horizontal, 14)
                .padding(.top, max(safeInsets.top, 12) + 6)

                Spacer()

                // BOTTOM READER HUD BAR (Interactive Scrubber + High-Contrast Tool Row)
                VStack(spacing: 6) {
                    if pageCount > 1 {
                        HStack(spacing: 10) {
                            Text("\(min(shownPage + 1, pageCount))")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(.white)
                                .frame(minWidth: 26, alignment: .leading)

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
                                            // VoiceOver adjustable swipe fires set without onEditingChanged
                                            pageScrubPreview = nil
                                            if idx != pageIndex {
                                                HapticTap.selection()
                                                jumpToPage(idx)
                                            }
                                        }
                                    }
                                ),
                                in: 0...Double(max(pageCount - 1, 1)),
                                step: 1,
                                onEditingChanged: { editing in
                                    isScrubbing = editing
                                    if editing {
                                        pageScrubPreview = min(pageIndex, max(pageCount - 1, 0))
                                    } else if let target = pageScrubPreview {
                                        HapticTap.selection()
                                        jumpToPage(target)
                                        pageScrubPreview = nil
                                    }
                                }
                            )
                            .tint(activeCyan)
                            .accessibilityLabel("Thanh chuyển nhanh trang truyện")

                            Text("\(pageCount)")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(Color.white.opacity(0.74))
                                .frame(minWidth: 26, alignment: .trailing)
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                    }

                    HStack(spacing: 4) {
                        IconButton(
                            systemName: "crop",
                            tooltip: "Bộ lọc Metal & Cắt viền",
                            isActive: hasActiveFilter,
                            hierarchical: false,
                            activeColor: activeCyan
                        ) {
                            filterDrawer = true
                        }
                        IconButton(
                            systemName: "timer",
                            tooltip: "Tự cuộn & Hẹn giờ tắt",
                            isActive: autoscroll,
                            hierarchical: false,
                            activeColor: activeCyan
                        ) {
                            scrollDrawer = true
                        }

                        Spacer(minLength: 4)

                        Button {
                            HapticTap.light()
                            modeDrawer = true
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
                                Capsule()
                                    .fill(Color.white.opacity(0.14))
                                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.7))
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Đổi chế độ đọc: \(mode.accessibilityName)")

                        Spacer(minLength: 4)

                        if item.localArchivePath != nil {
                            Image(systemName: "doc.zipper")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(activeCyan)
                                .padding(.trailing, 2)
                                .accessibilityLabel("Đọc stream không giải nén")
                        }
                        IconButton(
                            systemName: app.inVault(sourceID: sourceID, item: item) ? "bookmark.fill" : "bookmark",
                            tooltip: "Thư viện riêng",
                            isActive: app.inVault(sourceID: sourceID, item: item),
                            hierarchical: false,
                            activeColor: activeCyan
                        ) {
                            app.toggleVault(sourceID: sourceID, item: item)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                    .padding(.top, pageCount > 1 ? 0 : 4)
                }
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(hudSurface)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(hudStroke, lineWidth: 0.9)
                        )
                )
                .shadow(color: .black.opacity(0.45), radius: 16, y: 6)
                .padding(.horizontal, 14)
                .padding(.bottom, max(safeInsets.bottom, 12) + 4)
            }
        }
        // Force dark color scheme strictly on floating reader HUD so IconButton .primary ink is ALWAYS crisp white
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    private func timerBadge(minutes: Int, safeTop: CGFloat) -> some View {
        VStack {
            HStack {
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "timer")
                    Text(TimeCodes.format(Double(remainingSeconds))).monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(app.theme.filledAccentColor, in: Capsule())
                .padding(.trailing, 20)
                .padding(.top, max(safeTop, 12) + (chromeVisible ? 64 : 8))
                .accessibilityLabel("Tự dừng sau \(TimeCodes.format(Double(remainingSeconds))), hẹn \(minutes) phút")
            }
            Spacer()
        }
        .allowsHitTesting(false)
    }

    // MARK: - In-Context Drawers

    private var modeDrawerContent: some View {
        @Bindable var theme = app.theme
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
                            .foregroundStyle(active ? app.theme.activeColor : app.theme.hsbInkColor)
                        Text(reading.accessibilityName)
                            .font(.subheadline.weight(active ? .semibold : .regular))
                            .foregroundStyle(app.theme.hsbInkColor)
                        Spacer()
                        Image(systemName: active ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(active ? app.theme.activeColor : app.theme.hsbSecondaryInkColor)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(
                        active ? app.theme.primaryColor.opacity(0.22) : app.theme.elevatedSurfaceColor.opacity(0.5),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Đệm lề ngang (Padding)")
                    Spacer()
                    Text("\(Int(horizontalPadding)) pt").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: $horizontalPadding, in: 0...48, step: 2).tint(app.theme.filledAccentColor)

                if mode == .webtoon {
                    HStack {
                        Text("Khoảng cách giữa mảnh ảnh")
                        Spacer()
                        Text("\(Int(webtoonGap)) px").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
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
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(
                                selected ? app.theme.primaryColor.opacity(0.28) : app.theme.elevatedSurfaceColor.opacity(0.55),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            Text("Màu nền (12 màu HSB)").font(.subheadline.weight(.semibold))
            HSBColorMatrixView(color: $theme.background) { app.persistSoon() }
        }
    }

    private var zoneDrawerContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Bản đồ vùng chạm").font(.headline)

            TapZonePreviewCard(preset: zonePreset, accent: app.theme.filledAccentColor, primary: app.theme.primaryColor)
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
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? app.theme.activeColor : app.theme.hsbSecondaryInkColor)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(
                        selected ? app.theme.primaryColor.opacity(0.22) : app.theme.elevatedSurfaceColor.opacity(0.5),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var filterDrawerContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tăng tốc đồ họa Metal").font(.headline)

            Toggle("Smart Invert Shader (Đọc đêm giữ màu da)", isOn: $smartInvert).tint(app.theme.filledAccentColor)
            Text("Shader GPU đảo nền giấy trắng sang đen OLED nhưng bảo toàn tông màu da và tranh màu.")
                .font(.caption).foregroundStyle(.secondary)

            Toggle("Enhance Filter (Unsharp Mask tăng nét)", isOn: $enhanceUnsharp).tint(app.theme.filledAccentColor)
            Toggle("Tự động cắt viền trắng (Auto-Crop)", isOn: $autoCrop).tint(app.theme.filledAccentColor)
            Text("Quét biên ảnh để loại bỏ viền trắng thừa, mở rộng khung tranh sát chiều ngang màn hình.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var scrollDrawerContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tự động cuộn & Hẹn giờ tắt").font(.headline)
            Toggle("Bật tự cuộn", isOn: $autoscroll).tint(app.theme.filledAccentColor)

            HStack {
                Text("Tốc độ cuộn")
                Spacer()
                Text("\(Int(scrollSpeed)) pt/s").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: $scrollSpeed, in: 16...200, step: 4).tint(app.theme.filledAccentColor)

            Text("Hẹn giờ dừng tự cuộn (tránh ngủ quên)").font(.subheadline.weight(.semibold))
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
                            .background(active ? app.theme.filledAccentColor : app.theme.primaryColor.opacity(0.22), in: Capsule())
                            .foregroundStyle(active ? .white : app.theme.hsbInkColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dừng tự cuộn sau \(chip.minutes) phút")
                }
            }

            if stopMinutes != nil {
                Button("Hủy hẹn giờ") {
                    stopMinutes = nil
                    remainingSeconds = 0
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .foregroundStyle(app.theme.filledAccentColor)
            }

            Text("Mẹo: Nhấn giữ lên trang truyện để bật/tắt cuộn nhanh liên tục.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - Lifecycle & Persistence

    private func bootstrap() async {
        let count = await ringCache.configure(archivePath: item.localArchivePath, pageURLs: item.pageURLs)
        resolvedPageCount = count
        restore()
        await ringCache.updateWindow(around: pageIndex, autoCrop: autoCrop)
    }

    private func restore() {
        guard !didRestore else { return }
        didRestore = true
        let ref = app.mediaRef(sourceID: sourceID, item: item)
        guard let snapshot = app.progress(for: ref) else { return }
        switch snapshot.payload {
        case .mangaPaged(let page, _):
            pageIndex = min(max(page, 0), max(pageCount - 1, 0))
        case .mangaWebtoon(let yOffset):
            mode = .webtoon
            webtoonOffset = CGFloat(yOffset)
            Task {
                try? await Task.sleep(nanoseconds: 120_000_000)
                scrollPosition.scrollTo(y: CGFloat(yOffset))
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
        while (autoscroll || fastScrollActive) && !Task.isCancelled {
            let speed = fastScrollActive ? max(scrollSpeed * 2.6, 180) : scrollSpeed
            if mode == .webtoon {
                scrollPosition.scrollTo(y: webtoonOffset + CGFloat(speed / 30.0))
                try? await Task.sleep(nanoseconds: 33_333_333)
            } else {
                let secPerPage = max(1.0, 90.0 / max(speed, 16))
                try? await Task.sleep(nanoseconds: UInt64(secPerPage * 1_000_000_000))
                if autoscroll || fastScrollActive {
                    step(forward: true, width: viewportWidth)
                }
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
        let payload: ProgressPayload = (mode == .webtoon)
            ? .mangaWebtoon(yOffset: Double(webtoonOffset))
            : .mangaPaged(page: pageIndex, total: pageCount)
        app.saveProgress(ProgressSnapshot(ref: app.mediaRef(sourceID: sourceID, item: item), updatedAt: Date(), payload: payload))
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
            content.colorEffect(ShaderLibrary.meineSmartInvert(.float(1.0)))
        } else {
            content
        }
    }
}

private struct OptionalSharpen: ViewModifier {
    var enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            content.layerEffect(ShaderLibrary.meineEnhanceSharpen(.float(1.25)), maxSampleOffset: CGSize(width: 1, height: 1))
        } else {
            content
        }
    }
}

// MARK: - Async Ring-Buffer Page View

private struct MangaCachedPageView: View {
    var cache: MangaRingBufferCache
    var index: Int
    var autoCrop: Bool
    var smartInvert: Bool
    var enhance: Bool
    var width: CGFloat
    var height: CGFloat?

    @State private var uiImage: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let uiImage {
                let aspect = uiImage.size.width > 0 ? (uiImage.size.height / uiImage.size.width) : 1.45
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .modifier(MangaMetalFilterModifier(smartInvert: smartInvert, enhance: enhance))
                    .frame(width: width, height: height ?? (width * aspect))
            } else if failed {
                VStack(spacing: 8) {
                    Image(systemName: "photo").font(.title2)
                    Text("Không tải được trang \(index + 1)").font(.caption)
                }
                .foregroundStyle(.secondary)
                .frame(width: width, height: height ?? (width * 1.35))
            } else {
                ProgressView()
                    .frame(width: width, height: height ?? (width * 1.35))
            }
        }
        .task(id: "\(index)-\(autoCrop)") {
            failed = false
            let img = await cache.image(at: index, autoCrop: autoCrop)
            uiImage = img
            if img == nil { failed = true }
        }
    }
}

// MARK: - Accurate Tap Zone Visual Preview

private struct TapZonePreviewCard: View {
    var preset: TapZonePreset
    var accent: Color
    var primary: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(primary.opacity(0.14))
                switch preset {
                case .leftRight:
                    HStack(spacing: 2) {
                        zoneCell("Trước", color: primary.opacity(0.35), darkText: true).frame(width: w * 0.35)
                        zoneCell("Menu", color: Color.gray.opacity(0.22), darkText: true).frame(width: w * 0.30)
                        zoneCell("Tiếp", color: accent.opacity(0.82), darkText: false).frame(width: w * 0.35)
                    }
                case .outerEdges:
                    HStack(spacing: 2) {
                        zoneCell("Trước", color: primary.opacity(0.35), darkText: true).frame(width: w * 0.20)
                        zoneCell("Menu", color: Color.gray.opacity(0.22), darkText: true).frame(width: w * 0.60)
                        zoneCell("Tiếp", color: accent.opacity(0.82), darkText: false).frame(width: w * 0.20)
                    }
                case .kindle:
                    HStack(spacing: 2) {
                        zoneCell("Trước", color: primary.opacity(0.35), darkText: true).frame(width: w * 0.20)
                        VStack(spacing: 2) {
                            zoneCell("Menu (Trên)", color: Color.gray.opacity(0.24), darkText: true).frame(height: h * 0.22)
                            zoneCell("Tiếp (80% Kindle)", color: accent.opacity(0.85), darkText: false)
                        }
                    }
                case .lShape:
                    VStack(spacing: 2) {
                        HStack(spacing: 2) {
                            zoneCell("Trước", color: primary.opacity(0.35), darkText: true).frame(width: w * 0.30)
                            zoneCell("Menu", color: Color.gray.opacity(0.22), darkText: true).frame(width: w * 0.40)
                            zoneCell("Tiếp", color: accent.opacity(0.82), darkText: false).frame(width: w * 0.30)
                        }
                        .frame(height: h * 0.75)
                        zoneCell("Tiếp (Chữ L)", color: accent.opacity(0.82), darkText: false)
                            .frame(height: h * 0.25)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func zoneCell(_ title: String, color: Color, darkText: Bool) -> some View {
        ZStack {
            Rectangle().fill(color)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(darkText ? Color.primary : Color.white)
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

// MARK: - Orientation Controller

private struct MangaOrientationHost: UIViewControllerRepresentable {
    var lock: MangaOrientationLock

    func makeUIViewController(context: Context) -> MangaOrientationController {
        let controller = MangaOrientationController()
        controller.lock = lock
        return controller
    }

    func updateUIViewController(_ controller: MangaOrientationController, context: Context) {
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
        setNeedsUpdateOfSupportedInterfaceOrientations()
        guard let scene = view.window?.windowScene else { return }
        let mask: UIInterfaceOrientationMask
        switch lock {
        case .portrait: mask = .portrait
        case .landscape: mask = .landscapeRight
        case .sensor: mask = .all
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }
}
