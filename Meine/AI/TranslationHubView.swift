import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Ổ Dịch Thuật (Main Tab: Background Translation Queue + Translated Library + Clear Settings)

struct TranslationHubView: View {
    private enum HubSegment: String, CaseIterable, Identifiable {
        case queue = "Hàng đợi"
        case library = "Thư viện dịch"
        case settings = "Cài đặt dịch"

        var id: String { rawValue }
    }

    @EnvironmentObject private var app: AppModel
    @ObservedObject private var hub = TranslationHubManager.shared
    @State private var selectedSegment: HubSegment = .queue
    @State private var selectedLibraryFilter: TranslationMediaKind? = nil
    @State private var searchQuery = ""
    @State private var showPickerSheet = false
    @State private var pickerInitialKind: TranslationMediaKind = .novel
    @State private var previewingJob: TranslationHubJob? = nil
    @State private var showFileImporter = false
    @State private var showAIProvidersSheet = false

    private var filteredLibraryJobs: [TranslationHubJob] {
        hub.completedJobs.filter { job in
            if let filter = selectedLibraryFilter, job.kind != filter { return false }
            let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            return job.title.lowercased().contains(q)
                || job.subtitle.lowercased().contains(q)
                || (job.previewSnippet?.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        CompatNavigationStack {
            VStack(spacing: 0) {
                Picker("Mục Ổ dịch thuật", selection: $selectedSegment) {
                    ForEach(HubSegment.allCases) { seg in
                        Text(seg.rawValue).tag(seg)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 10)

                switch selectedSegment {
                case .queue:
                    queueListView
                case .library:
                    libraryListView
                case .settings:
                    translationSettingsView
                }
            }
            .background(Color.clear)
            .navigationTitle("Ổ dịch thuật")
            .navigationBarTitleDisplayMode(.large)
            .meineTransparentNavigation()
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            pickerInitialKind = .movie
                            showPickerSheet = true
                        } label: {
                            Label("Dịch phim / Phụ đề", systemImage: TranslationMediaKind.movie.safeSymbolName)
                        }
                        Button {
                            pickerInitialKind = .manga
                            showPickerSheet = true
                        } label: {
                            Label("Dịch truyện tranh", systemImage: TranslationMediaKind.manga.safeSymbolName)
                        }
                        Button {
                            pickerInitialKind = .novel
                            showPickerSheet = true
                        } label: {
                            Label("Dịch truyện chữ", systemImage: TranslationMediaKind.novel.safeSymbolName)
                        }
                        Button {
                            pickerInitialKind = .lyrics
                            showPickerSheet = true
                        } label: {
                            Label("Dịch nhạc / Lời bài hát", systemImage: TranslationMediaKind.lyrics.safeSymbolName)
                        }
                        Divider()
                        Button {
                            showFileImporter = true
                        } label: {
                            Label("Nhập tệp .srt / .lrc / .txt", systemImage: "doc.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    .accessibilityLabel("Thêm vào Ổ dịch thuật")
                }
            }
            .onAppear {
                hub.registerGatewayConfigProvider { [weak app] in
                    app?.aiConfig ?? .empty
                }
            }
            .sheet(isPresented: $showPickerSheet) {
                TranslationHubEnqueueSheet(initialKind: pickerInitialKind)
            }
            .sheet(item: $previewingJob) { job in
                TranslationHubResultSheet(job: job)
            }
            .sheet(isPresented: $showAIProvidersSheet) {
                CompatNavigationStack {
                    ManageProvidersView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Đóng") { showAIProvidersSheet = false }
                            }
                        }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.plainText, .text, .data],
                allowsMultipleSelection: false
            ) { result in
                guard case .success(let urls) = result, let url = urls.first else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let content = try? String(contentsOf: url, encoding: .utf8), !content.isEmpty else {
                    app.showHUD("Không đọc được nội dung tệp văn bản.")
                    return
                }
                let ext = url.pathExtension.lowercased()
                let title = url.deletingPathExtension().lastPathComponent
                if ext == "srt" || ext == "vtt" || ext == "ass" {
                    _ = hub.enqueueRawSubtitleFile(title: title, subtitle: "Tệp phụ đề .\(ext)", rawContent: content)
                } else if ext == "lrc" {
                    _ = hub.enqueueLyrics(title: title, artist: "Tệp lời .lrc", rawLyrics: content)
                } else {
                    let paras = content.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                    _ = hub.enqueueJob(kind: .novel, title: title, subtitle: "Tệp văn bản", units: paras.isEmpty ? [content] : paras)
                }
                selectedSegment = .queue
                app.showHUD("Đã thêm \"\(title)\" vào Ổ dịch thuật")
            }
        }
        .compatToolbarHidden(true, forNavigationBar: false, forTabBar: true)
    }

    // MARK: - 1. Active Queue & Quick Add

    private var queueListView: some View {
        List {
            Section {
                quickGenreStrip
                    .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
            } header: {
                Text("Chọn nhanh để dịch nền")
            }
            .meineGlassListRow()

            let currentJobs = hub.activeJobs
            Section {
                if currentJobs.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "character.bubble")
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("Chưa có tác vụ dịch nào đang chạy")
                            .font(.subheadline.weight(.semibold))
                        Text("Chọn phim, truyện hoặc nhạc để dịch nền trong lúc bạn xem nội dung khác.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            HapticTap.light()
                            pickerInitialKind = .novel
                            showPickerSheet = true
                        } label: {
                            Label("Chọn phim / truyện để dịch", systemImage: "plus")
                                .font(.footnote.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(app.theme.filledAccentColor)
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    ForEach(currentJobs) { job in
                        activeJobRow(job)
                    }
                }
            } header: {
                HStack {
                    Text("Đang xử lý (\(currentJobs.count))")
                    Spacer()
                    if !currentJobs.isEmpty {
                        Text("Chạy nền tự động")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .meineGlassListRow()

            let failedJobs = hub.jobs.filter { $0.status == .failed || $0.status == .cancelled }
            if !failedJobs.isEmpty {
                Section("Cần thử lại") {
                    ForEach(failedJobs) { job in
                        HStack(spacing: 12) {
                            Image(systemName: job.kind.safeSymbolName)
                                .foregroundStyle(job.kind.accentColor)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(job.title)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Text(job.errorMessage ?? job.status.displayName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button("Thử lại") {
                                HapticTap.light()
                                hub.resumeJob(id: job.id)
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                hub.deleteJob(id: job.id)
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                        }
                    }
                }
                .meineGlassListRow()
            }
        }
        .listStyle(.insetGrouped)
        .compatScrollContentBackground(.hidden)
        .compatContentMargins(.bottom, app.activeAudioItem != nil ? 156 : 96)
    }

    private var quickGenreStrip: some View {
        HStack(spacing: 8) {
            ForEach(TranslationMediaKind.allCases) { kind in
                Button {
                    HapticTap.selection()
                    pickerInitialKind = kind
                    showPickerSheet = true
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: kind.safeSymbolName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(kind.accentColor)
                            .frame(width: 34, height: 34)
                            .background(kind.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Text(kind.shortName)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func activeJobRow(_ job: TranslationHubJob) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: job.kind.safeSymbolName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(job.kind.accentColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(job.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(job.kind == .manga && !job.subtitle.isEmpty
                         ? "\(job.subtitle) · \(job.completedUnits)/\(job.totalUnits) \(job.effectiveUnitLabel)"
                         : "\(job.kind.displayName) · \(job.completedUnits)/\(job.totalUnits) \(job.effectiveUnitLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if job.status == .running {
                    Button {
                        HapticTap.light()
                        hub.pauseJob(id: job.id)
                    } label: {
                        Image(systemName: "pause.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        HapticTap.light()
                        hub.resumeJob(id: job.id)
                    } label: {
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    .buttonStyle(.plain)
                }
            }

            ProgressView(value: job.progress)
                .tint(job.kind.accentColor)
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                hub.deleteJob(id: job.id)
            } label: {
                Label("Xóa", systemImage: "trash")
            }
        }
    }

    // MARK: - 2. Translated Library

    private var libraryListView: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filterChip(title: "Tất cả", isSelected: selectedLibraryFilter == nil) {
                            selectedLibraryFilter = nil
                        }
                        ForEach(TranslationMediaKind.allCases) { kind in
                            filterChip(title: kind.displayName, isSelected: selectedLibraryFilter == kind) {
                                selectedLibraryFilter = kind
                            }
                        }
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))
            }
            .meineGlassListRow()

            Section {
                if filteredLibraryJobs.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "books.vertical")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("Thư viện dịch đang trống")
                            .font(.subheadline.weight(.semibold))
                        Text("Bản dịch phim, truyện và nhạc hoàn tất sẽ tự lưu tại đây để mở lại ngay.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    ForEach(filteredLibraryJobs) { job in
                        Button {
                            HapticTap.selection()
                            previewingJob = job
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: job.kind.safeSymbolName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(job.kind.accentColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(job.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("\(job.kind.displayName) · \(job.totalUnits) \(job.effectiveUnitLabel) · \(job.targetLanguage)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    if let snippet = job.previewSnippet, !snippet.isEmpty {
                                        Text(snippet)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 2)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                hub.deleteJob(id: job.id)
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Đã dịch (\(filteredLibraryJobs.count))")
                    Spacer()
                    if !hub.completedJobs.isEmpty {
                        Button("Dọn sạch") {
                            HapticTap.light()
                            hub.clearCompletedJobs()
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }
            .meineGlassListRow()
        }
        .listStyle(.insetGrouped)
        .compatScrollContentBackground(.hidden)
        .searchable(text: $searchQuery, prompt: "Tìm bản dịch đã lưu…")
        .compatContentMargins(.bottom, app.activeAudioItem != nil ? 156 : 96)
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            action()
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    isSelected ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? app.theme.filledAccentInkColor : app.theme.chipUnselectedInk)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Clear User-Centric Translation Settings

    private var translationSettingsView: some View {
        @CompatBindable var app = app
        return List {
            Section("Chung") {
                Picker("Ngôn ngữ đích", selection: $hub.defaultTargetLanguage) {
                    Text("Tiếng Việt").tag("Tiếng Việt")
                    Text("English").tag("English")
                    Text("日本語").tag("日本語")
                    Text("中文").tag("中文")
                    Text("한국어").tag("한국어")
                }

                Picker("Bộ máy dịch mặc định", selection: $hub.enginePreference) {
                    ForEach(TranslationHubEnginePreference.allCases) { eng in
                        Text(eng.displayName).tag(eng)
                    }
                }

                Button {
                    HapticTap.selection()
                    showAIProvidersSheet = true
                } label: {
                    HStack {
                        Label("Nhà cung cấp AI & Giọng nói", systemImage: "sparkles")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(app.activeAIProviderLabel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .meineGlassListRow()

            Section("Truyện chữ") {
                Picker("Dịch hàng loạt mặc định", selection: $hub.defaultNovelBatchCount) {
                    Text("5 chương").tag(5)
                    Text("10 chương").tag(10)
                    Text("15 chương").tag(15)
                }
                Toggle("Nhớ ngữ cảnh & xưng hô bộ truyện", isOn: $app.novelReaderDefaults.autoStoryContextMemory)
                    .tint(app.theme.filledAccentColor)
            }
            .meineGlassListRow()

            Section("Truyện tranh") {
                Toggle("Giữ font truyện tranh đồng nhất", isOn: $app.mangaTranslationSettings.autoSelectRoleFonts)
                    .tint(app.theme.filledAccentColor)
                Toggle("Quét & ghi nhớ ngữ cảnh bộ truyện", isOn: $app.mangaTranslationSettings.autoStoryContextMemory)
                    .tint(app.theme.filledAccentColor)
            }
            .meineGlassListRow()

            Section("Phim & Phụ đề") {
                Toggle("Xuất phụ đề song ngữ", isOn: $hub.bilingualSubtitles)
                    .tint(app.theme.filledAccentColor)
                Toggle("Tự nạp phụ đề đã dịch khi phát", isOn: $hub.autoApplyTranslatedSubtitles)
                    .tint(app.theme.filledAccentColor)
            }
            .meineGlassListRow()

            Section("Chạy nền") {
                Toggle("Tiếp tục dịch khi xem phim / khóa màn hình", isOn: $app.allowBackgroundTranslate)
                    .tint(app.theme.filledAccentColor)
                    .compatOnChange(of: app.allowBackgroundTranslate) { _, on in
                        app.persistSoon()
                        BackgroundTranslateScheduler.syncPolicy(enabled: on)
                    }
            }
            .meineGlassListRow()
        }
        .listStyle(.insetGrouped)
        .compatScrollContentBackground(.hidden)
        .compatContentMargins(.bottom, app.activeAudioItem != nil ? 156 : 96)
    }
}

// MARK: - Quick Enqueue Media Picker Sheet (Pick from Library / Recents / Paste)

private struct TranslationHubEnqueueSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var hub = TranslationHubManager.shared

    @State private var selectedKind: TranslationMediaKind
    @State private var titleDraft = ""
    @State private var contentDraft = ""
    @State private var bilingual: Bool

    init(initialKind: TranslationMediaKind) {
        _selectedKind = State(initialValue: initialKind)
        _bilingual = State(initialValue: TranslationHubManager.shared.bilingualSubtitles)
    }

    private var matchingLibraryItems: [VaultRecord] {
        let wantedKinds: Set<MediaKind> = {
            switch selectedKind {
            case .movie: return [.cinema, .shortFilm, .shorts]
            case .manga: return [.manga]
            case .novel: return [.novel]
            case .lyrics: return [.music]
            }
        }()
        var combined: [VaultRecord] = []
        var seen = Set<String>()
        for entry in app.vault {
            if wantedKinds.contains(entry.kind), seen.insert(entry.id).inserted {
                combined.append(entry)
            }
        }
        return Array(combined.prefix(24))
    }

    var body: some View {
        CompatNavigationStack {
            List {
                Section("Thể loại") {
                    Picker("Thể loại", selection: $selectedKind) {
                        ForEach(TranslationMediaKind.allCases) { kind in
                            Text(kind.shortName).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if !matchingLibraryItems.isEmpty {
                    Section("Từ thư viện của bạn") {
                        ForEach(matchingLibraryItems) { record in
                            Button {
                                HapticTap.light()
                                enqueueFromVaultRecord(record)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: selectedKind.safeSymbolName)
                                        .foregroundStyle(selectedKind.accentColor)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(record.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(selectedKind.displayName)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text("Dịch nền")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                            }
                        }
                    }
                }

                Section("Hoặc dán nội dung trực tiếp") {
                    TextField("Tên phim / truyện / bài hát", text: $titleDraft)
                    ZStack(alignment: .topLeading) {
                        if contentDraft.isEmpty {
                            Text(placeholderText)
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 4)
                        }
                        TextEditor(text: $contentDraft)
                            .frame(minHeight: 120)
                            .font(.footnote)
                    }
                    if selectedKind == .movie || selectedKind == .lyrics {
                        Toggle("Giữ nguyên song ngữ", isOn: $bilingual)
                            .tint(app.theme.filledAccentColor)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Thêm vào Ổ dịch thuật")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bắt đầu dịch") {
                        submitCustomDraft()
                    }
                    .disabled(contentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var placeholderText: String {
        switch selectedKind {
        case .movie: return "Dán nội dung phụ đề .srt / .vtt hoặc thoại phim…"
        case .manga: return "Dán các đoạn thoại cần dịch…"
        case .novel: return "Dán chương truyện chữ (mỗi đoạn cách nhau dòng trống)…"
        case .lyrics: return "Dán lời bài hát (.lrc hoặc lời thuần)…"
        }
    }

    private func enqueueFromVaultRecord(_ record: VaultRecord) {
        if selectedKind == .manga {
            let appModel = app
            let batchLimit = max(1, hub.defaultNovelBatchCount)
            appModel.showHUD("Đang chuẩn bị chương cho \"\(record.title)\"…")
            Task { @MainActor in
                var seedItem = appModel.item(sourceID: record.sourceID, itemID: record.itemID)
                if var item = seedItem {
                    if let recURL = record.workDetailURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !recURL.isEmpty,
                       (item.workDetailURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                        item.workDetailURL = recURL
                    }
                    if let recSID = record.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !recSID.isEmpty,
                       (item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                        item.seriesID = recSID
                    }
                    seedItem = item
                }

                let seriesID = record.seriesID ?? seedItem?.seriesID ?? record.itemID
                var chapters = appModel.hydratedEpisodes(forSeriesID: seriesID, sourceID: record.sourceID)
                if chapters.count <= 1, let seed = seedItem {
                    let catalog = appModel.source(byID: record.sourceID)?.catalog ?? [seed]
                    let localResolved = MangaSeriesResolver.resolveChapters(for: seed, in: catalog)
                    if localResolved.count > chapters.count {
                        chapters = localResolved
                    }
                    if chapters.count <= 1 && seed.localArchivePath == nil {
                        let fetched = await appModel.ensureSeriesEpisodesHydrated(for: seed, sourceID: record.sourceID)
                        if !fetched.isEmpty {
                            chapters = fetched
                        }
                    }
                }
                if chapters.isEmpty, let seed = seedItem {
                    chapters = [seed]
                }
                guard !chapters.isEmpty else {
                    appModel.showHUD("Không tìm thấy chương truyện để dịch cho \"\(record.title)\"")
                    return
                }

                let startIdx = chapters.firstIndex(where: { $0.id == record.itemID }) ?? 0
                let selectedSlice = Array(chapters.enumerated().dropFirst(startIdx).prefix(batchLimit))
                let seriesTitle = seedItem?.seriesTitle ?? record.title
                let specs = selectedSlice.map { idx, chap in
                    MangaTranslationChapterSpec(
                        chapterIndex: idx,
                        item: chap,
                        seriesTitle: chap.seriesTitle ?? seriesTitle
                    )
                }

                let settings = appModel.mangaTranslationSettings
                let fontHints = appModel.customFonts
                    .filter { $0.supportsVietnamese }
                    .prefix(12)
                    .map { MangaFontHintDTO(id: $0.postScriptName, role: ($0.suggestedRole ?? .dialogue).rawValue, name: $0.displayName) }

                hub.registerGatewayConfigProvider { [weak appModel] in appModel?.aiConfig ?? .empty }
                hub.registerAsyncAIConfigProvider { [weak appModel] in await appModel?.ensureFreshActiveAIConfig() ?? .empty }
                hub.registerSourceProvider { [weak appModel] sid in appModel?.source(byID: sid) }

                _ = hub.enqueueMangaChapters(
                    sourceID: record.sourceID,
                    seriesTitle: seriesTitle,
                    chapters: specs,
                    initialPageCount: specs.first?.item.pageURLs.count ?? 0,
                    startPageIndex: 0,
                    targetLanguage: MangaTargetLanguage.forCode(settings.targetLanguageCode),
                    backend: MangaTranslateBackend(rawValue: settings.backendRaw) ?? .aiGateway,
                    ocrSpeed: MangaOCRSpeed(rawValue: settings.ocrSpeedRaw) ?? .accurate,
                    sourceLanguage: settings.sourceLanguage,
                    autoCrop: false,
                    isRTLPage: false,
                    preferLocalOnDeviceAI: UserDefaults.standard.bool(forKey: "meine.manga.preferLocalOnDeviceAI"),
                    storyContext: appModel.context(for: "manga|\(seriesTitle.lowercased())"),
                    customFontHints: fontHints,
                    colabOCRServerURL: settings.colabOCRServerURL,
                    maskStyle: settings.maskStyle,
                    maskBorderPaddingPx: settings.maskBorderPaddingPx
                )
                appModel.showHUD("Đang dịch nền \(specs.count) chương \"\(seriesTitle)\"")
            }
            return
        }

        _ = hub.enqueueJob(
            kind: selectedKind,
            title: record.title,
            subtitle: selectedKind.displayName,
            units: [record.title],
            sourceID: record.sourceID,
            itemID: record.itemID,
            bilingual: bilingual
        )
        app.showHUD("Đã đưa \"\(record.title)\" vào Ổ dịch thuật")
    }

    private func submitCustomDraft() {
        let title = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? selectedKind.displayName
            : titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        switch selectedKind {
        case .movie:
            _ = hub.enqueueRawSubtitleFile(title: title, subtitle: "Phụ đề tùy chỉnh", rawContent: contentDraft)
        case .lyrics:
            _ = hub.enqueueLyrics(title: title, artist: "Lời bài hát", rawLyrics: contentDraft)
        case .novel, .manga:
            let units = contentDraft
                .replacingOccurrences(of: "\r\n", with: "\n")
                .components(separatedBy: "\n\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            _ = hub.enqueueJob(
                kind: selectedKind,
                title: title,
                subtitle: selectedKind.displayName,
                units: units.isEmpty ? [contentDraft] : units,
                bilingual: bilingual
            )
        }
        app.showHUD("Đang dịch nền \"\(title)\"")
        dismiss()
    }
}

// MARK: - Translated Result Viewer & Export Sheet

private struct TranslationHubResultSheet: View {
    @Environment(\.dismiss) private var dismiss
    let job: TranslationHubJob
    @State private var copied = false

    private var contentText: String {
        TranslationHubManager.shared.loadTranslatedContent(for: job) ?? (job.previewSnippet ?? "")
    }

    var body: some View {
        CompatNavigationStack {
            ScrollView {
                Text(contentText.isEmpty ? "Chưa có nội dung bản dịch." : contentText)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .textSelection(.enabled)
            }
            .navigationTitle(job.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        UIPasteboard.general.string = contentText
                        copied = true
                        HapticTap.light()
                    } label: {
                        Label(copied ? "Đã chép" : "Sao chép", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                }
            }
        }
    }
}
