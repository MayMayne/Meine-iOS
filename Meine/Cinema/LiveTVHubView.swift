import SwiftUI

private struct LiveTVPlayTarget: Identifiable, Hashable {
    var id: String { "\(sourceID.rawValue)::\(item.id)" }
    let sourceID: SourceID
    let item: CatalogItem

    static func == (lhs: LiveTVPlayTarget, rhs: LiveTVPlayTarget) -> Bool {
        lhs.sourceID == rhs.sourceID && lhs.item.id == rhs.item.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(sourceID)
        hasher.combine(item.id)
    }
}

private struct LiveTVChannelEntry: Identifiable, Hashable {
    var id: String { "\(source.id.rawValue)::\(item.id)" }
    let source: SourceManifest
    let item: CatalogItem

    static func == (lhs: LiveTVChannelEntry, rhs: LiveTVChannelEntry) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(source.id)
        hasher.combine(item.id)
    }
}

private struct ChannelEPGPair {
    let current: IPTVEPGProgram?
    let next: IPTVEPGProgram?
}

struct LiveTVHubView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var isEmbeddedInNavigation: Bool = false
    var onSelectChannel: ((SourceID, CatalogItem) -> Void)? = nil

    @State private var searchText = ""
    @State private var selectedCategory = "Tất cả"
    @State private var showAddIPTV = false
    @State private var isRefreshing = false
    @State private var refreshTask: Task<Void, Never>? = nil
    @State private var playingTarget: LiveTVPlayTarget? = nil
    @State private var epgByChannelID: [String: ChannelEPGPair] = [:]

    private func isChannelFavorite(_ entry: LiveTVChannelEntry) -> Bool {
        app.isFavoriteLiveChannel(entry.id) || app.isFavoriteLiveChannel(entry.item.id)
    }

    private var allChannels: [LiveTVChannelEntry] {
        app.allLiveTVChannels.map { LiveTVChannelEntry(source: $0.source, item: $0.item) }
    }

    private var favoriteChannels: [LiveTVChannelEntry] {
        allChannels.filter { isChannelFavorite($0) }
    }

    private var categories: [String] {
        var seen: Set<String> = []
        var groups: [String] = []
        for entry in allChannels {
            let g = channelGroupTitle(for: entry.item)
            if !g.isEmpty && seen.insert(g).inserted {
                groups.append(g)
            }
        }
        groups.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        var result = ["Tất cả"]
        if !favoriteChannels.isEmpty {
            result.append("Yêu thích ★")
        }
        result.append(contentsOf: groups)
        return result
    }

    private var filteredChannels: [LiveTVChannelEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allChannels.filter { entry in
            let item = entry.item
            let group = channelGroupTitle(for: item)
            if selectedCategory == "Yêu thích ★" {
                guard isChannelFavorite(entry) else { return false }
            } else if selectedCategory != "Tất cả" {
                guard group == selectedCategory else { return false }
            }
            if query.isEmpty { return true }
            return item.title.lowercased().contains(query)
                || group.lowercased().contains(query)
                || entry.source.name.lowercased().contains(query)
        }
    }

    private var epgTaskKey: String {
        "\(allChannels.count)-\(selectedCategory)-\(filteredChannels.prefix(4).map(\.id).joined(separator: ","))"
    }

    var body: some View {
        Group {
            if isEmbeddedInNavigation {
                hubContent
            } else {
                NavigationStack {
                    hubContent
                }
            }
        }
    }

    private var hubContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if allChannels.isEmpty {
                    emptyStateView
                } else {
                    categoryStrip

                    if selectedCategory == "Tất cả",
                       searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       !favoriteChannels.isEmpty {
                        favoritesRail
                    }

                    channelListSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background {
            if isEmbeddedInNavigation {
                MetallicCanvasBackground(animated: false)
            }
        }
        .navigationTitle("Truyền hình Trực tuyến")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $searchText, prompt: "Tìm kênh TV, VTV, HBO, Thể thao...")
        .navigationDestination(item: $playingTarget) { target in
            PlayerHost(sourceID: target.sourceID, item: target.item)
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !allChannels.isEmpty {
                    Button {
                        refreshIPTVSources()
                    } label: {
                        if isRefreshing {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(isRefreshing)
                    .accessibilityLabel("Làm mới danh sách kênh")
                }

                Button {
                    HapticTap.light()
                    showAddIPTV = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Thêm nguồn IPTV")

                if !isEmbeddedInNavigation {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(app.theme.filledAccentColor)
                }
            }
        }
        .sheet(isPresented: $showAddIPTV) {
            SourceImportSheet()
        }
        .task(id: epgTaskKey) {
            await loadVisibleEPG()
        }
        .onDisappear {
            refreshTask?.cancel()
            refreshTask = nil
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "tv.and.mediabox")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(app.theme.filledAccentColor)
            Text("Chưa có kênh Truyền hình Trực tuyến")
                .font(.headline)
                .foregroundStyle(app.theme.inkColor)
                .multilineTextAlignment(.center)
            Text("Nạp liên kết M3U, M3U8, hoặc Xtream Codes để xem kênh LIVE kèm lịch phát sóng EPG Now/Next.")
                .font(.subheadline)
                .foregroundStyle(app.theme.secondaryInkColor)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
            Button {
                HapticTap.light()
                showAddIPTV = true
            } label: {
                Label("Thêm nguồn IPTV / M3U", systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
            }
            .buttonStyle(MeineButtonStyle(.primary))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 20)
        .meineSurface(.card, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { category in
                    let selected = selectedCategory == category
                    Button {
                        HapticTap.selection()
                        selectedCategory = category
                    } label: {
                        Text(category)
                            .font(.caption.weight(selected ? .bold : .medium))
                            .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background {
                                if selected {
                                    Capsule().fill(app.theme.filledAccentColor)
                                } else {
                                    Capsule()
                                        .fill(app.theme.surfaceCardFill)
                                        .overlay(Capsule().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                                }
                            }
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var favoritesRail: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Kênh yêu thích")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(app.theme.inkColor)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(favoriteChannels) { entry in
                        Button {
                            playChannel(source: entry.source, item: entry.item)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .topTrailing) {
                                    CachedCoverImage(
                                        urlString: entry.item.coverURL,
                                        fallbackSymbol: entry.item.symbol,
                                        maxPixelSize: 220
                                    )
                                    .frame(width: 126, height: 74)
                                    .background(Color.black.opacity(0.28))
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                    liveBadge
                                        .padding(6)
                                }
                                Text(entry.item.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(app.theme.inkColor)
                                    .lineLimit(1)
                                if let cur = epgByChannelID[entry.id]?.current {
                                    Text(cur.title)
                                        .font(.caption2)
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                        .lineLimit(1)
                                } else {
                                    Text(channelGroupTitle(for: entry.item))
                                        .font(.caption2)
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 126, alignment: .leading)
                            .padding(8)
                            .meineSurface(.card, cornerRadius: 14, border: app.theme.hairlineBorderColor)
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                    }
                }
            }
        }
    }

    private var channelListSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(filteredChannels.count) kênh")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(app.theme.secondaryInkColor)
                Spacer()
            }

            if filteredChannels.isEmpty {
                Text("Không tìm thấy kênh phù hợp.")
                    .font(.subheadline)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 32)
            } else {
                ForEach(filteredChannels) { entry in
                    channelRow(entry: entry)
                }
            }
        }
    }

    private func channelRow(entry: LiveTVChannelEntry) -> some View {
        let source = entry.source
        let item = entry.item
        let isFav = isChannelFavorite(entry)
        let epg = epgByChannelID[entry.id]
        let channelNo = tagValue(prefix: "ch:", in: item.tags)
        let group = channelGroupTitle(for: item)

        return HStack(spacing: 12) {
            Button {
                playChannel(source: source, item: item)
            } label: {
                HStack(spacing: 12) {
                    CachedCoverImage(
                        urlString: item.coverURL,
                        fallbackSymbol: item.symbol,
                        maxPixelSize: 200
                    )
                    .frame(width: 56, height: 56)
                    .background(Color.black.opacity(0.24))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6)
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            if let channelNo, !channelNo.isEmpty {
                                Text(channelNo)
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(app.theme.filledAccentColor.opacity(0.18), in: Capsule())
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(app.theme.inkColor)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            liveBadge
                        }

                        Text("\(group) · \(source.name)")
                            .font(.caption)
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .lineLimit(1)

                        if let cur = epg?.current {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Đang phát: \(cur.title)")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .lineLimit(1)
                                ProgressView(value: cur.progressFraction())
                                    .tint(app.theme.filledAccentColor)
                                if let nxt = epg?.next {
                                    Text("Tiếp theo: \(nxt.title)")
                                        .font(.caption2)
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                HapticTap.light()
                if app.isFavoriteLiveChannel(item.id) && !app.isFavoriteLiveChannel(entry.id) {
                    app.toggleFavoriteLiveChannel(item.id)
                } else {
                    app.toggleFavoriteLiveChannel(entry.id)
                }
            } label: {
                Image(systemName: isFav ? "star.fill" : "star")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isFav ? Color.orange : app.theme.secondaryInkColor)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFav ? "Bỏ yêu thích \(item.title)" : "Yêu thích \(item.title)")
        }
        .padding(12)
        .meineSurface(.card, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private var liveBadge: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(Color.red)
                .frame(width: 6, height: 6)
            Text("LIVE")
                .font(.system(size: 10, weight: .bold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Color.black.opacity(0.65), in: Capsule())
    }

    private func channelGroupTitle(for item: CatalogItem) -> String {
        let g = item.genres.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return g.isEmpty ? item.subtitle : g
    }

    private func tagValue(prefix: String, in tags: [String]) -> String? {
        for tag in tags where tag.hasPrefix(prefix) {
            return String(tag.dropFirst(prefix.count))
        }
        return nil
    }

    private func playChannel(source: SourceManifest, item: CatalogItem) {
        HapticTap.light()
        if let onSelectChannel {
            onSelectChannel(source.id, item)
        } else {
            playingTarget = LiveTVPlayTarget(sourceID: source.id, item: item)
        }
    }

    private func refreshIPTVSources() {
        refreshTask?.cancel()
        isRefreshing = true
        refreshTask = Task {
            defer {
                isRefreshing = false
                refreshTask = nil
            }
            for src in app.visibleSources where src.hasDynamicUpstream && src.catalog.contains(where: AppModel.isLiveTVItem) {
                if Task.isCancelled { return }
                await app.rehydrateSource(src.id, force: true)
            }
            if !Task.isCancelled {
                await loadVisibleEPG()
            }
        }
    }

    private func loadVisibleEPG() async {
        let sample = Array(filteredChannels.prefix(250))
        guard !sample.isEmpty else { return }

        var epgURLs: [String] = []
        var seenEPGs = Set<String>()
        for src in app.visibleSources {
            for up in src.activeUpstreams(includeNSFW: app.effectiveShowNSFW(for: src.id)) {
                if let raw = up.config["epgURL"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !raw.isEmpty,
                   seenEPGs.insert(raw).inserted {
                    epgURLs.append(raw)
                }
            }
        }
        for epgURL in epgURLs {
            if Task.isCancelled { return }
            await IPTVEPGStore.shared.loadIfNeeded(epgURLString: epgURL)
        }

        let now = Date()
        var loaded: [String: ChannelEPGPair] = [:]
        for entry in sample {
            if Task.isCancelled { return }
            let tvgID = tagValue(prefix: "epg:", in: entry.item.tags)
            let pair = await IPTVEPGStore.shared.nowAndNext(
                tvgID: tvgID,
                channelName: entry.item.title,
                at: now
            )
            if pair.current != nil || pair.next != nil {
                loaded[entry.id] = ChannelEPGPair(current: pair.current, next: pair.next)
            }
        }
        if !Task.isCancelled {
            epgByChannelID = loaded
        }
    }
}
