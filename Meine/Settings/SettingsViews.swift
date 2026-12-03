import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Global Settings Root (Strictly 4 Items per Section 1.3)

enum SettingsRoute: Hashable {
    case sources
    case sourceDetail(SourceID)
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
                case .sourceDetail(let sourceID):
                    SourceDetailManagementView(sourceID: sourceID)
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

// MARK: - 1. Source Manager (Per-Source Health, Individual Updates, Starter Pack, URL/QR/Folder/ZIP)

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
    @State private var zipProgress: ZIPExtractionProgress? = nil
    @State private var scanningDocs = false
    @State private var updatingAll = false
    @State private var updatingSourceIDs: Set<String> = []

    private func healthColor(for rec: SourceRuntimeRecord) -> Color {
        if rec.isPaused { return .secondary }
        switch rec.health {
        case .healthy: return .green
        case .degraded, .cloudflareBlocked: return .orange
        case .authRequired, .unreachable: return .red
        case .unknown: return .secondary
        }
    }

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

            Section("Thêm & Cập nhật nhanh") {
                Button {
                    activeSheet = .creator
                } label: {
                    Label("Tạo hoặc nạp nguồn (API · Web · Cloud · Đa app)", systemImage: "sparkles.rectangle.stack.badge.plus")
                }

                Button {
                    HapticTap.medium()
                    let starters = MeineStarterSources.allVerifiedStarterSources()
                    for s in starters {
                        app.importManifest(s)
                    }
                    app.showHUD("Đã cài \(starters.count) nguồn sống (Phim · Truyện · Sách · Nhạc)")
                } label: {
                    Label("Cài gói nguồn sống 5 thể loại (1 chạm)", systemImage: "bolt.circle.fill")
                }

                Button {
                    activeSheet = .qr
                } label: {
                    Label("Quét mã QR nguồn", systemImage: "qrcode.viewfinder")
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
                        if scanningDocs { ProgressView().controlSize(.small) }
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
                    guard !updatingAll else { return }
                    updatingAll = true
                    Task {
                        await app.updateAllSources()
                        updatingAll = false
                    }
                } label: {
                    HStack {
                        Label("Cập nhật tất cả nguồn", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if updatingAll { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(updatingAll)
            }

            Section {
                ForEach(app.sources, id: \.id) { source in
                    let runtime = app.runtimeRecord(for: source.id)
                    let isUpdating = updatingSourceIDs.contains(source.id.rawValue)
                    let engineLabel = source.upstreams.first?.kind.displayName ?? "Nội bộ"
                    let accentHex = source.design?.accentHex ?? "#177A94"
                    let iconSym = source.design?.iconSymbol ?? source.upstreams.first?.kind.symbol ?? "antenna.radiowaves.left.and.right"

                    NavigationLink(value: SettingsRoute.sourceDetail(source.id)) {
                        HStack(spacing: 12) {
                            Image(systemName: iconSym)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Color(hex: accentHex), in: app.theme.controlShape())
                                .opacity(runtime.isPaused ? 0.45 : 1.0)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(source.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(runtime.isPaused ? .secondary : .primary)
                                        .lineLimit(1)
                                    if source.passwordProtected {
                                        Image(systemName: app.unlocked.contains(source.id.rawValue) ? "lock.open.fill" : "lock.fill")
                                            .font(.caption2)
                                            .foregroundStyle(app.theme.warningColor)
                                    }
                                }

                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(healthColor(for: runtime))
                                        .frame(width: 7, height: 7)
                                    Text(runtime.isPaused ? "Tạm dừng" : "\(source.catalog.count) mục · \(engineLabel)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                if let err = runtime.lastError, !err.isEmpty, !runtime.health.isHealthy {
                                    Text(err)
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                        .lineLimit(1)
                                }
                            }

                            Spacer(minLength: 4)

                            Button {
                                guard !isUpdating else { return }
                                HapticTap.light()
                                updatingSourceIDs.insert(source.id.rawValue)
                                Task {
                                    _ = await app.updateSource(source.id)
                                    updatingSourceIDs.remove(source.id.rawValue)
                                }
                            } label: {
                                if isUpdating {
                                    ProgressView().controlSize(.small)
                                        .frame(width: 34, height: 34)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                        .frame(width: 34, height: 34)
                                        .background(app.theme.filledAccentColor.opacity(0.12), in: Circle())
                                }
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Cập nhật \(source.name)")
                        }
                        .padding(.vertical, 3)
                    }
                }
            } header: {
                Text("Quản lý từng nguồn (\(app.sources.count))")
            } footer: {
                Text("Chạm vào từng nguồn để xem sức khỏe, cập nhật riêng, sửa URL/ánh xạ API, quản lý cookie WebView hoặc chẩn đoán lỗi 5 bước.")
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
                    app.showError("Không đọc được kho tiện ích từ mã QR.")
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
                    if let opds = OPDSEngine.parseManifestIfOPDS(data: data, feedURL: url) {
                        app.importManifest(opds)
                        return
                    }
                    if let m3u = IPTVM3UEngine.parseManifestIfM3U(data: data, playlistURL: url) {
                        app.importManifest(m3u)
                        return
                    }
                    if let rss = PodcastRSSEngine.parseManifestIfPodcastRSS(data: data, feedURL: url) {
                        app.importManifest(rss)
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

// MARK: - 1B. Dedicated Per-Source Manager & Individual Updater (`SourceDetailManagementView`)

private enum SourceDetailModal: Identifiable {
    case webView(URL)
    case jsonEditor

    var id: String {
        switch self {
        case .webView(let u): return "web:\(u.absoluteString)"
        case .jsonEditor: return "jsonEditor"
        }
    }
}

struct SourceDetailManagementView: View {
    let sourceID: SourceID
    var isPresentedInSheet: Bool = false

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var updating = false
    @State private var diagnosing = false
    @State private var diagnosticReport: SourceDiagnosticReport?
    @State private var activeModal: SourceDetailModal?

    // Editable config fields (loaded once on appear)
    @State private var didLoadFields = false
    @State private var nameDraft = ""
    @State private var updateURLDraft = ""
    @State private var primaryURLDraft = ""
    @State private var searchURLDraft = ""
    @State private var detailURLDraft = ""
    @State private var itemsPathDraft = ""
    @State private var coverBaseDraft = ""
    @State private var mirrorsDraft = ""
    @State private var headersDraft = ""
    @State private var rawJSONDraft = ""
    @State private var jsonSaveError: String?

    // WebView cookies inspection
    @State private var cookieCount = 0
    @State private var cookieDomains: [String] = []

    // Password dialog
    @State private var showPasswordAlert = false
    @State private var passwordModeUnlock = false
    @State private var passwordDraft = ""
    @State private var confirmDelete = false

    private var source: SourceManifest? {
        app.sources.first(where: { $0.id == sourceID })
    }

    private var runtime: SourceRuntimeRecord {
        app.runtimeRecord(for: sourceID)
    }

    private var healthColor: Color {
        if runtime.isPaused { return .secondary }
        switch runtime.health {
        case .healthy: return .green
        case .degraded, .cloudflareBlocked: return .orange
        case .authRequired, .unreachable: return .red
        case .unknown: return .secondary
        }
    }

    var body: some View {
        Group {
            if let source {
                sourceDetailList(for: source)
            } else {
                ContentUnavailableView("Nguồn không còn tồn tại", systemImage: "antenna.radiowaves.left.and.right.slash")
            }
        }
        .navigationTitle(source?.name ?? "Quản lý nguồn")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .toolbar {
            if isPresentedInSheet {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .task(id: sourceID) {
            if let source, !didLoadFields {
                loadFields(from: source)
                didLoadFields = true
            }
            await refreshCookies()
        }
        .sheet(item: $activeModal) { modal in
            switch modal {
            case .webView(let url):
                SourceWebViewSheet(url: url, title: source?.name ?? "Xác thực nguồn") {
                    Task {
                        await refreshCookies()
                        _ = await app.updateSource(sourceID)
                    }
                }
            case .jsonEditor:
                rawJSONEditorSheet
            }
        }
        .alert(passwordModeUnlock ? "Mở khóa nguồn" : "Đặt mật khẩu nguồn", isPresented: $showPasswordAlert) {
            SecureField("Nhập mật khẩu", text: $passwordDraft)
            Button(passwordModeUnlock ? "Mở khóa" : "Lưu mật khẩu") {
                if passwordModeUnlock {
                    if !app.unlock(sourceID: sourceID, password: passwordDraft) {
                        app.showError("Mật khẩu không đúng.")
                    } else {
                        app.showHUD("Đã mở khóa nguồn")
                    }
                } else if !passwordDraft.isEmpty {
                    app.setPassword(passwordDraft, sourceID: sourceID)
                    app.showHUD("Đã khóa nguồn bằng mật khẩu")
                }
                passwordDraft = ""
            }
            Button("Hủy", role: .cancel) { passwordDraft = "" }
        }
        .confirmationDialog("Xóa nguồn này khỏi Meine?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Xóa nguồn", role: .destructive) {
                app.removeSource(sourceID)
                dismiss()
            }
            Button("Hủy", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func sourceDetailList(for source: SourceManifest) -> some View {
        let isUnlocked = app.unlocked.contains(source.id.rawValue)
        let webTarget = UpstreamRunner.webURL(forSource: source)
        let engineLabel = source.upstreams.first?.kind.displayName ?? "Nguồn tĩnh / Nội bộ"

        List {
            // 1) Health & Summary Header
            Section {
                HStack(spacing: 14) {
                    Image(systemName: source.design?.iconSymbol ?? source.upstreams.first?.kind.symbol ?? "antenna.radiowaves.left.and.right")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(Color(hex: source.design?.accentHex ?? "#177A94"), in: app.theme.controlShape())

                    VStack(alignment: .leading, spacing: 4) {
                        Text(source.name)
                            .font(.headline)
                            .lineLimit(2)
                        HStack(spacing: 6) {
                            Circle().fill(healthColor).frame(width: 8, height: 8)
                            Text(runtime.isPaused ? "Đang tạm dừng" : runtime.health.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(healthColor)
                            Text("·")
                                .foregroundStyle(.secondary)
                            Text(engineLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            Text("\(source.catalog.count) mục")
                            if case .healthy(let ms, _) = runtime.health, ms > 0 {
                                Text("· \(ms) ms")
                            }
                            if let updatedAt = runtime.lastUpdatedAt {
                                Text("· \(updatedAt, style: .relative)")
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                if let err = runtime.lastError, !err.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }
            }

            // 2) Individual Update, Schedule & Cache Controls
            Section("Cập nhật & Vận hành") {
                Button {
                    guard !updating else { return }
                    HapticTap.medium()
                    updating = true
                    Task {
                        _ = await app.updateSource(source.id)
                        updating = false
                    }
                } label: {
                    HStack {
                        Label(updating ? "Đang cập nhật nguồn…" : "Cập nhật nguồn này ngay", systemImage: "arrow.clockwise.circle.fill")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if updating { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(updating)

                Picker(
                    "Lịch tự cập nhật",
                    selection: Binding(
                        get: { runtime.updatePolicy },
                        set: { newVal in
                            app.setSourceAutoUpdateInterval(source.id, interval: newVal)
                        }
                    )
                ) {
                    ForEach(SourceAutoUpdateInterval.allCases) { interval in
                        Text(interval.label).tag(interval)
                    }
                }

                Toggle(
                    "Tạm dừng nguồn (ẩn khỏi Trang chủ)",
                    isOn: Binding(
                        get: { runtime.isPaused },
                        set: { paused in
                            app.setSourcePaused(source.id, paused: paused)
                        }
                    )
                )
                .tint(app.theme.filledAccentColor)

                Button {
                    HapticTap.light()
                    app.clearCacheForSource(source.id)
                } label: {
                    Label("Xóa bộ nhớ đệm chi tiết & ảnh chương", systemImage: "sparkles.rectangle.stack")
                }
            }

            // 3) 5-Stage Live Diagnostic Runner
            Section {
                Button {
                    guard !diagnosing else { return }
                    HapticTap.light()
                    diagnosing = true
                    Task {
                        diagnosticReport = await SourceDiagnosticRunner.diagnose(source: source)
                        diagnosing = false
                    }
                } label: {
                    HStack {
                        Label(diagnosing ? "Đang chạy chẩn đoán 5 bước…" : "Chẩn đoán kết nối & ánh xạ (5 bước)", systemImage: "stethoscope")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if diagnosing { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(diagnosing)

                if let report = diagnosticReport {
                    ForEach(report.stages) { stage in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: stage.passed ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                .foregroundStyle(stage.passed ? .green : .red)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text("\(stage.id). \(stage.title)")
                                        .font(.caption.weight(.semibold))
                                    Spacer()
                                    if stage.latencyMs > 0 {
                                        Text("\(stage.latencyMs) ms")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text(stage.detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    if let hint = report.recommendedHint {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "lightbulb.fill")
                                .foregroundStyle(.yellow)
                            Text(hint)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                Text("Kiểm tra & Gỡ lỗi nguồn")
            }

            // 4) Endpoint, Mapping, Headers & Mirrors Editor
            Section("Cấu hình URL · Ánh xạ · Mirror · Headers") {
                TextField("Tên hiển thị nguồn", text: $nameDraft)
                TextField("Update URL (.json / manifest)", text: $updateURLDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.caption, design: .monospaced))

                if !source.upstreams.isEmpty && source.upstreams.first?.kind != .local {
                    TextField("Endpoint chính (listURL / baseURL / url)", text: $primaryURLDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))

                    if source.upstreams.first?.kind == .rest || source.upstreams.first?.kind == .graphql || source.upstreams.first?.kind == .scraper {
                        TextField("Search URL ({query}, {page})", text: $searchURLDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))

                        TextField("Detail URL ({slug}, {id})", text: $detailURLDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))

                        TextField("itemsPath (VD: data.items)", text: $itemsPathDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))

                        TextField("coverBaseURL (VD: https://phimimg.com)", text: $coverBaseDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Tên miền dự phòng / Mirrors (mỗi dòng 1 URL)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("https://mirror1.example.com", text: $mirrorsDraft, axis: .vertical)
                            .lineLimit(2...4)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("HTTP Headers tuỳ chỉnh (Key: Value mỗi dòng)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("Authorization: Bearer …", text: $headersDraft, axis: .vertical)
                            .lineLimit(2...4)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))
                    }
                }

                Button {
                    saveEditableFields(for: source)
                } label: {
                    Label("Lưu cấu hình & Cập nhật lại", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                }

                Button {
                    prepareRawJSON(for: source)
                    activeModal = .jsonEditor
                } label: {
                    Label("Chỉnh sửa Manifest JSON nâng cao", systemImage: "curlybraces")
                }
            }

            // 5) WebView Auth & Cookie Session Controls
            if let webTarget {
                Section("Phiên đăng nhập & Cookie WebView") {
                    HStack {
                        Label("Cookie đã lưu", systemImage: "checkmark.shield")
                        Spacer()
                        Text(cookieCount > 0 ? "\(cookieCount) cookie (\(cookieDomains.count) miền)" : "Chưa có")
                            .font(.caption)
                            .foregroundStyle(cookieCount > 0 ? .green : .secondary)
                    }

                    Button {
                        HapticTap.light()
                        activeModal = .webView(webTarget)
                    } label: {
                        Label("Mở WebView xác thực / Giải Cloudflare", systemImage: "globe")
                    }

                    if cookieCount > 0 {
                        Button(role: .destructive) {
                            Task {
                                let hosts = UpstreamRunner.hosts(forSource: source)
                                await WebViewCookieBridge.clearCookies(forHosts: hosts)
                                await refreshCookies()
                                app.showHUD("Đã xóa cookie của \(source.name)")
                            }
                        } label: {
                            Label("Xóa cookie phiên nguồn này", systemImage: "trash.slash")
                        }
                    }
                }
            }

            // 6) Security, Export & Delete
            Section("Bảo mật & Chia sẻ") {
                if source.passwordProtected {
                    if isUnlocked {
                        Button {
                            app.lock(source.id)
                        } label: {
                            Label("Khóa lại nguồn", systemImage: "lock.fill")
                        }
                    } else {
                        Button {
                            passwordModeUnlock = true
                            passwordDraft = ""
                            showPasswordAlert = true
                        } label: {
                            Label("Mở khóa bằng mật khẩu", systemImage: "lock.open")
                        }
                        if BiometricAuth.isAvailable {
                            Button {
                                Task { _ = await app.unlockWithBiometrics(sourceID: source.id) }
                            } label: {
                                Label("Mở khóa bằng \(BiometricAuth.biometryName)", systemImage: BiometricAuth.symbolName)
                            }
                        }
                    }
                } else {
                    Button {
                        passwordModeUnlock = false
                        passwordDraft = ""
                        showPasswordAlert = true
                    } label: {
                        Label("Đặt mật khẩu khóa nguồn", systemImage: "key")
                    }
                }

                Button {
                    prepareRawJSON(for: source)
                    UIPasteboard.general.string = rawJSONDraft
                    app.showHUD("Đã chép Manifest JSON của \(source.name)")
                } label: {
                    Label("Sao chép Manifest JSON", systemImage: "doc.on.doc")
                }

                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Xóa nguồn này", systemImage: "trash")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(MetallicCanvasBackground(animated: false))
    }

    private var rawJSONEditorSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if let jsonSaveError {
                    Text(jsonSaveError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                }
                FastCodeTextView(text: $rawJSONDraft, placeholder: "{ ... }")
                    .padding(8)
                    .background(app.theme.surfaceCardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 16)
            }
            .padding(.vertical, 12)
            .navigationTitle("Chỉnh sửa JSON nguồn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { activeModal = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        do {
                            var decoded = try SourceImporter.decode(rawJSONDraft)
                            decoded.id = sourceID
                            app.updateSourceManifest(decoded)
                            didLoadFields = false
                            loadFields(from: decoded)
                            didLoadFields = true
                            jsonSaveError = nil
                            activeModal = nil
                            Task { _ = await app.updateSource(sourceID) }
                        } catch {
                            jsonSaveError = error.localizedDescription
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func loadFields(from source: SourceManifest) {
        nameDraft = source.name
        updateURLDraft = source.updateURL?.absoluteString ?? ""
        if let first = source.upstreams.first {
            primaryURLDraft = first.config["listURL"]?.string
                ?? first.config["baseURL"]?.string
                ?? first.config["url"]?.string
                ?? ""
            searchURLDraft = first.config["searchURL"]?.string ?? ""
            detailURLDraft = first.config["detailURL"]?.string ?? ""
            itemsPathDraft = first.config["itemsPath"]?.string ?? ""
            coverBaseDraft = first.config["coverBaseURL"]?.string ?? ""
            var mirrorSet: [String] = source.mirrors.map(\.absoluteString)
            for m in first.config["mirrors"]?.array?.compactMap(\.string) ?? [] where !mirrorSet.contains(m) {
                mirrorSet.append(m)
            }
            mirrorsDraft = mirrorSet.joined(separator: "\n")
            if let hdrObj = first.config["headers"]?.object {
                headersDraft = hdrObj.keys.sorted().compactMap { k in
                    hdrObj[k]?.stringified.map { "\(k): \($0)" }
                }.joined(separator: "\n")
            } else {
                headersDraft = ""
            }
        }
    }

    private func saveEditableFields(for source: SourceManifest) {
        var edited = source
        let trimmedName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty { edited.name = trimmedName }
        let trimmedUpdate = updateURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.updateURL = trimmedUpdate.isEmpty ? nil : URL(string: trimmedUpdate)

        let mirrorLines = mirrorsDraft
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        edited.mirrors = mirrorLines.compactMap { URL(string: $0) }

        if var first = edited.upstreams.first, first.kind != .local {
            var dict = first.config.object ?? [:]
            let pURL = primaryURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if !pURL.isEmpty {
                if first.kind == .rest || first.kind == .graphql {
                    dict["listURL"] = .string(pURL)
                } else if first.kind == .opds || first.kind == .iptvM3U || first.kind == .podcastRSS || first.kind == .scraper || first.kind.isCloudStorage {
                    dict["url"] = .string(pURL)
                } else {
                    dict["baseURL"] = .string(pURL)
                }
            }
            if first.kind == .rest || first.kind == .graphql || first.kind == .scraper {
                let sURL = searchURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                if sURL.isEmpty { dict.removeValue(forKey: "searchURL") } else { dict["searchURL"] = .string(sURL) }
                let dURL = detailURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                if dURL.isEmpty { dict.removeValue(forKey: "detailURL") } else { dict["detailURL"] = .string(dURL) }
                let ip = itemsPathDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                if ip.isEmpty { dict.removeValue(forKey: "itemsPath") } else { dict["itemsPath"] = .string(ip) }
                let cb = coverBaseDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                if cb.isEmpty { dict.removeValue(forKey: "coverBaseURL") } else { dict["coverBaseURL"] = .string(cb) }
            }
            if mirrorLines.isEmpty {
                dict.removeValue(forKey: "mirrors")
            } else {
                dict["mirrors"] = .array(mirrorLines.map { .string($0) })
            }
            var parsedHeaders: [String: JSONValue] = [:]
            for line in headersDraft.components(separatedBy: .newlines) {
                let raw = line.trimmingCharacters(in: .whitespaces)
                guard let colon = raw.firstIndex(of: ":") else { continue }
                let k = String(raw[..<colon]).trimmingCharacters(in: .whitespaces)
                let v = String(raw[raw.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                if !k.isEmpty && !v.isEmpty { parsedHeaders[k] = .string(v) }
            }
            if parsedHeaders.isEmpty {
                dict.removeValue(forKey: "headers")
            } else {
                dict["headers"] = .object(parsedHeaders)
            }
            first.config = .object(dict)
            edited.upstreams[0] = first
        }

        app.updateSourceManifest(edited)
        HapticTap.success()
        updating = true
        Task {
            _ = await app.updateSource(edited.id)
            updating = false
        }
    }

    private func prepareRawJSON(for source: SourceManifest) {
        var exportCopy = source
        // Strip large cached catalog array when editing manifest config so the JSON editor stays snappy
        if exportCopy.catalog.count > 25 && !exportCopy.upstreams.isEmpty {
            exportCopy.catalog = []
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(exportCopy), let str = String(data: data, encoding: .utf8) {
            rawJSONDraft = str
        }
        jsonSaveError = nil
    }

    private func refreshCookies() async {
        guard let source else { return }
        let hosts = UpstreamRunner.hosts(forSource: source)
        let summary = await WebViewCookieBridge.cookieSummary(forHosts: hosts)
        cookieCount = summary.count
        cookieDomains = summary.domains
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
