import SwiftUI
import UniformTypeIdentifiers

// MARK: - Personal Source-Overlay Vault & Community Sharing View

struct OverlayVaultView: View {
    @EnvironmentObject private var app: AppModel

    @State private var personalEntries: [OverlayEntryMeta] = []
    @State private var subscriptions: [OverlayRepoSubscription] = []
    @State private var selectedKindFilter: OverlayPayloadKind? = nil
    @State private var syncingCloud = false
    @State private var statusBanner: String? = nil
    @State private var selectedSyncProfileID: String = ""

    @State private var showSubscribeSheet = false
    @State private var repoNameDraft = ""
    @State private var repoURLDraft = ""
    @State private var subscribingRepo = false

    @State private var showImportPicker = false
    @State private var shareFileURL: URL? = nil
    @State private var showShareSheet = false
    @State private var inspectedEntry: OverlayEntryMeta? = nil
    @State private var inspectedText: String = ""

    private var syncableProfiles: [LinkedStorageProfile] {
        app.linkedStorageProfiles.filter { $0.kind != .pikpak }
    }

    private var filteredEntries: [OverlayEntryMeta] {
        guard let k = selectedKindFilter else { return personalEntries }
        return personalEntries.filter { $0.kind == k }
    }

    var body: some View {
        let accent = app.theme.filledAccentColor
        List {
            if let statusBanner, !statusBanner.isEmpty {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(accent)
                        Text(statusBanner)
                            .font(.caption)
                            .foregroundStyle(.primary)
                    }
                }
            }

            Section {
                HStack(spacing: 12) {
                    statPill(title: "Bản chỉnh sửa", value: "\(personalEntries.count)", symbol: "square.and.pencil", tint: accent)
                    statPill(title: "Kho chia sẻ", value: "\(subscriptions.filter(\.enabled).count)", symbol: "globe", tint: .teal)
                }
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                .listRowBackground(Color.clear)
            }

            // MARK: Cloud / Google Drive / iCloud Sync
            Section {
                if syncableProfiles.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "externaldrive.badge.icloud")
                            .foregroundStyle(.secondary)
                        Text("Chưa liên kết Google Drive / iCloud / WebDAV. Hãy liên kết trong Cài đặt → Kho lưu trữ liên kết để đồng bộ bản chỉnh sửa lên mây.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Picker("Kho đồng bộ", selection: $selectedSyncProfileID) {
                        ForEach(syncableProfiles) { profile in
                            Text("\(profile.name) (\(profile.kind.shortTitle))").tag(profile.id)
                        }
                    }

                    Button {
                        Task { await runCloudSync() }
                    } label: {
                        HStack {
                            Label(syncingCloud ? "Đang đồng bộ…" : "Đồng bộ ngay lên Cloud / Drive", systemImage: "arrow.triangle.2.circlepath.icloud.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(accent)
                            Spacer()
                            if syncingCloud {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(syncingCloud || selectedSyncProfileID.isEmpty)
                }
            } header: {
                Text("Lưu trữ cá nhân & Đồng bộ Cloud / Drive")
            } footer: {
                Text("Mọi bản dịch lời bài hát, phụ đề, chỉnh sửa truyện bạn tạo trên nguồn trực tuyến được lưu bền vững trên máy và đồng bộ 2 chiều qua Google Drive, iCloud hoặc WebDAV.")
            }

            // MARK: Export / Share & Import Pack
            Section("Chia sẻ & Nhập gói chỉnh sửa") {
                Button {
                    Task { await exportAndShareAll() }
                } label: {
                    Label("Xuất & Chia sẻ kho chỉnh sửa (.meineoverlay.json)", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.medium))
                }
                .disabled(personalEntries.isEmpty)

                Button {
                    showImportPicker = true
                } label: {
                    Label("Nhập gói chỉnh sửa từ tệp (.meineoverlay.json)", systemImage: "square.and.arrow.down")
                        .font(.subheadline.weight(.medium))
                }
            }

            // MARK: Subscribed Community Overlay Repositories
            Section {
                ForEach(subscriptions) { sub in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(sub.name)
                                .font(.subheadline.weight(.semibold))
                            Text("\(sub.entryCount) mục · \(URL(string: sub.indexURL)?.host ?? sub.indexURL)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { sub.enabled },
                            set: { val in
                                Task {
                                    await PersonalOverlayVault.shared.toggleSubscription(id: sub.id, enabled: val)
                                    await reloadData()
                                }
                            }
                        ))
                        .labelsHidden()
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            Task {
                                await PersonalOverlayVault.shared.removeSubscription(id: sub.id)
                                await reloadData()
                            }
                        } label: {
                            Label("Xoá", systemImage: "trash")
                        }
                    }
                }

                Button {
                    repoNameDraft = ""
                    repoURLDraft = ""
                    showSubscribeSheet = true
                } label: {
                    Label("Đăng ký kho chia sẻ từ URL", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(accent)
                }

                if !subscriptions.isEmpty {
                    Button {
                        Task {
                            let res = await PersonalOverlayVault.shared.refreshAllSubscriptions()
                            await reloadData()
                            statusBanner = res.errors.isEmpty
                                ? "Đã cập nhật \(res.refreshed) kho chia sẻ."
                                : "Đã cập nhật \(res.refreshed) kho · Lỗi: \(res.errors.joined(separator: ", "))"
                        }
                    } label: {
                        Label("Cập nhật tất cả kho chia sẻ", systemImage: "arrow.clockwise")
                            .font(.subheadline)
                    }
                }
            } header: {
                Text("Kho chia sẻ cộng đồng")
            } footer: {
                Text("Hỗ trợ liên kết trực tiếp file .meineoverlay.json (GitHub Raw, Google Drive công khai, WebDAV) hoặc liên kết meine://overlay-repo?url=…")
            }

            // MARK: Personal Edits Over Live Sources
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        MeineChoiceChip(title: "Tất cả (\(personalEntries.count))", isSelected: selectedKindFilter == nil) {
                            selectedKindFilter = nil
                        }
                        ForEach(OverlayPayloadKind.allCases) { kind in
                            let cnt = personalEntries.filter { $0.kind == kind }.count
                            if cnt > 0 {
                                MeineChoiceChip(title: "\(kind.title) (\(cnt))", isSelected: selectedKindFilter == kind) {
                                    selectedKindFilter = kind
                                }
                            }
                        }
                    }
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                .listRowBackground(Color.clear)

                if filteredEntries.isEmpty {
                    Text("Chưa có chỉnh sửa cá nhân nào. Khi bạn thêm/dịch lời bài hát, sửa phụ đề hoặc chỉnh bản dịch trên bất kỳ nguồn nào, bản chỉnh sửa sẽ tự động lưu tại đây.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(filteredEntries) { entry in
                        Button {
                            Task {
                                inspectedText = await PersonalOverlayVault.shared.textPayload(for: entry) ?? ""
                                inspectedEntry = entry
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: entry.kind.symbol)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(accent)
                                    .frame(width: 28, height: 28)
                                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.displayTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text(entry.kind.title)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(accent)
                                        if let creator = entry.creatorName, !creator.isEmpty {
                                            Text("· \(creator)")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Text("· \(ByteCountFormatter.string(fromByteCount: Int64(entry.byteSize), countStyle: .file))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                Task {
                                    await PersonalOverlayVault.shared.deletePersonalEntry(id: entry.id)
                                    await reloadData()
                                }
                            } label: {
                                Label("Xoá", systemImage: "trash")
                            }
                        }
                    }
                }
            } header: {
                Text("Bản chỉnh sửa cá nhân trên kho nguồn")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Kho chỉnh sửa & Chia sẻ")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if selectedSyncProfileID.isEmpty, let first = syncableProfiles.first {
                selectedSyncProfileID = app.activeLinkedStorageID ?? first.id
            }
            await reloadData()
        }
        .sheet(isPresented: $showSubscribeSheet) {
            CompatNavigationStack {
                Form {
                    Section("Thông tin kho chia sẻ") {
                        TextField("Tên kho (tuỳ chọn)", text: $repoNameDraft)
                        TextField("https://.../overlay-pack.meineoverlay.json", text: $repoURLDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                    }
                }
                .navigationTitle("Đăng ký kho chia sẻ")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Huỷ") { showSubscribeSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(subscribingRepo ? "Đang tải…" : "Đăng ký") {
                            Task {
                                subscribingRepo = true
                                defer { subscribingRepo = false }
                                do {
                                    let sub = try await PersonalOverlayVault.shared.subscribeRepo(name: repoNameDraft, indexURL: repoURLDraft)
                                    await reloadData()
                                    statusBanner = "Đã thêm kho \"\(sub.name)\" (\(sub.entryCount) mục)."
                                    showSubscribeSheet = false
                                } catch {
                                    statusBanner = "Lỗi: \(error.localizedDescription)"
                                }
                            }
                        }
                        .disabled(subscribingRepo || repoURLDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .compatPresentationDetents([.medium])
        }
        .sheet(item: $inspectedEntry) { entry in
            CompatNavigationStack {
                ScrollView {
                    Text(inspectedText)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                .navigationTitle(entry.displayTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Đóng") { inspectedEntry = nil }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            Task { await exportAndShareSingle(entry) }
                        } label: {
                            Label("Chia sẻ", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showImportPicker,
            allowedContentTypes: [.json, .plainText],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let data = try Data(contentsOf: url)
                        let imported = try await PersonalOverlayVault.shared.importPackData(data, asPersonal: true)
                        await reloadData()
                        statusBanner = "Đã nhập \(imported.importedCount) mục từ \"\(imported.packName)\"."
                    } catch {
                        statusBanner = "Không nhập được tệp: \(error.localizedDescription)"
                    }
                }
            }
        }
        .sheet(isPresented: $showShareSheet) {
            if let shareFileURL {
                OverlayShareSheet(items: [shareFileURL])
            }
        }
    }

    private func statPill(title: String, value: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.headline.weight(.bold).monospacedDigit())
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func reloadData() async {
        personalEntries = await PersonalOverlayVault.shared.listPersonalEntries()
        subscriptions = await PersonalOverlayVault.shared.listSubscriptions()
    }

    private func runCloudSync() async {
        guard let profile = syncableProfiles.first(where: { $0.id == selectedSyncProfileID }) else { return }
        syncingCloud = true
        defer { syncingCloud = false }
        let secret = LinkedStorageVault.load(for: profile.id)
        do {
            let summary = try await PersonalOverlayVault.shared.syncWithCloud(profile: profile, secret: secret)
            await reloadData()
            statusBanner = "Đã đồng bộ \(profile.name): \(summary.mergedTotal) bản chỉnh sửa (tải về +\(summary.downloadedCount))."
        } catch {
            statusBanner = "Đồng bộ lỗi: \(error.localizedDescription)"
        }
    }

    private func exportAndShareAll() async {
        do {
            let data = try await PersonalOverlayVault.shared.exportPackData(packName: "Meine Personal Overlays")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Meine-Overlays.meineoverlay.json")
            try data.write(to: url, options: .atomic)
            shareFileURL = url
            showShareSheet = true
        } catch {
            statusBanner = "Lỗi xuất kho: \(error.localizedDescription)"
        }
    }

    private func exportAndShareSingle(_ entry: OverlayEntryMeta) async {
        do {
            let data = try await PersonalOverlayVault.shared.exportPackData(packName: entry.displayTitle, entryIDs: [entry.id])
            let safeName = entry.displayTitle.replacingOccurrences(of: "/", with: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).meineoverlay.json")
            try data.write(to: url, options: .atomic)
            shareFileURL = url
            showShareSheet = true
        } catch {
            statusBanner = "Lỗi chia sẻ: \(error.localizedDescription)"
        }
    }
}

private struct OverlayShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
