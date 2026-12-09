import AVFoundation
import AVKit
import Observation
import SwiftUI
import UIKit

struct ShortsFeedView: View {
    var sourceID: SourceID
    var items: [CatalogItem]
    var startID: String
    var initialLockedSeriesTitle: String? = nil
    var isFullScreenCover: Bool = false

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum ShortsModal: Identifiable {
        case seriesPlaylist
        case comments
        case share(String)

        var id: String {
            switch self {
            case .seriesPlaylist: return "seriesPlaylist"
            case .comments: return "comments"
            case .share(let t): return "share-\(t)"
            }
        }
    }

    private enum ShortResolutionStatus: Equatable {
        case resolving
        case failed(String)
    }

    @State private var feedItems: [CatalogItem]
    @State private var lockedSeriesTitle: String?
    @State private var activeID: String?
    @State private var skipNextResumeOnAttach = false
    @State private var autoScrollNext = false
    @State private var liked: Set<String> = []
    @State private var hearts: [String: Int] = [:]
    @State private var commentsByItem: [String: [String]] = [:]
    @State private var playbackClockState = ShortsPlaybackClock()
    @State private var pausedIndicator = false
    @State private var cleanMode = false
    @State private var heartBursts: [ShortsHeartBurst] = []
    @State private var lastTapTime: Date = .distantPast
    @State private var lastHold2xEndedAt: Date = .distantPast
    @State private var singleTapTask: Task<Void, Never>?
    @State private var backgroundPauseTask: Task<Void, Never>?
    @State private var navToken = UUID()
    @State private var activeModal: ShortsModal?
    @State private var commentDraft = ""
    private struct ResolvedShortStream {
        var url: URL
        var expiresAt: Date?

        var isExpired: Bool {
            if let expiresAt { return Date() >= expiresAt }
            return false
        }
    }

    @State private var resolvedStreams: [String: ResolvedShortStream] = [:]
    @State private var resolvedUpstreamURLs: [String: URL] = [:]
    @State private var hydratedSeriesByKey: [String: [CatalogItem]] = [:]
    @State private var resolutionStatusByID: [String: ShortResolutionStatus] = [:]
    @State private var resolveTask: Task<Void, Never>?
    @State private var preResolveTask: Task<Void, Never>?
    @State private var resolveGen: UInt64 = 0
    @State private var selectedSeriesEdition: String? = nil
    @GestureState private var isHolding2x = false

    private let pool = ShortsPlayerPool.shared

    init(
        sourceID: SourceID,
        items: [CatalogItem],
        startID: String,
        initialLockedSeriesTitle: String? = nil,
        isFullScreenCover: Bool = false
    ) {
        self.sourceID = sourceID
        self.items = items
        self.startID = startID
        self.initialLockedSeriesTitle = initialLockedSeriesTitle
        self.isFullScreenCover = isFullScreenCover
        self._feedItems = State(initialValue: items)
        self._lockedSeriesTitle = State(initialValue: initialLockedSeriesTitle)
    }

    private var currentItem: CatalogItem? {
        feedItems.first(where: { $0.id == activeID }) ?? feedItems.first
    }

    var body: some View {
        GeometryReader { geo in
            let rawInsets = geo.safeAreaInsets
            let size = CGSize(
                width: geo.size.width + rawInsets.leading + rawInsets.trailing,
                height: geo.size.height + rawInsets.top + rawInsets.bottom
            )
            let insets = MeineSafeArea.resolved(rawInsets, size: size)
            let isLandscape = size.width > size.height

            ZStack {
                Color.black.ignoresSafeArea()
                if feedItems.isEmpty {
                    emptyView
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(feedItems) { item in
                                shortCard(item, size: size, insets: insets, isLandscape: isLandscape)
                                    .frame(width: size.width, height: size.height)
                                    .id(item.id)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $activeID)
                }

                if !cleanMode {
                    topBar(safeTop: insets.top, insets: insets, isLandscape: isLandscape)
                        .transition(.opacity)
                } else {
                    cleanModeRestoreOverlay(insets: insets, isLandscape: isLandscape)
                        .transition(.opacity)
                }

                if isHolding2x {
                    VStack {
                        HStack(spacing: 5) {
                            Image(systemName: "forward.fill")
                                .font(.caption2.weight(.bold))
                            Text("2x")
                                .font(.caption.monospacedDigit().weight(.bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .meinePlayerGlassCapsule(tone: .pill)
                        .padding(.top, max(insets.top, 14) + 8)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .enableInteractivePopBack()
        .preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .statusBarHidden(true)
        .onAppear(perform: boot)
        .onChange(of: autoScrollNext) { _, enabled in
            pool.autoLoop = !(enabled || lockedSeriesTitle != nil)
            if app.shortsDefaults.autoScrollNext != enabled {
                app.shortsDefaults.autoScrollNext = enabled
                app.persistSoon()
            }
        }
        .onChange(of: lockedSeriesTitle) { _, locked in
            pool.autoLoop = !(autoScrollNext || locked != nil)
            pool.recordFeedContext(sourceID: sourceID, items: feedItems, activeID: activeID, lockedSeriesTitle: locked)
        }
        .onChange(of: cleanMode) { _, clean in
            if app.shortsDefaults.cleanMode != clean {
                app.shortsDefaults.cleanMode = clean
                app.persistSoon()
            }
        }
        .onChange(of: isHolding2x) { wasHolding, holding in
            if holding {
                singleTapTask?.cancel()
                singleTapTask = nil
                HapticTap.light()
                pool.setRate(2.0)
            } else {
                if wasHolding {
                    lastHold2xEndedAt = Date()
                }
                pool.setRate(1.0)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                backgroundPauseTask?.cancel()
                backgroundPauseTask = nil
            } else if phase == .background {
                if let activeID { persist(activeID) }
                // Give iOS automatic inline PiP 400ms to engage before pausing non-PiP background playback!
                backgroundPauseTask?.cancel()
                backgroundPauseTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    guard !Task.isCancelled else { return }
                    if !pool.isPiPActive && !pool.pendingPiPStart && UIApplication.shared.applicationState == .background {
                        pool.pause()
                    }
                }
            }
        }
        .onDisappear {
            singleTapTask?.cancel()
            backgroundPauseTask?.cancel()
            backgroundPauseTask = nil
            resolveTask?.cancel()
            preResolveTask?.cancel()
            playbackClockState.clearScrub()
            if !isFullScreenCover && pool.activeNavigationToken == navToken {
                pool.activeNavigationToken = nil
            }
            pool.onPlayToEnd = nil
            pool.autoLoop = true
            pool.setRate(1.0)
            if let activeID { persist(activeID) }
            let keepPiP = pool.isPiPActive || pool.pendingPiPStart || pool.isFullscreenRestorePresented
            if !keepPiP {
                pool.setInlineAutoPiPEnabled(false)
                pool.pause()
            }
        }
        .onChange(of: activeID) { old, new in
            singleTapTask?.cancel()
            playbackClockState.clearScrub()
            heartBursts.removeAll()
            pool.setRate(1.0)
            if let old, old != new { persist(old) }
            pool.recordFeedContext(sourceID: sourceID, items: feedItems, activeID: new, lockedSeriesTitle: lockedSeriesTitle)
            if let new, old != new {
                let shouldResume = !skipNextResumeOnAttach
                skipNextResumeOnAttach = false
                attach(new, resume: shouldResume)
            }
        }
        .task { await playbackClock() }
        .sheet(item: $activeModal) { modal in
            switch modal {
            case .seriesPlaylist:
                seriesPlaylistSheet
            case .comments:
                commentsSheet
            case .share(let title):
                ShareSheet(items: [title])
            }
        }
    }

    // MARK: - Top Floating Controls (TikTok Feed Mode + System PiP + Auto-Scroll + Series Playlist)

    private func topBar(safeTop: CGFloat, insets: EdgeInsets, isLandscape: Bool) -> some View {
        let currentIndex = feedItems.firstIndex(where: { $0.id == activeID }) ?? 0
        let feedAccent = Color(hex: app.theme.darkFilledAccentHex)
        let pillShape = app.theme.uiTemplate.pillShape()

        return ShortsScrubDimContainer(clock: playbackClockState, reduceMotion: reduceMotion, dimmedOpacity: 0.0) {
            VStack {
                MeineGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        IconButton(systemName: "chevron.backward", tooltip: "Quay lại", hierarchical: false, activeColor: feedAccent) {
                            if let activeID { persist(activeID) }
                            dismiss()
                        }
                        .meinePlayerGlassCircle(tone: .orb, interactive: true)

                        Spacer(minLength: 4)

                        // Center TikTok Feed Pill: shows "Đề xuất" or active Series Playlist with 1-tap return!
                        if let lockedTitle = lockedSeriesTitle {
                            HStack(spacing: 6) {
                                Image(systemName: "rectangle.stack.fill")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(feedAccent)
                                Text(lockedTitle)
                                    .font(.caption.weight(.bold))
                                    .lineLimit(1)
                                if initialLockedSeriesTitle == nil {
                                    Button {
                                        HapticTap.light()
                                        returnToContinuousFeed()
                                    } label: {
                                        Text("Đề xuất")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(Color.white.opacity(0.92), in: Capsule())
                                            .frame(minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Quay lại luồng Đề xuất liên tục")
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.leading, 12)
                            .padding(.trailing, initialLockedSeriesTitle == nil ? 6 : 12)
                            .frame(minHeight: 44)
                            .meinePlayerGlass(in: pillShape, cornerRadius: 999, tone: .pill, interactive: true)
                        } else if feedItems.count > 1 {
                            HStack(spacing: 5) {
                                Text("Đề xuất")
                                    .font(.caption.weight(.bold))
                                Text("·")
                                    .opacity(0.55)
                                Text("\(currentIndex + 1)/\(feedItems.count)")
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .opacity(0.85)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .meinePlayerGlass(in: pillShape, cornerRadius: 999, tone: .pill)
                        }

                        Spacer(minLength: 4)

                        if AVPictureInPictureController.isPictureInPictureSupported() {
                            IconButton(
                                systemName: pool.isPiPActive ? "pip.exit" : "pip.enter",
                                tooltip: pool.isPiPActive ? "Tắt cửa sổ PiP" : "Xem dạng cửa sổ nổi (PiP)",
                                isActive: pool.isPiPActive,
                                hierarchical: false,
                                activeColor: feedAccent
                            ) {
                                let started = pool.togglePiP()
                                if !started && pool.pendingPiPStart {
                                    app.showHUD("Đang bật cửa sổ PiP…")
                                } else if !started && !pool.isPiPActive && !pool.hasLoadedItem() {
                                    app.showHUD("Đang tải luồng video ngắn…")
                                }
                            }
                            .meinePlayerGlassCircle(tone: .orb, interactive: true)
                        }

                        IconButton(
                            systemName: autoScrollNext ? "arrow.down.to.line.circle.fill" : "arrow.down.to.line.circle",
                            tooltip: autoScrollNext ? "Tắt tự lướt video tiếp" : "Bật tự lướt video tiếp",
                            isActive: autoScrollNext,
                            hierarchical: false,
                            activeColor: feedAccent
                        ) {
                            autoScrollNext.toggle()
                            app.showHUD(autoScrollNext ? "Tự lướt sang video tiếp theo khi hết" : "Lặp lại video hiện tại")
                        }
                        .meinePlayerGlassCircle(tone: .orb, interactive: true)

                        IconButton(systemName: "eye.slash", tooltip: "Chế độ sạch (ẩn giao diện)", hierarchical: false, activeColor: feedAccent) {
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                                cleanMode = true
                            }
                        }
                        .meinePlayerGlassCircle(tone: .orb, interactive: true)
                    }
                }
                .foregroundStyle(.white)
                .padding(.leading, max(insets.leading, isLandscape ? 24 : 12))
                .padding(.trailing, max(insets.trailing, isLandscape ? 24 : 12))
                .padding(.top, max(safeTop, 10) + 4)
                Spacer()
            }
        }
    }

    private func cleanModeRestoreOverlay(insets: EdgeInsets, isLandscape: Bool) -> some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                Button {
                    HapticTap.light()
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                        cleanMode = false
                    }
                } label: {
                    Image(systemName: "eye.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(width: 44, height: 44)
                        .meinePlayerGlassCircle(tone: .orb, interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hiện lại giao diện")
                .padding(.trailing, max(insets.trailing, isLandscape ? 24 : 16))
                .padding(.bottom, max(insets.bottom, 16) + 8)
            }
        }
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.portrait.slash")
                .font(.system(size: 46, weight: .ultraLight))
            Text("Chưa có video ngắn")
                .font(.headline)
        }
        .foregroundStyle(.white.opacity(0.8))
    }

    // MARK: - Single Vertical Short Slot (TikTok / Douyin UX + Landscape Adaptive)

    private func shortCard(_ item: CatalogItem, size: CGSize, insets: EdgeInsets, isLandscape: Bool) -> some View {
        let isCurrent = item.id == activeID
        let leadPad = max(insets.leading, isLandscape ? 28 : 16)
        let trailPad = max(insets.trailing, isLandscape ? 28 : 12)
        let resState = resolutionStatusByID[item.id]
        let playableNow = hasPlayableStream(item)

        return ZStack {
            staticPoster(item, isLandscape: isLandscape, resState: resState, playableNow: playableNow)

            if isCurrent && playableNow {
                ShortsVideoSurface(
                    pool: pool,
                    videoGravity: isLandscape ? .resizeAspect : .resizeAspectFill
                )
            }

            // Subtle cinema vignette keeping bottom captions & right rail crisp on bright clips
            LinearGradient(
                colors: [
                    .black.opacity(cleanMode ? 0.0 : 0.34),
                    .clear,
                    .clear,
                    .black.opacity(cleanMode ? 0.0 : 0.78)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            // Gesture surface for single-tap pause/play, double-tap heart burst, and hold-to-2x speed
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 1)
                        .onEnded { value in
                            guard isCurrent else { return }
                            handleVideoTap(item: item, location: value.location)
                        }
                )
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.36)
                        .sequenced(before: DragGesture(minimumDistance: 0))
                        .updating($isHolding2x) { value, state, _ in
                            if case .second(true, _) = value {
                                state = true
                            }
                        }
                )

            // Double-tap floating heart particles
            if isCurrent {
                ForEach(heartBursts) { burst in
                    ShortsHeartBurstView(burst: burst, reduceMotion: reduceMotion)
                }
                .allowsHitTesting(false)
            }

            // Center Play / Resolving / Retry / Buffering indicator
            if isCurrent, case .resolving = resState {
                VStack(spacing: 10) {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                        .scaleEffect(1.15)
                    Text("Đang tải luồng phim ngắn…")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .meinePlayerGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), cornerRadius: 18, tone: .pill)
                .allowsHitTesting(false)
            } else if isCurrent, case .failed(let msg) = resState, !playableNow {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 32, weight: .medium))
                        .foregroundStyle(.orange)
                    Text(msg)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    Button {
                        HapticTap.light()
                        attach(item.id, resume: false)
                    } label: {
                        Label("Thử lại", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                .frame(maxWidth: 260)
                .meinePlayerGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), cornerRadius: 20, tone: .pill)
            } else if isCurrent && pausedIndicator {
                Image(systemName: "play.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .offset(x: 2)
                    .padding(22)
                    .meinePlayerGlassCircle(tone: .orb, interactive: false)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.84).combined(with: .opacity))
                    .allowsHitTesting(false)
            } else if isCurrent && playableNow {
                ShortsBufferingBadge(clock: playbackClockState)
            }

            // TikTok / Douyin bottom metadata + right rail + slim scrub bar + persistent bottom Episode Playlist bar
            if !cleanMode {
                let eps = seriesEpisodes(for: item)
                let showBottomPlaylistBar = eps.count > 1 || isVaxShortItem(item)
                VStack(spacing: 0) {
                    Spacer()

                    ShortsScrubDimContainer(clock: playbackClockState, reduceMotion: reduceMotion) {
                        HStack(alignment: .bottom, spacing: 14) {
                            bottomInfoBlock(
                                item,
                                episodes: eps,
                                isLandscape: isLandscape,
                                showInlineSeriesPill: !showBottomPlaylistBar
                            )
                            rightActionRail(item, episodes: eps, isCurrent: isCurrent, isLandscape: isLandscape)
                        }
                        .padding(.leading, leadPad)
                        .padding(.trailing, trailPad)
                        .padding(.bottom, isLandscape ? 4 : 6)
                    }

                    bottomScrubBar(item, width: size.width, safeBottom: showBottomPlaylistBar ? 0 : insets.bottom)

                    if showBottomPlaylistBar {
                        bottomEpisodePlaylistBar(
                            item: item,
                            episodes: eps,
                            leadPad: leadPad,
                            trailPad: trailPad,
                            safeBottom: insets.bottom
                        )
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    /// Signature TikTok / Douyin docked bottom Episode Playlist bar ("Danh sách tập · Tên phim · Tập X/N ⌃").
    private func bottomEpisodePlaylistBar(
        item: CatalogItem,
        episodes eps: [CatalogItem],
        leadPad: CGFloat,
        trailPad: CGFloat,
        safeBottom: CGFloat
    ) -> some View {
        let feedAccent = Color(hex: app.theme.darkFilledAccentHex)
        let sTitle = ShortsFeedBuilder.seriesDisplayTitle(for: item, episodes: eps)
        let epNumber = item.episode ?? ((eps.firstIndex(where: { $0.id == item.id }) ?? 0) + 1)
        let totalEps = max(item.episodeTotal ?? eps.count, eps.count)
        let isResolvingDetail = (resolutionStatusByID[item.id] == .resolving) && eps.count <= 1

        return ShortsScrubDimContainer(clock: playbackClockState, reduceMotion: reduceMotion, dimmedOpacity: 0.0) {
            Button {
                HapticTap.light()
                activeModal = .seriesPlaylist
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.stack.badge.play.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(feedAccent)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Danh sách tập · \(sTitle)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if isResolvingDetail {
                            Text("Đang tải danh sách tập…")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.72))
                        } else if totalEps > 1 {
                            Text("Đang xem Tập \(epNumber)/\(totalEps) · Nhấn để chọn tập tiếp theo")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.76))
                                .lineLimit(1)
                        } else {
                            Text("Xem playlist & lưu vào bộ sưu tập")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.74))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 6)

                    if totalEps > 1 {
                        Text("\(epNumber)/\(totalEps)")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(feedAccent, in: Capsule())
                    }

                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.84))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 46)
                .meinePlayerGlass(
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous),
                    cornerRadius: 16,
                    tone: .pill,
                    interactive: true
                )
            }
            .buttonStyle(.plain)
            .padding(.leading, leadPad)
            .padding(.trailing, trailPad)
            .padding(.top, 2)
            .padding(.bottom, max(safeBottom, 10))
            .accessibilityLabel("Mở danh sách tập \(sTitle), đang xem tập \(epNumber) trên \(totalEps)")
        }
    }

    private func handleVideoTap(item: CatalogItem, location: CGPoint) {
        let now = Date()
        // Suppress accidental finger-up tap right after releasing Hold-to-2x speed!
        guard !isHolding2x, now.timeIntervalSince(lastHold2xEndedAt) > 0.28 else { return }

        if now.timeIntervalSince(lastTapTime) < 0.27 {
            singleTapTask?.cancel()
            singleTapTask = nil
            lastTapTime = now
            triggerDoubleTapLike(item: item, at: location)
        } else {
            lastTapTime = now
            singleTapTask?.cancel()
            singleTapTask = Task {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled, !isHolding2x else { return }
                togglePlayPause()
            }
        }
    }

    private func togglePlayPause() {
        HapticTap.light()
        if pool.isPlaying() {
            pool.pause()
            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                pausedIndicator = true
            }
        } else {
            pool.play()
            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                pausedIndicator = false
            }
        }
    }

    private func triggerDoubleTapLike(item: CatalogItem, at location: CGPoint) {
        HapticTap.medium()
        if !liked.contains(item.id) {
            liked.insert(item.id)
            hearts[item.id, default: 0] += 1
        }
        let burst = ShortsHeartBurst(
            location: location,
            angle: Double.random(in: -22...22)
        )
        heartBursts.append(burst)
        Task {
            try? await Task.sleep(nanoseconds: 780_000_000)
            heartBursts.removeAll { $0.id == burst.id }
        }
    }

    private func staticPoster(
        _ item: CatalogItem,
        isLandscape: Bool,
        resState: ShortResolutionStatus?,
        playableNow: Bool
    ) -> some View {
        ZStack {
            LinearGradient(
                colors: ArtworkColorExtractor.deterministicPalette(for: item.title),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if item.coverURL != nil {
                if isLandscape {
                    CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol)
                        .aspectRatio(9.0 / 16.0, contentMode: .fit)
                } else {
                    CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol)
                }
            }
            if !playableNow && !isResolvableShort(item) && resState == nil {
                VStack(spacing: 10) {
                    Image(systemName: "play.slash")
                        .font(.system(size: 40, weight: .ultraLight))
                        .foregroundStyle(.white.opacity(0.84))
                    Text("Chưa có luồng phát cho video này")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .meinePlayerGlassCapsule(tone: .pill)
                }
            }
        }
    }

    private func bottomInfoBlock(
        _ item: CatalogItem,
        episodes eps: [CatalogItem],
        isLandscape: Bool,
        showInlineSeriesPill: Bool
    ) -> some View {
        let feedAccent = Color(hex: app.theme.darkFilledAccentHex)
        let pillShape = app.theme.uiTemplate.pillShape()
        let sTitle = ShortsFeedBuilder.seriesDisplayTitle(for: item, episodes: eps)
        let epNumber = item.episode ?? ((eps.firstIndex(where: { $0.id == item.id }) ?? 0) + 1)
        let totalEps = max(item.episodeTotal ?? eps.count, eps.count)

        return VStack(alignment: .leading, spacing: 6) {
            if showInlineSeriesPill && eps.count > 1 {
                Button {
                    HapticTap.light()
                    activeModal = .seriesPlaylist
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.stack.badge.play")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(feedAccent)
                        Text("Trọn bộ: \(sTitle)")
                            .font(.caption.weight(.bold))
                            .lineLimit(1)
                        Text("· Tập \(epNumber)/\(totalEps)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white.opacity(0.82))
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.76))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .meinePlayerGlass(in: pillShape, cornerRadius: 999, tone: .pill, interactive: true)
                    .frame(minHeight: 44, alignment: .bottomLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mở danh sách trọn bộ \(sTitle), đang xem tập \(epNumber) trên \(totalEps)")
            }

            if let creator = item.artist, !creator.isEmpty {
                Text(creator)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.55), radius: 4, y: 1)
                    .lineLimit(1)
            }

            Text(item.title)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white.opacity(0.96))
                .shadow(color: .black.opacity(0.55), radius: 4, y: 1)
                .lineLimit(1)

            if !item.subtitle.isEmpty && !isLandscape {
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.86))
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                    .lineLimit(2)
            }

            // Classic TikTok / Douyin original sound ticker
            HStack(spacing: 6) {
                Image(systemName: "music.note")
                    .font(.caption2.weight(.semibold))
                Text("Âm thanh gốc · \(item.artist ?? item.title)")
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.white.opacity(0.86))
            .padding(.top, 2)
        }
        .frame(maxWidth: isLandscape ? 360 : .infinity, alignment: .leading)
    }

    private func rightActionRail(_ item: CatalogItem, episodes eps: [CatalogItem], isCurrent: Bool, isLandscape: Bool) -> some View {
        let isLiked = liked.contains(item.id)
        let likeCount = hearts[item.id, default: 0]
        let commentCount = commentsByItem[item.id, default: []].count
        let saved = app.inVault(sourceID: sourceID, item: item)
        let dlStatus = app.downloads.status(sourceID: sourceID, itemID: item.id)
        let feedAccent = Color(hex: app.theme.darkFilledAccentHex)

        return MeineGlassContainer(spacing: 10) {
            VStack(spacing: isLandscape ? 8 : 11) {
                if !isLandscape {
                    creatorAvatarBadge(item, episodeCount: eps.count, accent: feedAccent)
                }

                ShortsRailButton(
                    symbol: isLiked ? "heart.fill" : "heart",
                    tint: isLiked ? Color(hex: "#FF3B6B") : .white,
                    tooltip: "Thích",
                    badge: likeCount > 0 ? "\(likeCount)" : nil,
                    compact: isLandscape
                ) {
                    HapticTap.medium()
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.pillSpring) {
                        if isLiked {
                            liked.remove(item.id)
                            hearts[item.id] = max(0, likeCount - 1)
                        } else {
                            liked.insert(item.id)
                            hearts[item.id] = likeCount + 1
                        }
                    }
                }

                ShortsRailButton(
                    symbol: "bubble.right.fill",
                    tint: .white,
                    tooltip: "Bình luận",
                    badge: commentCount > 0 ? "\(commentCount)" : nil,
                    compact: isLandscape
                ) {
                    activeModal = .comments
                }

                // TikTok Series Playlist Button (Watch Whole Series or Save to Playlist)
                ShortsRailButton(
                    symbol: "rectangle.stack.badge.play",
                    tint: eps.count > 1 ? feedAccent : .white,
                    tooltip: eps.count > 1 ? "Trọn bộ Series (\(eps.count) tập)" : "Lưu vào Playlist",
                    badge: eps.count > 1 ? "\(eps.count) tập" : nil,
                    compact: isLandscape
                ) {
                    activeModal = .seriesPlaylist
                }

                ShortsRailButton(
                    symbol: saved ? "bookmark.fill" : "bookmark",
                    tint: saved ? feedAccent : .white,
                    tooltip: saved ? "Đã lưu" : "Lưu",
                    badge: nil,
                    compact: isLandscape
                ) {
                    app.toggleVault(sourceID: sourceID, item: item)
                }

                // 1-tap Offline Download with crisp determinate circular progress ring
                downloadRailButton(item: item, status: dlStatus, compact: isLandscape)

                if !isLandscape {
                    ShortsRailButton(
                        symbol: "arrowshape.turn.up.right.fill",
                        tint: .white,
                        tooltip: "Chia sẻ",
                        badge: nil,
                        compact: false
                    ) {
                        activeModal = .share(item.title)
                    }

                    ShortsSpinningDisc(
                        coverURL: item.coverURL,
                        spinning: isCurrent && !pausedIndicator && !reduceMotion
                    )
                    .padding(.top, 2)
                }
            }
        }
    }

    private func creatorAvatarBadge(_ item: CatalogItem, episodeCount: Int, accent: Color) -> some View {
        let initial = String((item.artist ?? item.title).trimmingCharacters(in: CharacterSet(charactersIn: "@ ")).prefix(1)).uppercased()
        return Button {
            HapticTap.light()
            activeModal = .seriesPlaylist
        } label: {
            ZStack(alignment: .bottom) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: ArtworkColorExtractor.deterministicPalette(for: item.artist ?? item.title),
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    if item.coverURL != nil {
                        CachedCoverImage(urlString: item.coverURL, fallbackSymbol: "person.fill")
                            .clipShape(Circle())
                    } else {
                        Text(initial.isEmpty ? "M" : initial)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 44, height: 44)
                .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))

                if episodeCount > 1 {
                    Image(systemName: "rectangle.stack.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 18, height: 18)
                        .background(accent, in: Circle())
                        .offset(y: 7)
                }
            }
            .padding(.bottom, 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(episodeCount > 1 ? "Mở trọn bộ \(episodeCount) tập" : "Mở danh sách phát")
    }

    private func downloadRailButton(item: CatalogItem, status: DownloadItemStatus, compact: Bool) -> some View {
        Button {
            HapticTap.light()
            switch status {
            case .completed:
                app.showHUD("Đã lưu offline trong Thư viện")
            case .downloading:
                app.downloads.cancel(key: OfflineDownloadManager.makeKey(sourceID: sourceID, itemID: item.id))
                app.showHUD("Đã huỷ tải")
            case .idle, .failed:
                Task { @MainActor in
                    var dlItem = item
                    if dlItem.streamURL == nil {
                        let cachedStream = resolvedStreams[item.id].flatMap { $0.isExpired ? nil : $0.url }
                        if let cachedUpstream = resolvedUpstreamURLs[item.id] ?? cachedStream {
                            dlItem.streamURL = cachedUpstream.absoluteString
                        } else if let resolved = await resolveConcreteStream(for: item, updateSeriesCache: false) {
                            dlItem.streamURL = (resolved.upstream ?? resolved.playable).absoluteString
                        }
                    }
                    app.downloads.download(sourceID: sourceID, item: dlItem, source: app.source(byID: sourceID)) { msg in
                        app.showHUD(msg)
                    }
                }
            }
        } label: {
            ZStack {
                switch status {
                case .downloading(let progress):
                    DownloadProgressRing(progress: progress, tint: .white, size: 22, lineWidth: 2.5)
                case .completed:
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color(hex: "#4ADE80"))
                case .idle, .failed:
                    Image(systemName: "arrow.down.circle")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: compact ? 42 : 46, height: compact ? 42 : 46)
            .meinePlayerGlassCircle(tone: .clearLens, interactive: true)
            .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(status == .completed ? "Đã tải offline" : "Tải video offline")
    }

    /// Slim TikTok/Douyin scrub bar (3pt at rest -> expands to 8pt with live timecode while scrubbing horizontally).
    /// Isolated in `ShortsBottomScrubBar` so 5Hz playback ticks & 120Hz scrub drags never re-evaluate the entire Shorts feed!
    private func bottomScrubBar(_ item: CatalogItem, width: CGFloat, safeBottom: CGFloat) -> some View {
        let isCurrent = item.id == activeID
        let liveDur = isCurrent && playbackClockState.duration > 0 ? playbackClockState.duration : (item.duration ?? lengthFallback)
        let total = max(liveDur, 0.01)
        return ShortsBottomScrubBar(
            clock: playbackClockState,
            isCurrent: isCurrent,
            total: total,
            savedFraction: isCurrent ? 0 : savedFraction(item),
            width: width,
            safeBottom: safeBottom,
            reduceMotion: reduceMotion
        ) { target in
            pool.seek(target)
        }
    }

    // MARK: - TikTok Series Playlist & Full-Series Watch Drawer

    private var seriesPlaylistSheet: some View {
        let active = currentItem ?? items.first
        let allEpisodes = active.map { seriesEpisodes(for: $0) } ?? feedItems
        let editions = AppModel.distinctEditions(in: allEpisodes)
        let activeEdition: String? = {
            guard editions.count > 1 else { return nil }
            if let chosen = selectedSeriesEdition, editions.contains(chosen) { return chosen }
            if let curEd = active?.edition, editions.contains(curEd) { return curEd }
            return editions.first
        }()
        let episodes: [CatalogItem] = {
            guard let activeEdition else { return allEpisodes }
            let filtered = allEpisodes.filter { $0.edition == activeEdition }
            return filtered.isEmpty ? allEpisodes : filtered
        }()
        let seriesTitle = active.map { ShortsFeedBuilder.seriesDisplayTitle(for: $0, episodes: episodes) } ?? "Danh sách phát"
        let watchedCount = episodes.filter { isEpisodeCompleted($0) }.count
        let existingPlaylists = app.shortsPlaylists

        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SheetFeedbackBanner()

                    // Series Summary & Full-Series Playlist Actions
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top, spacing: 12) {
                            if let cover = active?.coverURL {
                                CachedCoverImage(urlString: cover, fallbackSymbol: "play.rectangle.fill")
                                    .frame(width: 58, height: 78)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(seriesTitle)
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                Text("\(episodes.count) tập · Đã xem \(watchedCount)/\(episodes.count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.72))
                                if let creator = active?.artist, !creator.isEmpty {
                                    Text(creator)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex))
                                }
                            }
                            Spacer()
                        }

                        if editions.count > 1 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(editions, id: \.self) { ed in
                                        let sel = ed == activeEdition
                                        Button {
                                            HapticTap.selection()
                                            selectedSeriesEdition = ed
                                        } label: {
                                            Text(ed)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(sel ? app.theme.filledAccentInkColor : .white.opacity(0.86))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(
                                                    sel ? app.theme.filledAccentColor : Color.white.opacity(0.10),
                                                    in: Capsule()
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            if episodes.count > 1 {
                                Button {
                                    HapticTap.medium()
                                    let targetID = episodes.contains(where: { $0.id == active?.id }) ? (active?.id ?? episodes[0].id) : episodes[0].id
                                    focusSeriesFeed(episodes: episodes, title: seriesTitle, startAtID: targetID)
                                    activeModal = nil
                                } label: {
                                    Label(
                                        lockedSeriesTitle == seriesTitle ? "Đang xem trọn bộ" : "Xem trọn bộ",
                                        systemImage: "play.rectangle.on.rectangle.fill"
                                    )
                                }
                                .buttonStyle(MeineButtonStyle(.primary, compact: true))
                            }

                            Button {
                                HapticTap.medium()
                                _ = app.saveSeriesToPlaylist(
                                    title: seriesTitle,
                                    kind: .shorts,
                                    sourceID: sourceID,
                                    items: episodes
                                )
                            } label: {
                                Label("Lưu Playlist", systemImage: "text.badge.plus")
                            }
                            .buttonStyle(MeineButtonStyle(.secondary, compact: true, fill: Color.white.opacity(0.11), ink: Color(hex: app.theme.darkFilledAccentHex)))
                        }

                        if episodes.contains(where: { $0.streamURL != nil }) {
                            Button {
                                HapticTap.light()
                                let entries = episodes.map { (sourceID: sourceID, item: $0) }
                                app.downloads.downloadPlaylist(entries: entries) { app.showHUD($0) }
                            } label: {
                                Label("Tải trọn bộ \(episodes.count) tập xem offline", systemImage: "arrow.down.circle")
                            }
                            .buttonStyle(MeineButtonStyle(.secondary, compact: true, fill: Color.white.opacity(0.11), ink: .white))
                        }
                    }
                    .padding(16)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous))

                    // Episode Selector List (Shows Episode # + Title + Progress)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(episodes.count > 1 ? "Danh sách tập (\(episodes.count))" : "Video hiện tại")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.88))

                        ForEach(Array(episodes.enumerated()), id: \.element.id) { idx, row in
                            let isCurrent = row.id == activeID
                            let completed = isEpisodeCompleted(row)
                            let inProgress = app.progress(for: app.mediaRef(sourceID: sourceID, item: row)) != nil && !completed

                            Button {
                                HapticTap.selection()
                                if episodes.count > 1 && (lockedSeriesTitle != seriesTitle || !feedItems.contains(where: { $0.id == row.id })) {
                                    // Smoothly switch into watching this series starting at the tapped episode!
                                    focusSeriesFeed(episodes: episodes, title: seriesTitle, startAtID: row.id)
                                } else {
                                    skipNextResumeOnAttach = true
                                    activeID = row.id
                                }
                                activeModal = nil
                            } label: {
                                HStack(spacing: 12) {
                                    Text("Tập \(row.episode ?? (idx + 1))")
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .foregroundStyle(isCurrent ? app.theme.filledAccentInkColor : .white)
                                        .frame(width: 56, height: 38)
                                        .background(
                                            isCurrent ? app.theme.filledAccentColor : Color.white.opacity(0.10),
                                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        )

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(row.title)
                                            .font(.subheadline.weight(isCurrent ? .bold : .medium))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        HStack(spacing: 6) {
                                            if let dur = row.duration, dur > 0 {
                                                Text(TimeCodes.format(dur))
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.white.opacity(0.65))
                                            }
                                            if isCurrent {
                                                Text("Đang phát")
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex))
                                            } else if completed {
                                                Text("Đã xem")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(app.theme.successColor)
                                            } else if inProgress {
                                                Text("Đang xem")
                                                    .font(.caption2)
                                                    .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex).opacity(0.82))
                                            }
                                        }
                                    }

                                    Spacer()

                                    if completed {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(app.theme.successColor)
                                    } else if isCurrent {
                                        Image(systemName: "waveform")
                                            .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex))
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .frame(minHeight: 54)
                                .background(
                                    isCurrent ? Color.white.opacity(0.14) : Color.white.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                        .strokeBorder(isCurrent ? Color(hex: app.theme.darkFilledAccentHex).opacity(0.55) : Color.clear, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Existing Saved Shorts Playlists (1-tap add current video)
                    if !existingPlaylists.isEmpty, let active {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Danh sách Shorts (\(existingPlaylists.count))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.88))

                            ForEach(existingPlaylists) { col in
                                HStack(spacing: 10) {
                                    Button {
                                        HapticTap.selection()
                                        let resolved = app.playlistItems(for: col).map(\.item)
                                        if !resolved.isEmpty {
                                            focusSeriesFeed(episodes: resolved, title: col.title, startAtID: resolved[0].id)
                                            activeModal = nil
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "rectangle.stack.fill")
                                                .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex))
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(col.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                Text("\(col.items.count) video")
                                                    .font(.caption2)
                                                    .foregroundStyle(.white.opacity(0.68))
                                            }
                                            Spacer()
                                        }
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        HapticTap.light()
                                        app.addItem(active, sourceID: sourceID, toCollectionID: col.id)
                                    } label: {
                                        Image(systemName: "plus.circle.fill")
                                            .font(.title3)
                                            .foregroundStyle(Color(hex: app.theme.darkFilledAccentHex))
                                            .frame(width: 44, height: 44)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Thêm vào \(col.title)")
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(Color(hex: "#0D1117").ignoresSafeArea())
            .navigationTitle("Danh sách tập & Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { activeModal = nil }
                }
                if lockedSeriesTitle != nil && initialLockedSeriesTitle == nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Về Đề xuất") {
                            returnToContinuousFeed()
                            activeModal = nil
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
        .preferredColorScheme(.dark)
    }

    // MARK: - Local Comments Drawer

    private var commentsSheet: some View {
        let currentKey = activeID ?? startID
        let rows = commentsByItem[currentKey, default: ["Góc quay đẹp quá!", "Chuyển cảnh mượt thật."]]
        return NavigationStack {
            VStack(spacing: 12) {
                List(Array(rows.enumerated()), id: \.offset) { _, text in
                    Text(text).font(.subheadline)
                }
                .listStyle(.plain)

                HStack(spacing: 8) {
                    TextField("Viết bình luận…", text: $commentDraft)
                        .textFieldStyle(.roundedBorder)
                    Button("Gửi") {
                        let clean = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        commentsByItem[currentKey, default: rows].append(clean)
                        commentDraft = ""
                    }
                    .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
            .navigationTitle("Bình luận (\(rows.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { activeModal = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
    }

    // MARK: - Continuous Feed, Lazy Vax Hydration & Offline-First 2MB Preload Management

    private func seriesCacheKey(for item: CatalogItem) -> String {
        if let sid = item.seriesID, !sid.isEmpty { return sid }
        return item.id
    }

    private func isVaxShortItem(_ item: CatalogItem) -> Bool {
        VaxUpstreamEngine.isDetailScheme(item.detailURL) || VaxUpstreamEngine.isVideoScheme(item.detailURL)
    }

    private func isResolvableShort(_ item: CatalogItem) -> Bool {
        if isVaxShortItem(item) { return true }
        if let raw = item.streamURL, let url = MediaLocator.url(for: raw) {
            return CloudDriveResolver.isDeferredCloudURL(url) || DrivePublicResolver.isGoogleDriveDownloadURL(url)
        }
        return false
    }

    private func seriesEpisodes(for item: CatalogItem) -> [CatalogItem] {
        let key = seriesCacheKey(for: item)
        if let cached = hydratedSeriesByKey[key], !cached.isEmpty {
            return cached
        }
        let appHydrated = app.hydratedEpisodes(forSeriesID: key, sourceID: sourceID)
        if !appHydrated.isEmpty {
            return appHydrated
        }
        let sourceCatalog = app.source(byID: sourceID)?.catalog ?? []
        let merged = sourceCatalog.isEmpty ? (feedItems + items) : (sourceCatalog + feedItems)
        return ShortsFeedBuilder.seriesEpisodes(for: item, in: merged)
    }

    private func isEpisodeCompleted(_ row: CatalogItem) -> Bool {
        let snap = app.progress(for: app.mediaRef(sourceID: sourceID, item: row))
        if case .cinema(_, _, let done) = snap?.payload { return done }
        return false
    }

    private func focusSeriesFeed(episodes: [CatalogItem], title: String, startAtID: String) {
        guard !episodes.isEmpty else { return }
        let target = episodes.contains(where: { $0.id == startAtID }) ? startAtID : episodes[0].id
        let isSameClip = (target == activeID)
        if !isSameClip, let activeID {
            persist(activeID)
        }
        feedItems = episodes
        lockedSeriesTitle = title
        pool.autoLoop = false
        if isSameClip {
            // Keep seamless uninterrupted playback while locking the vertical queue to this series!
            preloadNeighbors(of: target)
        } else {
            // Single clean attach handled by .onChange(of: activeID) starting from 00:00
            skipNextResumeOnAttach = true
            activeID = target
        }
        app.showHUD("Đang xem trọn bộ: \(title)")
    }

    private func returnToContinuousFeed() {
        let current = activeID
        feedItems = items
        lockedSeriesTitle = nil
        pool.autoLoop = !autoScrollNext
        if let current, items.contains(where: { $0.id == current }) {
            preloadNeighbors(of: current)
        } else if let first = items.first {
            activeID = first.id
        }
        app.showHUD("Đã quay lại luồng lướt liên tục")
    }

    private func advanceToNextShort() {
        guard let currentID = activeID,
              let idx = feedItems.firstIndex(where: { $0.id == currentID }) else { return }
        let nextIdx = idx + 1
        guard feedItems.indices.contains(nextIdx) else {
            // Reached end of feed -> replay cleanly
            pool.seek(0)
            pool.play()
            return
        }
        let nextID = feedItems[nextIdx].id
        withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeInOut(duration: 0.25)) {
            activeID = nextID
        }
    }

    private func resolvedPlayURL(for item: CatalogItem) -> URL? {
        if let local = app.downloads.localMediaURL(sourceID: sourceID, itemID: item.id) {
            return local
        }
        if let cached = resolvedStreams[item.id], !cached.isExpired {
            return cached.url
        }
        guard let raw = item.streamURL, !raw.isEmpty, let url = MediaLocator.url(for: raw) else { return nil }
        if CloudDriveResolver.isDeferredCloudURL(url) || DrivePublicResolver.isGoogleDriveDownloadURL(url) {
            return nil
        }
        return url
    }

    private func hasPlayableStream(_ item: CatalogItem) -> Bool {
        resolvedPlayURL(for: item) != nil
    }

    private func boot() {
        if !isFullScreenCover {
            pool.activeNavigationToken = navToken
        }
        autoScrollNext = app.shortsDefaults.autoScrollNext
        cleanMode = app.shortsDefaults.cleanMode
        pool.autoLoop = !(autoScrollNext || lockedSeriesTitle != nil)
        pool.onPlayToEnd = {
            advanceToNextShort()
        }
        let target = feedItems.contains(where: { $0.id == startID }) ? startID : (feedItems.first?.id ?? "")
        let resumingLivePiP = (pool.activeItemID == target && pool.hasLoadedItem() && (pool.isPiPActive || pool.isPlaying()))
        activeID = target
        pool.recordFeedContext(sourceID: sourceID, items: feedItems, activeID: target, lockedSeriesTitle: lockedSeriesTitle)
        AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .shorts)
        if resumingLivePiP {
            pool.configurePiPIfNeeded(autoStartFromInline: true)
            preloadNeighbors(of: target)
            return
        }
        attach(target, resume: true)
    }

    private func attach(_ id: String, resume: Bool) {
        pausedIndicator = false
        resolveTask?.cancel()
        resolveTask = nil
        resolveGen &+= 1
        let myGen = resolveGen
        playbackClockState.duration = 0

        guard let item = feedItems.first(where: { $0.id == id }) else {
            if !pool.isPiPActive {
                pool.attach(url: nil)
            }
            return
        }

        if let readyURL = resolvedPlayURL(for: item) {
            resolutionStatusByID.removeValue(forKey: id)
            let upstream = resolvedUpstreamURLs[id] ?? readyURL
            pool.attach(url: readyURL, upstreamURL: upstream, cacheKey: ShortsPreloader.cacheKey(item.id))
            if resume {
                applyResume(item)
            } else {
                pool.seek(0)
                playbackClockState.seconds = 0
            }
            pool.play()
            preloadNeighbors(of: id)
            return
        }

        guard isResolvableShort(item) else {
            if !pool.isPiPActive {
                pool.attach(url: nil)
            }
            return
        }

        // Detach previous audio immediately while resolving this Meine/deferred Short (unless PiP is still transitioning)!
        if !pool.isPiPActive {
            pool.attach(url: nil)
        }
        resolutionStatusByID[id] = .resolving
        resolveTask = Task { @MainActor in
            guard let resolved = await resolveConcreteStream(for: item, updateSeriesCache: true, allowWebViewSniff: true) else {
                guard !Task.isCancelled, resolveGen == myGen, activeID == id else { return }
                resolutionStatusByID[id] = .failed("Không thể tải luồng video ngắn từ nguồn này.")
                return
            }
            guard !Task.isCancelled, resolveGen == myGen, activeID == id else { return }
            resolvedStreams[id] = ResolvedShortStream(url: resolved.playable, expiresAt: resolved.expiresAt)
            if let up = resolved.upstream {
                resolvedUpstreamURLs[id] = up
            }
            resolutionStatusByID.removeValue(forKey: id)
            pool.attach(
                url: resolved.playable,
                upstreamURL: resolved.upstream ?? resolved.playable,
                cacheKey: ShortsPreloader.cacheKey(item.id)
            )
            if resume {
                applyResume(item)
            } else {
                pool.seek(0)
                playbackClockState.seconds = 0
            }
            pool.play()
            preloadNeighbors(of: id)
        }
    }

    /// Resolves `meine://` / `vax://` detail & video schemes, or deferred cloud / Google Drive URLs into an immediately playable AVPlayer URL,
    /// caching all hydrated series episodes so the bottom Episode Playlist bar populates automatically.
    private func resolveConcreteStream(
        for item: CatalogItem,
        updateSeriesCache: Bool,
        allowWebViewSniff: Bool = true
    ) async -> (playable: URL, upstream: URL?, expiresAt: Date?)? {
        if let local = app.downloads.localMediaURL(sourceID: sourceID, itemID: item.id) {
            return (local, local, nil)
        }
        if let cached = resolvedStreams[item.id], !cached.isExpired {
            return (cached.url, resolvedUpstreamURLs[item.id] ?? cached.url, cached.expiresAt)
        }

        var workingItem = item
        // 1) Hydrate series episodes if this Short card is a work-level `vax://detail|` or `meine://detail|` item
        if let detail = workingItem.detailURL, VaxUpstreamEngine.isDetailScheme(detail) {
            let tempWork = CatalogWorkGrouper.buildWork(from: [workingItem], sourceID: sourceID)
            if let src = app.source(byID: sourceID),
               let hydrated = await VaxUpstreamEngine.fetchWorkDetail(work: tempWork, detailSchemeURL: detail, source: src),
               !hydrated.episodes.isEmpty {
                let normalizedEpisodes = hydrated.episodes.map { ep -> CatalogItem in
                    var copy = ep
                    copy.kind = .shorts
                    return copy
                }
                if updateSeriesCache {
                    let key = seriesCacheKey(for: workingItem)
                    hydratedSeriesByKey[key] = normalizedEpisodes
                    if let firstSID = normalizedEpisodes.first?.seriesID, !firstSID.isEmpty {
                        hydratedSeriesByKey[firstSID] = normalizedEpisodes
                    }
                    app.registerHydratedEpisodes(normalizedEpisodes, sourceID: sourceID, workID: hydrated.id)
                }
                // Pick the most recently watched episode (or Episode 1) to play right away
                var resumeEp = normalizedEpisodes[0]
                var latestDate: Date = .distantPast
                for ep in normalizedEpisodes {
                    if let snap = app.progress(for: app.mediaRef(sourceID: sourceID, item: ep)), snap.updatedAt > latestDate {
                        latestDate = snap.updatedAt
                        resumeEp = ep
                    }
                }
                workingItem = resumeEp
            } else {
                return nil
            }
        }

        // 2) Resolve `vax://video|` or `meine://video|` to direct MP4 / HLS URL + register required headers
        if let detail = workingItem.detailURL, VaxUpstreamEngine.isVideoScheme(detail) {
            guard let resolvedVax = await VaxUpstreamEngine.resolveVideoStream(
                videoSchemeURL: detail,
                mirrors: workingItem.mirrors,
                allowWebViewSniff: allowWebViewSniff
            ),
                  let upstreamURL = MediaLocator.url(for: resolvedVax.streamURL) else {
                return nil
            }
            if allowWebViewSniff {
                AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .shorts)
            }
            if !resolvedVax.headers.isEmpty {
                if let hostName = upstreamURL.host {
                    CloudHTTPAuthRegistry.shared.register(
                        host: hostName,
                        headers: resolvedVax.headers,
                        allowHTTP: upstreamURL.scheme?.lowercased() == "http",
                        sourceID: sourceID.rawValue
                    )
                }
                CloudHTTPAuthRegistry.shared.register(
                    urlPrefix: resolvedVax.streamURL,
                    headers: resolvedVax.headers,
                    sourceID: sourceID.rawValue
                )
            }
            let playable: URL
            if HLSAdCleaner.isHLSURL(upstreamURL) && !CloudMediaTypeSniffer.isLocalNetworkHost(upstreamURL) {
                playable = await LocalHLSProxyServer.shared.proxiedURL(for: upstreamURL)
            } else {
                playable = upstreamURL
            }
            return (playable, upstreamURL, nil)
        }

        // 3) Direct, `.linkedOnly`, or deferred cloud / Google Drive URL
        let initialCandidate: URL? = app.downloads.linkedPlaybackDeferredURL(sourceID: sourceID, itemID: workingItem.id)
            ?? workingItem.streamURL.flatMap(MediaLocator.url)
        guard var candidate = initialCandidate else {
            return nil
        }
        var expiresAt: Date? = nil
        if CloudDriveResolver.isDeferredCloudURL(candidate) {
            let deferred = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(candidate, sourceIDKey: sourceID.rawValue)
            guard deferred.errorMessage == nil else { return nil }
            candidate = deferred.url
        }
        if DrivePublicResolver.isGoogleDriveDownloadURL(candidate) {
            if let fid = DrivePublicResolver.extractFileID(from: candidate), !fid.isEmpty {
                let rk = URLComponents(url: candidate, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name.caseInsensitiveCompare("resourcekey") == .orderedSame })?.value
                if let fast = await DrivePlaybackResolver.shared.resolveFastVideoStreams(fileID: fid, resourceKey: rk),
                   let opt = fast.bestProgressive {
                    return (opt.url, opt.url, fast.expiresAt)
                }
            }
            let drive = await DrivePublicResolver.resolveDirectPlayableURL(
                for: candidate,
                filenameHint: workingItem.title,
                badgeHint: workingItem.badge,
                playIntent: true,
                profile: .video
            )
            guard drive.errorMessage == nil else { return nil }
            candidate = drive.url
            expiresAt = Date().addingTimeInterval(20 * 60)
        }
        let playable: URL
        if HLSAdCleaner.isHLSURL(candidate) && !CloudMediaTypeSniffer.isLocalNetworkHost(candidate) {
            playable = await LocalHLSProxyServer.shared.proxiedURL(for: candidate)
        } else {
            playable = candidate
        }
        return (playable, candidate, expiresAt)
    }

    private func applyResume(_ item: CatalogItem) {
        let ref = app.mediaRef(sourceID: sourceID, item: item)
        guard let snapshot = app.progress(for: ref) else {
            pool.seek(0)
            playbackClockState.seconds = 0
            return
        }
        let playing = (item.duration ?? 0) > 0 ? Duration.seconds(item.duration ?? 0) : nil
        let decision = ResumePolicy.decide(snapshot: snapshot, nowPlayingDuration: playing)
        switch decision.action {
        case .resume(let from, _):
            let mark = Double(from.components.seconds) + Double(from.components.attoseconds) / 1e18
            pool.seek(mark)
            playbackClockState.seconds = mark
        default:
            pool.seek(0)
            playbackClockState.seconds = 0
        }
    }

    private func preloadNeighbors(of id: String) {
        preResolveTask?.cancel()
        preResolveTask = nil
        guard let index = feedItems.firstIndex(where: { $0.id == id }) else { return }
        for offset in [index + 1, index - 1] where feedItems.indices.contains(offset) {
            let neighbor = feedItems[offset]
            if app.downloads.isDownloaded(sourceID: sourceID, itemID: neighbor.id) { continue }
            if let ready = resolvedPlayURL(for: neighbor) {
                let key = ShortsPreloader.cacheKey(neighbor.id)
                Task { await ShortsPreloader.preload(url: ready, key: key) }
            }
        }
        // Pre-resolve the NEXT Meine/Drive Short in the swipe queue without engaging foreground WebView sniffing!
        let nextIdx = index + 1
        if feedItems.indices.contains(nextIdx) {
            let nextItem = feedItems[nextIdx]
            if resolvedPlayURL(for: nextItem) == nil, isResolvableShort(nextItem) {
                preResolveTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(450))
                    guard !Task.isCancelled else { return }
                    if let resolved = await resolveConcreteStream(for: nextItem, updateSeriesCache: true, allowWebViewSniff: false) {
                        guard !Task.isCancelled else { return }
                        resolvedStreams[nextItem.id] = ResolvedShortStream(url: resolved.playable, expiresAt: resolved.expiresAt)
                        if let up = resolved.upstream {
                            resolvedUpstreamURLs[nextItem.id] = up
                        }
                    }
                }
            }
        }
    }

    private func playbackClock() async {
        while !Task.isCancelled {
            if let currentID = activeID, !currentID.isEmpty {
                if !playbackClockState.isScrubbing {
                    let s = pool.seconds
                    if abs(playbackClockState.seconds - s) >= 0.04 {
                        playbackClockState.seconds = s
                    }
                }
                let knownDur = pool.knownDuration()
                if knownDur > 0 && abs(playbackClockState.duration - knownDur) >= 0.25 {
                    playbackClockState.duration = knownDur
                }
                let nextBuf = pool.isBuffering() && !pausedIndicator
                if playbackClockState.isBuffering != nextBuf {
                    playbackClockState.isBuffering = nextBuf
                }
                if Date().timeIntervalSince(playbackClockState.lastSaved) >= ResumePolicy.autosaveInterval {
                    persist(currentID)
                }
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    private func persist(_ id: String) {
        guard let item = feedItems.first(where: { $0.id == id }) else { return }
        let total = max(playbackClockState.duration > 0 ? playbackClockState.duration : (item.duration ?? lengthFallback), 0.01)
        let now = item.id == activeID ? playbackClockState.seconds : savedSeconds(item)
        let completed = ResumePolicy.markCompleted(current: now, duration: total)
        app.saveProgress(
            ProgressSnapshot(
                ref: app.mediaRef(sourceID: sourceID, item: item),
                updatedAt: Date(),
                payload: .cinema(current: .seconds(now), duration: .seconds(total), completed: completed)
            )
        )
        playbackClockState.lastSaved = Date()
    }

    private var lengthFallback: Double {
        let v = pool.knownDuration()
        return v.isFinite && v > 0 ? v : 1
    }

    private func savedFraction(_ item: CatalogItem) -> Double {
        min(1, savedSeconds(item) / max(item.duration ?? 1, 0.01))
    }

    private func savedSeconds(_ item: CatalogItem) -> Double {
        guard let snap = app.progress(for: app.mediaRef(sourceID: sourceID, item: item)),
              case .cinema(let current, _, _) = snap.payload else { return 0 }
        return Double(current.components.seconds) + Double(current.components.attoseconds) / 1e18
    }
}

// MARK: - Isolated 120Hz Shorts Playback & Scrub Leaf State

@MainActor
@Observable
private final class ShortsPlaybackClock {
    var seconds: Double = 0
    var duration: Double = 0
    var isBuffering: Bool = false
    var isScrubbing: Bool = false
    var scrubPreviewSeconds: Double? = nil
    @ObservationIgnored var lastSaved: Date = .distantPast

    func clearScrub() {
        scrubPreviewSeconds = nil
        if isScrubbing {
            isScrubbing = false
        }
    }
}

private struct ShortsBufferingBadge: View {
    var clock: ShortsPlaybackClock

    var body: some View {
        if clock.isBuffering {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(.white)
                .scaleEffect(1.15)
                .padding(16)
                .meinePlayerGlassCircle(tone: .clearLens, interactive: false)
                .allowsHitTesting(false)
        }
    }
}

private struct ShortsScrubDimContainer<Content: View>: View {
    var clock: ShortsPlaybackClock
    var reduceMotion: Bool
    var dimmedOpacity: Double = 0.22
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .opacity(clock.isScrubbing ? dimmedOpacity : 1.0)
            .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: clock.isScrubbing)
    }
}

private struct ShortsBottomScrubBar: View {
    var clock: ShortsPlaybackClock
    var isCurrent: Bool
    var total: Double
    var savedFraction: Double
    var width: CGFloat
    var safeBottom: CGFloat
    var reduceMotion: Bool
    var onCommitSeek: (Double) -> Void

    @GestureState private var scrubGestureActive = false

    private var activeScrub: Bool {
        isCurrent && scrubGestureActive && clock.scrubPreviewSeconds != nil
    }

    var body: some View {
        let displayedSec = activeScrub ? (clock.scrubPreviewSeconds ?? clock.seconds) : clock.seconds
        let fraction = isCurrent
            ? min(1, max(0, displayedSec / total))
            : savedFraction
        let barHeight: CGFloat = activeScrub ? 8 : 3

        VStack(spacing: 6) {
            if activeScrub {
                HStack(spacing: 6) {
                    Text(TimeCodes.format(displayedSec))
                        .foregroundStyle(.white)
                    Text("/")
                        .foregroundStyle(.white.opacity(0.55))
                    Text(TimeCodes.format(total))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .font(.callout.monospacedDigit().weight(.bold))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .meinePlayerGlassCapsule(tone: .pill)
                .transition(.opacity)
            }

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.28))
                    .frame(height: barHeight)
                Capsule()
                    .fill(.white)
                    .frame(width: max(barHeight, width * fraction), height: barHeight)
                if activeScrub {
                    Circle()
                        .fill(.white)
                        .frame(width: 14, height: 14)
                        .shadow(color: .black.opacity(0.4), radius: 4)
                        .offset(x: min(max(0, width * fraction - 7), max(0, width - 14)))
                }
            }
            .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: activeScrub)
            .frame(height: 44, alignment: .bottom)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6)
                    .updating($scrubGestureActive) { value, state, _ in
                        if abs(value.translation.width) >= abs(value.translation.height) {
                            state = true
                        }
                    }
                    .onChanged { value in
                        guard isCurrent,
                              abs(value.translation.width) >= abs(value.translation.height) else { return }
                        let ratio = min(max(Double(value.location.x / max(width, 1)), 0), 1)
                        clock.scrubPreviewSeconds = ratio * total
                        if !clock.isScrubbing {
                            clock.isScrubbing = true
                        }
                    }
                    .onEnded { value in
                        guard isCurrent, clock.scrubPreviewSeconds != nil else {
                            clock.clearScrub()
                            return
                        }
                        let ratio = min(max(Double(value.location.x / max(width, 1)), 0), 1)
                        let target = ratio * total
                        clock.seconds = target
                        clock.clearScrub()
                        onCommitSeek(target)
                    }
            )
            Color.clear.frame(height: max(safeBottom, 6))
        }
        .onChange(of: scrubGestureActive) { _, active in
            if !active && isCurrent {
                clock.clearScrub()
            }
        }
        .accessibilityLabel("Thanh tiến trình video ngắn")
    }
}


// MARK: - Double-Tap Heart Burst Particle (TikTok / Douyin Signature)

private struct ShortsHeartBurst: Identifiable {
    let id = UUID()
    let location: CGPoint
    let angle: Double
}

private struct ShortsHeartBurstView: View {
    var burst: ShortsHeartBurst
    var reduceMotion: Bool
    @State private var popped = false
    @State private var faded = false

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 76, weight: .bold))
            .foregroundStyle(
                LinearGradient(
                    colors: [Color(hex: "#FF5C8D"), Color(hex: "#FF2D55")],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .opacity(faded ? 0.0 : (popped ? 0.96 : 0.0))
            .position(burst.location)
            .onAppear {
                popped = true
                Task {
                    try? await Task.sleep(nanoseconds: 340_000_000)
                    faded = true
                }
            }
    }
}

// MARK: - Spinning Mini Audio Disc (Retains Exact Angle on Pause)

private struct ShortsSpinningDisc: View {
    var coverURL: String?
    var spinning: Bool

    var body: some View {
        discBody
    }

    private var discBody: some View {
        ZStack {
            Circle()
                .fill(
                    AngularGradient(
                        colors: [Color(hex: "#1A1D24"), Color(hex: "#3A3F4B"), Color(hex: "#15181E"), Color(hex: "#3A3F4B"), Color(hex: "#1A1D24")],
                        center: .center
                    )
                )
                .frame(width: 42, height: 42)
            ZStack {
                Circle()
                    .fill(Color(hex: "#FF3B6B").opacity(0.85))
                Image(systemName: "music.note")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                if coverURL != nil {
                    CachedCoverImage(urlString: coverURL, fallbackSymbol: "")
                }
            }
            .frame(width: 24, height: 24)
            .clipShape(Circle())
            Circle()
                .fill(.black)
                .frame(width: 6, height: 6)
        }
        .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
    }
}

private struct ShortsRailButton: View {
    var symbol: String
    var tint: Color
    var tooltip: String
    var badge: String?
    var compact: Bool = false
    var action: () -> Void

    @State private var showTip = false
    @State private var suppressTap = false

    var body: some View {
        Button {
            if suppressTap {
                suppressTap = false
                return
            }
            HapticTap.light()
            action()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font((compact ? Font.title3 : Font.title2).weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: compact ? 42 : 46, height: compact ? 42 : 46)
                    .meinePlayerGlassCircle(tone: .clearLens, interactive: true)
                if let badge {
                    Text(badge)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.55), radius: 3)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tooltip)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.42).onEnded { _ in
                suppressTap = true
                HapticTap.selection()
                showTip = true
                Task {
                    try? await Task.sleep(nanoseconds: 1_400_000_000)
                    showTip = false
                }
            }
        )
        .popover(isPresented: $showTip, arrowEdge: .trailing) {
            Text(tooltip)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .presentationCompactAdaptation(.popover)
                .meineSheetPresentation()
        }
    }
}

private struct ShortsVideoSurface: UIViewRepresentable {
    var pool: ShortsPlayerPool
    var videoGravity: AVLayerVideoGravity = .resizeAspectFill

    func makeUIView(context: Context) -> ShortsPlayerCanvas {
        let canvas = ShortsPlayerCanvas()
        pool.bind(canvas, videoGravity: videoGravity)
        return canvas
    }

    func updateUIView(_ view: ShortsPlayerCanvas, context: Context) {
        pool.bind(view, videoGravity: videoGravity)
    }
}
