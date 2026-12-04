import AVFoundation
import SwiftUI
import UIKit

struct ShortsFeedView: View {
    var sourceID: SourceID
    var items: [CatalogItem]
    var startID: String
    var initialLockedSeriesTitle: String? = nil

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

    @State private var feedItems: [CatalogItem]
    @State private var lockedSeriesTitle: String?
    @State private var activeID: String?
    @State private var skipNextResumeOnAttach = false
    @State private var autoScrollNext = false
    @State private var liked: Set<String> = []
    @State private var hearts: [String: Int] = [:]
    @State private var commentsByItem: [String: [String]] = [:]
    @State private var seconds: Double = 0
    @State private var pausedIndicator = false
    @State private var isBuffering = false
    @State private var cleanMode = false
    @State private var scrubPreviewSeconds: Double?
    @State private var heartBursts: [ShortsHeartBurst] = []
    @State private var lastTapTime: Date = .distantPast
    @State private var lastHold2xEndedAt: Date = .distantPast
    @State private var singleTapTask: Task<Void, Never>?
    @State private var activeModal: ShortsModal?
    @State private var commentDraft = ""
    @State private var lastSaved = Date.distantPast
    @GestureState private var isHolding2x = false
    @GestureState private var scrubGestureActive = false

    private let pool = ShortsPlayerPool.shared

    init(
        sourceID: SourceID,
        items: [CatalogItem],
        startID: String,
        initialLockedSeriesTitle: String? = nil
    ) {
        self.sourceID = sourceID
        self.items = items
        self.startID = startID
        self.initialLockedSeriesTitle = initialLockedSeriesTitle
        self._feedItems = State(initialValue: items)
        self._lockedSeriesTitle = State(initialValue: initialLockedSeriesTitle)
    }

    private var isScrubbing: Bool {
        scrubGestureActive && scrubPreviewSeconds != nil
    }

    private var currentItem: CatalogItem? {
        feedItems.first(where: { $0.id == activeID }) ?? feedItems.first
    }

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let size = CGSize(
                width: geo.size.width + insets.leading + insets.trailing,
                height: geo.size.height + insets.top + insets.bottom
            )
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
                        .background(.ultraThinMaterial, in: Capsule())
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
            pool.autoLoop = !enabled
            if app.shortsDefaults.autoScrollNext != enabled {
                app.shortsDefaults.autoScrollNext = enabled
                app.persistSoon()
            }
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
        .onChange(of: scrubGestureActive) { _, active in
            // Guaranteed cleanup whenever ScrollView or system swipe cancels the scrub gesture!
            if !active {
                scrubPreviewSeconds = nil
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive {
                if let activeID { persist(activeID) }
                pool.pause()
            }
        }
        .onDisappear {
            singleTapTask?.cancel()
            scrubPreviewSeconds = nil
            pool.onPlayToEnd = nil
            pool.autoLoop = true
            pool.setRate(1.0)
            if let activeID { persist(activeID) }
            pool.pause()
        }
        .onChange(of: activeID) { old, new in
            singleTapTask?.cancel()
            scrubPreviewSeconds = nil
            heartBursts.removeAll()
            pool.setRate(1.0)
            if let old, old != new { persist(old) }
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

    // MARK: - Top Floating Controls (TikTok Feed Mode + Auto-Scroll + Series Playlist)

    private func topBar(safeTop: CGFloat, insets: EdgeInsets, isLandscape: Bool) -> some View {
        let currentIndex = feedItems.firstIndex(where: { $0.id == activeID }) ?? 0
        let feedAccent = Color(hex: app.theme.darkFilledAccentHex)
        let pillShape = app.theme.uiTemplate.pillShape()

        return VStack {
            HStack(spacing: 8) {
                IconButton(systemName: "chevron.backward", tooltip: "Quay lại", hierarchical: false, activeColor: feedAccent) {
                    if let activeID { persist(activeID) }
                    dismiss()
                }
                .background(
                    Circle()
                        .fill(Color(hex: "#0D1018").opacity(0.66))
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.7))
                )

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
                    .background(
                        pillShape
                            .fill(Color(hex: "#0D1018").opacity(0.76))
                            .background(.ultraThinMaterial, in: pillShape)
                            .overlay(pillShape.strokeBorder(.white.opacity(0.20), lineWidth: 0.8))
                    )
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
                    .background(
                        pillShape
                            .fill(Color(hex: "#0D1018").opacity(0.64))
                            .background(.ultraThinMaterial, in: pillShape)
                            .overlay(pillShape.strokeBorder(.white.opacity(0.18), lineWidth: 0.7))
                    )
                }

                Spacer(minLength: 4)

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
                .background(
                    Circle()
                        .fill(Color(hex: "#0D1018").opacity(0.66))
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.7))
                )

                IconButton(systemName: "eye.slash", tooltip: "Chế độ sạch (ẩn giao diện)", hierarchical: false, activeColor: feedAccent) {
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                        cleanMode = true
                    }
                }
                .background(
                    Circle()
                        .fill(Color(hex: "#0D1018").opacity(0.66))
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.7))
                )
            }
            .foregroundStyle(.white)
            .padding(.leading, max(insets.leading, isLandscape ? 24 : 12))
            .padding(.trailing, max(insets.trailing, isLandscape ? 24 : 12))
            .padding(.top, max(safeTop, 10) + 4)
            Spacer()
        }
        .opacity(isScrubbing ? 0.0 : 1.0)
        .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: isScrubbing)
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
                        .background(.ultraThinMaterial.opacity(0.75), in: Circle())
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

        return ZStack {
            staticPoster(item, isLandscape: isLandscape)

            if isCurrent && hasPlayableStream(item) {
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
                    .black.opacity(cleanMode ? 0.0 : 0.76)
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

            // Center Play / Buffering indicator
            if isCurrent && pausedIndicator {
                Image(systemName: "play.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(22)
                    .background(Color(hex: "#0D1018").opacity(0.72), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.9))
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.84).combined(with: .opacity))
                    .allowsHitTesting(false)
            } else if isCurrent && isBuffering && hasPlayableStream(item) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(1.15)
                    .padding(16)
                    .background(.black.opacity(0.45), in: Circle())
                    .allowsHitTesting(false)
            }

            // TikTok / Douyin bottom metadata + Series Playlist pill + right rail + slim interactive scrub bar
            if !cleanMode {
                VStack(spacing: 0) {
                    Spacer()

                    HStack(alignment: .bottom, spacing: 14) {
                        bottomInfoBlock(item, isLandscape: isLandscape)
                        rightActionRail(item, isCurrent: isCurrent, isLandscape: isLandscape)
                    }
                    .padding(.leading, leadPad)
                    .padding(.trailing, trailPad)
                    .padding(.bottom, isLandscape ? 4 : 8)
                    .opacity(isScrubbing ? 0.22 : 1.0)
                    .animation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState, value: isScrubbing)

                    bottomScrubBar(item, width: size.width, safeBottom: insets.bottom)
                }
                .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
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

    private func staticPoster(_ item: CatalogItem, isLandscape: Bool) -> some View {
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
            if !hasPlayableStream(item) {
                VStack(spacing: 10) {
                    Image(systemName: "play.slash")
                        .font(.system(size: 40, weight: .ultraLight))
                        .foregroundStyle(.white.opacity(0.84))
                    Text("Chưa có luồng phát cho video này")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
        }
    }

    private func bottomInfoBlock(_ item: CatalogItem, isLandscape: Bool) -> some View {
        let eps = seriesEpisodes(for: item)
        let feedAccent = Color(hex: app.theme.darkFilledAccentHex)
        let pillShape = app.theme.uiTemplate.pillShape()
        let sTitle = ShortsFeedBuilder.seriesDisplayTitle(for: item, episodes: eps)
        let epNumber = item.episode ?? ((eps.firstIndex(where: { $0.id == item.id }) ?? 0) + 1)
        let totalEps = max(item.episodeTotal ?? eps.count, eps.count)

        return VStack(alignment: .leading, spacing: 6) {
            if eps.count > 1 {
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
                    .background(
                        pillShape
                            .fill(Color(hex: "#0D1018").opacity(0.80))
                            .background(.ultraThinMaterial, in: pillShape)
                            .overlay(pillShape.strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
                    )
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

    private func rightActionRail(_ item: CatalogItem, isCurrent: Bool, isLandscape: Bool) -> some View {
        let isLiked = liked.contains(item.id)
        let likeCount = hearts[item.id, default: 0]
        let commentCount = commentsByItem[item.id, default: []].count
        let saved = app.inVault(sourceID: sourceID, item: item)
        let dlStatus = app.downloads.status(sourceID: sourceID, itemID: item.id)
        let eps = seriesEpisodes(for: item)
        let feedAccent = Color(hex: app.theme.darkFilledAccentHex)

        return VStack(spacing: isLandscape ? 8 : 11) {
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
                app.downloads.download(sourceID: sourceID, item: item) { msg in
                    app.showHUD(msg)
                }
            }
        } label: {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial.opacity(0.65))
                    .frame(width: compact ? 42 : 46, height: compact ? 42 : 46)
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
            .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(status == .completed ? "Đã tải offline" : "Tải video offline")
    }

    /// Slim TikTok/Douyin scrub bar (3pt at rest -> expands to 8pt with live timecode while scrubbing horizontally).
    /// Driven by `@GestureState` + horizontal drag intent so vertical paging swipes NEVER hijack or stick UI state!
    private func bottomScrubBar(_ item: CatalogItem, width: CGFloat, safeBottom: CGFloat) -> some View {
        let total = max(item.duration ?? lengthFallback, 0.01)
        let activeScrub = item.id == activeID && isScrubbing
        let displayedSec = activeScrub ? (scrubPreviewSeconds ?? seconds) : seconds
        let fraction = item.id == activeID
            ? min(1, max(0, displayedSec / total))
            : savedFraction(item)
        let barHeight: CGFloat = activeScrub ? 8 : 3

        return VStack(spacing: 6) {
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
                .background(.ultraThinMaterial, in: Capsule())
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
                        guard item.id == activeID,
                              abs(value.translation.width) >= abs(value.translation.height) else { return }
                        let ratio = min(max(Double(value.location.x / max(width, 1)), 0), 1)
                        scrubPreviewSeconds = ratio * total
                    }
                    .onEnded { value in
                        guard item.id == activeID, scrubPreviewSeconds != nil else {
                            scrubPreviewSeconds = nil
                            return
                        }
                        let ratio = min(max(Double(value.location.x / max(width, 1)), 0), 1)
                        let target = ratio * total
                        seconds = target
                        pool.seek(target)
                        scrubPreviewSeconds = nil
                    }
            )
            Color.clear.frame(height: max(safeBottom, 6))
        }
        .accessibilityLabel("Thanh tiến trình video ngắn")
    }

    // MARK: - TikTok Series Playlist & Full-Series Watch Drawer

    private var seriesPlaylistSheet: some View {
        let active = currentItem ?? items.first
        let episodes = active.map { seriesEpisodes(for: $0) } ?? feedItems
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

                        HStack(spacing: 8) {
                            if episodes.count > 1 {
                                Button {
                                    HapticTap.medium()
                                    focusSeriesFeed(episodes: episodes, title: seriesTitle, startAtID: active?.id ?? episodes[0].id)
                                    activeModal = nil
                                } label: {
                                    Label(
                                        lockedSeriesTitle == seriesTitle ? "Đang xem" : "Trọn bộ",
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
                                if episodes.count > 1 && lockedSeriesTitle != seriesTitle {
                                    // Smoothly switch into watching this series starting at the tapped episode!
                                    focusSeriesFeed(episodes: episodes, title: seriesTitle, startAtID: row.id)
                                } else {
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
            .navigationTitle("Trọn bộ & Playlist")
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

    // MARK: - Continuous Feed, Series Switching & Offline-First 2MB Preload Management

    private func seriesEpisodes(for item: CatalogItem) -> [CatalogItem] {
        let catalog = app.sources.first(where: { $0.id == sourceID })?.catalog ?? items
        return ShortsFeedBuilder.seriesEpisodes(for: item, in: catalog)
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
        guard let raw = item.streamURL, !raw.isEmpty else { return nil }
        return MediaLocator.url(for: raw)
    }

    private func hasPlayableStream(_ item: CatalogItem) -> Bool {
        resolvedPlayURL(for: item) != nil
    }

    private func boot() {
        autoScrollNext = app.shortsDefaults.autoScrollNext
        cleanMode = app.shortsDefaults.cleanMode
        pool.autoLoop = !autoScrollNext
        pool.onPlayToEnd = {
            advanceToNextShort()
        }
        let target = feedItems.contains(where: { $0.id == startID }) ? startID : (feedItems.first?.id ?? "")
        activeID = target
        Task { await AudioSessionCoordinator.shared.request(.videoExclusive) }
        attach(target, resume: true)
    }

    private func attach(_ id: String, resume: Bool) {
        pausedIndicator = false
        guard let item = feedItems.first(where: { $0.id == id }) else {
            pool.attach(url: nil)
            return
        }
        let url = resolvedPlayURL(for: item)
        pool.attach(url: url, cacheKey: ShortsPreloader.cacheKey(item.id))
        if resume {
            applyResume(item)
        } else {
            pool.seek(0)
            seconds = 0
        }
        if url != nil { pool.play() }
        preloadNeighbors(of: id)
    }

    private func applyResume(_ item: CatalogItem) {
        let ref = app.mediaRef(sourceID: sourceID, item: item)
        guard let snapshot = app.progress(for: ref) else {
            pool.seek(0)
            seconds = 0
            return
        }
        let playing = (item.duration ?? 0) > 0 ? Duration.seconds(item.duration ?? 0) : nil
        let decision = ResumePolicy.decide(snapshot: snapshot, nowPlayingDuration: playing)
        switch decision.action {
        case .resume(let from, _):
            let mark = Double(from.components.seconds) + Double(from.components.attoseconds) / 1e18
            pool.seek(mark)
            seconds = mark
        default:
            pool.seek(0)
            seconds = 0
        }
    }

    private func preloadNeighbors(of id: String) {
        guard let index = feedItems.firstIndex(where: { $0.id == id }) else { return }
        for offset in [index + 1, index - 1] where feedItems.indices.contains(offset) {
            let neighbor = feedItems[offset]
            if app.downloads.isDownloaded(sourceID: sourceID, itemID: neighbor.id) { continue }
            guard let raw = neighbor.streamURL, let url = MediaLocator.url(for: raw) else { continue }
            let key = ShortsPreloader.cacheKey(neighbor.id)
            Task { await ShortsPreloader.preload(url: url, key: key) }
        }
    }

    private func playbackClock() async {
        while !Task.isCancelled {
            if let currentID = activeID, !currentID.isEmpty {
                if !isScrubbing {
                    seconds = pool.seconds
                }
                isBuffering = pool.isBuffering() && !pausedIndicator
                if Date().timeIntervalSince(lastSaved) >= ResumePolicy.autosaveInterval {
                    persist(currentID)
                }
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    private func persist(_ id: String) {
        guard let item = feedItems.first(where: { $0.id == id }) else { return }
        let total = max(item.duration ?? lengthFallback, 0.01)
        let now = item.id == activeID ? seconds : savedSeconds(item)
        let completed = ResumePolicy.markCompleted(current: now, duration: total)
        app.saveProgress(
            ProgressSnapshot(
                ref: app.mediaRef(sourceID: sourceID, item: item),
                updatedAt: Date(),
                payload: .cinema(current: .seconds(now), duration: .seconds(total), completed: completed)
            )
        )
        lastSaved = Date()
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
            .shadow(color: Color(hex: "#FF2D55").opacity(0.45), radius: 14, y: 4)
            .rotationEffect(.degrees(reduceMotion ? 0 : burst.angle))
            .scaleEffect(reduceMotion ? 1.0 : (faded ? 1.38 : (popped ? 1.0 : 0.35)))
            .offset(y: (faded && !reduceMotion) ? -42 : 0)
            .opacity(faded ? 0.0 : (popped ? 0.96 : 0.0))
            .position(burst.location)
            .onAppear {
                withAnimation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.24, dampingFraction: 0.62)) {
                    popped = true
                }
                Task {
                    try? await Task.sleep(nanoseconds: 340_000_000)
                    withAnimation(.easeOut(duration: 0.36)) {
                        faded = true
                    }
                }
            }
    }
}

// MARK: - Spinning Mini Audio Disc (Retains Exact Angle on Pause)

private struct ShortsSpinningDisc: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var coverURL: String?
    var spinning: Bool
    @State private var pausedAngle: Double = 0
    @State private var spinStartDate: Date? = nil

    var body: some View {
        let shouldSpin = spinning && !reduceMotion && scenePhase == .active
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldSpin)) { ctx in
            let currentAngle: Double = {
                guard shouldSpin, let start = spinStartDate else { return pausedAngle }
                return pausedAngle + ctx.date.timeIntervalSince(start) * 45.0
            }()
            discBody
                .rotationEffect(.degrees(currentAngle))
        }
        .onAppear {
            if shouldSpin { spinStartDate = Date() }
        }
        .onChange(of: shouldSpin) { _, nowSpinning in
            if nowSpinning {
                spinStartDate = Date()
            } else if let start = spinStartDate {
                pausedAngle = (pausedAngle + Date().timeIntervalSince(start) * 45.0).truncatingRemainder(dividingBy: 360.0)
                spinStartDate = nil
            }
        }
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
                    .background(.ultraThinMaterial.opacity(0.65), in: Circle())
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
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
                .presentationBackground(.ultraThinMaterial)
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
