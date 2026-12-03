import SwiftUI
import UIKit

struct MangaReaderView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let sourceID: SourceID
    let item: CatalogItem

    private struct LoadedMangaChapter: Identifiable {
        let chapterIndex: Int
        let item: CatalogItem
        let cache: MangaRingBufferCache
        var resolvedPageCount: Int
        var id: String { item.id }
        var pageCount: Int { resolvedPageCount > 0 ? resolvedPageCount : MangaPageSynth.placeholderCount }
        var hasExternalMedia: Bool { resolvedPageCount > 0 }
    }

    private enum MangaModal: String, Identifiable {
        case mode, zone, filter, scroll, chapters
        var id: String { rawValue }
    }

    // Tachimanga Continuous Multi-Chapter State
    @State private var seriesChapters: [CatalogItem] = []
    @State private var activeChapterIndex = 0
    @State private var loadedChapters: [LoadedMangaChapter] = []
    @State private var appendingNextChapter = false
    @State private var chapterStreamGeneration = 0
    @State private var chapterListDescending = false

    @State private var mode: ReadingMode = .webtoon
    @State private var zonePreset: TapZonePreset = .kindle
    @State private var pageIndex = 0
    @State private var pageScrubPreview: Int?
    @State private var isScrubbing = false
    @State private var suppressWebtoonAppearUntil: Date = .distantPast
    @State private var webtoonJumpID: MangaChapterPageID?
    @State private var webtoonOffset: CGFloat = 0
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var webtoonGap: Double = 0
    @State private var horizontalPadding: Double = 0
    @State private var chromeVisible = true
    @State private var viewportWidth: CGFloat = 390

    // Unified Modal Router (Zero sibling sheet collisions)
    @State private var activeModal: MangaModal?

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

    private var pageCount: Int {
        activeChapter?.pageCount ?? MangaPageSynth.placeholderCount
    }

    private var hasPreviousChapter: Bool {
        activeChapterIndex > 0 && !seriesChapters.isEmpty
    }

    private var hasNextChapter: Bool {
        activeChapterIndex + 1 < seriesChapters.count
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
                    let activeCyan = Color(hex: app.theme.darkFilledAccentHex)
                    let pillShape = app.theme.uiTemplate.pillShape()
                    VStack {
                        Spacer()
                        Button {
                            fastScrollActive = false
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "bolt.fill")
                                    .foregroundStyle(activeCyan)
                                Text("Đang cuộn nhanh · Chạm để dừng")
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(
                                pillShape
                                    .fill(Color(hex: "#0D1018").opacity(0.84))
                                    .background(.ultraThinMaterial, in: pillShape)
                                    .overlay(pillShape.strokeBorder(activeCyan.opacity(0.55), lineWidth: 0.9))
                            )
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
                        HStack(spacing: 8) {
                            Spacer()
                            // In paged modes, offer 1-tap Next Chapter button on the final page (just like Tachimanga!)
                            if mode != .webtoon && pageIndex >= max(pageCount - 1, 0) && hasNextChapter {
                                Button {
                                    HapticTap.medium()
                                    Task { await switchToChapter(activeChapterIndex + 1, startAtLastPage: false) }
                                } label: {
                                    HStack(spacing: 5) {
                                        Text("Chương tiếp")
                                            .font(.caption2.weight(.bold))
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.weight(.bold))
                                    }
                                    .foregroundStyle(app.theme.filledAccentInkColor)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 36)
                                    .background(app.theme.filledAccentColor.opacity(0.95), in: Capsule())
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }

                            HStack(spacing: 6) {
                                if seriesChapters.count > 1 {
                                    Text("Ch.\(activeChapterIndex + 1)")
                                        .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex))
                                    Text("·")
                                        .foregroundStyle(.white.opacity(0.45))
                                }
                                Text("\(min(pageIndex + 1, pageCount)) / \(pageCount)")
                                    .foregroundStyle(.white.opacity(0.94))
                            }
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(Color.black.opacity(0.66))
                                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.7))
                            )
                            .allowsHitTesting(false)
                        }
                        .padding(.trailing, 14)
                        .padding(.bottom, max(insets.bottom, 10) + 6)
                    }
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
        .sheet(item: $activeModal) { modal in
            switch modal {
            case .mode:
                DrawerChrome { modeDrawerContent }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                    .presentationBackground(.ultraThinMaterial)
            case .zone:
                DrawerChrome { zoneDrawerContent }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                    .presentationBackground(.ultraThinMaterial)
            case .filter:
                DrawerChrome { filterDrawerContent }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                    .presentationBackground(.ultraThinMaterial)
            case .scroll:
                DrawerChrome { scrollDrawerContent }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                    .presentationBackground(.ultraThinMaterial)
            case .chapters:
                chapterListSheet
            }
        }
        .task { await bootstrap() }
        .task { await periodicAutosave() }
        .task(id: autoscroll || fastScrollActive) { await runAutoScrollLoop() }
        .task(id: autoscroll && stopMinutes != nil) { await runCountdownTimer() }
        .onChange(of: pageIndex) { _, newIdx in
            if let chap = activeChapter {
                Task { await chap.cache.updateWindow(around: newIdx, autoCrop: autoCrop) }
            }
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

    // MARK: - Reading Stages (Tachimanga Continuous Multi-Chapter Webtoon + Seamless Paged Modes)

    @ViewBuilder
    private func stage(in size: CGSize) -> some View {
        let dual = mode == .dualPage && size.width > 640
        if mode == .webtoon {
            webtoonStage(size: size)
        } else if let chap = activeChapter {
            if dual {
                dualSpreadStage(chapter: chap, size: size)
            } else if mode == .singleVertical {
                singleVerticalStage(chapter: chap, size: size)
            } else {
                horizontalPagerStage(chapter: chap, size: size)
            }
        } else {
            ProgressView()
                .frame(width: size.width, height: size.height)
        }
    }

    private func webtoonStage(size: CGSize) -> some View {
        let contentWidth = max(120, size.width - CGFloat(horizontalPadding * 2))
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: webtoonGap) {
                    // Tachimanga top Previous Chapter banner if user started mid-series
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
                                        .foregroundStyle(app.theme.hsbInkColor)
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
                                    .fill(app.theme.elevatedSurfaceColor.opacity(0.65))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.8)
                                    )
                            )
                            .padding(.horizontal, 16)
                            .padding(.top, 56)
                            .padding(.bottom, 12)
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(loadedChapters) { chapter in
                        ForEach(0..<chapter.pageCount, id: \.self) { index in
                            let slotID = MangaChapterPageID(chapterID: chapter.item.id, pageIndex: index)
                            pageSlot(chapter: chapter, index: index, width: contentWidth, height: nil)
                                .id(slotID)
                                .onAppear {
                                    handleWebtoonPageAppear(chapter: chapter, pageIndex: index)
                                }
                        }

                        // Tachimanga-style Chapter Transition Divider Card between continuous chapters
                        tachimangaChapterDivider(after: chapter)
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

    private func tachimangaChapterDivider(after chapter: LoadedMangaChapter) -> some View {
        let nextIndex = chapter.chapterIndex + 1
        let nextChapter: CatalogItem? = seriesChapters.indices.contains(nextIndex) ? seriesChapters[nextIndex] : nil
        let isNextAlreadyLoaded = loadedChapters.contains(where: { $0.chapterIndex == nextIndex })

        return VStack(spacing: 14) {
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(app.theme.successColor)
                    Text("Đã đọc xong")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(app.theme.hsbSecondaryInkColor)
                }
                Text(chapter.item.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(app.theme.hsbInkColor)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            if let nextChapter {
                Rectangle()
                    .fill(app.theme.hairlineBorderColor)
                    .frame(width: 120, height: 1)

                VStack(spacing: 6) {
                    Text("Chương tiếp theo")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                    Text(nextChapter.title)
                        .font(.callout.weight(.bold))
                        .foregroundStyle(app.theme.hsbInkColor)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)

                    if isNextAlreadyLoaded {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.down")
                            Text("Vuốt xuống để đọc tiếp")
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(app.theme.hsbSecondaryInkColor)
                        .padding(.top, 2)
                    } else if appendingNextChapter {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Đang nạp \(nextChapter.title)…")
                                .font(.caption)
                                .foregroundStyle(app.theme.hsbSecondaryInkColor)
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
                        .foregroundStyle(app.theme.hsbSecondaryInkColor)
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
                .fill(app.theme.elevatedSurfaceColor.opacity(0.72))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.9)
                )
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 20)
        .onAppear {
            if nextChapter != nil && !isNextAlreadyLoaded {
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
        Task { await chapter.cache.updateWindow(around: idx, autoCrop: autoCrop) }

        // Automatically preload & append the next chapter when nearing the bottom of the last loaded chapter!
        if let lastLoaded = loadedChapters.last,
           chapter.chapterIndex == lastLoaded.chapterIndex,
           idx >= max(0, chapter.pageCount - 3),
           chapter.chapterIndex + 1 < seriesChapters.count {
            Task { await appendNextChapterIfNeeded() }
        }
    }

    private func singleVerticalStage(chapter: LoadedMangaChapter, size: CGSize) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(0..<chapter.pageCount, id: \.self) { index in
                    pageSlot(chapter: chapter, index: index, width: max(120, size.width - CGFloat(horizontalPadding * 2)), height: size.height)
                        .frame(width: size.width, height: size.height)
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .id(chapter.item.id)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: Binding<Int?>(
            get: { pageIndex },
            set: { if let val = $0 { pageIndex = min(max(val, 0), max(chapter.pageCount - 1, 0)) } }
        ))
    }

    /// Horizontal LTR & RTL pager (keeps indices 0..<pageCount unreversed and uses layoutDirection for true RTL).
    private func horizontalPagerStage(chapter: LoadedMangaChapter, size: CGSize) -> some View {
        TabView(selection: Binding(
            get: { min(max(pageIndex, 0), max(chapter.pageCount - 1, 0)) },
            set: { pageIndex = min(max($0, 0), max(chapter.pageCount - 1, 0)) }
        )) {
            ForEach(0..<chapter.pageCount, id: \.self) { index in
                pageSlot(chapter: chapter, index: index, width: max(120, size.width - CGFloat(horizontalPadding * 2)), height: size.height)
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
                    dualSlot(chapter: chapter, index: left, width: halfW, height: size.height)
                    dualSlot(chapter: chapter, index: right, width: halfW, height: size.height)
                }
                .environment(\.layoutDirection, .leftToRight)
                .tag(start)
            }
        }
        .id(chapter.item.id)
        .tabViewStyle(.page(indexDisplayMode: .never))
    }

    @ViewBuilder
    private func dualSlot(chapter: LoadedMangaChapter, index: Int, width: CGFloat, height: CGFloat) -> some View {
        if index >= 0 && index < chapter.pageCount {
            pageSlot(chapter: chapter, index: index, width: width, height: height)
                .frame(width: width, height: height)
        } else {
            app.theme.backgroundColor.frame(width: width, height: height)
        }
    }

    @ViewBuilder
    private func pageSlot(chapter: LoadedMangaChapter, index: Int, width: CGFloat, height: CGFloat?) -> some View {
        if chapter.hasExternalMedia {
            MangaCachedPageView(
                chapterID: chapter.item.id,
                cache: chapter.cache,
                index: index,
                autoCrop: autoCrop,
                smartInvert: smartInvert,
                enhance: enhanceUnsharp,
                width: width,
                height: height
            )
        } else {
            MangaSynthPage(index: index, total: chapter.pageCount, crop: autoCrop)
                .modifier(MangaMetalFilterModifier(smartInvert: smartInvert, enhance: enhanceUnsharp))
                .frame(width: width, height: height ?? (width * 1.48))
                .clipped()
        }
    }

    private func handleTap(_ action: TapZoneAction, width: CGFloat) {
        switch action {
        case .menu:
            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) { chromeVisible.toggle() }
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
        let candidate = pageIndex + delta * strideStep
        if candidate >= pageCount {
            if hasNextChapter {
                Task { await switchToChapter(activeChapterIndex + 1, startAtLastPage: false) }
            }
            return
        }
        if candidate < 0 {
            if hasPreviousChapter {
                Task { await switchToChapter(activeChapterIndex - 1, startAtLastPage: true) }
            }
            return
        }
        pageIndex = min(max(candidate, 0), max(pageCount - 1, 0))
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
                        activeColor: activeCyan
                    ) {
                        persist()
                        dismiss()
                    }

                    Button {
                        if seriesChapters.count > 1 {
                            HapticTap.light()
                            activeModal = .chapters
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
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(activeCyan)
                                }
                            }
                            Text(
                                seriesChapters.count > 1
                                    ? "Ch. \(activeChapterIndex + 1)/\(seriesChapters.count) · Trang \(min(shownPage + 1, pageCount))/\(pageCount)"
                                    : "Trang \(min(shownPage + 1, pageCount)) / \(pageCount)"
                            )
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.82))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chương hiện tại: \(activeItem.title), trang \(min(shownPage + 1, pageCount)) trên \(pageCount)")

                    // 1-Tap Orientation Lock Cycle (Sensor -> Portrait -> Landscape) promoted directly to HUD
                    IconButton(
                        systemName: orientation.symbol,
                        tooltip: "Khóa hướng: \(orientation.accessibilityName)",
                        isActive: orientation != .sensor,
                        hierarchical: false,
                        activeColor: activeCyan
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
                .background(
                    app.theme.uiTemplate.pillShape()
                        .fill(hudSurface)
                        .background(.ultraThinMaterial, in: app.theme.uiTemplate.pillShape())
                        .overlay(app.theme.uiTemplate.pillShape().strokeBorder(hudStroke, lineWidth: 0.9))
                )
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                .padding(.horizontal, 14)
                .padding(.top, max(safeInsets.top, 12) + 6)

                Spacer()

                // BOTTOM TACHIMANGA READER HUD BAR (Prev Chapter · Interactive Scrubber · Next Chapter + Tool Row)
                VStack(spacing: 6) {
                    if pageCount > 1 || seriesChapters.count > 1 {
                        HStack(spacing: 6) {
                            if seriesChapters.count > 1 {
                                IconButton(
                                    systemName: "backward.end.fill",
                                    tooltip: "Chương trước",
                                    hierarchical: false,
                                    activeColor: activeCyan
                                ) {
                                    guard hasPreviousChapter else { return }
                                    Task { await switchToChapter(activeChapterIndex - 1, startAtLastPage: false) }
                                }
                                .opacity(hasPreviousChapter ? 1.0 : 0.32)
                                .disabled(!hasPreviousChapter)
                            }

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
                            .disabled(pageCount <= 1)
                            .accessibilityLabel("Thanh chuyển nhanh trang truyện")

                            Text("\(pageCount)")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(Color.white.opacity(0.74))
                                .frame(minWidth: 24, alignment: .trailing)

                            if seriesChapters.count > 1 {
                                IconButton(
                                    systemName: "forward.end.fill",
                                    tooltip: "Chương tiếp theo",
                                    hierarchical: false,
                                    activeColor: activeCyan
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
                            activeColor: activeCyan
                        ) {
                            activeModal = .filter
                        }
                        IconButton(
                            systemName: "timer",
                            tooltip: "Tự cuộn & Hẹn giờ tắt",
                            isActive: autoscroll,
                            hierarchical: false,
                            activeColor: activeCyan
                        ) {
                            activeModal = .scroll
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

                        if activeItem.localArchivePath != nil {
                            Image(systemName: "doc.zipper")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(activeCyan)
                                .padding(.trailing, 2)
                                .accessibilityLabel("Đọc stream không giải nén")
                        }
                        IconButton(
                            systemName: app.inVault(sourceID: sourceID, item: activeItem) ? "bookmark.fill" : "bookmark",
                            tooltip: "Thư viện riêng",
                            isActive: app.inVault(sourceID: sourceID, item: activeItem),
                            hierarchical: false,
                            activeColor: activeCyan
                        ) {
                            app.toggleVault(sourceID: sourceID, item: activeItem)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                    .padding(.top, (pageCount > 1 || seriesChapters.count > 1) ? 0 : 4)
                }
                .background(
                    app.theme.uiTemplate.cardShape()
                        .fill(hudSurface)
                        .background(.ultraThinMaterial, in: app.theme.uiTemplate.cardShape())
                        .overlay(
                            app.theme.uiTemplate.cardShape()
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
                .background(
                    app.theme.uiTemplate.pillShape()
                        .fill(Color(hex: "#0D1018").opacity(0.84))
                        .background(.ultraThinMaterial, in: app.theme.uiTemplate.pillShape())
                        .overlay(app.theme.uiTemplate.pillShape().strokeBorder(activeCyan.opacity(0.55), lineWidth: 0.9))
                )
                .padding(.trailing, 20)
                .padding(.top, max(safeTop, 12) + (chromeVisible ? 64 : 8))
                .accessibilityLabel("Tự dừng sau \(TimeCodes.format(Double(remainingSeconds))), hẹn \(minutes) phút")
            }
            Spacer()
        }
        .allowsHitTesting(false)
    }

    // MARK: - Tachimanga Chapter List Drawer

    private var chapterListSheet: some View {
        let indexed = Array(seriesChapters.enumerated())
        let displayed = chapterListDescending ? Array(indexed.reversed()) : indexed

        return NavigationStack {
            List {
                ForEach(displayed, id: \.element.id) { idx, chap in
                    let isCurrent = idx == activeChapterIndex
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
                        activeModal = nil
                        Task { await switchToChapter(idx, startAtLastPage: false) }
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(chap.episode ?? (idx + 1))")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(isCurrent ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                                .frame(width: 34, height: 34)
                                .background(
                                    isCurrent ? app.theme.filledAccentColor : app.theme.filledAccentColor.opacity(0.16),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                Text(chap.title)
                                    .font(.subheadline.weight(isCurrent ? .bold : .medium))
                                    .foregroundStyle(isCurrent ? app.theme.filledAccentColor : .primary)
                                    .lineLimit(2)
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
                                }
                            }
                            Spacer()
                            if isCurrent {
                                Image(systemName: "book.fill")
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Danh sách chương (\(seriesChapters.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { activeModal = nil }
                }
                ToolbarItem(placement: .topBarTrailing) {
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
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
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

            Divider()

            Text("Màu nền").font(.subheadline.weight(.semibold))
            HSBColorMatrixView(color: $theme.background) { app.persistSoon() }
        }
    }

    private var zoneDrawerContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Bản đồ vùng chạm").font(.headline)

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
            Toggle("Bật tự cuộn", isOn: $autoscroll).tint(app.theme.filledAccentColor)

            HStack {
                Text("Tốc độ cuộn")
                Spacer()
                Text("\(Int(scrollSpeed)) pt/s").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: $scrollSpeed, in: 16...200, step: 4).tint(app.theme.filledAccentColor)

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

    private func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        chapterStreamGeneration &+= 1
        let gen = chapterStreamGeneration

        let hydrated = app.hydratedEpisodes(forSeriesID: item.seriesID, sourceID: sourceID)
        let resolved: [CatalogItem]
        if !hydrated.isEmpty, hydrated.contains(where: { $0.id == item.id }) {
            resolved = hydrated
        } else {
            let catalog = app.sources.first(where: { $0.id == sourceID })?.catalog ?? [item]
            resolved = MangaSeriesResolver.resolveChapters(for: item, in: catalog)
        }
        seriesChapters = resolved
        let startIdx = resolved.firstIndex(where: { $0.id == item.id }) ?? 0
        activeChapterIndex = startIdx

        let firstChap = await loadChapterModel(at: startIdx)
        guard chapterStreamGeneration == gen else { return }
        loadedChapters = [firstChap]
        restore(for: firstChap)
        await firstChap.cache.updateWindow(around: pageIndex, autoCrop: autoCrop)
    }

    private func loadChapterModel(at index: Int) async -> LoadedMangaChapter {
        var target = seriesChapters[index]
        if target.pageURLs.isEmpty && target.localArchivePath == nil && target.detailURL != nil {
            let resolvedPages = await MangaChapterPageResolver.resolvePages(for: target)
            if !resolvedPages.isEmpty {
                target.pageURLs = resolvedPages
                if seriesChapters.indices.contains(index) {
                    seriesChapters[index] = target
                }
            }
        }
        let cache = MangaRingBufferCache()
        let count = await cache.configure(archivePath: target.localArchivePath, pageURLs: target.pageURLs)
        return LoadedMangaChapter(chapterIndex: index, item: target, cache: cache, resolvedPageCount: count)
    }

    private func appendNextChapterIfNeeded() async {
        guard !appendingNextChapter,
              let last = loadedChapters.last else { return }
        let nextIdx = last.chapterIndex + 1
        guard seriesChapters.indices.contains(nextIdx),
              !loadedChapters.contains(where: { $0.chapterIndex == nextIdx }) else { return }

        appendingNextChapter = true
        let gen = chapterStreamGeneration
        defer { appendingNextChapter = false }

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

    private func switchToChapter(_ targetIndex: Int, startAtLastPage: Bool) async {
        guard seriesChapters.indices.contains(targetIndex) else { return }
        persist()
        chapterStreamGeneration &+= 1
        let gen = chapterStreamGeneration
        suppressWebtoonAppearUntil = Date().addingTimeInterval(0.45)

        // Evict existing chapter caches cleanly before focusing target chapter
        for chap in loadedChapters {
            await chap.cache.clearDecodedImages()
        }

        let targetChap = await loadChapterModel(at: targetIndex)
        guard chapterStreamGeneration == gen else {
            await targetChap.cache.clearDecodedImages()
            return
        }
        activeChapterIndex = targetIndex
        loadedChapters = [targetChap]
        let startPage = startAtLastPage ? max(0, targetChap.pageCount - 1) : 0
        pageIndex = startPage
        webtoonOffset = 0
        await targetChap.cache.updateWindow(around: startPage, autoCrop: autoCrop)
        if mode == .webtoon {
            webtoonJumpID = MangaChapterPageID(chapterID: targetChap.item.id, pageIndex: startPage)
        }
        app.showHUD(targetChap.item.title)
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
        let targetItem = activeItem
        let payload: ProgressPayload = (mode == .webtoon && loadedChapters.count <= 1)
            ? .mangaWebtoon(yOffset: Double(webtoonOffset))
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
    var chapterID: String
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
        .task(id: "\(chapterID)-\(index)-\(autoCrop)") {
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
