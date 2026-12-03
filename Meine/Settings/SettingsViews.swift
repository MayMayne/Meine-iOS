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
                        title: "AI & Giọng nói",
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
                        detail: "Xuất & Khôi phục"
                    ) { BackupRestoreView() }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .onScrollPhaseChange { _, phase in
                ScrollMotionGate.shared.isScrolling = phase.isScrolling
            }
            .onDisappear {
                ScrollMotionGate.shared.isScrolling = false
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.large)
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private func settingsRow<Dest: View>(
        symbol: String,
        title: String,
        detail: String,
        @ViewBuilder dest: () -> Dest
    ) -> some View {
        let iconShape = app.theme.controlShape()
        return NavigationLink {
            dest()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .symbolRenderingMode(.hierarchical)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(width: 38, height: 38)
                    .background(app.theme.chipUnselectedFill, in: iconShape)
                    .overlay(iconShape.strokeBorder(app.theme.chipBorderColor, lineWidth: app.theme.uiTemplate.borderWidth))

                Text(title)
                    .font(.system(.body, design: app.theme.uiTemplate.labelFontDesign).weight(.medium))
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

private enum SourceManagerSheet: Identifiable {
    case creator
    case qr
    case keiyoushiBrowser(MihonRepoIndex)

    var id: String {
        switch self {
        case .creator: return "creator"
        case .qr: return "qr"
        case .keiyoushiBrowser(let repo): return "keiyoushi:\(repo.repoURL)"
        }
    }
}

struct SourceManagerView: View {
    @Environment(AppModel.self) private var app
    @State private var activeSheet: SourceManagerSheet?
    @State private var passwordTarget: SourceID?
    @State private var passwordModeUnlock = false
    @State private var passwordDraft = ""
    @State private var zipProgress: ZIPExtractionProgress? = nil

    var body: some View {
        List {
            if let progress = zipProgress {
                Section("Đang giải nén thư mục ZIP") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("\(progress.completedFiles)/\(max(1, progress.totalFiles)) tệp")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text("\(Int(progress.fraction * 100))%")
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                        ProgressView(value: progress.fraction)
                            .tint(app.theme.filledAccentColor)
                        if !progress.currentFileName.isEmpty {
                            Text(progress.currentFileName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("Thêm nguồn") {
                Button {
                    activeSheet = .creator
                } label: {
                    Label("Tạo hoặc nạp nguồn", systemImage: "sparkles.rectangle.stack.badge.plus")
                }
                Button {
                    activeSheet = .qr
                } label: {
                    Label("Quét mã QR", systemImage: "qrcode.viewfinder")
                }
                Button {
                    activeSheet = nil
                    app.isPresentingSystemPicker = true
                    UIKitFolderPickerPresenter.shared.presentFolderPicker(
                        onPick: { picked in
                            app.isPresentingSystemPicker = false
                            app.importLocalFolder(
                                picked.url,
                                preAccessed: picked.accessed,
                                preBookmarkData: picked.bookmarkData
                            )
                        },
                        onCancel: {
                            app.isPresentingSystemPicker = false
                        }
                    )
                } label: {
                    Label("Thêm thư mục từ máy", systemImage: "folder.badge.plus")
                }
                Button {
                    activeSheet = nil
                    app.isPresentingSystemPicker = true
                    UIKitFolderPickerPresenter.shared.presentZIPPicker(
                        onPick: { zipURL in
                            app.isPresentingSystemPicker = false
                            zipProgress = nil
                            app.importZIPFolderSource(
                                zipURL: zipURL,
                                deleteSourceZIPAfterExtract: true,
                                onProgress: { prog in zipProgress = prog },
                                completion: { _, _ in zipProgress = nil }
                            )
                        },
                        onCancel: {
                            app.isPresentingSystemPicker = false
                        }
                    )
                } label: {
                    Label("Nhập thư mục nén (.ZIP)", systemImage: "doc.zipper")
                }
                .disabled(zipProgress != nil)
                Button {
                    Task { await app.refreshSourceETags(force: true) }
                } label: {
                    Label("Cập nhật tất cả nguồn", systemImage: "arrow.triangle.2.circlepath")
                }
            }

            Section("Nguồn của bạn (\(app.sources.count))") {
                ForEach(app.sources, id: \.id) { source in
                    let isUnlocked = app.unlocked.contains(source.id.rawValue)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(source.name)
                                    .font(.headline)
                                    .lineLimit(1)
                                Text("\(source.catalog.count) mục")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if source.passwordProtected {
                                Image(systemName: isUnlocked ? "lock.open.fill" : "lock.fill")
                                    .foregroundStyle(isUnlocked ? app.theme.filledAccentColor : app.theme.warningColor)
                                    .accessibilityLabel(isUnlocked ? "Đã mở khóa" : "Đang khóa")
                            }
                        }

                        HStack(spacing: 10) {
                            if source.passwordProtected {
                                if isUnlocked {
                                    Button {
                                        app.lock(source.id)
                                    } label: {
                                        Label("Khóa lại", systemImage: "lock.fill")
                                    }
                                    .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                                } else {
                                    Button("Mở khóa") {
                                        passwordTarget = source.id
                                        passwordModeUnlock = true
                                        passwordDraft = ""
                                    }
                                    .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))

                                    if BiometricAuth.isAvailable {
                                        Button {
                                            Task { _ = await app.unlockWithBiometrics(sourceID: source.id) }
                                        } label: {
                                            Image(systemName: BiometricAuth.symbolName)
                                        }
                                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                                        .accessibilityLabel("Mở bằng Face ID")
                                    }
                                }
                            } else {
                                Button {
                                    passwordTarget = source.id
                                    passwordModeUnlock = false
                                    passwordDraft = ""
                                } label: {
                                    Label("Đặt mật khẩu", systemImage: "key")
                                }
                                .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                            }

                            Spacer()

                            Menu {
                                Button {
                                    passwordTarget = source.id
                                    passwordModeUnlock = false
                                    passwordDraft = ""
                                } label: {
                                    Label(source.passwordProtected ? "Đổi mật khẩu" : "Đặt mật khẩu", systemImage: "key")
                                }
                                Button(role: .destructive) {
                                    app.removeSource(source.id)
                                } label: {
                                    Label("Xóa nguồn", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                                    .font(.title3)
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Tùy chọn nguồn \(source.name)")
                        }
                    }
                    .padding(.vertical, 6)
                    .swipeActions(edge: .trailing) {
                        Button("Xóa", role: .destructive) { app.removeSource(source.id) }
                    }
                }
            }

            if !app.localBookmarks.isEmpty {
                Section("Thư mục cục bộ") {
                    ForEach(app.localBookmarks) { bm in
                        HStack(spacing: 10) {
                            Image(systemName: bm.relativeDocumentsSubpath != nil ? "iphone.gen3" : "folder.fill")
                                .foregroundStyle(app.theme.filledAccentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bm.name)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                if let sub = bm.relativeDocumentsSubpath {
                                    Text("Tệp › Trên iPhone › Meine › \(sub)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            if let sidRaw = bm.sourceIDRaw {
                                Button {
                                    HapticTap.light()
                                    Task { _ = await app.rescanLocalSource(SourceID(rawValue: sidRaw)) }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Quét lại \(bm.name)")
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Xóa", role: .destructive) {
                                app.deleteLocalBookmark(bm.id)
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(MetallicCanvasBackground(animated: false))
        .navigationTitle("Nguồn")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                IconButton(systemName: "plus", tooltip: "Thêm nguồn") { activeSheet = .creator }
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
            case .keiyoushiBrowser(let repo):
                KeiyoushiRepoBrowserSheet(repo: repo) { manifest, shouldClose in
                    app.importManifest(manifest)
                    if shouldClose { activeSheet = nil }
                }
            }
        }
        .alert(
            passwordModeUnlock ? "Mở khóa nguồn" : "Đặt mật khẩu",
            isPresented: Binding(
                get: { passwordTarget != nil },
                set: { if !$0 { passwordTarget = nil } }
            )
        ) {
            SecureField("Mật khẩu hoặc PIN", text: $passwordDraft)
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
                    app.showHUD("Đã khóa nguồn")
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
        if let unsupported = CloudDriveDetector.unsupportedHostReason(for: trimmed) {
            app.showError(unsupported)
            return
        }
        if MihonRepoParser.isMihonRepoURL(trimmed) {
            Task {
                if let repo = try? await MihonRepoParser.fetchAndParse(from: trimmed) {
                    activeSheet = .keiyoushiBrowser(repo)
                } else {
                    app.showError("Không đọc được kho Keiyoushi/Mihon từ mã QR.")
                }
            }
            return
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"), let url = URL(string: trimmed) {
            if let detected = CloudDriveDetector.detect(trimmed) {
                let manifest = CloudDriveDetector.makeManifest(detection: detected, customName: nil)
                app.importManifest(manifest)
                return
            }
            Task {
                if let (data, _) = try? await MeineNetwork.apiSession.data(from: url) {
                    if let repo = MihonRepoParser.parse(data: data, repoURL: url.absoluteString), !repo.extensions.isEmpty {
                        activeSheet = .keiyoushiBrowser(repo)
                        return
                    }
                    if let manifest = try? SourceImporter.decode(data: data) {
                        app.importManifest(manifest)
                        return
                    }
                    if let stremio = StremioAddonEngine.parseManifestIfStremio(data: data, manifestURL: url) {
                        app.importManifest(stremio)
                        return
                    }
                }
                if let probed = await CloudDriveDetector.probeUnknownURL(trimmed) {
                    let manifest = CloudDriveDetector.makeManifest(detection: probed, customName: nil)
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
            app.showError("Mã QR không đúng định dạng nguồn Meine.")
        }
    }
}

// MARK: - 2. Storage Quota & Background Translate

struct CacheQuotaView: View {
    @Environment(AppModel.self) private var app
    @State private var usedBytes: Int = 0

    var body: some View {
        @Bindable var app = app
        Form {
            Section("Bộ nhớ đệm") {
                Stepper(value: $app.cacheQuotaGB, in: 0.5...32, step: 0.5) {
                    Text("Giới hạn: \(app.cacheQuotaGB, specifier: "%.1f") GB")
                }
                .onChange(of: app.cacheQuotaGB) { _, val in
                    app.persistSoon()
                    Task { await LRUDiskCache.shared.setQuota(gigabytes: val) }
                }

                HStack {
                    Text("Đang dùng")
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(usedBytes), countStyle: .file))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Button("Dọn bộ nhớ đệm", role: .destructive) {
                    Task {
                        await LRUDiskCache.shared.clearAll()
                        await AudioStreamCache.shared.clearAll()
                        await AudioMetadataHarvester.shared.clearAll()
                        app.clearHarvestedArtworkReferences()
                        usedBytes = await totalCacheUsageBytes()
                        app.showHUD("Đã dọn bộ nhớ đệm")
                    }
                }
            }

            Section("Dịch chạy ngầm") {
                Toggle("Tiếp tục dịch khi tắt màn hình", isOn: $app.allowBackgroundTranslate)
                    .tint(app.theme.filledAccentColor)
                    .onChange(of: app.allowBackgroundTranslate) { _, on in
                        app.persistSoon()
                        BackgroundTranslateScheduler.syncPolicy(enabled: on)
                        app.showHUD(on ? "Đã bật dịch chạy ngầm" : "Đã tắt dịch chạy ngầm")
                    }
            }
        }
        .scrollContentBackground(.hidden)
        .background(MetallicCanvasBackground(animated: false))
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

// MARK: - 4. Encrypted .meinebackup Export & Restore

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
            Section("Bảo vệ bản sao lưu") {
                SecureField("Mã PIN (tối thiểu 4 ký tự)", text: $pin)
                Toggle("Kèm khóa API", isOn: Bindable(app).includeSecretsInBackup)
                    .tint(app.theme.filledAccentColor)
            }

            Section {
                Button {
                    exportNow()
                } label: {
                    Label("Xuất bản sao lưu", systemImage: "square.and.arrow.up")
                }

                Button {
                    activeSheet = .importFile
                } label: {
                    Label("Khôi phục từ tệp", systemImage: "square.and.arrow.down")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(MetallicCanvasBackground(animated: false))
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
