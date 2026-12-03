import SwiftUI

/// Rich Work Detail Screen (Apple TV+ / Infuse / Tachimanga aesthetic):
/// Displays a single grouped Movie, Series, Manga, or Novel with hero artwork,
/// metadata, synopsis, cast/creators, primary Play/Continue CTA, bookmark/download,
/// and all episodes or chapters cleanly nested inside.
struct WorkDetailView: View {
    let sourceID: SourceID
    let workID: String
    var onOpenItem: (SourceID, CatalogItem, Int?) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hydratedWork: CatalogWork?
    @State private var loadingDetail = false
    @State private var expandSynopsis = false
    @State private var sortAscending = true
    @State private var selectedSeason: Int? = nil

    private var source: SourceManifest? {
        app.source(byID: sourceID)
    }

    private var baseWork: CatalogWork? {
        guard let src = source else { return nil }
        if let found = app.work(forWorkID: workID, in: src) {
            return found
        }
        if let transient = app.item(sourceID: sourceID, itemID: workID) {
            return CatalogWorkGrouper.buildWork(from: [transient], sourceID: sourceID)
        }
        return nil
    }

    private var work: CatalogWork? {
        hydratedWork ?? baseWork
    }

    private var sourceAccent: Color {
        if let hex = source?.design?.usableAccentHex {
            return Color(hex: hex)
        }
        return app.theme.filledAccentColor
    }

    private var sourceAccentInk: Color {
        if let hex = source?.design?.usableAccentHex {
            return Color.contrastingInk(forHex: hex)
        }
        return app.theme.filledAccentInkColor
    }

    private var resolvedScheme: ColorScheme {
        app.canvasIsDark(for: source?.design) ? .dark : .light
    }

    private var sourceCanvasColor: Color {
        if !app.theme.homeBackdropMode.forcesDarkCanvas,
           let bgHex = source?.design?.backgroundHex?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bgHex.isEmpty {
            return Color(hex: bgHex)
        }
        if resolvedScheme == .dark {
            return app.theme.isDarkHSBCanvas ? app.theme.backgroundColor : Color(hex: "#090D16")
        }
        return app.theme.backgroundColor
    }

    var body: some View {
        let scheme = resolvedScheme
        ZStack(alignment: .topLeading) {
            Color.clear.ignoresSafeArea()

            if let work {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        heroHeader(work)

                        VStack(alignment: .leading, spacing: 18) {
                            primaryActionRow(work)

                            if !work.genres.isEmpty {
                                genreStrip(work.genres)
                            }

                            if let synopsis = work.synopsis, !synopsis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                synopsisBlock(synopsis)
                            }

                            if work.director != nil || work.author != nil || !work.cast.isEmpty {
                                creditsBlock(work)
                            }

                            if loadingDetail {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text("Đang tải danh sách tập…")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            episodesOrChaptersSection(work)
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 42)
                    }
                }
                .onScrollPhaseChange { _, phase in
                    ScrollMotionGate.shared.isScrolling = phase.isScrolling
                }
                .ignoresSafeArea(edges: .top)
            } else {
                ContentUnavailableView("Không tìm thấy tác phẩm", systemImage: "film.stack")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(scheme, for: .navigationBar)
        .environment(\.colorScheme, scheme)
        .onAppear {
            app.presentedDetailSourceID = sourceID
        }
        .onDisappear {
            ScrollMotionGate.shared.isScrolling = false
            if app.presentedDetailSourceID == sourceID {
                app.presentedDetailSourceID = nil
            }
        }
        .task(id: workID) {
            await hydrateIfNeeded()
        }
    }

    // MARK: - Hero Banner + Poster + Title

    @ViewBuilder
    private func heroHeader(_ work: CatalogWork) -> some View {
        let backdropDuplicatesCover = work.backdropURL == nil || work.backdropURL == work.coverURL
        ZStack(alignment: .bottomLeading) {
            CachedCoverImage(
                urlString: work.backdropURL ?? work.coverURL,
                fallbackSymbol: work.kind.symbol,
                maxPixelSize: 720
            )
            .frame(height: 340)
            .frame(maxWidth: .infinity)
            .scaleEffect(backdropDuplicatesCover ? 1.06 : 1.0)
            .opacity(backdropDuplicatesCover ? 0.52 : 0.88)
            .clipped()
            .overlay(
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.54),
                        Color.black.opacity(0.24),
                        sourceCanvasColor.opacity(0.84),
                        sourceCanvasColor.opacity(0.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .mask(
                LinearGradient(
                    colors: [.white, .white, .white.opacity(0.65), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            HStack(alignment: .bottom, spacing: 14) {
                ZStack {
                    LinearGradient(
                        colors: [sourceAccent.opacity(0.28), sourceAccent.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    CachedCoverImage(
                        urlString: work.coverURL ?? work.backdropURL,
                        fallbackSymbol: work.kind.symbol,
                        maxPixelSize: 360
                    )
                }
                .frame(width: 102, height: 148)
                .meineMediaFrame(cornerRadius: app.theme.controlCornerRadius)
                .shadow(color: .black.opacity(0.32), radius: 14, y: 8)

                VStack(alignment: .leading, spacing: 6) {
                    Text(work.title)
                        .font(.system(.title2, design: app.theme.displayFontDesign).weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(3)

                    metaFactsLine(work)
                }
                .padding(.bottom, 4)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)
        }
    }

    private func metaFactsLine(_ work: CatalogWork) -> some View {
        var facts: [String] = []
        if let year = work.year, !year.isEmpty { facts.append(year) }
        if let status = work.status, !status.isEmpty { facts.append(status) }
        if let badge = work.countBadge, !badge.isEmpty, !facts.contains(badge) { facts.append(badge) }
        return HStack(spacing: 8) {
            if let rating = work.rating, rating > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(sourceAccent)
                    Text(String(format: "%.1f", rating))
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
            }
            if !facts.isEmpty {
                Text(facts.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Primary Play / Continue + Bookmark + Download

    private func primaryActionRow(_ work: CatalogWork) -> some View {
        let resumeTarget = resolveResumeTarget(for: work)
        let isBookmarked = app.inVault(sourceID: sourceID, item: work.primaryItem)
        let controlShape = app.theme.controlShape()
        let actionLabel: String = {
            if resumeTarget.hasProgress {
                return work.kind == .cinema || work.kind == .shortFilm ? "Xem tiếp" : "Đọc tiếp"
            }
            return work.kind == .cinema || work.kind == .shortFilm ? "Xem ngay" : "Đọc ngay"
        }()

        return HStack(spacing: 10) {
            Button {
                HapticTap.medium()
                onOpenItem(sourceID, resumeTarget.item, resumeTarget.chapterIndex)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: work.kind == .cinema || work.kind == .shortFilm ? "play.fill" : "book.fill")
                        .font(.subheadline.weight(.bold))
                    Text(actionLabel)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(sourceAccentInk)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(sourceAccent, in: controlShape)
            }
            .buttonStyle(TactileCardButtonStyle(pressScale: 0.97))

            Button {
                HapticTap.selection()
                app.toggleVault(sourceID: sourceID, item: work.primaryItem)
            } label: {
                Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isBookmarked ? sourceAccent : .primary)
                    .frame(width: 48, height: 48)
                    .meineSurface(.scrollCard, cornerRadius: app.theme.controlCornerRadius, border: app.theme.chipBorderColor)
            }
            .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
            .accessibilityLabel(isBookmarked ? "Bỏ lưu" : "Lưu vào Kho")

            if work.primaryItem.streamURL != nil {
                let downloaded = app.downloads.isDownloaded(sourceID: sourceID, itemID: work.primaryItem.id)
                Button {
                    HapticTap.light()
                    if !downloaded {
                        app.downloads.download(sourceID: sourceID, item: work.primaryItem) { msg in
                            app.showHUD(msg)
                        }
                    }
                } label: {
                    Image(systemName: downloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(downloaded ? app.theme.successColor : .primary)
                        .frame(width: 48, height: 48)
                        .meineSurface(.scrollCard, cornerRadius: app.theme.controlCornerRadius, border: app.theme.chipBorderColor)
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
                .accessibilityLabel(downloaded ? "Đã tải về" : "Tải về")
            }
        }
    }

    // MARK: - Genres, Synopsis & Cast

    private func genreStrip(_ genres: [String]) -> some View {
        let pillShape = app.theme.pillShape()
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(genres, id: \.self) { genre in
                    Text(genre)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary.opacity(0.86))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.primary.opacity(0.08), in: pillShape)
                        .overlay(pillShape.strokeBorder(.primary.opacity(0.14), lineWidth: 0.65))
                }
            }
        }
    }

    private func synopsisBlock(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(expandSynopsis ? nil : 3)
                .lineSpacing(3)

            if text.count > 130 {
                Button {
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                        expandSynopsis.toggle()
                    }
                } label: {
                    Text(expandSynopsis ? "Thu gọn" : "Xem thêm")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(sourceAccent)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func creditsBlock(_ work: CatalogWork) -> some View {
        let pillShape = app.theme.pillShape()
        return VStack(alignment: .leading, spacing: 10) {
            if let director = work.director, !director.isEmpty {
                HStack(spacing: 6) {
                    Text("Đạo diễn")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(director)
                        .font(.caption.weight(.medium))
                }
            }
            if let author = work.author, !author.isEmpty {
                HStack(spacing: 6) {
                    Text("Tác giả")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(author)
                        .font(.caption.weight(.medium))
                }
            }
            if !work.cast.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(work.kind == .manga || work.kind == .novel ? "Nhân vật" : "Diễn viên")
                        .font(.subheadline.weight(.semibold))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(work.cast, id: \.self) { person in
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(sourceAccent.opacity(0.18))
                                        .frame(width: 24, height: 24)
                                        .overlay(
                                            Text(String(person.prefix(1)).uppercased())
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(sourceAccent)
                                        )
                                    Text(person)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                }
                                .padding(.leading, 6)
                                .padding(.trailing, 12)
                                .padding(.vertical, 6)
                                .background(.primary.opacity(0.08), in: pillShape)
                                .overlay(pillShape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.6))
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Episodes / Chapters Section (LazyVStack + Zero Repeated Thumbnail Spam)

    @ViewBuilder
    private func episodesOrChaptersSection(_ work: CatalogWork) -> some View {
        if work.kind == .novel, work.episodes.count == 1, !work.primaryItem.chapters.isEmpty {
            let chapters = work.primaryItem.chapters
            let indices = sortAscending ? Array(chapters.indices) : Array(chapters.indices.reversed())

            LazyVStack(alignment: .leading, spacing: 10) {
                sectionBar(title: "Chương (\(chapters.count))")
                ForEach(indices, id: \.self) { idx in
                    let chapter = chapters[idx]
                    Button {
                        HapticTap.light()
                        onOpenItem(sourceID, work.primaryItem, idx)
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(idx + 1)")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(sourceAccent)
                                .frame(width: 28, height: 28)
                                .background(sourceAccent.opacity(0.14), in: app.theme.pillShape())
                            Text(chapter.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(minHeight: 48)
                        .meineSurface(.scrollCard, cornerRadius: app.theme.controlCornerRadius, border: app.theme.chipBorderColor)
                    }
                    .buttonStyle(.plain)
                }
            }
        } else if work.episodes.count > 1 {
            let seasons = Array(Set(work.episodes.compactMap(\.season))).sorted()
            let activeSeason = selectedSeason ?? seasons.first
            let filteredEpisodes: [CatalogItem] = {
                let base = seasons.count > 1
                    ? work.episodes.filter { ($0.season ?? seasons.first) == activeSeason }
                    : work.episodes
                return sortAscending ? base : base.reversed()
            }()
            // Only show episode thumbnails when episodes actually have distinct artwork (avoid stamping 1 poster 60x!).
            let hasDistinctCovers = Set(work.episodes.compactMap(\.coverURL).filter { !$0.isEmpty }).count > 1
            let sectionTitle = (work.kind == .manga || work.kind == .novel)
                ? "Chương (\(work.episodes.count))"
                : "Tập phim (\(work.episodes.count))"

            LazyVStack(alignment: .leading, spacing: 10) {
                sectionBar(title: sectionTitle)

                if seasons.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(seasons, id: \.self) { season in
                                MeineChoiceChip(title: "Mùa \(season)", isSelected: activeSeason == season) {
                                    selectedSeason = season
                                }
                            }
                        }
                    }
                }

                ForEach(filteredEpisodes) { ep in
                    episodeRow(ep, work: work, showThumbnail: hasDistinctCovers)
                }
            }
        }
    }

    private func sectionBar(title: String) -> some View {
        HStack {
            Text(title)
                .font(.headline)
            Spacer()
            Button {
                HapticTap.selection()
                withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                    sortAscending.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: sortAscending ? "arrow.up.arrow.down" : "arrow.down.to.line")
                        .font(.caption.weight(.semibold))
                    Text(sortAscending ? "Cũ → Mới" : "Mới → Cũ")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(sourceAccent)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func cleanedEpisodeTitle(_ ep: CatalogItem, work: CatalogWork) -> String {
        if work.episodes.count == 1 { return ep.title }
        let subTrimmed = ep.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let subLower = subTrimmed.lowercased()
        let isGenericSubtitle = subTrimmed.isEmpty
            || subTrimmed == work.subtitle
            || subTrimmed == work.title
            || subLower.contains("google drive")
            || subLower.contains("onedrive")
            || subLower.contains("dropbox")
            || subLower.contains("webdav")
            || subLower.contains("phụ đề")
            || subLower.contains(" · ")
            || subLower == "otruyen"
            || subLower == "mangadex"
            || subLower == "cứu truyện"
        if !isGenericSubtitle {
            if let n = ep.episode {
                return work.kind == .manga ? "Chương \(n) · \(subTrimmed)" : "Tập \(n) · \(subTrimmed)"
            }
        }
        // Strip redundant leading series title (e.g. "One Piece - Tập 12" -> "Tập 12") safely across NFC/NFD Unicode
        let baseTitle = work.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleaned = ep.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !baseTitle.isEmpty,
           let prefixRange = cleaned.range(of: baseTitle, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) {
            let tail = String(cleaned[prefixRange.upperBound...])
                .trimmingCharacters(in: CharacterSet(charactersIn: " -–—·:|"))
            if !tail.isEmpty {
                cleaned = tail
            }
        }
        return cleaned
    }

    private func episodeRow(_ ep: CatalogItem, work: CatalogWork, showThumbnail: Bool) -> some View {
        let ref = app.mediaRef(sourceID: sourceID, item: ep)
        let frac = app.progress(for: ref)?.completionFraction ?? 0
        let epNumber = ep.episode.map { "\($0)" }
        let displayTitle = cleanedEpisodeTitle(ep, work: work)
        let isSpecialTitle: Bool = {
            let low = displayTitle.lowercased()
            return low.contains("ngoại truyện") || low.contains("movie") || low.contains("ova") || low.contains("special") || low.contains("sp")
        }()

        return Button {
            HapticTap.light()
            onOpenItem(sourceID, ep, nil)
        } label: {
            HStack(spacing: 12) {
                if showThumbnail, ep.coverURL != nil, (work.kind == .cinema || work.kind == .shortFilm) {
                    ZStack {
                        LinearGradient(
                            colors: [sourceAccent.opacity(0.24), sourceAccent.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        CachedCoverImage(urlString: ep.coverURL, fallbackSymbol: ep.kind.symbol, maxPixelSize: 360)
                    }
                    .frame(width: 92, height: 54)
                    .meineMediaFrame(cornerRadius: app.theme.controlCornerRadius)
                    .overlay(alignment: .bottomLeading) {
                        if frac > 0.02 {
                            GeometryReader { bar in
                                Capsule()
                                    .fill(sourceAccent)
                                    .frame(width: bar.size.width * min(1, max(0.05, frac)), height: 3)
                            }
                            .frame(height: 3)
                            .padding(4)
                        }
                    }
                } else {
                    Group {
                        if let epNumber {
                            Text(epNumber)
                                .font(.caption.weight(.bold).monospacedDigit())
                        } else if isSpecialTitle {
                            Text("SP")
                                .font(.caption2.weight(.bold))
                        } else {
                            Image(systemName: work.kind == .cinema || work.kind == .shortFilm ? "play.fill" : "book.pages.fill")
                                .font(.caption2.weight(.bold))
                        }
                    }
                    .foregroundStyle(frac > 0.02 ? sourceAccentInk : sourceAccent)
                    .frame(minWidth: 34, minHeight: 34)
                    .padding(.horizontal, 4)
                    .background(frac > 0.02 ? sourceAccent : sourceAccent.opacity(0.14), in: app.theme.pillShape())
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if let dur = ep.duration, dur > 0 {
                            Text(TimeCodes.format(dur))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else if !ep.pageURLs.isEmpty {
                            Text("\(ep.pageURLs.count) trang")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else if let badge = ep.badge, !badge.isEmpty, work.kind == .cinema {
                            Text(badge)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        if frac > 0.02 {
                            Text("\(Int(frac * 100))%")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(sourceAccent)
                        }
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: work.kind == .cinema || work.kind == .shortFilm ? "play.circle.fill" : "chevron.right")
                    .font(work.kind == .cinema || work.kind == .shortFilm ? .title3 : .caption.weight(.semibold))
                    .foregroundStyle(work.kind == .cinema || work.kind == .shortFilm ? sourceAccent : Color.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(minHeight: 54)
            .meineSurface(.scrollCard, cornerRadius: app.theme.controlCornerRadius, border: app.theme.chipBorderColor)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private func resolveResumeTarget(for work: CatalogWork) -> (item: CatalogItem, chapterIndex: Int?, hasProgress: Bool) {
        if work.kind == .novel, work.episodes.count == 1 {
            let ref = app.mediaRef(sourceID: sourceID, item: work.primaryItem)
            if let snap = app.progress(for: ref), case .novel(let chID, _, _) = snap.payload,
               let idx = work.primaryItem.chapters.firstIndex(where: { $0.id == chID }) {
                return (work.primaryItem, idx, true)
            }
            return (work.primaryItem, 0, false)
        }
        var latestItem: CatalogItem?
        var latestDate: Date = .distantPast
        for ep in work.episodes {
            let ref = app.mediaRef(sourceID: sourceID, item: ep)
            if let snap = app.progress(for: ref), snap.updatedAt > latestDate {
                latestDate = snap.updatedAt
                latestItem = ep
            }
        }
        if let latestItem {
            return (latestItem, nil, true)
        }
        return (work.primaryItem, nil, false)
    }

    private func hydrateIfNeeded() async {
        guard let src = source, let current = baseWork else { return }
        let needsDetail = (current.detailURL != nil) || src.upstreams.contains(where: {
            DynamicAPIConfig.parse(from: $0.config).detailURL?.isEmpty == false
        })
        guard needsDetail else { return }
        loadingDetail = true
        defer { loadingDetail = false }
        if let enriched = await UpstreamRunner.fetchWorkDetail(source: src, work: current) {
            hydratedWork = enriched
            app.registerHydratedEpisodes(enriched.episodes, sourceID: sourceID, workID: enriched.id)
        }
    }
}
