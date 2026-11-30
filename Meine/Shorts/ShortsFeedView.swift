import AVFoundation
import SwiftUI
import UIKit

struct ShortsFeedView: View {
    var sourceID: SourceID
    var items: [CatalogItem]
    var startID: String

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeID: String?
    @State private var liked: Set<String> = []
    @State private var hearts: [String: Int] = [:]
    @State private var commentsByItem: [String: [String]] = [:]
    @State private var seconds: Double = 0
    @State private var pausedIndicator = false
    @State private var shareTitle: String?
    @State private var episodesOpen = false
    @State private var commentsOpen = false
    @State private var commentDraft = ""
    @State private var lastSaved = Date.distantPast

    private let pool = ShortsPlayerPool.shared

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let size = CGSize(
                width: geo.size.width + insets.leading + insets.trailing,
                height: geo.size.height + insets.top + insets.bottom
            )
            ZStack {
                Color.black.ignoresSafeArea()
                if items.isEmpty {
                    emptyView
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(items) { item in
                                shortCard(item, size: size, insets: insets)
                                    .frame(width: size.width, height: size.height)
                                    .id(item.id)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $activeID)
                }

                topBar(safeTop: insets.top)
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
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive {
                if let activeID { persist(activeID) }
                pool.pause()
            }
        }
        .onDisappear {
            if let activeID { persist(activeID) }
            pool.pause()
        }
        .onChange(of: activeID) { old, new in
            if let old, old != new { persist(old) }
            if let new, old != new { attach(new, resume: true) }
        }
        .task { await playbackClock() }
        .sheet(isPresented: $episodesOpen) { episodeDrawerSheet }
        .sheet(isPresented: $commentsOpen) { commentsSheet }
        .sheet(item: shareBinding) { ticket in
            ShareSheet(items: [ticket.title])
        }
    }

    // MARK: - Top Floating Controls

    private func topBar(safeTop: CGFloat) -> some View {
        VStack {
            HStack {
                IconButton(systemName: "chevron.backward", tooltip: "Quay lại") {
                    if let activeID { persist(activeID) }
                    dismiss()
                }
                Spacer()
                IconButton(systemName: "rectangle.grid.2x2", tooltip: "Khay chọn tập (1–100)") {
                    episodesOpen = true
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.top, max(safeTop, 12) + 4)
            Spacer()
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

    // MARK: - Single 9:16 Short Slot

    private func shortCard(_ item: CatalogItem, size: CGSize, insets: EdgeInsets) -> some View {
        let isCurrent = item.id == activeID
        return ZStack {
            if isCurrent && hasPlayableStream(item) {
                ShortsVideoSurface(pool: pool)
            } else {
                staticPoster(item)
            }

            LinearGradient(
                colors: [.black.opacity(0.28), .clear, .clear, .black.opacity(0.75)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            if isCurrent && pausedIndicator {
                Image(systemName: "play.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(.white.opacity(0.86))
                    .padding(22)
                    .background(.ultraThinMaterial, in: Circle())
                    .transition(.scale.combined(with: .opacity))
                    .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                Spacer()
                HStack(alignment: .bottom, spacing: 14) {
                    bottomInfoBlock(item)
                    rightActionRail(item)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 8)

                bottomScrubBar(item, width: size.width, safeBottom: insets.bottom)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture {
            guard isCurrent else { return }
            HapticTap.light()
            if pool.isPlaying() {
                pool.pause()
                withAnimation(MeineMotion.quickState) { pausedIndicator = true }
            } else {
                pool.play()
                withAnimation(MeineMotion.quickState) { pausedIndicator = false }
            }
        }
    }

    private func staticPoster(_ item: CatalogItem) -> some View {
        ZStack {
            LinearGradient(
                colors: ArtworkColorExtractor.deterministicPalette(for: item.title),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if item.coverURL != nil {
                CachedCoverImage(urlString: item.coverURL, fallbackSymbol: item.symbol)
            }
            VStack(spacing: 12) {
                if item.coverURL == nil {
                    Image(systemName: item.symbol.contains(".") ? item.symbol : "rectangle.portrait")
                        .font(.system(size: 56, weight: .ultraLight))
                        .foregroundStyle(.white.opacity(0.84))
                }
                if !hasPlayableStream(item) {
                    Text("Tập mẫu · Nạp nguồn video 9:16 để phát")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
        }
    }

    private func bottomInfoBlock(_ item: CatalogItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let ep = item.episode {
                let total = max(item.episodeTotal ?? seriesItems.count, ep)
                Button {
                    HapticTap.light()
                    episodesOpen = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "rectangle.stack.fill").font(.caption2)
                        Text("Tập \(ep)/\(total)").font(.caption.weight(.bold))
                        Image(systemName: "chevron.up").font(.caption2)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chọn tập, đang xem tập \(ep) trên \(total)")
            }

            Text(item.title)
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(1)

            if !item.subtitle.isEmpty {
                Text(item.subtitle)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rightActionRail(_ item: CatalogItem) -> some View {
        let isLiked = liked.contains(item.id)
        let likeCount = hearts[item.id, default: 0]
        let commentCount = commentsByItem[item.id, default: []].count

        return VStack(spacing: 14) {
            ShortsRailButton(
                symbol: isLiked ? "heart.fill" : "heart",
                tint: isLiked ? Color.pink : .white,
                tooltip: "Thích",
                badge: likeCount > 0 ? "\(likeCount)" : nil
            ) {
                HapticTap.medium()
                if isLiked {
                    liked.remove(item.id)
                    hearts[item.id] = max(0, likeCount - 1)
                } else {
                    liked.insert(item.id)
                    hearts[item.id] = likeCount + 1
                }
            }

            ShortsRailButton(
                symbol: "bubble.right.fill",
                tint: .white,
                tooltip: "Bình luận",
                badge: commentCount > 0 ? "\(commentCount)" : nil
            ) {
                commentsOpen = true
            }

            ShortsRailButton(
                symbol: app.inVault(sourceID: sourceID, item: item) ? "bookmark.fill" : "bookmark",
                tint: app.inVault(sourceID: sourceID, item: item) ? Color(hex: "#8ECAE6") : .white,
                tooltip: "Lưu vào Thư viện riêng",
                badge: nil
            ) {
                app.toggleVault(sourceID: sourceID, item: item)
            }

            ShortsRailButton(
                symbol: "arrowshape.turn.up.right.fill",
                tint: .white,
                tooltip: "Chia sẻ",
                badge: nil
            ) {
                shareTitle = item.title
            }
        }
    }

    /// Ultra-thin 2pt visual bar backed by a full 44pt HIG touch target hugging the safe bottom edge.
    private func bottomScrubBar(_ item: CatalogItem, width: CGFloat, safeBottom: CGFloat) -> some View {
        let fraction = item.id == activeID ? liveFraction(item) : savedFraction(item)
        return VStack(spacing: 0) {
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.26)).frame(height: 2)
                Rectangle()
                    .fill(Color(hex: "#8ECAE6"))
                    .frame(width: max(2, width * fraction), height: 2)
            }
            .frame(height: 44, alignment: .bottom)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard item.id == activeID else { return }
                        let ratio = min(max(Double(value.location.x / max(width, 1)), 0), 1)
                        let total = max(item.duration ?? lengthFallback, 1)
                        let target = ratio * total
                        seconds = target
                        pool.seek(target)
                    }
            )
            Color.clear.frame(height: max(safeBottom, 4))
        }
        .accessibilityLabel("Thanh tiến trình video ngắn")
    }

    // MARK: - PineDrama Bottom Sheet Episode Grid (1..100+)

    private var episodeDrawerSheet: some View {
        let series = seriesItems
        return NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 10)], spacing: 10) {
                    ForEach(series) { row in
                        let isCurrent = row.id == activeID
                        let snap = app.progress(for: app.mediaRef(sourceID: sourceID, item: row))
                        let completed: Bool = {
                            if case .cinema(_, _, let done) = snap?.payload { return done }
                            return false
                        }()
                        let inProgress = snap != nil && !completed

                        Button {
                            HapticTap.selection()
                            activeID = row.id
                            episodesOpen = false
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Text(episodeLabel(row))
                                    .font(.callout.monospacedDigit().weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(
                                        isCurrent
                                            ? app.theme.filledAccentColor
                                            : (completed ? Color.white.opacity(0.14) : Color.white.opacity(0.07)),
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(isCurrent ? Color(hex: "#8ECAE6") : Color.clear, lineWidth: 1.5)
                                    )
                                if completed {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(Color(hex: "#8ECAE6"))
                                        .padding(5)
                                } else if inProgress {
                                    Circle()
                                        .fill(Color(hex: "#8ECAE6"))
                                        .frame(width: 7, height: 7)
                                        .padding(6)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                        .accessibilityLabel("Tập \(episodeLabel(row))")
                    }
                }
                .padding(20)
            }
            .background(Color(hex: "#0D1117").ignoresSafeArea())
            .navigationTitle("Chọn tập (\(series.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { episodesOpen = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
        .preferredColorScheme(.dark)
    }

    // MARK: - Local Comments Drawer (Keyboard-Friendly Medium + Large Detents)

    private var commentsSheet: some View {
        let currentKey = activeID ?? startID
        let rows = commentsByItem[currentKey, default: ["Tập này mở màn cuốn thật!", "Tua mượt không độ trễ."]]
        return NavigationStack {
            VStack(spacing: 12) {
                List(rows, id: \.self) { text in
                    Text(text).font(.subheadline)
                }
                .listStyle(.plain)

                HStack(spacing: 8) {
                    TextField("Viết bình luận…", text: $commentDraft)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        let clean = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        commentsByItem[currentKey, default: rows].append(clean)
                        commentDraft = ""
                    } label: {
                        Text("Gửi")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(app.theme.filledAccentColor)
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
            .navigationTitle("Bình luận (\(rows.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { commentsOpen = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
    }

    // MARK: - Playback & 2MB Preload Management

    private var seriesItems: [CatalogItem] {
        guard let current = items.first(where: { $0.id == activeID }) ?? items.first,
              let series = current.seriesID, !series.isEmpty else {
            return items
        }
        let rows = app.itemsForSeries(series, sourceID: sourceID)
        return rows.isEmpty ? items.filter { $0.seriesID == series } : rows
    }

    private var shareBinding: Binding<ShortsShareTicket?> {
        Binding(
            get: { shareTitle.map { ShortsShareTicket(title: $0) } },
            set: { shareTitle = $0?.title }
        )
    }

    private func hasPlayableStream(_ item: CatalogItem) -> Bool {
        guard let raw = item.streamURL, !raw.isEmpty else { return false }
        return MediaLocator.url(for: raw) != nil
    }

    private func boot() {
        let target = items.contains(where: { $0.id == startID }) ? startID : (items.first?.id ?? "")
        activeID = target
        Task { await AudioSessionCoordinator.shared.request(.videoExclusive) }
        attach(target, resume: true)
    }

    private func attach(_ id: String, resume: Bool) {
        pausedIndicator = false
        guard let item = items.first(where: { $0.id == id }) else {
            pool.attach(url: nil)
            return
        }
        let url = (item.streamURL ?? "").isEmpty ? nil : MediaLocator.url(for: item.streamURL ?? "")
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
        case .resume(let from, let toast):
            let mark = Double(from.components.seconds) + Double(from.components.attoseconds) / 1e18
            pool.seek(mark)
            seconds = mark
            app.showHUD(toast)
        default:
            pool.seek(0)
            seconds = 0
        }
    }

    private func preloadNeighbors(of id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        for offset in [index + 1, index - 1] where items.indices.contains(offset) {
            let neighbor = items[offset]
            guard let raw = neighbor.streamURL, let url = MediaLocator.url(for: raw) else { continue }
            let key = ShortsPreloader.cacheKey(neighbor.id)
            Task { await ShortsPreloader.preload(url: url, key: key) }
        }
    }

    private func playbackClock() async {
        while !Task.isCancelled {
            if let currentID = activeID, !currentID.isEmpty {
                seconds = pool.seconds
                if Date().timeIntervalSince(lastSaved) >= ResumePolicy.autosaveInterval {
                    persist(currentID)
                }
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
    }

    private func persist(_ id: String) {
        guard let item = items.first(where: { $0.id == id }) else { return }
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

    private func liveFraction(_ item: CatalogItem) -> Double {
        min(1, max(0, seconds / max(item.duration ?? lengthFallback, 0.01)))
    }

    private func savedFraction(_ item: CatalogItem) -> Double {
        min(1, savedSeconds(item) / max(item.duration ?? 1, 0.01))
    }

    private func savedSeconds(_ item: CatalogItem) -> Double {
        guard let snap = app.progress(for: app.mediaRef(sourceID: sourceID, item: item)),
              case .cinema(let current, _, _) = snap.payload else { return 0 }
        return Double(current.components.seconds) + Double(current.components.attoseconds) / 1e18
    }

    private func episodeLabel(_ item: CatalogItem) -> String {
        if let ep = item.episode { return "\(ep)" }
        return item.title
    }
}

private struct ShortsRailButton: View {
    var symbol: String
    var tint: Color
    var tooltip: String
    var badge: String?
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
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 46, height: 46)
                    .background(.ultraThinMaterial.opacity(0.65), in: Circle())
                if let badge {
                    Text(badge)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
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

private struct ShortsShareTicket: Identifiable {
    var id: String { title }
    var title: String
}

private struct ShortsVideoSurface: UIViewRepresentable {
    var pool: ShortsPlayerPool

    func makeUIView(context: Context) -> ShortsPlayerCanvas {
        let canvas = ShortsPlayerCanvas()
        pool.bind(canvas)
        return canvas
    }

    func updateUIView(_ view: ShortsPlayerCanvas, context: Context) {
        pool.bind(view)
    }
}
