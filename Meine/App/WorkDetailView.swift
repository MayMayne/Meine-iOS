import SwiftUI

/// Rich Work Detail Screen (Apple TV+ / Infuse / Tachimanga aesthetic):
/// Displays a single grouped Movie, Series, Manga, or Novel with hero artwork,
/// interactive clickable genre pills, in-app WebView bridge, primary Play/Continue CTA,
/// bookmark/download (including Manga CBZ & Novel TXT), and all episodes or chapters cleanly nested inside.
struct WorkDetailView: View {
    let sourceID: SourceID
    let workID: String
    var onOpenItem: (SourceID, CatalogItem, Int?) -> Void

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hydratedWork: CatalogWork?
    @State private var loadingDetail = false
    @State private var detailLoadFailed = false
    @State private var detailFailedReason: String? = nil
    @State private var expandSynopsis = false
    @State private var sortAscending = true
    @State private var selectedEdition: String? = nil
    @State private var selectedSeason: Int? = nil
    @State private var webViewTarget: WebSheetTarget?
    @State private var prewarmCloudTask: Task<Void, Never>?
    @State private var prewarmMangaTask: Task<Void, Never>?
    @State private var prewarmNovelTask: Task<Void, Never>?

    private struct WebSheetTarget: Identifiable {
        let id = UUID()
        let url: URL
        let title: String
    }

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
        if let hydratedWork {
            return hydratedWork
        }
        guard let base = baseWork else { return nil }
        let key = UpstreamRunner.workDetailCacheKey(sourceID: sourceID, work: base)
        if let cached = WorkDetailCache.shared.peekSync(key) {
            return cached.work
        }
        return base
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
        let hasCustomSourceBG = !app.theme.homeBackdropMode.forcesDarkCanvas
            && (source?.design?.backgroundHex?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        ZStack(alignment: .topLeading) {
            (hasCustomSourceBG ? sourceCanvasColor : Color.clear)
                .ignoresSafeArea()

            if let work {
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            heroHeader(work)

                            VStack(alignment: .leading, spacing: 18) {
                                primaryActionRow(work)

                                if !work.genres.isEmpty {
                                    genreStrip(work.genres, kind: work.kind)
                                }

                                if let synopsis = work.synopsis, !synopsis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    synopsisBlock(synopsis)
                                }

                                if hasDisplayableCredits(work) {
                                    creditsBlock(work)
                                }

                                if loadingDetail {
                                    HStack(spacing: 8) {
                                        ProgressView().controlSize(.small)
                                        Text("Đang tải danh sách tập…")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                } else if detailLoadFailed {
                                    detailFailedBanner(for: work)
                                }

                                episodesOrChaptersSection(work, scrollProxy: scrollProxy)
                            }
                            .padding(.horizontal, 18)
                            .padding(.bottom, 42)
                        }
                    }
                    .compatTrackScrollMotionGate()
                    .ignoresSafeArea(edges: .top)
                }
            } else {
                CompatContentUnavailableView("Không tìm thấy tác phẩm", systemImage: "film.stack")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .compatToolbarBackground(.hidden, forNavigationBar: true)
        .compatToolbarColorScheme(scheme, forNavigationBar: true)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if let work, let webURL = UpstreamRunner.webURL(forWork: work, in: source) {
                    let authInfo = VaxUpstreamEngine.lastAuthChallenge(forURL: webURL)
                    Button {
                        HapticTap.light()
                        let openURL = (detailLoadFailed ? authInfo?.loginURL : nil) ?? webURL
                        webViewTarget = WebSheetTarget(url: openURL, title: work.title)
                    } label: {
                        Image(systemName: authInfo != nil ? "person.badge.key.fill" : "globe")
                            .font(.subheadline.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(authInfo != nil ? "Đăng nhập / Xác thực nguồn trong WebView" : "Mở trang gốc trong WebView")
                }
            }
        }
        .sheet(item: $webViewTarget) { target in
            sourceWebSheet(for: target)
        }
        .hidesMeineTabBar()
        .environment(\.colorScheme, scheme)
        .onDisappear {
            ScrollMotionGate.shared.isScrolling = false
            cancelPrewarms()
        }
        .compatOnChange(of: workID) { _, _ in
            cancelPrewarms()
        }
        .task(id: workID) {
            await hydrateIfNeeded(force: false)
        }
    }

    private func detailFailedBanner(for work: CatalogWork) -> some View {
        let fallbackWebURL = UpstreamRunner.webURL(forWork: work, in: source)
        let authInfo = fallbackWebURL.flatMap { VaxUpstreamEngine.lastAuthChallenge(forURL: $0) }
        let authTargetURL = authInfo?.loginURL ?? fallbackWebURL
        let iconName: String = authInfo != nil ? "lock.shield.fill" : "wifi.exclamationmark"
        let genericDetailFail: String = {
            if let reason = detailFailedReason?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty {
                return "Không thể tải chi tiết tập/chương từ nguồn (\(reason))."
            }
            return "Không thể tải chi tiết tập/chương từ nguồn."
        }()
        let statusText: String = authInfo?.requiresAccountLogin == true
            ? "Nguồn này yêu cầu đăng nhập tài khoản để tải danh sách tập."
            : (authInfo != nil
                ? "Nguồn đang bật xác thực chống bot / Cloudflare."
                : genericDetailFail)
        let actionLabel: String = authInfo?.requiresAccountLogin == true
            ? "Đăng nhập nguồn"
            : "Xác thực / Mở WebView"

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: iconName)
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
            }
            HStack(spacing: 10) {
                Button {
                    HapticTap.light()
                    WebViewCookieBridge.invalidateCachesAfterAuthSync(sourceID: sourceID.rawValue)
                    Task {
                        await hydrateIfNeeded(force: true)
                    }
                } label: {
                    Text("Thử lại")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(sourceAccent)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if let targetURL = authTargetURL {
                    Text("·").font(.caption).foregroundStyle(.tertiary)
                    Button {
                        HapticTap.light()
                        webViewTarget = WebSheetTarget(url: targetURL, title: work.title)
                    } label: {
                        Text(actionLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .meineSurface(.scrollCard, cornerRadius: app.theme.controlCornerRadius, border: app.theme.chipBorderColor)
    }

    private func handleDetectedWebStream(url detectedURL: URL, headers detectedHeaders: [String: String]) {
        guard let currentWork = work, !currentWork.episodes.isEmpty else { return }
        webViewTarget = nil
        if !detectedHeaders.isEmpty {
            if let h = detectedURL.host {
                CloudHTTPAuthRegistry.shared.register(
                    host: h,
                    headers: detectedHeaders,
                    allowHTTP: detectedURL.scheme?.lowercased() == "http",
                    sourceID: sourceID.rawValue
                )
            }
            CloudHTTPAuthRegistry.shared.register(
                urlPrefix: detectedURL.absoluteString,
                headers: detectedHeaders,
                sourceID: sourceID.rawValue
            )
        }
        var directItem = currentWork.primaryItem
        directItem.streamURL = detectedURL.absoluteString
        onOpenItem(sourceID, directItem, nil)
    }

    @ViewBuilder
    private func sourceWebSheet(for target: WebSheetTarget) -> some View {
        let supportsDirectVideo = (work?.kind == .cinema || work?.kind == .shortFilm || work?.kind == .shorts)
        if supportsDirectVideo {
            SourceWebViewSheet(
                url: target.url,
                title: target.title,
                onPlayDetectedStream: { (detectedURL: URL, detectedHeaders: [String: String]) in
                    handleDetectedWebStream(url: detectedURL, headers: detectedHeaders)
                },
                onCookiesSynced: {
                    WebViewCookieBridge.invalidateCachesAfterAuthSync(sourceID: sourceID.rawValue)
                    Task { await hydrateIfNeeded(force: true) }
                }
            )
        } else {
            SourceWebViewSheet(
                url: target.url,
                title: target.title,
                onCookiesSynced: {
                    WebViewCookieBridge.invalidateCachesAfterAuthSync(sourceID: sourceID.rawValue)
                    Task { await hydrateIfNeeded(force: true) }
                }
            )
        }
    }

    // MARK: - Hero Banner + Poster + Title

    @ViewBuilder
    private func heroHeader(_ work: CatalogWork) -> some View {
        let backdropDuplicatesCover = work.backdropURL == nil || work.backdropURL == work.coverURL
        let hasCustomSourceBG = !app.theme.homeBackdropMode.forcesDarkCanvas
            && (source?.design?.backgroundHex?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        ZStack(alignment: .bottomLeading) {
            CachedCoverImage(
                urlString: work.backdropURL ?? work.coverURL,
                fallbackSymbol: work.kind.symbol,
                maxPixelSize: 720
            )
            .frame(height: 340)
            .frame(maxWidth: .infinity)
            .scaleEffect(backdropDuplicatesCover ? 1.06 : 1.0)
            .opacity(backdropDuplicatesCover ? 0.54 : 0.90)
            .clipped()
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [Color.black.opacity(0.42), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 120)
            }
            .mask {
                if hasCustomSourceBG {
                    Rectangle()
                } else {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.0),
                            .init(color: .black, location: 0.54),
                            .init(color: .black.opacity(0.35), location: 0.82),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .overlay {
                if hasCustomSourceBG {
                    LinearGradient(
                        stops: [
                            .init(color: Color.clear, location: 0.0),
                            .init(color: sourceCanvasColor.opacity(0.76), location: 0.78),
                            .init(color: sourceCanvasColor, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }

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
                .shadow(color: .black.opacity(0.24), radius: 12, y: 6)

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
        if let year = EditorialMetadataSanitizer.normalizeYear(work.year), !year.isEmpty {
            facts.append(year)
        }
        if let status = EditorialMetadataSanitizer.cleanText(work.status), !status.isEmpty {
            facts.append(status)
        }
        if let badge = EditorialMetadataSanitizer.cleanText(work.countBadge), !badge.isEmpty, !facts.contains(badge) {
            facts.append(badge)
        }
        let validRating: Double? = {
            guard let r = EditorialMetadataSanitizer.normalizeRating(work.rating), r >= 0.1 else { return nil }
            return r
        }()
        return HStack(spacing: 8) {
            if let rating = validRating {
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
                if work.kind == .music { return "Nghe tiếp" }
                return work.kind == .cinema || work.kind == .shortFilm ? "Xem tiếp" : "Đọc tiếp"
            }
            if work.kind == .music { return "Nghe ngay" }
            return work.kind == .cinema || work.kind == .shortFilm ? "Xem ngay" : "Đọc ngay"
        }()

        let isPlayableEpisodeScheme: (String?) -> Bool = { raw in
            guard let u = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty else { return false }
            return u.hasPrefix("vbook://chap|")
                || VBookUpstreamEngine.isTrackScheme(u)
                || u.hasPrefix("hentaipark://audio|")
                || u.hasPrefix("hentaipark://video|")
                || u.hasPrefix("hentaipark://manga|")
                || u.hasPrefix("hentaipark://novel|")
                || VaxUpstreamEngine.isVideoScheme(u)
                || VaxUpstreamEngine.isNovelScheme(u)
                || MeineMusicUpstreamEngine.isTrackScheme(u)
        }
        let isUnhydratedDetailPlaceholder: Bool = {
            if !(resumeTarget.item.streamURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                return false
            }
            if isPlayableEpisodeScheme(resumeTarget.item.detailURL) {
                return false
            }
            guard work.episodes.count <= 1 else { return false }
            let itemDetail = resumeTarget.item.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
            let d = (itemDetail?.isEmpty == false ? itemDetail : nil) ?? UpstreamRunner.resolvedWorkDetailURL(for: work)
            guard let d else { return false }
            if VaxUpstreamEngine.isDetailScheme(d) || d.hasPrefix("vbook://detail|") || d.hasPrefix("hentaipark://detail|") {
                return true
            }
            guard work.kind == .manga || work.kind == .novel else { return false }
            return d.hasPrefix("mangadex://manga/")
                || d.hasPrefix("cuutruyen://manga/")
                || d.hasPrefix("otruyen://manga/")
                || d.hasPrefix("comick://manga|")
                || d.hasPrefix("wpmanga://manga|")
                || d.hasPrefix("cotruyenday://manga|")
                || (d.hasPrefix("cotruyenday-api://") && !d.hasPrefix("cotruyenday-api://chapter/"))
        }()
        let waitingForDetail = loadingDetail && isUnhydratedDetailPlaceholder

        let downloadTarget = resumeTarget.item
        let canDownload = app.downloads.isDownloadable(downloadTarget)

        return HStack(spacing: 10) {
            Button {
                HapticTap.medium()
                if isUnhydratedDetailPlaceholder {
                    Task {
                        if !loadingDetail {
                            await hydrateIfNeeded(force: true)
                        }
                        if let readyWork = self.work {
                            let target = resolveResumeTarget(for: readyWork)
                            let readyHasStream = !(target.item.streamURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                            let readyHasPlayable = isPlayableEpisodeScheme(target.item.detailURL)
                            if readyHasStream || readyHasPlayable || readyWork.episodes.count > 1 || readyWork.kind == .music {
                                cancelPrewarms()
                                onOpenItem(sourceID, target.item, target.chapterIndex)
                            }
                        }
                    }
                    return
                }
                cancelPrewarms()
                onOpenItem(sourceID, resumeTarget.item, resumeTarget.chapterIndex)
            } label: {
                HStack(spacing: 8) {
                    if waitingForDetail {
                        ProgressView()
                            .controlSize(.small)
                            .tint(sourceAccentInk)
                    } else {
                        Image(systemName: work.kind == .music
                            ? "headphones"
                            : (work.kind == .cinema || work.kind == .shortFilm ? "play.fill" : "book.fill"))
                            .font(.subheadline.weight(.bold))
                    }
                    Text(waitingForDetail
                        ? (work.kind == .manga || work.kind == .novel ? "Đang tải chương…" : "Đang tải tập…")
                        : (isUnhydratedDetailPlaceholder && detailLoadFailed ? "Thử tải lại tập" : actionLabel))
                        .font(.system(.subheadline, design: app.theme.effectiveLabelFontDesign).weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(sourceAccentInk)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background {
                    let tpl = app.theme.uiTemplate
                    let brutalStroke: Color = app.effectiveCanvasIsDark ? Color(hex: "#FFF8E7") : Color(hex: "#141414")
                    ZStack {
                        if tpl == .neoBrutal {
                            controlShape
                                .fill(brutalStroke)
                                .offset(x: 3, y: 3)
                        }
                        controlShape.fill(sourceAccent)
                        if tpl == .liquidGlass || tpl == .soft3DRealism || tpl == .claymorphism {
                            controlShape.fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(tpl == .claymorphism ? 0.34 : 0.28),
                                        Color.white.opacity(0.04),
                                        Color.black.opacity(tpl == .soft3DRealism ? 0.14 : (tpl == .claymorphism ? 0.10 : 0.0))
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        }
                    }
                }
                .overlay {
                    let tpl = app.theme.uiTemplate
                    if tpl == .neoBrutal {
                        let brutalStroke: Color = app.effectiveCanvasIsDark ? Color(hex: "#FFF8E7") : Color(hex: "#141414")
                        controlShape.strokeBorder(brutalStroke, lineWidth: max(2.0, app.theme.effectiveBorderWidth))
                    } else if tpl == .liquidGlass || tpl == .soft3DRealism || tpl == .claymorphism || tpl == .darkElevation {
                        controlShape.strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(tpl == .darkElevation ? 0.28 : 0.62),
                                    Color.white.opacity(0.08),
                                    Color.white.opacity(tpl == .darkElevation ? 0.06 : 0.24)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: tpl == .claymorphism ? 1.25 : 0.95
                        )
                    }
                }
                .shadow(
                    color: (app.theme.uiTemplate == .claymorphism || app.theme.uiTemplate == .soft3DRealism)
                        ? sourceAccent.opacity(app.effectiveCanvasIsDark ? 0.32 : 0.28)
                        : .clear,
                    radius: app.theme.uiTemplate == .claymorphism ? 10 : 8,
                    y: app.theme.uiTemplate == .claymorphism ? 5 : 4
                )
            }
            .disabled(waitingForDetail)
            .buttonStyle(TactileCardButtonStyle(pressScale: 0.97))

            Button {
                HapticTap.selection()
                var bookmarkItem = work.primaryItem
                if let resolvedWorkURL = UpstreamRunner.resolvedWorkDetailURL(for: work),
                   !UpstreamRunner.isEpisodeMediaScheme(resolvedWorkURL) {
                    bookmarkItem.workDetailURL = resolvedWorkURL
                }
                if bookmarkItem.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true {
                    bookmarkItem.seriesID = work.id
                }
                if bookmarkItem.seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true {
                    bookmarkItem.seriesTitle = work.title
                }
                app.toggleVault(sourceID: sourceID, item: bookmarkItem)
            } label: {
                Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isBookmarked ? sourceAccent : .primary)
                    .compatContentTransitionSymbolReplace()
                    .frame(width: 48, height: 48)
                    .meineSurface(.scrollCard, cornerRadius: app.theme.controlCornerRadius, border: app.theme.chipBorderColor)
            }
            .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
            .accessibilityLabel(isBookmarked ? "Bỏ lưu" : "Lưu vào Kho")

            if canDownload {
                PrimaryWorkDownloadButton(
                    sourceID: sourceID,
                    item: downloadTarget,
                    source: source,
                    accent: sourceAccent
                )
            }
        }
    }

    // MARK: - Interactive 1-Tap Clickable Genres, Synopsis & Cast

    private func genreStrip(_ genres: [String], kind: MediaKind) -> some View {
        let pillShape = app.theme.pillShape()
        let uniqueGenres = Array(NSOrderedSet(array: genres).compactMap { $0 as? String })
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(uniqueGenres, id: \.self) { genre in
                    CompatNavigationLink(value: Route.genre(genre, kind, sourceID.rawValue)) {
                        HStack(spacing: 5) {
                            Text(genre)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary.opacity(0.90))
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                                .imageScale(.small)
                                .foregroundStyle(sourceAccent.opacity(0.85))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(sourceAccent.opacity(0.10), in: pillShape)
                        .overlay(pillShape.strokeBorder(sourceAccent.opacity(0.28), lineWidth: 0.7))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tìm thêm thể loại \(genre)")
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

    private struct SanitizedCredits {
        var directors: [String]
        var authors: [String]
        var singers: [String]
        var studios: [String]
        var cast: [String]

        var isEmpty: Bool {
            directors.isEmpty && authors.isEmpty && singers.isEmpty && studios.isEmpty && cast.isEmpty
        }
    }

    private func sanitizedCredits(for work: CatalogWork) -> SanitizedCredits {
        let directors = EditorialMetadataSanitizer.cleanPersonList([work.director].compactMap { $0 })
        let dirSet = Set(directors.map { $0.lowercased() })

        let rawAuthors = EditorialMetadataSanitizer.cleanPersonList([work.author].compactMap { $0 })
        let authors = rawAuthors.filter { !dirSet.contains($0.lowercased()) }
        let authSet = Set(authors.map { $0.lowercased() })

        let rawArtist = EditorialMetadataSanitizer.cleanPersonList([work.artist ?? work.primaryItem.artist].compactMap { $0 })
        let singers: [String] = work.kind == .music
            ? rawArtist.filter { !authSet.contains($0.lowercased()) && !dirSet.contains($0.lowercased()) }
            : []
        let extraAuthors: [String] = (work.kind == .manga || work.kind == .novel)
            ? rawArtist.filter { !authSet.contains($0.lowercased()) && !dirSet.contains($0.lowercased()) }
            : []
        let allAuthors = authors + extraAuthors

        let studios = EditorialMetadataSanitizer.cleanPersonList([work.studio].compactMap { $0 })

        var castNames = EditorialMetadataSanitizer.cleanPersonList(work.cast)
        if !dirSet.isEmpty {
            let filtered = castNames.filter { !dirSet.contains($0.lowercased()) }
            if !filtered.isEmpty {
                castNames = filtered
            }
        }
        let uniqueCast = Array(NSOrderedSet(array: castNames).compactMap { $0 as? String })
        return SanitizedCredits(
            directors: Array(NSOrderedSet(array: directors).compactMap { $0 as? String }),
            authors: Array(NSOrderedSet(array: allAuthors).compactMap { $0 as? String }),
            singers: Array(NSOrderedSet(array: singers).compactMap { $0 as? String }),
            studios: Array(NSOrderedSet(array: studios).compactMap { $0 as? String }),
            cast: uniqueCast
        )
    }

    private func hasDisplayableCredits(_ work: CatalogWork) -> Bool {
        !sanitizedCredits(for: work).isEmpty
    }

    @ViewBuilder
    private func creatorTagRow(
        title: String,
        symbol: String,
        names: [String],
        role: CreatorRole,
        work: CatalogWork
    ) -> some View {
        let pillShape = app.theme.pillShape()
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(sourceAccent)
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                let originUpstreamID: String? = {
                    if let tag = work.primaryItem.tags.first(where: { $0.hasPrefix("up:") }) {
                        let up = String(tag.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !up.isEmpty { return up }
                    }
                    if let sep = work.primaryItem.id.range(of: "::") {
                        let prefix = String(work.primaryItem.id[..<sep.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !prefix.isEmpty { return prefix }
                    }
                    return nil
                }()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(names, id: \.self) { person in
                            CompatNavigationLink(value: Route.creator(person, role, work.kind, work.sourceID.rawValue, originUpstreamID)) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(sourceAccent.opacity(0.18))
                                        .frame(width: 22, height: 22)
                                        .overlay(
                                            Text(String(person.prefix(1)).uppercased())
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(sourceAccent)
                                        )
                                    Text(person)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.leading, 5)
                                .padding(.trailing, 10)
                                .padding(.vertical, 5)
                                .background(.primary.opacity(0.08), in: pillShape)
                                .overlay(pillShape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.6))
                            }
                            .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                            .accessibilityLabel("\(title) \(person)")
                        }
                    }
                }
            }
        }
    }

    private func creditsBlock(_ work: CatalogWork) -> some View {
        let credits = sanitizedCredits(for: work)
        return VStack(alignment: .leading, spacing: 10) {
            creatorTagRow(
                title: "Đạo diễn",
                symbol: "megaphone.fill",
                names: credits.directors,
                role: .director,
                work: work
            )
            creatorTagRow(
                title: "Tác giả",
                symbol: work.kind == .manga || work.kind == .novel ? "pencil.line" : "person.text.rectangle",
                names: credits.authors,
                role: .author,
                work: work
            )
            creatorTagRow(
                title: "Ca sĩ",
                symbol: "music.mic",
                names: credits.singers,
                role: .singer,
                work: work
            )
            creatorTagRow(
                title: "Studio",
                symbol: "building.2.fill",
                names: credits.studios,
                role: .studio,
                work: work
            )
            creatorTagRow(
                title: work.kind == .manga || work.kind == .novel ? "Nhân vật" : "Diễn viên",
                symbol: "person.2.fill",
                names: credits.cast,
                role: .cast,
                work: work
            )
        }
    }

    // MARK: - Episodes / Chapters Section (LazyVStack + Per-Episode Download + Batch Download)

    @ViewBuilder
    private func episodesOrChaptersSection(_ work: CatalogWork, scrollProxy: ScrollViewProxy) -> some View {
        let resumeTarget = resolveResumeTarget(for: work)
        if work.kind == .novel, work.episodes.count == 1, !work.primaryItem.chapters.isEmpty {
            let chapters = work.primaryItem.chapters
            let indices = sortAscending ? Array(chapters.indices) : Array(chapters.indices.reversed())
            let activeChIdx = resumeTarget.hasProgress ? resumeTarget.chapterIndex : nil
            let resumeChipLabel: String? = activeChIdx.map { "Đang đọc: Ch. \($0 + 1)" }

            LazyVStack(alignment: .leading, spacing: 10) {
                sectionBar(
                    title: "Chương (\(chapters.count))",
                    batchDownloadItems: [work.primaryItem],
                    activeJumpLabel: resumeChipLabel
                ) {
                    guard let activeChIdx else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                        scrollProxy.scrollTo("novel-ch-\(activeChIdx)", anchor: .center)
                    }
                }
                ForEach(indices, id: \.self) { idx in
                    let chapter = chapters[idx]
                    let isActive = activeChIdx == idx
                    Button {
                        HapticTap.light()
                        cancelPrewarms()
                        onOpenItem(sourceID, work.primaryItem, idx)
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(idx + 1)")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(isActive ? sourceAccentInk : sourceAccent)
                                .frame(width: 28, height: 28)
                                .background(isActive ? sourceAccent : sourceAccent.opacity(0.14), in: app.theme.pillShape())
                            Text(chapter.title)
                                .font(.subheadline.weight(isActive ? .semibold : .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: isActive ? "checkmark.circle.fill" : "chevron.right")
                                .font(isActive ? .subheadline : .caption2.weight(.semibold))
                                .foregroundStyle(isActive ? sourceAccent : .secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(minHeight: 48)
                        .meineSurface(
                            .scrollCard,
                            cornerRadius: app.theme.controlCornerRadius,
                            border: isActive ? sourceAccent.opacity(0.65) : app.theme.chipBorderColor
                        )
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        SourceDownloadContextMenuItems(sourceID: sourceID, item: work.primaryItem, work: work)
                    }
                    .id("novel-ch-\(idx)")
                }
            }
        } else if work.episodes.count > 1 || (hydratedWork != nil && !work.episodes.isEmpty) {
            let partition: (
                editions: [String],
                editionCounts: [String: Int],
                activeEdition: String?,
                editionEpisodes: [CatalogItem],
                seasons: [Int],
                activeSeason: Int?,
                filteredEpisodes: [CatalogItem],
                hasDistinctCovers: Bool
            ) = {
                var edOrder: [String] = []
                var edBuckets: [String: [CatalogItem]] = [:]
                for ep in work.episodes {
                    guard let rawEd = ep.edition?.trimmingCharacters(in: .whitespacesAndNewlines), !rawEd.isEmpty else { continue }
                    if edBuckets[rawEd] == nil { edOrder.append(rawEd) }
                    edBuckets[rawEd, default: []].append(ep)
                }
                let counts = edBuckets.mapValues(\.count)
                let activeEd: String? = {
                    guard edOrder.count > 1 else { return edOrder.first }
                    if let sel = selectedEdition, edBuckets[sel] != nil { return sel }
                    return edOrder.first
                }()
                let edEps = (edOrder.count > 1 && activeEd != nil) ? (edBuckets[activeEd!] ?? work.episodes) : work.episodes
                var seasonSet = Set<Int>()
                var firstCover: String?
                var distinctCovers = false
                for ep in edEps {
                    if let s = ep.season { seasonSet.insert(s) }
                    if !distinctCovers, let c = ep.coverURL, !c.isEmpty {
                        if firstCover == nil {
                            firstCover = c
                        } else if firstCover != c {
                            distinctCovers = true
                        }
                    }
                }
                let sortedSeasons = seasonSet.sorted()
                let activeSeas: Int? = {
                    if let sel = selectedSeason, seasonSet.contains(sel) { return sel }
                    return sortedSeasons.first
                }()
                let baseFiltered = sortedSeasons.count > 1
                    ? edEps.filter { ($0.season ?? sortedSeasons.first) == activeSeas }
                    : edEps
                let finalEps = sortAscending ? baseFiltered : baseFiltered.reversed()
                return (edOrder, counts, activeEd, edEps, sortedSeasons, activeSeas, finalEps, distinctCovers)
            }()
            let displayCount = partition.editions.count > 1 ? partition.editionEpisodes.count : work.episodes.count
            let sectionTitle: String = {
                if work.kind == .music { return "Bản thu (\(displayCount))" }
                if work.kind == .manga || work.kind == .novel { return "Chương (\(displayCount))" }
                return "Tập phim (\(displayCount))"
            }()
            let activeJumpLabel: String? = {
                guard resumeTarget.hasProgress else { return nil }
                let activeEp = resumeTarget.item
                if let epNum = activeEp.episode {
                    if work.kind == .manga || work.kind == .novel { return "Đang đọc: Ch. \(epNum)" }
                    if work.kind == .music { return "Đang nghe: #\(epNum)" }
                    return "Đang xem: Tập \(epNum)"
                }
                let shortTitle = cleanedEpisodeTitle(activeEp, work: work)
                if work.kind == .manga || work.kind == .novel { return "Đang đọc: \(shortTitle)" }
                if work.kind == .music { return "Đang nghe: \(shortTitle)" }
                return "Đang xem: \(shortTitle)"
            }()

            LazyVStack(alignment: .leading, spacing: 10) {
                sectionBar(
                    title: sectionTitle,
                    batchDownloadItems: partition.filteredEpisodes,
                    activeJumpLabel: activeJumpLabel
                ) {
                    guard resumeTarget.hasProgress else { return }
                    let targetItem = resumeTarget.item
                    let targetID = "ep-\(targetItem.id)"
                    var changedFilter = false
                    if partition.editions.count > 1,
                       let ed = targetItem.edition?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !ed.isEmpty,
                       partition.activeEdition != ed {
                        selectedEdition = ed
                        changedFilter = true
                    }
                    if partition.seasons.count > 1,
                       let s = targetItem.season,
                       partition.activeSeason != s {
                        selectedSeason = s
                        changedFilter = true
                    }
                    if changedFilter {
                        Task { @MainActor in
                            try? await Task.compatSleep(milliseconds: 80)
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                                scrollProxy.scrollTo(targetID, anchor: .center)
                            }
                        }
                    } else {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                            scrollProxy.scrollTo(targetID, anchor: .center)
                        }
                    }
                }

                if partition.editions.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(partition.editions, id: \.self) { edition in
                                let edCount = partition.editionCounts[edition] ?? 0
                                MeineChoiceChip(
                                    title: edCount > 1 ? "\(edition) (\(edCount))" : edition,
                                    isSelected: partition.activeEdition == edition
                                ) {
                                    HapticTap.selection()
                                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                                        selectedEdition = edition
                                        selectedSeason = nil
                                    }
                                    if work.kind == .cinema || work.kind == .shortFilm {
                                        let nextTarget = resolveResumeTarget(for: work).item
                                        prewarmCloudMediaIfNeeded(item: nextTarget, sourceIDKey: sourceID.rawValue)
                                    }
                                }
                            }
                        }
                    }
                }

                if partition.seasons.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(partition.seasons, id: \.self) { season in
                                MeineChoiceChip(title: "Mùa \(season)", isSelected: partition.activeSeason == season) {
                                    HapticTap.selection()
                                    selectedSeason = season
                                }
                            }
                        }
                    }
                }

                ForEach(partition.filteredEpisodes) { ep in
                    episodeRow(
                        ep,
                        work: work,
                        showThumbnail: partition.hasDistinctCovers,
                        isActiveProgress: resumeTarget.hasProgress && resumeTarget.item.id == ep.id
                    )
                    .id("ep-\(ep.id)")
                }
            }
        } else if !loadingDetail && !detailLoadFailed && (work.episodes.isEmpty || (work.episodes.count == 1 && (work.primaryItem.streamURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false) && work.primaryItem.chapters.isEmpty && work.primaryItem.pageURLs.isEmpty && work.detailURL != nil)) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Nguồn chưa trả về danh sách tập/chương cho tác phẩm này.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    Button {
                        HapticTap.light()
                        VaxJSRuntime.shared.clearScriptCache()
                        VaxJSRuntime.shared.evictAllPooledContexts()
                        VaxUpstreamEngine.clearDeadHosts()
                        VBookJSRuntime.clearFastFetchCache()
                        SharedDeadHostCache.shared.clearAll()
                        Task {
                            await VBookHomeTabCache.shared.clearAll()
                            await hydrateIfNeeded(force: true)
                        }
                    } label: {
                        Text("Tải lại danh sách")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(sourceAccent)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if let webURL = UpstreamRunner.webURL(forWork: work, in: source) {
                        Button {
                            HapticTap.light()
                            webViewTarget = WebSheetTarget(url: webURL, title: work.title)
                        } label: {
                            Text("Mở trang gốc WebView")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .meineSurface(.scrollCard, cornerRadius: app.theme.controlCornerRadius, border: app.theme.chipBorderColor)
        }
    }

    private func sectionBar(
        title: String,
        batchDownloadItems: [CatalogItem],
        activeJumpLabel: String? = nil,
        onJumpToActive: (() -> Void)? = nil
    ) -> some View {
        let hasDownloadable = batchDownloadItems.contains { app.downloads.isDownloadable($0) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.headline)
                Spacer()
                if hasDownloadable {
                    Button {
                        HapticTap.light()
                        let entries = batchDownloadItems
                            .filter { app.downloads.isDownloadable($0) }
                            .map { (sourceID: sourceID, item: $0) }
                        app.downloads.downloadPlaylist(entries: entries) { msg in
                            app.showHUD(msg)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.circle")
                                .font(.caption.weight(.semibold))
                            Text("Tải tất cả")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(sourceAccent)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(sourceAccent.opacity(0.12), in: app.theme.pillShape())
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    HapticTap.selection()
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
                        sortAscending.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: sortAscending ? "arrow.up" : "arrow.down")
                            .font(.caption.weight(.semibold))
                            .compatContentTransitionSymbolReplace()
                        Text(sortAscending ? "Cũ → Mới" : "Mới → Cũ")
                            .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(sourceAccent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if let activeJumpLabel, let onJumpToActive {
                Button {
                    HapticTap.selection()
                    onJumpToActive()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "scope")
                            .font(.caption.weight(.bold))
                        Text(activeJumpLabel)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .lineLimit(1)
                        Image(systemName: "arrow.down.to.line.compact")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(app.theme.filledAccentInkColor)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(app.theme.filledAccentColor, in: app.theme.pillShape())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Cuộn đến tập hoặc chương đang xem và đặt ở giữa màn hình")
            }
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

    private func episodeRow(_ ep: CatalogItem, work: CatalogWork, showThumbnail: Bool, isActiveProgress: Bool = false) -> some View {
        let ref = app.mediaRef(sourceID: sourceID, item: ep)
        let frac = app.progress(for: ref)?.completionFraction ?? 0
        let epNumber = ep.episode.map { "\($0)" }
        let displayTitle = cleanedEpisodeTitle(ep, work: work)
        let isSpecialTitle: Bool = {
            let low = displayTitle.lowercased()
            return low.contains("ngoại truyện") || low.contains("movie") || low.contains("ova") || low.contains("special") || low.contains("sp")
        }()
        let canDownload = app.downloads.isDownloadable(ep)

        return HStack(spacing: 6) {
            Button {
                HapticTap.light()
                cancelPrewarms()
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
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                            } else if isSpecialTitle {
                                Text("SP")
                                    .font(.caption2.weight(.bold))
                            } else {
                                Image(systemName: work.kind == .cinema || work.kind == .shortFilm ? "play.fill" : "book.pages.fill")
                                    .font(.caption2.weight(.bold))
                            }
                        }
                        .foregroundStyle((frac > 0.02 || isActiveProgress) ? sourceAccentInk : sourceAccent)
                        .frame(width: 38, height: 34)
                        .background((frac > 0.02 || isActiveProgress) ? sourceAccent : sourceAccent.opacity(0.14), in: app.theme.pillShape())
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
                    if !canDownload {
                        Image(systemName: isActiveProgress ? "checkmark.circle.fill" : (work.kind == .cinema || work.kind == .shortFilm ? "play.circle.fill" : "chevron.right"))
                            .font(work.kind == .cinema || work.kind == .shortFilm || isActiveProgress ? .title3 : .caption.weight(.semibold))
                            .foregroundStyle((work.kind == .cinema || work.kind == .shortFilm || isActiveProgress) ? sourceAccent : Color.secondary)
                            .frame(width: 28, height: 28)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if canDownload {
                EpisodeDownloadButton(
                    sourceID: sourceID,
                    item: ep,
                    source: source,
                    accent: sourceAccent,
                    displayTitle: displayTitle
                )
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, canDownload ? 8 : 12)
        .padding(.vertical, 10)
        .frame(minHeight: 54)
        .meineSurface(
            .scrollCard,
            cornerRadius: app.theme.controlCornerRadius,
            border: isActiveProgress ? sourceAccent.opacity(0.65) : app.theme.chipBorderColor
        )
        .contextMenu {
            Button {
                HapticTap.light()
                cancelPrewarms()
                onOpenItem(sourceID, ep, nil)
            } label: {
                Label("Mở ngay", systemImage: "play.circle")
            }
            SourceDownloadContextMenuItems(sourceID: sourceID, item: ep)
            if work.episodes.count > 1 {
                Divider()
                Button {
                    HapticTap.light()
                    app.triggerSourceDownload(sourceID: sourceID, work: work)
                } label: {
                    Label("Chọn nhiều tập/chương để tải…", systemImage: "checklist")
                }
            }
        }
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
        let editions = AppModel.distinctEditions(in: work.episodes)
        let scopedEpisodes: [CatalogItem] = {
            if editions.count > 1, let sel = selectedEdition, editions.contains(sel) {
                let matching = work.episodes.filter {
                    $0.edition?.trimmingCharacters(in: .whitespacesAndNewlines) == sel
                }
                if !matching.isEmpty { return matching }
            }
            return work.episodes
        }()
        var latestItem: CatalogItem?
        var latestDate: Date = .distantPast
        for ep in scopedEpisodes {
            let ref = app.mediaRef(sourceID: sourceID, item: ep)
            if let snap = app.progress(for: ref), snap.updatedAt > latestDate {
                latestDate = snap.updatedAt
                latestItem = ep
            }
        }
        if let latestItem {
            return (latestItem, nil, true)
        }
        return (scopedEpisodes.first ?? work.primaryItem, nil, false)
    }

    private func applyHydratedDetail(_ enriched: CatalogWork, source src: SourceManifest) {
        hydratedWork = enriched
        detailLoadFailed = false
        detailFailedReason = nil
        app.registerHydratedWork(enriched, sourceID: sourceID, aliasWorkID: workID)
        app.registerHydratedEpisodes(
            enriched.episodes,
            sourceID: sourceID,
            workID: enriched.id,
            workDetailURL: enriched.detailURL,
            aliasWorkID: workID
        )
        if selectedEdition == nil {
            let editions = AppModel.distinctEditions(in: enriched.episodes)
            if editions.count > 1 {
                var latestEd: String?
                var latestDate: Date = .distantPast
                for ep in enriched.episodes {
                    guard let ed = ep.edition?.trimmingCharacters(in: .whitespacesAndNewlines), !ed.isEmpty else { continue }
                    if let snap = app.progress(for: app.mediaRef(sourceID: sourceID, item: ep)), snap.updatedAt > latestDate {
                        latestDate = snap.updatedAt
                        latestEd = ed
                    }
                }
                selectedEdition = latestEd ?? editions.first
            }
        }
        // Warm the resume/first manga chapter, novel chapter, OR Cloud/Drive cinema stream in background so opening Reader/Player is instant!
        if enriched.kind == .manga {
            let targetChapter = resolveResumeTarget(for: enriched).item
            prewarmMangaIfNeeded(chapter: targetChapter, source: src)
        } else if enriched.kind == .novel {
            let targetChapter = resolveResumeTarget(for: enriched).item
            prewarmNovelIfNeeded(chapter: targetChapter, source: src)
        } else if enriched.kind == .cinema || enriched.kind == .shortFilm || enriched.kind == .music {
            let targetEp = resolveResumeTarget(for: enriched).item
            prewarmCloudMediaIfNeeded(item: targetEp, sourceIDKey: sourceID.rawValue)
        }
    }

    private func hydrateIfNeeded(force: Bool = false) async {
        guard let src = source, let current = baseWork else { return }
        let owningUp: UpstreamDescriptor? = src.upstreams.first { up in
            current.primaryItem.tags.contains("up:\(up.id)")
                || current.primaryItem.id.hasPrefix("\(up.id)-")
                || current.primaryItem.id.hasPrefix("\(up.id):")
        }
        let upstreamHasDetailTpl: Bool = {
            if let owningUp {
                return DynamicAPIConfig.parse(from: owningUp.config).detailURL?.isEmpty == false
            }
            if current.primaryItem.streamURL != nil && current.detailURL == nil {
                return false
            }
            return src.upstreams.contains {
                DynamicAPIConfig.parse(from: $0.config).detailURL?.isEmpty == false
            }
        }()
        let resolvedDetail = UpstreamRunner.resolvedWorkDetailURL(for: current) ?? current.detailURL
        let isLegacySingleEpisodeBookmark = current.episodes.count <= 1 && UpstreamRunner.isEpisodeMediaScheme(current.detailURL)
        let needsDetail = (resolvedDetail != nil) || isLegacySingleEpisodeBookmark || upstreamHasDetailTpl
        if needsDetail {
            let detailKey = UpstreamRunner.workDetailCacheKey(sourceID: sourceID, work: current)
            if !force, let cached = WorkDetailCache.shared.peekSync(detailKey) {
                applyHydratedDetail(cached.work, source: src)
                guard cached.isStale else { return }
                // Silent background SWR revalidation: keep cached episodes visible without spinner flash
                if let refreshed = await UpstreamRunner.fetchWorkDetail(source: src, work: current, forceRefresh: true) {
                    applyHydratedDetail(refreshed, source: src)
                }
                return
            }

            detailLoadFailed = false
            detailFailedReason = nil
            VaxUpstreamEngine.clearDetailDiagnostic()
            _ = VBookUpstreamEngine.takeLastDetailDiagnostic()
            loadingDetail = true
            defer { loadingDetail = false }
            if let enriched = await UpstreamRunner.fetchWorkDetail(source: src, work: current, forceRefresh: force) {
                applyHydratedDetail(enriched, source: src)
            } else {
                let vaxDiag = VaxUpstreamEngine.takeLastDetailDiagnostic()
                let vbookDiag = VBookUpstreamEngine.takeLastDetailDiagnostic()
                detailFailedReason = (vaxDiag?.isEmpty == false ? vaxDiag : nil)
                    ?? (vbookDiag?.isEmpty == false ? vbookDiag : nil)
                detailLoadFailed = true
            }
        } else if current.kind == .manga {
            let targetChapter = resolveResumeTarget(for: current).item
            prewarmMangaIfNeeded(chapter: targetChapter, source: src)
        } else if current.kind == .novel {
            let targetChapter = resolveResumeTarget(for: current).item
            prewarmNovelIfNeeded(chapter: targetChapter, source: src)
        } else if current.kind == .cinema || current.kind == .shortFilm || current.kind == .music {
            let targetEp = resolveResumeTarget(for: current).item
            prewarmCloudMediaIfNeeded(item: targetEp, sourceIDKey: sourceID.rawValue)
        }
    }

    private func cancelPrewarms() {
        prewarmCloudTask?.cancel()
        prewarmCloudTask = nil
        prewarmMangaTask?.cancel()
        prewarmMangaTask = nil
        prewarmNovelTask?.cancel()
        prewarmNovelTask = nil
    }

    private func prewarmMangaIfNeeded(chapter: CatalogItem, source: SourceManifest) {
        prewarmMangaTask?.cancel()
        prewarmMangaTask = nil
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        prewarmMangaTask = Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return }
            let pages = await MangaChapterPageResolver.resolvePages(for: chapter, source: source)
            guard !Task.isCancelled else { return }
            MangaRingBufferCache.prewarmLeadingPages(urls: pages, count: 4)
        }
    }

    private func prewarmNovelIfNeeded(chapter: CatalogItem, source: SourceManifest) {
        prewarmNovelTask?.cancel()
        prewarmNovelTask = nil
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled,
              !PlaybackBandwidthGate.isActive else { return }
        guard chapter.chapters.isEmpty,
              app.downloads.localMediaURL(sourceID: sourceID, itemID: chapter.id) == nil else { return }

        let detail = chapter.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let stream = chapter.streamURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let scraperConfig = source.upstreams.first(where: { $0.kind == .scraper })?.config
        let fallbackTitle = chapter.title

        prewarmNovelTask = Task.detached(priority: .utility) {
            try? await Task.compatSleep(milliseconds: 120)
            guard !Task.isCancelled, !PlaybackBandwidthGate.isActive else { return }

            if detail.hasPrefix("vbook://chap|") {
                _ = await VBookUpstreamEngine.resolveNovelChapterDetailed(detailSchemeURL: detail)
            } else if detail.hasPrefix("hentaipark://novel|") {
                _ = await HentaiParkUpstreamEngine.fetchNovelText(novelSchemeURL: detail)
            } else if VaxUpstreamEngine.isNovelScheme(detail) {
                _ = await VaxUpstreamEngine.fetchNovelText(novelSchemeURL: detail)
            } else if LazyZIPArchiveEngine.isLazyZIPURL(stream) {
                _ = try? await LazyZIPArchiveEngine.resolveEntryIfNeeded(urlString: stream)
            } else if let remoteStr = (!stream.isEmpty ? stream : (!detail.isEmpty ? detail : nil)),
                      let url = MediaLocator.url(for: remoteStr),
                      !url.isFileURL,
                      (url.scheme?.lowercased() == "http" || url.scheme?.lowercased() == "https") {
                // Never fire speculative multi-MB downloads against Google Drive before user taps Read!
                if DrivePublicResolver.isGoogleDriveDownloadURL(url) || CloudMediaTypeSniffer.isGoogleHTTPSHost(url) {
                    return
                }
                if let cfg = scraperConfig {
                    _ = await CSSWebScraperEngine.fetchWebChapterText(url: url, config: cfg)
                } else {
                    _ = await RemoteNovelTextLoader.load(from: url, fallbackTitle: fallbackTitle)
                }
            }
        }
    }

    private func prewarmCloudMediaIfNeeded(item: CatalogItem, sourceIDKey: String) {
        prewarmCloudTask?.cancel()
        prewarmCloudTask = nil
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled,
              !PlaybackBandwidthGate.isActive else { return }

        let profile: CloudMediaChunkBuffer.StreamProfile = (item.kind == .music) ? .audio : .video
        if profile == .video {
            LocalMediaHeaderProxy.shared.startListenerInBackground()
        }

        let remoteStreamURL: URL? = {
            guard let raw = item.streamURL,
                  let url = MediaLocator.url(for: raw),
                  !url.isFileURL else { return nil }
            return url
        }()
        guard profile == .video || remoteStreamURL != nil else { return }

        let titleHint = item.title
        let badgeHint = item.badge
        prewarmCloudTask = Task(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                if profile == .video {
                    group.addTask(priority: .userInitiated) {
                        try? await Task.compatSleep(milliseconds: 30)
                        guard !Task.isCancelled, !PlaybackBandwidthGate.isActive else { return }
                        await LocalMediaHeaderProxy.shared.prewarmListener()
                        guard !Task.isCancelled, !PlaybackBandwidthGate.isActive else { return }
                        await EpisodeStreamPrewarmCache.shared.prewarm(item: item, prewarmHLS: true)
                    }
                }

                if let url = remoteStreamURL {
                    group.addTask(priority: .utility) {
                        try? await Task.compatSleep(milliseconds: 300)
                        guard !Task.isCancelled, !PlaybackBandwidthGate.isActive else { return }
                        if profile == .video {
                            await LocalMediaHeaderProxy.shared.prewarmListener()
                        }
                        guard !Task.isCancelled, !PlaybackBandwidthGate.isActive else { return }
                        // Never fire speculative multi-MB Range + `moov`/`Cues` fetches against Google Drive before user taps Play!
                        if DrivePublicResolver.isGoogleDriveDownloadURL(url) || CloudMediaTypeSniffer.isGoogleHTTPSHost(url) {
                            return
                        }
                        var candidate = url
                        if CloudDriveResolver.isDeferredCloudURL(candidate) {
                            let deferred = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(candidate, sourceIDKey: sourceIDKey)
                            guard !Task.isCancelled, !PlaybackBandwidthGate.isActive, deferred.errorMessage == nil else { return }
                            candidate = deferred.url
                        }
                        guard !Task.isCancelled, !PlaybackBandwidthGate.isActive else { return }
                        if !DrivePublicResolver.isGoogleDriveDownloadURL(candidate),
                           !CloudMediaTypeSniffer.isGoogleHTTPSHost(candidate),
                           CloudMediaTypeSniffer.isCloudHost(candidate) {
                            await CloudMediaChunkBuffer.shared.prewarmHead(
                                url: candidate,
                                targetBytes: 524_288,
                                filenameHint: titleHint,
                                badgeHint: badgeHint,
                                profile: profile
                            )
                        }
                    }
                }
            }
        }
    }
}

private struct PrimaryWorkDownloadButton: View {
    @EnvironmentObject private var app: AppModel
    let sourceID: SourceID
    let item: CatalogItem
    let source: SourceManifest?
    let accent: Color

    var body: some View {
        let dlStatus = app.downloads.status(sourceID: sourceID, itemID: item.id)
        Button {
            HapticTap.light()
            switch dlStatus {
            case .completed:
                app.showHUD("Đã có bản offline")
            case .downloading:
                app.downloads.cancel(key: OfflineDownloadManager.makeKey(sourceID: sourceID, itemID: item.id))
                app.showHUD("Đã hủy tải")
            case .idle, .failed:
                app.downloads.download(sourceID: sourceID, item: item, source: source) { msg in
                    app.showHUD(msg)
                }
            }
        } label: {
            Group {
                switch dlStatus {
                case .downloading(let prog):
                    DownloadProgressRing(progress: prog, tint: accent, size: 22, lineWidth: 2.5)
                case .completed:
                    Image(systemName: "checkmark.circle.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(app.theme.successColor)
                        .compatContentTransitionSymbolReplace()
                default:
                    Image(systemName: "arrow.down.circle")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .compatContentTransitionSymbolReplace()
                }
            }
            .frame(width: 48, height: 48)
            .meineSurface(.scrollCard, cornerRadius: app.theme.controlCornerRadius, border: app.theme.chipBorderColor)
        }
        .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
        .accessibilityLabel(dlStatus == .completed ? "Đã tải về" : "Tải về offline")
    }
}

private struct EpisodeDownloadButton: View {
    @EnvironmentObject private var app: AppModel
    let sourceID: SourceID
    let item: CatalogItem
    let source: SourceManifest?
    let accent: Color
    let displayTitle: String

    var body: some View {
        let dlStatus = app.downloads.status(sourceID: sourceID, itemID: item.id)
        Button {
            HapticTap.light()
            switch dlStatus {
            case .completed:
                app.showHUD("Đã có bản offline")
            case .downloading:
                app.downloads.cancel(key: OfflineDownloadManager.makeKey(sourceID: sourceID, itemID: item.id))
            case .idle, .failed:
                app.downloads.download(sourceID: sourceID, item: item, source: source) { msg in
                    app.showHUD(msg)
                }
            }
        } label: {
            Group {
                switch dlStatus {
                case .downloading(let prog):
                    DownloadProgressRing(progress: prog, tint: accent, size: 18, lineWidth: 2.2)
                case .completed:
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(app.theme.successColor)
                        .compatContentTransitionSymbolReplace()
                default:
                    Image(systemName: "arrow.down.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .compatContentTransitionSymbolReplace()
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tải \(displayTitle)")
    }
}
