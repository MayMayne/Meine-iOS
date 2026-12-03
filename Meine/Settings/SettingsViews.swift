import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Global Settings Root (Strictly 4 Items per Section 1.3)

enum SettingsRoute: Hashable {
    case sources
    case ai
    case cache
    case backup
    case linkedStorage
}

struct SettingsRootView: View {
    @Environment(AppModel.self) private var app
    @State private var settingsPath: [SettingsRoute] = []

    var body: some View {
        NavigationStack(path: $settingsPath) {
            List {
                Section {
                    settingsRow(
                        route: .sources,
                        symbol: "antenna.radiowaves.left.and.right",
                        title: "Nguồn",
                        detail: "\(app.sources.count) nguồn"
                    )

                    settingsRow(
                        route: .ai,
                        symbol: "sparkles",
                        title: "AI & Giọng nói",
                        detail: app.activeAIProviderLabel
                    )

                    settingsRow(
                        route: .cache,
                        symbol: "internaldrive",
                        title: "Bộ nhớ đệm",
                        detail: app.activeLinkedStorageProfile.map { "Kho: \($0.name)" }
                            ?? String(format: "%.1f GB", app.cacheQuotaGB)
                    )

                    settingsRow(
                        route: .backup,
                        symbol: "archivebox",
                        title: "Sao lưu",
                        detail: "Xuất & Khôi phục"
                    )
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .contentMargins(.bottom, 92, for: .scrollContent)
            .trackTabBarScroll()
            .onScrollPhaseChange { _, phase in
                ScrollMotionGate.shared.isScrolling = phase.isScrolling
            }
            .onDisappear {
                ScrollMotionGate.shared.isScrolling = false
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .sources:
                    SourceManagerView()
                case .ai:
                    ManageProvidersView()
                        .hidesMeineTabBar()
                case .cache:
                    CacheQuotaView()
                case .backup:
                    BackupRestoreView()
                case .linkedStorage:
                    LinkedStorageSettingsView()
                }
            }
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private func settingsRow(
        route: SettingsRoute,
        symbol: String,
        title: String,
        detail: String
    ) -> some View {
        let iconShape = app.theme.controlShape()
        return NavigationLink(value: route) {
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
    @State private var scanningDocs = false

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
                    scanningDocs = true
                    Task {
                        _ = await app.syncDocumentsLibrarySources(force: true)
                        scanningDocs = false
                    }
                } label: {
                    HStack {
                        Label("Quét lại Thư viện Meine (Tệp › Meine)", systemImage: "folder.badge.gearshape")
                        Spacer()
                        if scanningDocs {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                .disabled(scanningDocs)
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

                            if let bm = app.localBookmarks.first(where: { $0.sourceIDRaw == source.id.rawValue }) {
                                Button {
                                    Task { _ = await app.rescanLocalSource(source.id) }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                                .accessibilityLabel("Quét lại thư mục \(bm.name)")
                            }

                            Button(role: .destructive) {
                                app.removeSource(source.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(MeineButtonStyle(.destructive, fullWidth: false, compact: true))
                            .accessibilityLabel("Xóa nguồn \(source.name)")
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if !app.localBookmarks.isEmpty {
                Section("Thư mục cục bộ đã liên kết (\(app.localBookmarks.count))") {
                    ForEach(app.localBookmarks) { bm in
                        HStack(spacing: 12) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(app.theme.filledAccentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bm.name)
                                    .font(.subheadline.weight(.medium))
                                if let sub = bm.relativeDocumentsSubpath, !sub.isEmpty {
                                    Text("Tệp › Meine › \(sub)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let sid = bm.sourceIDRaw {
                                Button {
                                    Task { _ = await app.rescanLocalSource(SourceID(rawValue: sid)) }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(app.theme.filledAccentColor)
                            }
                            Button(role: .destructive) {
                                app.deleteLocalBookmark(bm.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(MetallicCanvasBackground(animated: false))
        .navigationTitle("Nguồn")
        .hidesMeineTabBar()
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .creator:
                SourceImportSheet()
            case .qr:
                QRScannerSheet { code in
                    activeSheet = nil
                    handleQRCode(code)
                }
            case .keiyoushiBrowser(let repo):
                KeiyoushiRepoBrowserSheet(repo: repo) { manifest, closeAll in
                    app.importManifest(manifest)
                    if closeAll { activeSheet = nil }
                }
            }
        }
        .alert(
            passwordModeUnlock ? "Mở khóa nguồn" : "Đặt mật khẩu nguồn",
            isPresented: Binding(
                get: { passwordTarget != nil },
                set: { if !$0 { passwordTarget = nil } }
            )
        ) {
            SecureField("Nhập mật khẩu", text: $passwordDraft)
            Button(passwordModeUnlock ? "Mở khóa" : "Lưu mật khẩu") {
                if let target = passwordTarget {
                    if passwordModeUnlock {
                        if !app.unlock(sourceID: target, password: passwordDraft) {
                            app.showError("Mật khẩu không đúng.")
                        } else {
                            app.showHUD("Đã mở khóa nguồn")
                        }
                    } else if !passwordDraft.isEmpty {
                        app.setPassword(passwordDraft, sourceID: target)
                        app.showHUD("Đã khóa nguồn bằng mật khẩu")
                    }
                }
                passwordTarget = nil
                passwordDraft = ""
            }
            Button("Hủy", role: .cancel) {
                passwordTarget = nil
                passwordDraft = ""
            }
        }
    }

    private func handleQRCode(_ code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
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
        } else if app.importPublicPlaylistPayload(trimmed) {
            app.showHUD("Đã nhập danh sách phát từ mã QR")
        } else {
            app.showError("Mã QR không đúng định dạng nguồn Meine.")
        }
    }
}

// MARK: - 2. Storage Quota, Linked Download Storage Vault & Background Translate

struct CacheQuotaView: View {
    @Environment(AppModel.self) private var app
    @State private var usedBytes: Int = 0

    var body: some View {
        @Bindable var app = app
        Form {
            Section("Kho lưu trữ tải về (Liên kết)") {
                NavigationLink(value: SettingsRoute.linkedStorage) {
                    HStack(spacing: 12) {
                        Image(systemName: app.activeLinkedStorageProfile?.kind.symbol ?? "externaldrive.badge.plus")
                            .font(.title3)
                            .foregroundStyle(app.theme.filledAccentColor)
                            .frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.activeLinkedStorageProfile?.name ?? "Liên kết kho lưu trữ")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            Text(
                                app.activeLinkedStorageProfile.map {
                                    "\($0.kind.shortTitle) · \($0.policy == .linkedOnly ? "Chỉ lưu trên kho" : "Lưu kép")"
                                } ?? "WebDAV, Nextcloud, Alist, S3/R2 hoặc Tệp iPhone"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                }
            }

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
                        await MangaBubbleTranslationEngine.shared.clearAllCache()
                        await WorkDetailCache.shared.clearAll()
                        await MangaChapterPageCache.shared.clearAll()
                        await Task.detached(priority: .utility) {
                            ThumbnailDiskCache.clearAll()
                            MangaPageDiskCache.clearAll()
                        }.value
                        CoverImagePipeline.clearMemory()
                        URLCache.shared.removeAllCachedResponses()
                        app.clearHarvestedArtworkReferences()
                        usedBytes = await totalCacheUsageBytes()
                        app.showHUD("Đã dọn sạch toàn bộ bộ nhớ đệm")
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
        .hidesMeineTabBar()
        .task {
            usedBytes = await totalCacheUsageBytes()
        }
    }

    private func totalCacheUsageBytes() async -> Int {
        let lru = await LRUDiskCache.shared.usageBytes()
        let audio = await AudioStreamCache.shared.usageBytes()
        let artwork = await AudioMetadataHarvester.shared.usageBytes()
        let mangaTrans = await MangaBubbleTranslationEngine.shared.usageBytes()
        let diskMisc = await Task.detached(priority: .utility) {
            ThumbnailDiskCache.usageBytes() + MangaPageDiskCache.usageBytes()
        }.value
        let urlCache = URLCache.shared.currentDiskUsage
        return lru + audio + artwork + mangaTrans + diskMisc + urlCache
    }
}

// MARK: - 3. Linked Download Storage Vault Settings View

struct LinkedStorageSettingsView: View {
    @Environment(AppModel.self) private var app

    @State private var showAddForm = false
    @State private var draftKind: LinkedStorageTargetKind = .webdav
    @State private var draftName: String = ""
    @State private var draftPolicy: LinkedStoragePolicy = .mirror
    @State private var draftEndpoint: String = ""
    @State private var draftBasePath: String = "/MeineDownloads"
    @State private var draftBucket: String = ""
    @State private var draftRegion: String = "auto"
    @State private var draftUsername: String = ""
    @State private var draftPassword: String = ""
    @State private var draftToken: String = ""
    @State private var draftAccessKey: String = ""
    @State private var draftSecretKey: String = ""
    @State private var draftBookmarkBase64: String? = nil
    @State private var draftBookmarkLabel: String? = nil
    @State private var draftAutoUpload: Bool = true
    @State private var testing = false
    @State private var testFeedback: (ok: Bool, message: String)? = nil

    var body: some View {
        Form {
            Section {
                Text("Liên kết kho lưu trữ cá nhân để tự động đồng bộ phim, nhạc, truyện tranh (.cbz) và truyện chữ bạn tải từ nguồn về kho riêng. Mật khẩu & khóa API được mã hóa tuyệt đối trong iOS Keychain.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !app.linkedStorageProfiles.isEmpty {
                Section("Kho đang liên kết (\(app.linkedStorageProfiles.count))") {
                    ForEach(app.linkedStorageProfiles) { profile in
                        let isActive = app.activeLinkedStorageID == profile.id
                        HStack(spacing: 12) {
                            Image(systemName: profile.kind.symbol)
                                .font(.title3)
                                .foregroundStyle(isActive ? app.theme.filledAccentColor : .secondary)
                                .frame(width: 28)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(profile.name)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    if isActive {
                                        Text("Mặc định")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(app.theme.filledAccentColor)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                                    }
                                }
                                Text(profile.summarySubtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Text(profile.policy.title)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                HapticTap.selection()
                                app.setActiveLinkedStorage(isActive ? nil : profile.id)
                                app.showHUD(isActive ? "Đã tắt đồng bộ kho mặc định" : "Đã đặt \(profile.name) làm kho tải về")
                            } label: {
                                Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isActive ? app.theme.filledAccentColor : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Xoá", role: .destructive) {
                                app.removeLinkedStorageProfile(profile.id)
                                app.showHUD("Đã gỡ kho \(profile.name)")
                            }
                        }
                    }
                }
            }

            Section {
                Button {
                    HapticTap.light()
                    resetDraft()
                    showAddForm.toggle()
                } label: {
                    Label(
                        showAddForm ? "Thu gọn biểu mẫu thêm kho" : "Thêm kho lưu trữ mới",
                        systemImage: showAddForm ? "chevron.up.circle" : "plus.circle.fill"
                    )
                }
            }

            if showAddForm {
                Section("Loại kho lưu trữ") {
                    Picker("Giao thức", selection: $draftKind) {
                        ForEach(LinkedStorageTargetKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    TextField("Tên gợi nhớ (VD: NAS Nhà, R2 Backup)", text: $draftName)
                    Picker("Chính sách lưu", selection: $draftPolicy) {
                        ForEach(LinkedStoragePolicy.allCases) { pol in
                            Text(pol.title).tag(pol)
                        }
                    }
                    Text(draftPolicy.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Toggle("Tự động đẩy lên kho sau khi tải", isOn: $draftAutoUpload)
                        .tint(app.theme.filledAccentColor)
                }

                Section("Cấu hình kết nối") {
                    switch draftKind {
                    case .localDocuments:
                        TextField("Thư mục con trong Documents (mặc định: MeineDownloads)", text: $draftBasePath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    case .localBookmark:
                        Button {
                            app.isPresentingSystemPicker = true
                            UIKitFolderPickerPresenter.shared.presentFolderPicker(
                                onPick: { picked in
                                    app.isPresentingSystemPicker = false
                                    defer {
                                        if picked.accessed {
                                            picked.url.stopAccessingSecurityScopedResource()
                                        }
                                    }
                                    if let bm = picked.bookmarkData ?? (try? picked.url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)) {
                                        draftBookmarkBase64 = bm.base64EncodedString()
                                        draftBookmarkLabel = picked.url.lastPathComponent
                                        if draftName.isEmpty { draftName = picked.url.lastPathComponent }
                                    } else {
                                        testFeedback = (false, "Không lấy được quyền lưu thư mục này.")
                                    }
                                },
                                onCancel: {
                                    app.isPresentingSystemPicker = false
                                }
                            )
                        } label: {
                            Label(
                                draftBookmarkLabel.map { "Đã chọn: \($0)" } ?? "Chọn thư mục trong Tệp / iCloud / USB",
                                systemImage: "folder.badge.plus"
                            )
                        }
                    case .webdav, .nextcloud:
                        TextField("URL máy chủ (VD: https://nas.domain/dav)", text: $draftEndpoint)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Thư mục đích (VD: /MeineDownloads)", text: $draftBasePath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Tên đăng nhập", text: $draftUsername)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Mật khẩu ứng dụng", text: $draftPassword)
                        SecureField("Hoặc Bearer Token (tuỳ chọn)", text: $draftToken)
                    case .alist:
                        TextField("URL Alist / OpenList (VD: https://drive.example.com)", text: $draftEndpoint)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Thư mục đích trên Alist (VD: /MeineDownloads)", text: $draftBasePath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Alist Token (hoặc điền tài khoản bên dưới)", text: $draftToken)
                        TextField("Tài khoản Alist", text: $draftUsername)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Mật khẩu Alist", text: $draftPassword)
                    case .s3:
                        TextField("Endpoint (VD: https://<id>.r2.cloudflarestorage.com)", text: $draftEndpoint)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Tên Bucket", text: $draftBucket)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Region (mặc định: auto / us-east-1)", text: $draftRegion)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Tiền tố thư mục (VD: /MeineDownloads)", text: $draftBasePath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Access Key ID", text: $draftAccessKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Secret Access Key", text: $draftSecretKey)
                    }

                    if let feedback = testFeedback {
                        HStack(spacing: 8) {
                            Image(systemName: feedback.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(feedback.ok ? .green : .orange)
                            Text(feedback.message)
                                .font(.caption)
                                .foregroundStyle(feedback.ok ? .green : .orange)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            testDraftConnection()
                        } label: {
                            HStack(spacing: 6) {
                                if testing { ProgressView().controlSize(.small) }
                                Text("Kiểm tra ghi")
                            }
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                        .disabled(testing)

                        Button {
                            saveDraftProfile()
                        } label: {
                            Text("Lưu & Kích hoạt")
                        }
                        .buttonStyle(MeineButtonStyle(.primary, compact: true))
                        .disabled(testing)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(MetallicCanvasBackground(animated: false))
        .navigationTitle("Kho lưu trữ liên kết")
        .hidesMeineTabBar()
    }

    private func buildDraft() -> (LinkedStorageProfile, LinkedStorageSecret) {
        let cleanName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = LinkedStorageProfile(
            name: cleanName.isEmpty ? draftKind.shortTitle : cleanName,
            kind: draftKind,
            policy: draftPolicy,
            endpointURL: draftKind.requiresEndpoint ? draftEndpoint.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            remoteBasePath: draftBasePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "/MeineDownloads" : draftBasePath,
            bucket: draftKind == .s3 ? draftBucket.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            region: draftKind == .s3 ? (draftRegion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "auto" : draftRegion) : nil,
            relativeDocumentsSubpath: draftKind == .localDocuments ? draftBasePath.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) : nil,
            bookmarkBase64: draftKind == .localBookmark ? draftBookmarkBase64 : nil,
            autoUploadOnDownload: draftAutoUpload
        )
        let secret = LinkedStorageSecret(
            username: draftUsername.isEmpty ? nil : draftUsername,
            password: draftPassword.isEmpty ? nil : draftPassword,
            token: draftToken.isEmpty ? nil : draftToken,
            accessKeyID: draftAccessKey.isEmpty ? nil : draftAccessKey,
            secretAccessKey: draftSecretKey.isEmpty ? nil : draftSecretKey
        )
        return (profile, secret)
    }

    private func testDraftConnection() {
        let (profile, secret) = buildDraft()
        testing = true
        testFeedback = nil
        Task {
            do {
                let msg = try await LinkedStorageExporter.shared.testConnection(profile: profile, secret: secret)
                testing = false
                testFeedback = (true, msg)
            } catch {
                testing = false
                testFeedback = (false, error.localizedDescription)
            }
        }
    }

    private func saveDraftProfile() {
        let (profile, secret) = buildDraft()
        if profile.kind.requiresEndpoint, (profile.endpointURL ?? "").isEmpty {
            testFeedback = (false, "Vui lòng nhập URL máy chủ kho lưu trữ.")
            return
        }
        if profile.kind == .localBookmark, profile.bookmarkBase64 == nil {
            testFeedback = (false, "Vui lòng chọn một thư mục trong Tệp trước khi lưu.")
            return
        }
        if profile.kind == .s3 {
            if (profile.bucket ?? "").isEmpty {
                testFeedback = (false, "Vui lòng nhập tên Bucket S3/R2.")
                return
            }
            if (secret.accessKeyID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (secret.secretAccessKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                testFeedback = (false, "Vui lòng nhập Access Key ID và Secret Access Key.")
                return
            }
        }
        app.saveLinkedStorageProfile(profile, secret: secret, activate: true)
        app.showHUD("Đã liên kết kho \(profile.name)")
        showAddForm = false
        resetDraft()
    }

    private func resetDraft() {
        draftName = ""
        draftEndpoint = ""
        draftBasePath = "/MeineDownloads"
        draftBucket = ""
        draftRegion = "auto"
        draftUsername = ""
        draftPassword = ""
        draftToken = ""
        draftAccessKey = ""
        draftSecretKey = ""
        draftBookmarkBase64 = nil
        draftBookmarkLabel = nil
        draftAutoUpload = true
        testFeedback = nil
    }
}

// MARK: - 4. Encrypted .meinebackup Export & Restore (MEINE2 AES-256-GCM + AAD + PBKDF2 600k)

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
    @State private var lastExportedURL: URL?
    @State private var incomingData: Data?
    @State private var showRestoreChoice = false

    var body: some View {
        Form {
            Section {
                SecureField("Mã PIN bảo vệ (tối thiểu 6 ký tự khi xuất)", text: $pin)
                Toggle("Kèm khóa API & thông tin đăng nhập kho", isOn: Bindable(app).includeSecretsInBackup)
                    .tint(app.theme.filledAccentColor)
            } header: {
                Text("Bảo vệ bản sao lưu (AES-256-GCM · 600k vòng)")
            } footer: {
                Text("Kho riêng tư chỉ được đóng gói vào bản sao lưu khi bạn đã mở khóa Kho riêng trước đó.")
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
        .hidesMeineTabBar()
        .sheet(item: $activeSheet, onDismiss: {
            if let tmp = lastExportedURL {
                try? FileManager.default.removeItem(at: tmp)
                lastExportedURL = nil
            }
        }) { sheet in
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
        guard pin.count >= 6 else {
            app.showError("Mã PIN sao lưu cần tối thiểu 6 ký tự để đảm bảo an toàn.")
            return
        }
        do {
            let data = try app.makeBackup(pin: pin)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Meine-v3-\(Int(Date().timeIntervalSince1970)).meinebackup")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            lastExportedURL = url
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
