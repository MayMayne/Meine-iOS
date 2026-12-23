import SwiftUI
import UniformTypeIdentifiers

// MARK: - Personal Multi-Type Source Builder (Mix API, Web, Cloud, PikPak, Plugins, IPTV & Local in 1 Source)

struct PersonalSourceBuilderSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    /// When non-nil, appends new categories/upstreams directly into this existing source instead of creating a new one.
    var existingSourceID: SourceID? = nil
    var onSaved: ((SourceID) -> Void)? = nil

    enum AddChannelTab: String, CaseIterable, Identifiable {
        case api = "API"
        case web = "Web CSS"
        case cloud = "Cloud / Drive"
        case plugin = "Plugin / Repo"
        case stream = "IPTV / RSS"
        case local = "Thư mục máy"

        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .api: return "bolt.horizontal.circle.fill"
            case .web: return "globe"
            case .cloud: return "externaldrive.badge.icloud"
            case .plugin: return "puzzlepiece.extension.fill"
            case .stream: return "tv.fill"
            case .local: return "folder.fill"
            }
        }
    }

    struct DraftLocalBookmarkEntry: Identifiable {
        let id = UUID().uuidString
        let name: String
        let bookmarkData: Data
        let scopedURL: URL?
        let relativeDocumentsSubpath: String?
        let filterKind: MediaKind?
        let upstreamID: String
    }

    @State private var sourceName: String = "Nguồn Cá Nhân"
    @State private var sourceTagline: String = "Phim · Truyện · Nhạc · Đám mây"
    @State private var sourceSymbol: String = "sparkles.rectangle.stack.fill"
    @State private var selectedAccentHex: String = "#0A84FF"

    @State private var activeTab: AddChannelTab = .api
    @State private var draftUpstreams: [UpstreamDescriptor] = []
    @State private var draftLocalBookmarks: [DraftLocalBookmarkEntry] = []

    // Shared category & kind pickers for new upstream
    @State private var entryName: String = ""
    @State private var entryCategory: String = "Phim"
    @State private var entryMediaKind: MediaKind = .cinema
    @State private var entryURL: String = ""

    // Web CSS fields
    @State private var cssItemSelector: String = "article, .item, .card"
    @State private var cssTitleSelector: String = "h2, h3, .title, a"
    @State private var cssLinkSelector: String = "a"
    @State private var cssCoverSelector: String = "img"

    // API subtype
    @State private var apiPresetKind: UpstreamKind = .rest

    // Stream subtype
    @State private var streamKind: UpstreamKind = .iptvM3U

    private enum PluginBrowserSheet: Identifiable {
        case vax(VaxRepoIndex)
        case meineMusic(MeineMusicRepoIndex)
        case keiyoushi(MihonRepoIndex)
        case vbook(VBookRepoIndex)

        var id: String {
            switch self {
            case .vax(let r): return "vax:\(r.id)"
            case .meineMusic(let r): return "music:\(r.id)"
            case .keiyoushi(let r): return "kei:\(r.repoURL)"
            case .vbook(let r): return "vbook:\(r.repoURL)"
            }
        }
    }

    // Plugin repo quick-launch sheets
    @State private var activePluginSheet: PluginBrowserSheet? = nil
    @State private var loadingPluginRepo = false
    @State private var localFilterKind: MediaKind? = nil

    private let iconOptions = [
        "sparkles.rectangle.stack.fill",
        "square.stack.3d.up.fill",
        "star.circle.fill",
        "film.stack.fill",
        "books.vertical.fill",
        "music.note.house.fill",
        "externaldrive.badge.icloud",
        "bolt.shield.fill"
    ]

    private let accentOptions = ["#0A84FF", "#AF52DE", "#FF375F", "#FF9F0A", "#30D158", "#5AC8FA"]
    private let categorySuggestions = ["Phim", "Anime", "Short", "Truyện tranh", "Tiểu thuyết", "Nhạc", "Truyền hình", "Cloud"]

    var body: some View {
        CompatNavigationStack {
            Form {
                if existingSourceID == nil {
                    identitySection
                } else if let existing = app.sources.first(where: { $0.id == existingSourceID }) {
                    Section("Thêm vào nguồn") {
                        Label(existing.name, systemImage: existing.design?.iconSymbol ?? "sparkles.rectangle.stack.fill")
                            .font(.subheadline.weight(.bold))
                    }
                }

                addChannelSection

                if !draftUpstreams.isEmpty {
                    Section("Danh mục đã thêm (\(draftUpstreams.count))") {
                        ForEach(draftUpstreams, id: \.id) { up in
                            HStack(spacing: 10) {
                                Image(systemName: up.kind.symbol)
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(up.displayTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text(up.resolvedCategory)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(app.theme.filledAccentColor)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                                        Text(up.kind.displayName)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    draftUpstreams.removeAll { $0.id == up.id }
                                    draftLocalBookmarks.removeAll { $0.upstreamID == up.id }
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .navigationTitle(existingSourceID == nil ? "Tạo Nguồn Cá Nhân" : "Thêm Thể Loại / Nguồn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Huỷ") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existingSourceID == nil ? "Tạo nguồn" : "Lưu (\(draftUpstreams.count))") {
                        savePersonalSource()
                    }
                    .compatFontWeight(.bold)
                    .disabled(existingSourceID != nil && draftUpstreams.isEmpty)
                }
            }
            .sheet(item: $activePluginSheet) { sheet in
                switch sheet {
                case .vax(let repo):
                    VaxRepoBrowserSheet(
                        repo: repo,
                        targetMergeSourceID: existingSourceID
                    ) { shouldClose in
                        activePluginSheet = nil
                        if shouldClose { dismiss() }
                    }
                    .injectMeineEnvironment(app)
                case .meineMusic(let repo):
                    MeineMusicRepoBrowserSheet(
                        repo: repo,
                        targetMergeSourceID: existingSourceID
                    ) { shouldClose in
                        activePluginSheet = nil
                        if shouldClose { dismiss() }
                    }
                    .injectMeineEnvironment(app)
                case .keiyoushi(let repo):
                    KeiyoushiRepoBrowserSheet(
                        repo: repo,
                        targetMergeSourceID: existingSourceID
                    ) { shouldClose in
                        activePluginSheet = nil
                        if shouldClose { dismiss() }
                    }
                    .injectMeineEnvironment(app)
                case .vbook(let repo):
                    VBookRepoBrowserSheet(repo: repo) { manifest, _ in
                        if let existingSourceID {
                            app.appendUpstreams(manifest.upstreams, to: existingSourceID)
                            app.showHUD("Đã thêm \(manifest.name) vào nguồn")
                            activePluginSheet = nil
                        } else {
                            for up in manifest.upstreams where !draftUpstreams.contains(where: { $0.id == up.id }) {
                                draftUpstreams.append(up)
                            }
                            activePluginSheet = nil
                        }
                    }
                    .injectMeineEnvironment(app)
                }
            }
        }
    }

    // MARK: - Section 1: Identity

    private var identitySection: some View {
        Section("Thông tin nguồn cá nhân") {
            TextField("Tên nguồn (VD: Kho Phim & Truyện của tôi)", text: $sourceName)
            TextField("Mô tả ngắn", text: $sourceTagline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(iconOptions, id: \.self) { sym in
                        Button {
                            HapticTap.light()
                            sourceSymbol = sym
                        } label: {
                            Image(systemName: sym)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(sourceSymbol == sym ? .white : .primary)
                                .frame(width: 36, height: 36)
                                .background(
                                    sourceSymbol == sym ? Color(hex: selectedAccentHex) : Color.secondary.opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }

            HStack(spacing: 10) {
                Text("Màu nhấn")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                ForEach(accentOptions, id: \.self) { hex in
                    Button {
                        HapticTap.light()
                        selectedAccentHex = hex
                    } label: {
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 24, height: 24)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white, lineWidth: selectedAccentHex == hex ? 2.5 : 0)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Section 2: Add Multi-Type Upstream

    private var addChannelSection: some View {
        Section("Thêm nguồn") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AddChannelTab.allCases) { tab in
                        Button {
                            HapticTap.light()
                            activeTab = tab
                        } label: {
                            Label(tab.rawValue, systemImage: tab.symbol)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(activeTab == tab ? .white : .primary)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 34)
                                .background(
                                    activeTab == tab ? app.theme.filledAccentColor : Color.secondary.opacity(0.14),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }

            // Shared category & media kind selector
            if activeTab != .plugin {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(categorySuggestions, id: \.self) { cat in
                            Button {
                                entryCategory = cat
                                syncMediaKind(forCategory: cat)
                            } label: {
                                Text(cat)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(entryCategory == cat ? .white : .primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        entryCategory == cat ? app.theme.filledAccentColor : Color.secondary.opacity(0.12),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Picker("Định dạng nội dung", selection: $entryMediaKind) {
                    Text("Phim / Anime").tag(MediaKind.cinema)
                    Text("Short lướt dọc").tag(MediaKind.shorts)
                    Text("Truyện tranh").tag(MediaKind.manga)
                    Text("Tiểu thuyết / Sách").tag(MediaKind.novel)
                    Text("Nhạc / Audio").tag(MediaKind.music)
                }
            }

            switch activeTab {
            case .api:
                apiBuilderFields
            case .web:
                webScraperFields
            case .cloud:
                cloudBuilderFields
            case .plugin:
                pluginQuickAddFields
            case .stream:
                streamBuilderFields
            case .local:
                localFolderFields
            }
        }
    }

    @ViewBuilder
    private var apiBuilderFields: some View {
        Picker("Loại API", selection: $apiPresetKind) {
            Text("REST / JSON API").tag(UpstreamKind.rest)
            Text("Stremio Addon (manifest.json)").tag(UpstreamKind.stremioAddon)
            Text("MangaDex API").tag(UpstreamKind.mangadex)
            Text("OTruyen API").tag(UpstreamKind.otruyen)
            Text("Cứu Truyện API").tag(UpstreamKind.cuutruyen)
            Text("OPDS Sách / Truyện chữ").tag(UpstreamKind.opds)
            Text("Suwayomi Manga Server").tag(UpstreamKind.suwayomi)
        }
        TextField("Tên mục (tuỳ chọn, VD: KKPhim, Truyện HD)", text: $entryName)
        TextField("URL API (https://…)", text: $entryURL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
        Button {
            addAPIUpstream()
        } label: {
            Label("Thêm API vào nguồn", systemImage: "plus.circle.fill")
                .font(.subheadline.weight(.semibold))
        }
        .disabled(entryURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && apiPresetKind != .mangadex && apiPresetKind != .otruyen && apiPresetKind != .cuutruyen)
    }

    @ViewBuilder
    private var webScraperFields: some View {
        TextField("Tên trang web", text: $entryName)
        TextField("URL trang danh sách (https://…)", text: $entryURL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
        TextField("CSS thẻ mục (VD: article, .item)", text: $cssItemSelector)
            .font(.caption.monospaced())
            .textInputAutocapitalization(.never)
        TextField("CSS tiêu đề (VD: h3 a, .title)", text: $cssTitleSelector)
            .font(.caption.monospaced())
            .textInputAutocapitalization(.never)
        TextField("CSS liên kết (VD: a)", text: $cssLinkSelector)
            .font(.caption.monospaced())
            .textInputAutocapitalization(.never)
        TextField("CSS ảnh bìa (VD: img)", text: $cssCoverSelector)
            .font(.caption.monospaced())
            .textInputAutocapitalization(.never)
        Button {
            addWebScraperUpstream()
        } label: {
            Label("Thêm Trang Web vào nguồn", systemImage: "plus.circle.fill")
                .font(.subheadline.weight(.semibold))
        }
        .disabled(entryURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @ViewBuilder
    private var cloudBuilderFields: some View {
        if !app.linkedStorageProfiles.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Chọn nhanh từ Kho Lưu Trữ đã kết nối")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(app.linkedStorageProfiles) { profile in
                    Button {
                        addLinkedProfileAsUpstream(profile)
                    } label: {
                        HStack {
                            Image(systemName: profile.kind.symbol)
                                .foregroundStyle(app.theme.filledAccentColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(profile.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(profile.summarySubtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        TextField("Hoặc dán link Google Drive / OneDrive / Dropbox / WebDAV / Alist / S3", text: $entryURL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
        TextField("Tên mục (tuỳ chọn)", text: $entryName)
        Button {
            addCloudLinkUpstream()
        } label: {
            Label("Thêm Cloud / Drive vào nguồn", systemImage: "plus.circle.fill")
                .font(.subheadline.weight(.semibold))
        }
        .disabled(entryURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @ViewBuilder
    private var pluginQuickAddFields: some View {
        Text("URL kho nguồn (.json, index.pb, tachiyomi://)")
            .font(.caption)
            .foregroundStyle(.secondary)

        TextField("https://.../movie.json, music.json hoặc index.json", text: $entryURL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)

        Button {
            openPastedPluginRepo(entryURL)
        } label: {
            HStack {
                Label("Mở kho nguồn từ URL", systemImage: "square.and.arrow.down.on.square")
                Spacer()
                if loadingPluginRepo { ProgressView().controlSize(.small) }
            }
        }
        .disabled(loadingPluginRepo || entryURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func openPastedPluginRepo(_ rawURL: String) {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        loadingPluginRepo = true
        Task { @MainActor in
            defer { loadingPluginRepo = false }
            if let musicRepo = try? await MeineMusicRepoParser.fetchRepoIndex(from: trimmed), !musicRepo.plugins.isEmpty {
                activePluginSheet = .meineMusic(musicRepo)
                return
            }
            if let vaxRepo = try? await VaxRepoParser.fetchRepoIndex(from: trimmed), !vaxRepo.plugins.isEmpty {
                activePluginSheet = .vax(vaxRepo)
                return
            }
            if VBookRepoParser.isLikelyVBookRepoURL(trimmed),
               let vbookRepo = try? await VBookRepoParser.fetchRepoIndex(from: trimmed), !vbookRepo.entries.isEmpty {
                activePluginSheet = .vbook(vbookRepo)
                return
            }
            do {
                let mihonRepo = try await MihonRepoParser.fetchAndParse(from: trimmed)
                activePluginSheet = .keiyoushi(mihonRepo)
            } catch {
                if let vbookRepo = try? await VBookRepoParser.fetchRepoIndex(from: trimmed), !vbookRepo.entries.isEmpty {
                    activePluginSheet = .vbook(vbookRepo)
                    return
                }
                app.showHUD("Không tải được kho nguồn từ URL này: \(error.localizedDescription)")
            }
        }
    }

    @ViewBuilder
    private var streamBuilderFields: some View {
        Picker("Loại luồng", selection: $streamKind) {
            Text("IPTV / M3U Playlist").tag(UpstreamKind.iptvM3U)
            Text("Podcast / RSS Nhạc").tag(UpstreamKind.podcastRSS)
            Text("Link phát trực tiếp (MP4/HLS)").tag(UpstreamKind.directMedia)
        }
        TextField("Tên danh sách / kênh", text: $entryName)
        TextField("URL M3U / RSS / Luồng phát (https://…)", text: $entryURL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
        Button {
            addStreamUpstream()
        } label: {
            Label("Thêm luồng vào nguồn", systemImage: "plus.circle.fill")
                .font(.subheadline.weight(.semibold))
        }
        .disabled(entryURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @ViewBuilder
    private var localFolderFields: some View {
        Picker("Lọc loại tệp trong thư mục", selection: $localFilterKind) {
            Text("Tất cả (Phim, Nhạc, Truyện)").tag(MediaKind?.none)
            Text("Chỉ Phim").tag(MediaKind?.some(.cinema))
            Text("Chỉ Nhạc").tag(MediaKind?.some(.music))
            Text("Chỉ Truyện tranh").tag(MediaKind?.some(.manga))
            Text("Chỉ Tiểu thuyết / Sách").tag(MediaKind?.some(.novel))
        }
        Button {
            HapticTap.light()
            app.isPresentingSystemPicker = true
            UIKitFolderPickerPresenter.shared.presentFolderPicker(
                onPick: { picked in
                    app.isPresentingSystemPicker = false
                    handlePickedLocalFolderResult(picked)
                },
                onCancel: {
                    app.isPresentingSystemPicker = false
                }
            )
        } label: {
            Label("Chọn thư mục từ Tệp / iCloud / USB…", systemImage: "folder.badge.plus")
                .font(.subheadline.weight(.semibold))
        }
        Button {
            HapticTap.light()
            app.isPresentingSystemPicker = true
            UIKitFolderPickerPresenter.shared.presentZIPPicker(
                onPick: { zipURL in
                    app.isPresentingSystemPicker = false
                    handlePickedLocalZIP(zipURL)
                },
                onCancel: {
                    app.isPresentingSystemPicker = false
                }
            )
        } label: {
            Label("Nhập tệp nén nguồn / thư mục (.ZIP)…", systemImage: "doc.zipper")
                .font(.subheadline.weight(.semibold))
        }
    }

    // MARK: - Upstream Construction Actions

    private func syncMediaKind(forCategory cat: String) {
        switch cat {
        case "Phim", "Anime", "Truyền hình": entryMediaKind = .cinema
        case "Short": entryMediaKind = .shorts
        case "Truyện tranh": entryMediaKind = .manga
        case "Tiểu thuyết": entryMediaKind = .novel
        case "Nhạc": entryMediaKind = .music
        default: break
        }
    }

    private func addAPIUpstream() {
        let raw = entryURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = entryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (URL(string: raw)?.host ?? apiPresetKind.displayName)
            : entryName.trimmingCharacters(in: .whitespacesAndNewlines)
        var cfg: [String: JSONValue] = [
            "name": .string(title),
            "defaultKind": .string(entryMediaKind.rawValue),
            "mediaKind": .string(entryMediaKind.rawValue)
        ]
        if !raw.isEmpty {
            cfg["url"] = .string(raw)
            if apiPresetKind == .rest || apiPresetKind == .graphql { cfg["listURL"] = .string(raw) }
            if apiPresetKind == .suwayomi { cfg["serverURL"] = .string(raw) }
        }
        let up = UpstreamDescriptor(
            id: "api-\(UUID().uuidString.prefix(8))",
            kind: apiPresetKind,
            config: .object(cfg),
            name: title,
            category: entryCategory
        )
        draftUpstreams.append(up)
        entryName = ""
        entryURL = ""
        HapticTap.light()
    }

    private func addWebScraperUpstream() {
        let raw = entryURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let title = entryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (URL(string: raw)?.host ?? "Trang Web")
            : entryName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cfg: [String: JSONValue] = [
            "url": .string(raw),
            "name": .string(title),
            "defaultKind": .string(entryMediaKind.rawValue),
            "mediaKind": .string(entryMediaKind.rawValue),
            "itemSelector": .string(cssItemSelector),
            "titleSelector": .string(cssTitleSelector),
            "linkSelector": .string(cssLinkSelector),
            "coverSelector": .string(cssCoverSelector)
        ]
        let up = UpstreamDescriptor(
            id: "web-\(UUID().uuidString.prefix(8))",
            kind: .scraper,
            config: .object(cfg),
            name: title,
            category: entryCategory
        )
        draftUpstreams.append(up)
        entryName = ""
        entryURL = ""
        HapticTap.light()
    }

    private func addLinkedProfileAsUpstream(_ profile: LinkedStorageProfile) {
        let kind: UpstreamKind = {
            switch profile.kind {
            case .pikpak: return .pikpak
            case .googleDrive: return .googleDrivePublic
            case .oneDrive: return .oneDrive
            case .dropbox: return .dropbox
            case .yandexDisk: return .yandexDisk
            case .pcloud: return .pcloudPublic
            case .nextcloud: return .nextcloudPublic
            case .alist, .megaAlist: return .alist
            case .s3: return .s3Public
            case .webdav: return .webdav
            case .sftp, .ftp, .nfs: return .webdav
            case .localDocuments, .localBookmark: return .local
            }
        }()
        var cfg: [String: JSONValue] = [
            "linkedProfileID": .string(profile.id),
            "path": .string(profile.remoteBasePath),
            "name": .string(profile.name),
            "defaultKind": .string(entryMediaKind.rawValue),
            "mediaKind": .string(entryMediaKind.rawValue)
        ]
        if let ep = profile.endpointURL, !ep.isEmpty { cfg["url"] = .string(ep) }
        if profile.kind == .pikpak { cfg["folderID"] = .string("") }
        let up = UpstreamDescriptor(
            id: "cloud-\(profile.id.prefix(8))-\(UUID().uuidString.prefix(4))",
            kind: kind,
            config: .object(cfg),
            name: profile.name,
            category: entryCategory
        )
        draftUpstreams.append(up)
        HapticTap.light()
    }

    private func addCloudLinkUpstream() {
        let raw = entryURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let detected = CloudDriveDetector.detect(raw)
        let kind = detected?.kind ?? .webdav
        let title = entryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (detected?.suggestedName ?? kind.displayName)
            : entryName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cfg: [String: JSONValue] = [
            "url": .string(detected?.canonicalURL ?? raw),
            "name": .string(title),
            "defaultKind": .string(entryMediaKind.rawValue),
            "mediaKind": .string(entryMediaKind.rawValue)
        ]
        let up = UpstreamDescriptor(
            id: "cloud-\(UUID().uuidString.prefix(8))",
            kind: kind,
            config: .object(cfg),
            name: title,
            category: entryCategory
        )
        draftUpstreams.append(up)
        entryName = ""
        entryURL = ""
        HapticTap.light()
    }

    private func addStreamUpstream() {
        let raw = entryURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let title = entryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (URL(string: raw)?.host ?? streamKind.displayName)
            : entryName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cfg: [String: JSONValue] = [
            "url": .string(raw),
            "name": .string(title),
            "mediaKind": .string(entryMediaKind.rawValue)
        ]
        let up = UpstreamDescriptor(
            id: "stream-\(UUID().uuidString.prefix(8))",
            kind: streamKind,
            config: .object(cfg),
            name: title,
            category: entryCategory
        )
        draftUpstreams.append(up)
        entryName = ""
        entryURL = ""
        HapticTap.light()
    }

    private func handlePickedLocalFolderResult(_ picked: PickedFolderResult) {
        let folderURL = picked.url
        let relSubpath = LocalFolderManager.relativeSubpathIfInsideDocuments(folderURL)
        let bmData: Data
        if let pre = picked.bookmarkData, !pre.isEmpty {
            bmData = pre
        } else if relSubpath != nil {
            bmData = Data()
        } else if let full = (try? folderURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? folderURL.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)) {
            bmData = full
        } else {
            if picked.accessed { folderURL.stopAccessingSecurityScopedResource() }
            app.showHUD("Không thể tạo quyền truy cập cho thư mục này. Thử nhập dạng .ZIP.")
            return
        }
        let upID = "local-\(UUID().uuidString.prefix(8))"
        let folderName = folderURL.lastPathComponent
        draftLocalBookmarks.append(
            DraftLocalBookmarkEntry(
                name: folderName,
                bookmarkData: bmData,
                scopedURL: picked.accessed ? folderURL : nil,
                relativeDocumentsSubpath: relSubpath,
                filterKind: localFilterKind,
                upstreamID: upID
            )
        )
        var cfg: [String: JSONValue] = [
            "name": .string(folderName),
            "folderName": .string(folderName)
        ]
        if let filter = localFilterKind {
            cfg["mediaKind"] = .string(filter.rawValue)
        }
        let up = UpstreamDescriptor(
            id: upID,
            kind: .local,
            config: .object(cfg),
            name: folderName,
            category: entryCategory
        )
        draftUpstreams.append(up)
        app.showHUD("Đã thêm thư mục \"\(folderName)\"")
        HapticTap.light()
    }

    private func handlePickedLocalZIP(_ zipURL: URL) {
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                VBookPackageStore.inspectAndStageLocalZIP(at: zipURL)
            }.value
            switch outcome {
            case .manifests(let manifests):
                for m in manifests {
                    for up in m.upstreams where !draftUpstreams.contains(where: { $0.id == up.id }) {
                        draftUpstreams.append(up)
                    }
                    if m.upstreams.isEmpty {
                        app.importManifest(m)
                    }
                }
                app.showHUD("Đã thêm \(manifests.count) nguồn từ tệp ZIP")
            case .vbookBundle(let repo):
                activePluginSheet = .vbook(repo)
            case .vaxRepo(let repo):
                activePluginSheet = .vax(repo)
            case .meineMusicRepo(let repo):
                activePluginSheet = .meineMusic(repo)
            case .mihonRepo(let repo):
                activePluginSheet = .keiyoushi(repo)
            case .mediaFolderArchive(let staged):
                app.importZIPFolderSource(
                    zipURL: staged,
                    deleteSourceZIPAfterExtract: true,
                    filterKind: localFilterKind
                )
            case .error(let msg):
                app.showError(msg)
            }
        }
    }

    private func savePersonalSource() {
        let targetID: SourceID
        if let existingSourceID {
            targetID = existingSourceID
            if !draftUpstreams.isEmpty {
                app.appendUpstreams(draftUpstreams, to: existingSourceID)
            }
        } else {
            let cleanName = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalName = cleanName.isEmpty ? "Nguồn Cá Nhân" : cleanName
            targetID = SourceID(rawValue: "personal.\(UUID().uuidString.prefix(8).lowercased())")
            let manifest = SourceManifest(
                id: targetID,
                name: finalName,
                version: "1",
                design: SourceDesignTheme(
                    eyebrow: "Nguồn cá nhân",
                    tagline: sourceTagline.trimmingCharacters(in: .whitespacesAndNewlines),
                    iconSymbol: sourceSymbol,
                    accentHex: selectedAccentHex
                ),
                upstreams: draftUpstreams,
                isPersonal: true
            )
            app.importManifest(manifest)
        }

        // Persist any newly picked local folder bookmarks tied to this Personal Source + upstreamID
        for bm in draftLocalBookmarks {
            app.attachLocalFolderBookmark(
                name: bm.name,
                bookmarkData: bm.bookmarkData,
                filterKind: bm.filterKind,
                to: targetID,
                upstreamID: bm.upstreamID,
                scopedFolderURL: bm.scopedURL,
                relativeDocumentsSubpath: bm.relativeDocumentsSubpath
            )
        }

        HapticTap.medium()
        app.showHUD(existingSourceID == nil ? "Đã tạo Nguồn cá nhân" : "Đã thêm \(draftUpstreams.count) mục vào nguồn")
        onSaved?(targetID)
        dismiss()
    }
}
