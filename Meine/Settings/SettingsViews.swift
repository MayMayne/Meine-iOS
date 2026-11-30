import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Global Settings Root (Strictly 4 Items per Section 1.3)

struct SettingsRootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            List {
                Section {
                    settingsRow(
                        symbol: "antenna.radiowaves.left.and.right",
                        title: "Nguồn",
                        detail: "\(app.sources.count) nguồn"
                    ) { SourceManagerView() }

                    settingsRow(
                        symbol: "sparkles",
                        title: "AI & Providers",
                        detail: app.activeAIProviderLabel
                    ) { ManageProvidersView() }

                    settingsRow(
                        symbol: "internaldrive",
                        title: "Bộ nhớ đệm",
                        detail: String(format: "%.1f GB", app.cacheQuotaGB)
                    ) { CacheQuotaView() }

                    settingsRow(
                        symbol: "archivebox",
                        title: "Sao lưu",
                        detail: ".meinebackup"
                    ) { BackupRestoreView() }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(MetallicCanvasBackground())
            .safeAreaInset(edge: .bottom) { NowPlayingMiniBarSlot() }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private func settingsRow<Dest: View>(
        symbol: String,
        title: String,
        detail: String,
        @ViewBuilder dest: () -> Dest
    ) -> some View {
        NavigationLink {
            dest()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .symbolRenderingMode(.hierarchical)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(width: 38, height: 38)
                    .background(app.theme.primaryColor.opacity(0.24), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(app.theme.inkColor)

                Spacer()

                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .lineLimit(1)
            }
            .padding(.vertical, 6)
            .frame(minHeight: 48)
        }
        .accessibilityLabel("\(title), \(detail)")
    }
}

// MARK: - 1. Source Manager (URL, JSON/YAML, QR Scanner, File, Local Folder Bookmark, Face ID & Password)

private enum SourceManagerSheet: String, Identifiable {
    case creator
    case qr
    case folder

    var id: String { rawValue }
}

struct SourceManagerView: View {
    @Environment(AppModel.self) private var app
    @State private var activeSheet: SourceManagerSheet?
    @State private var passwordTarget: SourceID?
    @State private var passwordModeUnlock = false
    @State private var passwordDraft = ""

    var body: some View {
        List {
            Section("Tạo & Nạp nguồn") {
                Button {
                    activeSheet = .creator
                } label: {
                    Label("Tạo nguồn Local (Template) · Hướng dẫn .md · URL/Drive", systemImage: "sparkles.rectangle.stack.badge.plus")
                }
                Button {
                    activeSheet = .qr
                } label: {
                    Label("Quét mã QR nguồn", systemImage: "qrcode.viewfinder")
                }
                Button {
                    activeSheet = .folder
                } label: {
                    Label("Quét nhanh thư mục máy (Security-Scoped Bookmark)", systemImage: "folder.badge.plus")
                }
                Button {
                    Task { await app.refreshSourceETags(force: true) }
                } label: {
                    Label("Kiểm tra cập nhật ETag ngay", systemImage: "arrow.triangle.2.circlepath")
                }
            }

            Section("Danh mục nguồn (\(app.sources.count))") {
                ForEach(app.sources, id: \.id) { source in
                    let isUnlocked = app.unlocked.contains(source.id.rawValue)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(source.name).font(.headline)
                                Text("\(source.id.rawValue) · \(source.catalog.count) mục · v\(source.version)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if source.passwordProtected {
                                Image(systemName: isUnlocked ? "lock.open.fill" : "lock.fill")
                                    .foregroundStyle(isUnlocked ? app.theme.filledAccentColor : .orange)
                                    .accessibilityLabel(isUnlocked ? "Đã mở khóa" : "Đang khóa")
                            }
                        }

                        HStack(spacing: 10) {
                            Button {
                                passwordTarget = source.id
                                passwordModeUnlock = false
                                passwordDraft = ""
                            } label: {
                                Text("Mật khẩu")
                                    .font(.footnote.weight(.medium))
                                    .frame(minHeight: 36)
                            }
                            .buttonStyle(.bordered)

                            if source.passwordProtected {
                                if isUnlocked {
                                    Button {
                                        app.lock(source.id)
                                    } label: {
                                        Text("Khóa lại")
                                            .font(.footnote.weight(.medium))
                                            .frame(minHeight: 36)
                                    }
                                    .buttonStyle(.bordered)
                                } else {
                                    Button {
                                        passwordTarget = source.id
                                        passwordModeUnlock = true
                                        passwordDraft = ""
                                    } label: {
                                        Text("Mở khóa")
                                            .font(.footnote.weight(.medium))
                                            .foregroundStyle(app.theme.filledAccentInkColor)
                                            .frame(minHeight: 44)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(app.theme.filledAccentColor)

                                    if BiometricAuth.isAvailable {
                                        Button {
                                            Task { _ = await app.unlockWithBiometrics(sourceID: source.id) }
                                        } label: {
                                            Image(systemName: BiometricAuth.symbolName)
                                                .frame(minWidth: 44, minHeight: 36)
                                        }
                                        .buttonStyle(.bordered)
                                        .accessibilityLabel("Mở bằng Face ID / Touch ID")
                                    }
                                }
                            }
                            Spacer()
                            Button(role: .destructive) {
                                app.removeSource(source.id)
                            } label: {
                                Image(systemName: "trash")
                                    .frame(minWidth: 44, minHeight: 36)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Xóa nguồn \(source.name)")
                        }
                    }
                    .padding(.vertical, 6)
                    .swipeActions(edge: .trailing) {
                        Button("Xóa", role: .destructive) { app.removeSource(source.id) }
                    }
                }
            }

            if !app.localBookmarks.isEmpty {
                Section("Thư mục cục bộ đã cấp quyền vĩnh viễn") {
                    ForEach(app.localBookmarks) { bm in
                        HStack {
                            Image(systemName: "folder.fill").foregroundStyle(app.theme.filledAccentColor)
                            Text(bm.name).font(.subheadline)
                            Spacer()
                            Text("Bookmark Keychain").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(MetallicCanvasBackground())
        .navigationTitle("Nguồn")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                IconButton(systemName: "plus", tooltip: "Tạo / Nạp nguồn") { activeSheet = .creator }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .creator:
                SourceImportSheet()
            case .qr:
                QRScannerSheet { code in
                    handleQRCode(code)
                }
            case .folder:
                FolderPicker { folderURL in
                    app.importLocalFolder(folderURL)
                }
            }
        }
        .alert(
            passwordModeUnlock ? "Mở khóa nguồn riêng" : "Đặt mật khẩu nguồn",
            isPresented: Binding(
                get: { passwordTarget != nil },
                set: { if !$0 { passwordTarget = nil } }
            )
        ) {
            SecureField("Mật khẩu hoặc mã PIN", text: $passwordDraft)
            Button(passwordModeUnlock ? "Mở khóa" : "Lưu") {
                guard let id = passwordTarget else { return }
                let text = passwordDraft
                passwordTarget = nil
                passwordDraft = ""
                if passwordModeUnlock {
                    let ok = app.unlock(sourceID: id, password: text)
                    if ok { app.showHUD("Đã mở khóa nguồn") }
                    else { app.showError("Sai mật khẩu nguồn.") }
                } else if !text.isEmpty {
                    app.setPassword(text, sourceID: id)
                    app.showHUD("Đã khóa nguồn bằng PBKDF2-SHA256")
                }
            }
            Button("Hủy", role: .cancel) {
                passwordTarget = nil
                passwordDraft = ""
            }
        }
    }

    private func handleQRCode(_ code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"), let url = URL(string: trimmed) {
            Task {
                if let (data, _) = try? await URLSession.shared.data(from: url),
                   let text = String(data: data, encoding: .utf8),
                   let manifest = try? SourceImporter.decode(text) {
                    app.importManifest(manifest)
                } else {
                    app.showError("Không tải được nguồn từ mã QR.")
                }
            }
            return
        }
        if let manifest = try? SourceImporter.importQRPayload(trimmed) {
            app.importManifest(manifest)
        } else {
            app.showError("Mã QR không phải định dạng nguồn Meine.")
        }
    }
}

// Legacy SourceImportSheet moved and upgraded to 2-pillar SourceCreatorViews.swift (Local Templates + .md Guide + Quick Import).

// MARK: - 2. LRU Storage Quota & Background Batch Translate Switch

struct CacheQuotaView: View {
    @Environment(AppModel.self) private var app
    @State private var usedBytes: Int = 0

    var body: some View {
        @Bindable var app = app
        Form {
            Section("Hạn mức bộ nhớ đệm đĩa (LRU Storage Quota)") {
                Stepper(value: $app.cacheQuotaGB, in: 0.5...32, step: 0.5) {
                    Text("Hạn mức: \(app.cacheQuotaGB, specifier: "%.1f") GB")
                }
                .onChange(of: app.cacheQuotaGB) { _, val in
                    app.persistSoon()
                    Task { await LRUDiskCache.shared.setQuota(gigabytes: val) }
                }

                HStack {
                    Text("Đang sử dụng")
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(usedBytes), countStyle: .file))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Button("Dọn sạch bộ nhớ đệm", role: .destructive) {
                    Task {
                        await LRUDiskCache.shared.clearAll()
                        await AudioStreamCache.shared.clearAll()
                        await AudioMetadataHarvester.shared.clearAll()
                        app.clearHarvestedArtworkReferences()
                        usedBytes = await totalCacheUsageBytes()
                        app.showHUD("Đã giải phóng bộ nhớ đệm")
                    }
                }
            }

            Section("Dịch hàng loạt chạy ngầm (BGProcessingTaskRequest)") {
                Toggle("Cho phép dịch hàng loạt chạy ngầm", isOn: $app.allowBackgroundTranslate)
                    .tint(app.theme.filledAccentColor)
                    .onChange(of: app.allowBackgroundTranslate) { _, on in
                        app.persistSoon()
                        BackgroundTranslateScheduler.syncPolicy(enabled: on)
                        app.showHUD(on ? "Đã bật dịch hàng loạt chạy ngầm" : "Đã tắt dịch chạy ngầm")
                    }
                Text("Khi BẬT: đăng ký BGProcessingTaskRequest để hàng đợi dịch tiếp tục chạy khi khóa màn hình hoặc có Wi-Fi. Khi TẮT: chỉ dịch ở tiền cảnh và tự tạm dừng khi thoát app.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Bộ nhớ đệm")
        .task {
            usedBytes = await totalCacheUsageBytes()
        }
    }

    private func totalCacheUsageBytes() async -> Int {
        let lru = await LRUDiskCache.shared.usageBytes()
        let audio = await AudioStreamCache.shared.usageBytes()
        let artwork = await AudioMetadataHarvester.shared.usageBytes()
        return lru + audio + artwork
    }
}

// MARK: - 4. Encrypted .meinebackup Export & Restore (Native SwiftUI Dialog)

private enum BackupSheet: Identifiable {
    case share(URL)
    case importFile

    var id: String {
        switch self {
        case .share(let u): return "share-\(u.lastPathComponent)"
        case .importFile: return "importFile"
        }
    }
}

struct BackupRestoreView: View {
    @Environment(AppModel.self) private var app
    @State private var pin = ""
    @State private var activeSheet: BackupSheet?
    @State private var incomingData: Data?
    @State private var showRestoreChoice = false

    var body: some View {
        Form {
            Section("Mã hóa AES-GCM-256 (.meinebackup)") {
                SecureField("PIN sao lưu (tối thiểu 4 ký tự)", text: $pin)
                Toggle("Kèm khóa API trong bản sao lưu", isOn: Bindable(app).includeSecretsInBackup)
                    .tint(app.theme.filledAccentColor)
            }

            Section {
                Button {
                    exportNow()
                } label: {
                    Label("Xuất hồ sơ .meinebackup", systemImage: "square.and.arrow.up")
                }

                Button {
                    activeSheet = .importFile
                } label: {
                    Label("Khôi phục từ tệp .meinebackup", systemImage: "square.and.arrow.down")
                }
            }

            Section {
                Text("Gói .meinebackup lưu toàn bộ Nguồn, Tiến trình đọc/xem, Thư viện riêng, Danh sách/Album, Bảng xưng hô AI, Bảng phát âm và Giao diện HSB.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(MetallicCanvasBackground())
        .navigationTitle("Sao lưu")
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .share(let url):
                ShareSheet(items: [url])
            case .importFile:
                DocumentPicker(contentTypes: [.data, .item]) { url in
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        incomingData = data
                        showRestoreChoice = true
                    } else {
                        app.showError("Không đọc được tệp sao lưu .meinebackup.")
                    }
                }
            }
        }
        .confirmationDialog("Khôi phục hồ sơ Meine", isPresented: $showRestoreChoice, titleVisibility: .visible) {
            Button("Gộp vào dữ liệu hiện tại") {
                if let data = incomingData { restore(data, merge: true) }
            }
            Button("Thay thế toàn bộ dữ liệu", role: .destructive) {
                if let data = incomingData { restore(data, merge: false) }
            }
            Button("Hủy", role: .cancel) { incomingData = nil }
        } message: {
            Text("Hãy đảm bảo bạn đã nhập đúng mã PIN sao lưu ở phía trên trước khi chọn.")
        }
    }

    private func exportNow() {
        guard pin.count >= 4 else {
            app.showError("Mã PIN sao lưu cần tối thiểu 4 ký tự.")
            return
        }
        do {
            let data = try app.makeBackup(pin: pin)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Meine-v2-\(Int(Date().timeIntervalSince1970)).meinebackup")
            try data.write(to: url)
            activeSheet = .share(url)
        } catch {
            app.showError("Không xuất được bản sao lưu .meinebackup.")
        }
    }

    private func restore(_ data: Data, merge: Bool) {
        guard pin.count >= 4 else {
            app.showError("Nhập mã PIN trước khi khôi phục.")
            return
        }
        do {
            try app.restoreBackup(data, pin: pin, merge: merge)
            app.showHUD("Đã khôi phục toàn bộ hồ sơ")
        } catch {
            app.showError("Mã PIN sai hoặc tệp .meinebackup bị hỏng.")
        }
    }
}
