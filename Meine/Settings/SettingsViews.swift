import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Global Settings Root

enum SettingsRoute: Hashable {
    case sources
    case sourceDetail(SourceID)
    case playerReader
    case ai
    case cache
    case backup
    case linkedStorage
    case liveTV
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
                        route: .playerReader,
                        symbol: "play.rectangle.on.rectangle",
                        title: "Trình phát & Trình đọc",
                        detail: "Phim · Nhạc · Truyện"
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
                case .playerReader:
                    PlayerReaderSettingsView()
                case .ai:
                    ManageProvidersView()
                        .hidesMeineTabBar()
                case .cache:
                    CacheQuotaView()
                case .backup:
                    BackupRestoreView()
                case .linkedStorage:
                    LinkedStorageSettingsView()
                case .liveTV:
                    LiveTVHubView(isEmbeddedInNavigation: true)
                        .hidesMeineTabBar()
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

// MARK: - 1. Source Manager (Per-Source Health, Individual Updates, URL/QR/Folder/ZIP)

private enum SourceManagerSheet: Identifiable {
    case creator
    case qr
    case keiyoushiBrowser(MihonRepoIndex)
    case vbookBrowser(VBookRepoIndex)
    case installPicker(SourceManifest)

    var id: String {
        switch self {
        case .creator: return "creator"
        case .qr: return "qr"
        case .keiyoushiBrowser(let repo): return "keiyoushi:\(repo.repoURL)"
        case .vbookBrowser(let repo): return "vbook:\(repo.repoURL)"
        case .installPicker(let m): return "install:\(m.id.rawValue)"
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
    @State private var expandedSubSites: Set<String> = []
    @State private var swapSourceID: SourceID? = nil
    @State private var swapUpstreamID: String? = nil
    @State private var swapURLDraft: String = ""
    @State private var showQuickSwapAlert = false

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
        @Bindable var app = app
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

            Section("Nội dung & Kết nối") {
                Toggle(isOn: $app.showNSFWContent) {
                    Label("Hiện nội dung 18+ (NSFW)", systemImage: "eye.trianglebadge.exclamationmark")
                }
                .tint(app.theme.filledAccentColor)

                NavigationLink(value: SettingsRoute.liveTV) {
                    HStack {
                        Label("Truyền hình Trực tuyến (Live TV)", systemImage: "tv")
                        Spacer()
                        Text(app.allLiveTVChannels.isEmpty ? "Mở Hub" : "\(app.allLiveTVChannels.count) kênh")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                NavigationLink(value: SettingsRoute.playerReader) {
                    HStack {
                        Label("TorrServer P2P", systemImage: "externaldrive.connected.to.line.below")
                        Spacer()
                        Text(app.torrServerConfig.isConfigured ? (URL(string: app.torrServerConfig.normalizedBaseURL)?.host ?? "Đã kết nối") : "Chưa đặt")
                            .font(.caption)
                            .foregroundStyle(app.torrServerConfig.isConfigured ? .green : .secondary)
                    }
                }
            }

            Section("Thêm & Cập nhật nhanh") {
                Button {
                    activeSheet = .creator
                } label: {
                    Label("Tạo hoặc nạp nguồn (API · Web · vBook · IPTV · TorrServer)", systemImage: "sparkles.rectangle.stack.badge.plus")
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
                    let groups = source.methodGroups
                    let activeSubCount = source.activeUpstreams(includeNSFW: app.effectiveShowNSFW(for: source.id)).count
                    let totalSubCount = source.upstreams.count
                    let methodLabel: String = {
                        if totalSubCount > 1 {
                            return "\(activeSubCount)/\(totalSubCount) trang & API"
                        }
                        if groups.count > 1 {
                            return groups.map(\.shortTitle).joined(separator: " + ")
                        }
                        return source.upstreams.first?.kind.displayName ?? "Nội bộ"
                    }()
                    let accentHex = source.design?.accentHex ?? "#177A94"
                    let iconSym = source.design?.iconSymbol ?? source.upstreams.first?.kind.symbol ?? "antenna.radiowaves.left.and.right"
                    let isExpanded = expandedSubSites.contains(source.id.rawValue)

                    VStack(alignment: .leading, spacing: 6) {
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
                                        if source.hasNSFWUpstreams {
                                            Text("18+")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.red)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.red.opacity(0.14), in: Capsule())
                                        }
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
                                        Text(runtime.isPaused ? "Tạm dừng" : "\(source.catalog.count) mục · \(methodLabel)")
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

                        if !source.upstreams.isEmpty {
                            Button {
                                HapticTap.selection()
                                withAnimation(.easeOut(duration: 0.18)) {
                                    if isExpanded {
                                        expandedSubSites.remove(source.id.rawValue)
                                    } else {
                                        expandedSubSites.insert(source.id.rawValue)
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(isExpanded ? "Thu gọn trang web & API" : "Quản lý nhanh \(source.upstreams.count) trang web / API")
                                        .font(.caption2.weight(.semibold))
                                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                        .font(.caption2)
                                }
                                .foregroundStyle(app.theme.filledAccentColor)
                                .padding(.leading, 50)
                                .padding(.vertical, 2)
                            }
                            .buttonStyle(.borderless)

                            if isExpanded {
                                VStack(spacing: 6) {
                                    ForEach(source.upstreams, id: \.id) { up in
                                        HStack(spacing: 8) {
                                            Toggle("", isOn: Binding(
                                                get: { up.enabled },
                                                set: { val in
                                                    app.toggleUpstreamEnabled(sourceID: source.id, upstreamID: up.id, enabled: val)
                                                }
                                            ))
                                            .labelsHidden()
                                            .scaleEffect(0.8)
                                            .tint(app.theme.filledAccentColor)

                                            VStack(alignment: .leading, spacing: 1) {
                                                HStack(spacing: 4) {
                                                    Text(up.displayTitle)
                                                        .font(.caption.weight(.semibold))
                                                        .foregroundStyle(up.enabled ? .primary : .secondary)
                                                        .lineLimit(1)
                                                    if up.isNSFW {
                                                        Text("18+")
                                                            .font(.system(size: 9, weight: .bold))
                                                            .foregroundStyle(.red)
                                                            .padding(.horizontal, 4)
                                                            .background(Color.red.opacity(0.12), in: Capsule())
                                                    }
                                                }
                                                if let u = up.primaryEndpointURL {
                                                    Text(URL(string: u.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: ""))?.host ?? u)
                                                        .font(.caption2.monospaced())
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                }
                                            }

                                            Spacer()

                                            if let currentURL = up.primaryEndpointURL {
                                                Button {
                                                    swapSourceID = source.id
                                                    swapUpstreamID = up.id
                                                    swapURLDraft = currentURL
                                                    showQuickSwapAlert = true
                                                } label: {
                                                    Text("Đổi link")
                                                        .font(.caption2.weight(.semibold))
                                                        .padding(.horizontal, 8)
                                                        .padding(.vertical, 4)
                                                        .background(app.theme.chipUnselectedFill, in: Capsule())
                                                }
                                                .buttonStyle(.borderless)
                                            }

                                            Button(role: .destructive) {
                                                app.removeUpstream(sourceID: source.id, upstreamID: up.id)
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.caption)
                                                    .foregroundStyle(.red)
                                            }
                                            .buttonStyle(.borderless)
                                        }
                                        .padding(.vertical, 3)
                                        .padding(.horizontal, 8)
                                        .background(app.theme.chipUnselectedFill.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }
                                }
                                .padding(.leading, 44)
                                .padding(.bottom, 4)
                            }
                        }
                    }
                }
            } header: {
                Text("Quản lý tất cả nguồn (\(app.sources.count))")
            } footer: {
                Text("Bật/tắt 18+, đổi nhanh tên miền trang web/API khi link cũ hỏng hoặc xoá bớt trang không dùng mà không cần chờ chủ nguồn.")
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
        .alert("Đổi link trang web / API", isPresented: $showQuickSwapAlert) {
            TextField("https://tenmienmoi.com", text: $swapURLDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Lưu link mới") {
                if let sid = swapSourceID, let uid = swapUpstreamID {
                    app.updateUpstreamURL(sourceID: sid, upstreamID: uid, newURL: swapURLDraft)
                }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Chỉ cần dán tên miền hoặc link mới, toàn bộ đường dẫn tìm kiếm và chi tiết sẽ tự động đổi theo.")
        }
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
            case .vbookBrowser(let repo):
                VBookRepoBrowserSheet(repo: repo) { manifest, closeAll in
                    app.importManifest(manifest)
                    if closeAll { activeSheet = nil }
                }
            case .installPicker(let manifest):
                SourceInstallPickerSheet(manifest: manifest) { filteredManifest in
                    app.importManifest(filteredManifest)
                    activeSheet = nil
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
        func routeManifest(_ manifest: SourceManifest) {
            if manifest.upstreams.count > 1 {
                activeSheet = .installPicker(manifest)
            } else {
                app.importManifest(manifest)
            }
        }
        if IPTVExtendedParser.isDirectPlayerLinkURL(trimmed) {
            let lower = trimmed.lowercased()
            let kind: MediaKind = (lower.contains(".mp3") || lower.contains(".flac") || lower.contains(".m4a")) ? .music : .cinema
            if let manifest = IPTVExtendedParser.makeDirectMediaManifest(
                name: URL(string: trimmed)?.host ?? "Link phát trực tiếp",
                rawLinksText: trimmed,
                defaultKind: kind
            ) {
                app.importManifest(manifest)
                return
            }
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
        if VBookRepoParser.isLikelyVBookRepoURL(trimmed) {
            Task {
                if let repo = try? await VBookRepoParser.fetchRepoIndex(from: trimmed) {
                    activeSheet = .vbookBrowser(repo)
                } else {
                    app.showError("Không đọc được kho tiện ích vBook từ mã QR.")
                }
            }
            return
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"), let url = URL(string: trimmed) {
            if trimmed.lowercased().hasSuffix(".zip") && (trimmed.lowercased().contains("plugin") || trimmed.lowercased().contains("vbook")) {
                app.importManifest(VBookRepoParser.makeManifestFromPluginZipURL(url))
                return
            }
            if let detected = CloudDriveDetector.detect(trimmed) {
                let manifest = CloudDriveDetector.makeManifest(detection: detected, customName: nil)
                app.importManifest(manifest)
                return
            }
            Task {
                if let (data, _) = try? await MeineNetwork.apiSession.data(from: url) {
                    if let vRepo = VBookRepoParser.parseRepoIndex(data: data, repoURL: url.absoluteString) {
                        activeSheet = .vbookBrowser(vRepo)
                        return
                    }
                    if let repo = MihonRepoParser.parse(data: data, repoURL: url.absoluteString), !repo.extensions.isEmpty {
                        activeSheet = .keiyoushiBrowser(repo)
                        return
                    }
                    if let nuvio = NuvioPluginRepoParser.parseManifestIfNuvioRepo(data: data, manifestURL: url) {
                        routeManifest(nuvio)
                        return
                    }
                    if let manifest = try? SourceImporter.decode(data: data) {
                        routeManifest(manifest)
                        return
                    }
                    if let stremio = StremioAddonEngine.parseManifestIfStremio(data: data, manifestURL: url) {
                        routeManifest(stremio)
                        return
                    }
                    if let opds = OPDSEngine.parseManifestIfOPDS(data: data, feedURL: url) {
                        routeManifest(opds)
                        return
                    }
                    if let m3u = IPTVM3UEngine.parseManifestIfM3U(data: data, playlistURL: url) {
                        routeManifest(m3u)
                        return
                    }
                    if let rss = PodcastRSSEngine.parseManifestIfPodcastRSS(data: data, feedURL: url) {
                        routeManifest(rss)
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
            routeManifest(manifest)
        } else if app.importPublicPlaylistPayload(trimmed) {
            app.showHUD("Đã nhập danh sách phát từ mã QR")
        } else {
            app.showError("Mã QR không đúng định dạng nguồn Meine.")
        }
    }
}

// MARK: - 1B. Dedicated Per-Source Manager & Individual Updater (`SourceDetailManagementView` — Grouped by Upstream Method)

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

private struct EditableUpstreamDraft: Identifiable {
    let id: String
    var kind: UpstreamKind
    var name: String?
    var category: String?
    var isNSFW: Bool
    var enabled: Bool
    var originalConfig: [String: JSONValue]

    // Shared / API fields
    var primaryURL: String = ""
    var searchURL: String = ""
    var detailURL: String = ""
    var itemsPath: String = ""
    var coverBaseURL: String = ""
    var mirrorsText: String = ""
    var headersText: String = ""

    // Web CSS Scraper fields
    var itemSelector: String = ""
    var titleSelector: String = ""
    var linkSelector: String = ""
    var coverSelector: String = ""
    var chapterSelector: String = ""
    var chapterImageSelector: String = ""
    var chapterTextSelector: String = ""

    // vBook JS fields
    var pluginZipURL: String = ""
    var sourceURL: String = ""
    var pluginType: String = "novel"

    // IPTV / Xtream / Direct Media / TorrServer fields
    var epgURL: String = ""
    var xtreamUsername: String = ""
    var xtreamPassword: String = ""
    var xtreamIncludeVOD: Bool = true
    var xtreamIncludeSeries: Bool = true
    var directLinksText: String = ""

    // Cloud Storage fields
    var cloudSubpath: String = ""
    var cloudUsername: String = ""
    var cloudPassword: String = ""
    var cloudToken: String = ""

    init(upstream: UpstreamDescriptor, sourceIDRaw: String, sourceMirrors: [URL], isFirst: Bool) {
        self.id = upstream.id
        self.kind = upstream.kind
        self.name = upstream.name
        self.category = upstream.category
        self.isNSFW = upstream.isNSFW
        self.enabled = upstream.enabled
        let cfg = upstream.config.object ?? [:]
        self.originalConfig = cfg

        let listOrBase = cfg["listURL"]?.string ?? cfg["baseURL"]?.string
        let urlOrServer = cfg["torrServerURL"]?.string ?? cfg["url"]?.string ?? cfg["serverURL"]?.string
        self.primaryURL = listOrBase ?? urlOrServer ?? ""
        self.searchURL = cfg["searchURL"]?.string ?? ""
        self.detailURL = cfg["detailURL"]?.string ?? ""
        self.itemsPath = cfg["itemsPath"]?.string ?? ""
        self.coverBaseURL = cfg["coverBaseURL"]?.string ?? ""

        var mirrorSet: [String] = isFirst ? sourceMirrors.map(\.absoluteString) : []
        for m in cfg["mirrors"]?.array?.compactMap(\.string) ?? [] where !mirrorSet.contains(m) {
            mirrorSet.append(m)
        }
        self.mirrorsText = mirrorSet.joined(separator: "\n")

        if let hdrObj = cfg["headers"]?.object {
            self.headersText = hdrObj.keys.sorted().compactMap { k in
                hdrObj[k]?.stringified.map { "\(k): \($0)" }
            }.joined(separator: "\n")
        }

        // Web scraper selectors
        self.itemSelector = cfg["itemSelector"]?.string ?? ""
        self.titleSelector = cfg["titleSelector"]?.string ?? ""
        self.linkSelector = cfg["linkSelector"]?.string ?? ""
        self.coverSelector = cfg["coverSelector"]?.string ?? ""
        self.chapterSelector = cfg["chapterSelector"]?.string ?? ""
        self.chapterImageSelector = cfg["chapterImageSelector"]?.string ?? ""
        self.chapterTextSelector = cfg["chapterTextSelector"]?.string ?? ""

        // vBook JS
        self.pluginZipURL = cfg["pluginZipURL"]?.string ?? ""
        self.sourceURL = cfg["sourceURL"]?.string ?? ""
        self.pluginType = cfg["pluginType"]?.string ?? "novel"

        // IPTV / Xtream / Direct Media / TorrServer
        self.epgURL = cfg["epgURL"]?.string ?? ""
        let creds = CloudHTTPAuthRegistry.loadCredentials(forKey: sourceIDRaw)
        self.xtreamUsername = (cfg["username"]?.string?.isEmpty == false ? cfg["username"]?.string : creds?.username) ?? ""
        self.xtreamPassword = (cfg["password"]?.string?.isEmpty == false ? cfg["password"]?.string : creds?.password) ?? ""
        self.xtreamIncludeVOD = cfg["includeVOD"]?.bool ?? true
        self.xtreamIncludeSeries = cfg["includeSeries"]?.bool ?? true

        if let linksStr = cfg["links"]?.string, !linksStr.isEmpty {
            self.directLinksText = linksStr
        } else if let linksArr = cfg["links"]?.array {
            var lines: [String] = []
            for entry in linksArr {
                if let s = entry.string {
                    lines.append(s)
                } else if let obj = entry.object, let u = obj["url"]?.string {
                    let t = obj["title"]?.string ?? ""
                    lines.append(t.isEmpty ? u : "\(t) | \(u)")
                }
            }
            self.directLinksText = lines.joined(separator: "\n")
        } else if let rawLinks = cfg["rawLinks"]?.string {
            self.directLinksText = rawLinks
        }

        // Cloud
        self.cloudSubpath = cfg["path"]?.string ?? cfg["prefix"]?.string ?? ""
        self.cloudUsername = (cfg["username"]?.string?.isEmpty == false ? cfg["username"]?.string : creds?.username) ?? ""
        self.cloudPassword = (cfg["password"]?.string?.isEmpty == false ? cfg["password"]?.string : creds?.password) ?? ""
        self.cloudToken = (cfg["token"]?.string?.isEmpty == false ? cfg["token"]?.string : creds?.token) ?? ""
    }

    static func newBlank(kind: UpstreamKind, existingCount: Int) -> EditableUpstreamDraft {
        let uid = "\(kind.rawValue)-\(UUID().uuidString.prefix(6))"
        return EditableUpstreamDraft(
            upstream: UpstreamDescriptor(id: uid, kind: kind, config: .object([:])),
            sourceIDRaw: "",
            sourceMirrors: [],
            isFirst: false
        )
    }

    func toUpstreamDescriptor(sourceIDRaw: String) -> UpstreamDescriptor {
        var dict = originalConfig
        let pURL = primaryURL.trimmingCharacters(in: .whitespacesAndNewlines)

        switch kind {
        case .rest, .graphql:
            if !pURL.isEmpty { dict["listURL"] = .string(pURL) }
            setOrRemove(&dict, key: "searchURL", value: searchURL)
            setOrRemove(&dict, key: "detailURL", value: detailURL)
            setOrRemove(&dict, key: "itemsPath", value: itemsPath)
            setOrRemove(&dict, key: "coverBaseURL", value: coverBaseURL)

        case .scraper:
            if !pURL.isEmpty { dict["url"] = .string(pURL) }
            setOrRemove(&dict, key: "searchURL", value: searchURL)
            setOrRemove(&dict, key: "itemSelector", value: itemSelector)
            setOrRemove(&dict, key: "titleSelector", value: titleSelector)
            setOrRemove(&dict, key: "linkSelector", value: linkSelector)
            setOrRemove(&dict, key: "coverSelector", value: coverSelector)
            setOrRemove(&dict, key: "chapterSelector", value: chapterSelector)
            setOrRemove(&dict, key: "chapterImageSelector", value: chapterImageSelector)
            setOrRemove(&dict, key: "chapterTextSelector", value: chapterTextSelector)

        case .vbookJS:
            setOrRemove(&dict, key: "pluginZipURL", value: pluginZipURL)
            setOrRemove(&dict, key: "sourceURL", value: sourceURL)
            setOrRemove(&dict, key: "pluginType", value: pluginType)

        case .iptvM3U:
            if !pURL.isEmpty { dict["url"] = .string(pURL) }
            setOrRemove(&dict, key: "epgURL", value: epgURL)

        case .torrServer:
            let cleanTorr = pURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !cleanTorr.isEmpty {
                dict["torrServerURL"] = .string(cleanTorr)
                dict["url"] = .string(cleanTorr)
            }
            setOrRemove(&dict, key: "username", value: xtreamUsername)
            setOrRemove(&dict, key: "password", value: xtreamPassword)

        case .xtreamCodes:
            let cleanServer = pURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !cleanServer.isEmpty {
                dict["serverURL"] = .string(cleanServer)
                dict["url"] = .string(cleanServer)
            }
            dict["includeVOD"] = .bool(xtreamIncludeVOD)
            dict["includeSeries"] = .bool(xtreamIncludeSeries)
            dict.removeValue(forKey: "username")
            dict.removeValue(forKey: "password")
            let u = xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines)
            let p = xtreamPassword.trimmingCharacters(in: .whitespacesAndNewlines)
            if !sourceIDRaw.isEmpty && (!u.isEmpty || !p.isEmpty) {
                CloudHTTPAuthRegistry.saveCredentials(
                    CloudAuthCredentials(username: u.isEmpty ? nil : u, password: p.isEmpty ? nil : p),
                    forKey: sourceIDRaw
                )
            }

        case .directMedia:
            let cleanLinks = directLinksText.trimmingCharacters(in: .whitespacesAndNewlines)
            dict["links"] = .string(cleanLinks)
            dict.removeValue(forKey: "rawLinks")

        case .opds, .podcastRSS:
            if !pURL.isEmpty { dict["url"] = .string(pURL) }

        case .local:
            break

        default:
            if kind.isCloudStorage {
                if !pURL.isEmpty { dict["url"] = .string(pURL) }
                setOrRemove(&dict, key: "path", value: cloudSubpath)
                if kind == .s3Public {
                    setOrRemove(&dict, key: "prefix", value: cloudSubpath)
                }
                dict.removeValue(forKey: "username")
                dict.removeValue(forKey: "password")
                dict.removeValue(forKey: "token")
                let u = cloudUsername.trimmingCharacters(in: .whitespacesAndNewlines)
                let p = cloudPassword.trimmingCharacters(in: .whitespacesAndNewlines)
                let t = cloudToken.trimmingCharacters(in: .whitespacesAndNewlines)
                if !sourceIDRaw.isEmpty && (!u.isEmpty || !p.isEmpty || !t.isEmpty) {
                    CloudHTTPAuthRegistry.saveCredentials(
                        CloudAuthCredentials(
                            username: u.isEmpty ? nil : u,
                            password: p.isEmpty ? nil : p,
                            token: t.isEmpty ? nil : t
                        ),
                        forKey: sourceIDRaw
                    )
                }
            } else {
                if !pURL.isEmpty { dict["baseURL"] = .string(pURL) }
                setOrRemove(&dict, key: "searchURL", value: searchURL)
                setOrRemove(&dict, key: "detailURL", value: detailURL)
            }
        }

        // Mirrors & HTTP headers (applicable to all network upstreams)
        if kind != .local {
            let mirrorLines = mirrorsText
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if mirrorLines.isEmpty {
                dict.removeValue(forKey: "mirrors")
            } else {
                dict["mirrors"] = .array(mirrorLines.map { .string($0) })
            }

            var parsedHeaders: [String: JSONValue] = [:]
            for line in headersText.components(separatedBy: .newlines) {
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
        }

        return UpstreamDescriptor(
            id: id,
            kind: kind,
            config: .object(dict),
            name: name,
            category: category,
            isNSFW: isNSFW,
            enabled: enabled
        )
    }

    private func setOrRemove(_ dict: inout [String: JSONValue], key: String, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            dict.removeValue(forKey: key)
        } else {
            dict[key] = .string(trimmed)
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

    // Editable config fields (loaded once on appear, divided cleanly by UpstreamMethodGroup)
    @State private var didLoadFields = false
    @State private var nameDraft = ""
    @State private var updateURLDraft = ""
    @State private var upstreamDrafts: [EditableUpstreamDraft] = []
    @State private var rawJSONDraft = ""
    @State private var jsonSaveError: String?

    // WebView cookies inspection
    @State private var cookieCount = 0
    @State private var cookieDomains: [String] = []

    // Password dialog & 1-tap link swap dialog
    @State private var showPasswordAlert = false
    @State private var passwordModeUnlock = false
    @State private var passwordDraft = ""
    @State private var confirmDelete = false
    @State private var showAdvancedDeveloper = false
    @State private var swapUpstreamID: String? = nil
    @State private var swapURLDraft: String = ""
    @State private var showLinkSwapAlert = false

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

    private var presentMethodGroups: [UpstreamMethodGroup] {
        var seen: Set<UpstreamMethodGroup> = []
        var out: [UpstreamMethodGroup] = []
        for draft in upstreamDrafts {
            let g = draft.kind.methodGroup
            if seen.insert(g).inserted { out.append(g) }
        }
        return out
    }

    private func categorizedUpstreams(for source: SourceManifest) -> [(category: String, items: [UpstreamDescriptor])] {
        var order: [String] = []
        var map: [String: [UpstreamDescriptor]] = [:]
        for up in source.upstreams {
            let cat = up.resolvedCategory
            if map[cat] == nil { order.append(cat) }
            map[cat, default: []].append(up)
        }
        return order.map { ($0, map[$0] ?? []) }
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
        .alert("Đổi link trang web / API", isPresented: $showLinkSwapAlert) {
            TextField("https://tenmienmoi.com", text: $swapURLDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Lưu & Cập nhật") {
                if let uid = swapUpstreamID {
                    app.updateUpstreamURL(sourceID: sourceID, upstreamID: uid, newURL: swapURLDraft)
                    if let updated = source {
                        loadFields(from: updated)
                    }
                }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Dán tên miền hoặc URL mới để thay thế link cũ mà không cần đợi chủ nguồn.")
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
        let groups = presentMethodGroups
        let categorized = categorizedUpstreams(for: source)
        let showNSFW = app.effectiveShowNSFW(for: source.id)
        let activeCount = source.activeUpstreams(includeNSFW: showNSFW).count

        List {
            // 1) Clean Summary Header
            Section {
                VStack(alignment: .leading, spacing: 10) {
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
                                if !source.upstreams.isEmpty {
                                    Text("· \(activeCount)/\(source.upstreams.count) đang bật")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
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
                .padding(.vertical, 4)
            }

            // 2) Simple Quick Controls
            Section("Điều khiển nhanh") {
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
                        Label(updating ? "Đang cập nhật nguồn…" : "Cập nhật nguồn ngay", systemImage: "arrow.clockwise.circle.fill")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if updating { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(updating)

                if source.hasNSFWUpstreams || runtime.showNSFWOverride != nil {
                    Toggle(
                        "Hiện mục 18+ (NSFW)",
                        isOn: Binding(
                            get: { showNSFW },
                            set: { newVal in
                                app.setSourceShowNSFW(source.id, show: newVal)
                            }
                        )
                    )
                    .tint(app.theme.filledAccentColor)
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
                    Label("Xóa bộ nhớ đệm chi tiết & ảnh", systemImage: "sparkles.rectangle.stack")
                }
            }

            // 3) Clean Sub-Sources by Author Category (Toggle / Swap Domain / Delete Broken)
            ForEach(categorized, id: \.category) { catGroup in
                Section(catGroup.category) {
                    ForEach(catGroup.items, id: \.id) { up in
                        let hiddenNSFW = up.isNSFW && !showNSFW
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(
                                get: { up.enabled },
                                set: { newVal in
                                    app.toggleUpstreamEnabled(sourceID: source.id, upstreamID: up.id, enabled: newVal)
                                    if let updated = self.source { loadFields(from: updated) }
                                }
                            ))
                            .labelsHidden()
                            .tint(app.theme.filledAccentColor)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(up.displayTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(up.enabled && !hiddenNSFW ? .primary : .secondary)
                                        .lineLimit(1)

                                    Text(up.kind.methodGroup.shortTitle)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(app.theme.filledAccentColor.opacity(0.12), in: Capsule())

                                    if up.isNSFW {
                                        Text(hiddenNSFW ? "18+ (Đang ẩn)" : "18+")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.red)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.red.opacity(0.12), in: Capsule())
                                    }
                                }

                                if let urlStr = up.primaryEndpointURL {
                                    Text(urlStr)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }

                            Spacer(minLength: 4)

                            if let currentURL = up.primaryEndpointURL {
                                Button {
                                    HapticTap.light()
                                    swapUpstreamID = up.id
                                    swapURLDraft = currentURL
                                    showLinkSwapAlert = true
                                } label: {
                                    Text("Đổi link")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(app.theme.filledAccentColor.opacity(0.12), in: Capsule())
                                }
                                .buttonStyle(.borderless)
                            }

                            Button(role: .destructive) {
                                HapticTap.light()
                                app.removeUpstream(sourceID: source.id, upstreamID: up.id)
                                if let updated = self.source { loadFields(from: updated) }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.subheadline)
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Xoá \(up.displayTitle)")
                        }
                        .padding(.vertical, 3)
                    }
                }
            }

            // 4) Collapsed Advanced / Developer Controls (selectors, paths, JSON, diagnostics, WebView)
            Section {
                DisclosureGroup("Cài đặt nâng cao (Chủ nguồn)", isExpanded: $showAdvancedDeveloper) {
                    TextField("Tên hiển thị nguồn", text: $nameDraft)
                    TextField("Update URL (.json / manifest)", text: $updateURLDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))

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

                    ForEach(groups) { group in
                        let draftIDs = upstreamDrafts.filter { $0.kind.methodGroup == group }.map(\.id)
                        VStack(alignment: .leading, spacing: 6) {
                            Label(group.title, systemImage: group.symbol)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                                .padding(.top, 6)
                            ForEach(draftIDs, id: \.self) { draftID in
                                if let binding = safeDraftBinding(id: draftID) {
                                    upstreamEditorCard(draft: binding, source: source)
                                }
                            }
                        }
                    }

                    Menu {
                        Button { addUpstream(kind: .rest) } label: {
                            Label("Thêm phương pháp API (REST/JSON)", systemImage: "bolt.horizontal.circle")
                        }
                        Button { addUpstream(kind: .scraper) } label: {
                            Label("Thêm phương pháp Trang Web (CSS Selector)", systemImage: "globe")
                        }
                        Button { addUpstream(kind: .vbookJS) } label: {
                            Label("Thêm tiện ích vBook (.zip)", systemImage: "puzzlepiece.extension")
                        }
                        Button { addUpstream(kind: .iptvM3U) } label: {
                            Label("Thêm danh sách IPTV M3U/M3U8", systemImage: "tv.and.mediabox")
                        }
                        Button { addUpstream(kind: .xtreamCodes) } label: {
                            Label("Thêm tài khoản Xtream Codes", systemImage: "antenna.radiowaves.left.and.right")
                        }
                        Button { addUpstream(kind: .torrServer) } label: {
                            Label("Thêm máy chủ TorrServer", systemImage: "externaldrive.connected.to.line.below")
                        }
                        Button { addUpstream(kind: .directMedia) } label: {
                            Label("Thêm Link Phát trực tiếp", systemImage: "play.circle")
                        }
                    } label: {
                        Label("Thêm trang web / API khác vào nguồn này", systemImage: "plus.circle")
                    }

                    Button {
                        saveEditableFields(for: source)
                    } label: {
                        Label("Lưu cấu hình nâng cao & Cập nhật lại", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                    }

                    Button {
                        prepareRawJSON(for: source)
                        activeModal = .jsonEditor
                    } label: {
                        Label("Chỉnh sửa Manifest JSON nâng cao", systemImage: "curlybraces")
                    }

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
                    }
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
                    Label("Xóa hoàn toàn nguồn này", systemImage: "trash")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(MetallicCanvasBackground(animated: false))
    }

    private func safeDraftBinding(id: String) -> Binding<EditableUpstreamDraft>? {
        guard let initial = upstreamDrafts.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: {
                upstreamDrafts.first(where: { $0.id == id }) ?? initial
            },
            set: { updated in
                if let idx = upstreamDrafts.firstIndex(where: { $0.id == id }) {
                    upstreamDrafts[idx] = updated
                }
            }
        )
    }

    @ViewBuilder
    private func upstreamEditorCard(draft binding: Binding<EditableUpstreamDraft>, source: SourceManifest) -> some View {
        let draft = binding.wrappedValue
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(draft.kind.displayName, systemImage: draft.kind.symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(app.theme.filledAccentColor)
                Spacer()
                Text(draft.id)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if upstreamDrafts.count > 1 {
                    Button(role: .destructive) {
                        HapticTap.light()
                        let targetID = draft.id
                        upstreamDrafts.removeAll { $0.id == targetID }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Gỡ phương pháp \(draft.kind.displayName)")
                }
            }

            switch draft.kind {
            case .rest, .graphql:
                monoField("Endpoint danh sách (listURL)", text: binding.primaryURL)
                monoField("Search URL ({query}, {page})", text: binding.searchURL)
                monoField("Detail URL ({slug}, {id})", text: binding.detailURL)
                monoField("itemsPath (VD: data.items)", text: binding.itemsPath)
                monoField("coverBaseURL (VD: https://cdn.example.com)", text: binding.coverBaseURL)
                mirrorsAndHeadersFields(draft: binding)

            case .scraper:
                monoField("URL trang chủ / danh sách", text: binding.primaryURL)
                monoField("Search URL ({query})", text: binding.searchURL)
                monoField("itemSelector (VD: .item-card, article)", text: binding.itemSelector)
                monoField("titleSelector (VD: h3 a, .title)", text: binding.titleSelector)
                monoField("linkSelector (VD: a[href])", text: binding.linkSelector)
                monoField("coverSelector (VD: img)", text: binding.coverSelector)
                monoField("chapterSelector (danh sách chương)", text: binding.chapterSelector)
                monoField("chapterImageSelector (ảnh truyện tranh)", text: binding.chapterImageSelector)
                monoField("chapterTextSelector (nội dung truyện chữ)", text: binding.chapterTextSelector)
                mirrorsAndHeadersFields(draft: binding)

            case .vbookJS:
                monoField("URL tệp plugin.zip", text: binding.pluginZipURL)
                monoField("Trang web gốc (sourceURL)", text: binding.sourceURL)
                Picker("Loại nội dung vBook", selection: binding.pluginType) {
                    Text("Truyện chữ (novel)").tag("novel")
                    Text("Truyện tranh (comic)").tag("comic")
                    Text("Video / Phim (video)").tag("video")
                    Text("Âm thanh (audio)").tag("audio")
                }
                .font(.caption)

            case .iptvM3U:
                monoField("Playlist URL (.m3u / .m3u8)", text: binding.primaryURL)
                monoField("Lịch phát sóng EPG XMLTV (.xml / .xml.gz)", text: binding.epgURL)
                mirrorsAndHeadersFields(draft: binding)

            case .torrServer:
                monoField("Địa chỉ TorrServer (VD: http://192.168.1.10:8090)", text: binding.primaryURL)
                TextField("Username (tuỳ chọn)", text: binding.xtreamUsername)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption)
                SecureField("Password (tuỳ chọn)", text: binding.xtreamPassword)
                    .font(.caption)

            case .xtreamCodes:
                monoField("Server URL (VD: http://tv.domain:8080)", text: binding.primaryURL)
                TextField("Username", text: binding.xtreamUsername)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption)
                SecureField("Password (lưu mã hóa trong Keychain)", text: binding.xtreamPassword)
                    .font(.caption)
                Toggle("Bao gồm Phim lẻ (VOD)", isOn: binding.xtreamIncludeVOD)
                    .font(.caption)
                    .tint(app.theme.filledAccentColor)
                Toggle("Bao gồm Phim bộ (Series)", isOn: binding.xtreamIncludeSeries)
                    .font(.caption)
                    .tint(app.theme.filledAccentColor)

            case .directMedia:
                VStack(alignment: .leading, spacing: 4) {
                    Text("Danh sách liên kết phát (mỗi dòng: URL hoặc Tên | URL)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("https://example.com/live.m3u8", text: binding.directLinksText, axis: .vertical)
                        .lineLimit(3...6)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                }
                mirrorsAndHeadersFields(draft: binding)

            case .local:
                HStack {
                    Text("Nguồn thư mục cục bộ trên thiết bị")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Quét lại") {
                        Task { _ = await app.rescanLocalSource(source.id) }
                    }
                    .font(.caption.weight(.semibold))
                }

            default:
                if draft.kind.isCloudStorage {
                    monoField("URL Cloud / WebDAV / S3 / Alist", text: binding.primaryURL)
                    monoField("Thư mục con (path / prefix)", text: binding.cloudSubpath)
                    TextField("Tên đăng nhập (tuỳ chọn)", text: binding.cloudUsername)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.caption)
                    SecureField("Mật khẩu (lưu Keychain)", text: binding.cloudPassword)
                        .font(.caption)
                    SecureField("Token / Bearer (lưu Keychain)", text: binding.cloudToken)
                        .font(.caption)
                } else {
                    monoField("Endpoint chính (baseURL / url)", text: binding.primaryURL)
                    mirrorsAndHeadersFields(draft: binding)
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func monoField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.system(.caption, design: .monospaced))
    }

    @ViewBuilder
    private func mirrorsAndHeadersFields(draft binding: Binding<EditableUpstreamDraft>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Tên miền dự phòng / Mirrors (mỗi dòng 1 URL)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField("https://mirror1.example.com", text: binding.mirrorsText, axis: .vertical)
                .lineLimit(2...4)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(.caption, design: .monospaced))
        }
        VStack(alignment: .leading, spacing: 4) {
            Text("HTTP Headers tuỳ chỉnh (Key: Value mỗi dòng)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField("Referer: https://example.com", text: binding.headersText, axis: .vertical)
                .lineLimit(2...4)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(.caption, design: .monospaced))
        }
    }

    private func methodFooterNote(for group: UpstreamMethodGroup) -> String {
        switch group {
        case .api: return "Cấu hình endpoint JSON/GraphQL, đường dẫn mảng itemsPath và tên miền dự phòng cho phương pháp API."
        case .web: return "Cấu hình CSS Selector tách nội dung HTML hoặc gói tiện ích vBook JavaScriptCore."
        case .streamIPTV: return "Cấu hình danh sách kênh M3U/EPG, tài khoản Xtream Codes (mã hóa Keychain) hoặc liên kết trình phát trực tiếp."
        case .cloudLocal: return "Cấu hình kết nối Cloud/NAS hoặc quét lại thư mục cục bộ."
        }
    }

    private func addUpstream(kind: UpstreamKind) {
        HapticTap.selection()
        upstreamDrafts.append(EditableUpstreamDraft.newBlank(kind: kind, existingCount: upstreamDrafts.count))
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
        upstreamDrafts = source.upstreams.enumerated().map { idx, up in
            EditableUpstreamDraft(
                upstream: up,
                sourceIDRaw: source.id.rawValue,
                sourceMirrors: source.mirrors,
                isFirst: idx == 0
            )
        }
    }

    private func saveEditableFields(for source: SourceManifest) {
        var edited = source
        let trimmedName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty { edited.name = trimmedName }
        let trimmedUpdate = updateURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.updateURL = trimmedUpdate.isEmpty ? nil : URL(string: trimmedUpdate)

        if !upstreamDrafts.isEmpty {
            edited.upstreams = upstreamDrafts.map { $0.toUpstreamDescriptor(sourceIDRaw: source.id.rawValue) }
            // Keep top-level mirrors synced with first upstream's mirrors for compatibility
            let firstMirrors = upstreamDrafts[0].mirrorsText
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .compactMap { $0.isEmpty ? nil : URL(string: $0) }
            edited.mirrors = firstMirrors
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

// MARK: - 1C. Dedicated Player & Reader Settings (`PlayerReaderSettingsView`)

struct PlayerReaderSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var selectedSection: SettingsSection = .all
    @State private var showFontStudio = false
    @State private var confirmReset = false

    @State private var torrURLDraft = ""
    @State private var torrUserDraft = ""
    @State private var torrPassDraft = ""
    @State private var torrTesting = false
    @State private var torrTestStatus: String? = nil
    @State private var didLoadTorr = false

    enum SettingsSection: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case cinema = "Phim"
        case audio = "Nhạc"
        case manga = "Truyện"
        case novel = "Chữ"
        var id: String { rawValue }
    }

    private let cinemaRates: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                Picker("Nhóm cài đặt", selection: $selectedSection) {
                    ForEach(SettingsSection.allCases) { sec in
                        Text(sec.rawValue).tag(sec)
                    }
                }
                .pickerStyle(.segmented)
            }

            // 1) Cinema & IPTV Defaults
            if selectedSection == .all || selectedSection == .cinema {
                Section {
                    Picker("Động cơ phát video", selection: $app.cinemaDefaults.engineMode) {
                        ForEach(CinemaEngineMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    Picker("Tỉ lệ khung hình", selection: $app.cinemaDefaults.aspectMode) {
                        ForEach(CinemaAspectMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    Picker("Tốc độ phát mặc định", selection: $app.cinemaDefaults.playbackRate) {
                        ForEach(cinemaRates, id: \.self) { rate in
                            Text(String(format: "%.2gx", rate)).tag(rate)
                        }
                    }

                    Picker("Âm thanh rạp (DSP / EQ)", selection: $app.cinemaAudioMode) {
                        ForEach(CinemaAudioMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Khuếch đại âm lượng")
                            Spacer()
                            Text("\(Int(app.cinemaVolumeBoost * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.cinemaVolumeBoost, in: 1.0...2.0, step: 0.1)
                            .tint(app.theme.filledAccentColor)
                    }

                    Toggle("Lọc quảng cáo HLS tự động (VOD)", isOn: $app.cinemaHLSAdBlockEnabled)
                        .tint(app.theme.filledAccentColor)

                    Toggle("Tự bỏ qua Intro & chuyển tập", isOn: $app.cinemaDefaults.smartSkipEnabled)
                        .tint(app.theme.filledAccentColor)

                    Toggle("Ưu tiên VLC cho kênh IPTV Live", isOn: $app.cinemaDefaults.iptvPreferVLCForLive)
                        .tint(app.theme.filledAccentColor)

                    Toggle("Tự kết nối lại IPTV khi mất luồng", isOn: $app.cinemaDefaults.iptvAutoReconnect)
                        .tint(app.theme.filledAccentColor)

                    Picker("Chế độ phụ đề", selection: $app.cinemaDefaults.subtitleDisplayModeRaw) {
                        ForEach(SubtitleDisplayMode.allCases) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Cỡ chữ phụ đề")
                            Spacer()
                            Text("\(Int(app.cinemaDefaults.subtitleFontSize)) pt")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.cinemaDefaults.subtitleFontSize, in: 12...34, step: 1)
                            .tint(app.theme.filledAccentColor)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Độ mờ nền hộp phụ đề")
                            Spacer()
                            Text("\(Int(app.cinemaDefaults.subtitleBoxOpacity * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.cinemaDefaults.subtitleBoxOpacity, in: 0.0...0.95, step: 0.05)
                            .tint(app.theme.filledAccentColor)
                    }
                } header: {
                    Label("Trình phát Phim & IPTV", systemImage: "film.stack")
                } footer: {
                    Text("Tự động áp dụng mỗi khi mở phim hoặc chuyển kênh IPTV trực tiếp.")
                }

                Section {
                    Toggle("Bật thuyết minh phụ đề mặc định", isOn: $app.cinemaDefaults.subtitleDubbingEnabled)
                        .tint(app.theme.filledAccentColor)

                    Picker("Nguồn giọng thuyết minh", selection: $app.cinemaDefaults.subtitleDubbingUseAI) {
                        Text("Offline (iOS)").tag(false)
                        Text("Giọng AI").tag(true)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Tốc độ thuyết minh")
                            Spacer()
                            Text(String(format: "%.2fx", app.cinemaDefaults.subtitleDubbingRate))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.cinemaDefaults.subtitleDubbingRate, in: 0.7...1.8, step: 0.05)
                            .tint(app.theme.filledAccentColor)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Giảm nền phim khi đọc (Ducking)")
                            Spacer()
                            Text("\(Int(app.cinemaDefaults.subtitleDubbingDuckingVolume * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.cinemaDefaults.subtitleDubbingDuckingVolume, in: 0.05...0.85, step: 0.05)
                            .tint(app.theme.filledAccentColor)
                    }
                } header: {
                    Label("Thuyết minh Phụ đề (TTS)", systemImage: "waveform.and.mic")
                }

                Section {
                    TextField("http://192.168.1.10:8090", text: $torrURLDraft)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.subheadline, design: .monospaced))

                    TextField("Tên đăng nhập (tuỳ chọn)", text: $torrUserDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    SecureField("Mật khẩu (tuỳ chọn)", text: $torrPassDraft)

                    Toggle("Tự nạp trước buffer P2P", isOn: $app.torrServerConfig.autoPreload)
                        .tint(app.theme.filledAccentColor)

                    Toggle("Tự mở luồng torrent qua VLC", isOn: $app.torrServerConfig.preferVLC)
                        .tint(app.theme.filledAccentColor)

                    HStack(spacing: 12) {
                        Button {
                            testTorrServerConnection()
                        } label: {
                            if torrTesting {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("Đang kiểm tra…")
                                }
                            } else {
                                Label("Kiểm tra kết nối", systemImage: "antenna.radiowaves.left.and.right")
                            }
                        }
                        .disabled(torrTesting || torrURLDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Spacer()

                        Button {
                            saveTorrServerSettings()
                        } label: {
                            Label("Lưu cấu hình", systemImage: "checkmark.circle.fill")
                                .fontWeight(.semibold)
                        }
                        .tint(app.theme.filledAccentColor)
                    }

                    if let torrTestStatus, !torrTestStatus.isEmpty {
                        Text(torrTestStatus)
                            .font(.caption)
                            .foregroundStyle(torrTestStatus.hasPrefix("Lỗi") ? .red : .green)
                    }
                } header: {
                    Label("TorrServer P2P", systemImage: "externaldrive.connected.to.line.below")
                } footer: {
                    Text("Dùng chung cho các nguồn torrent / magnet và Stremio / Nuvio P2P. Mật khẩu được mã hoá trong Keychain iOS.")
                }

                Section {
                    Toggle("Tự chuyển video ngắn kế tiếp", isOn: $app.shortsDefaults.autoScrollNext)
                        .tint(app.theme.filledAccentColor)
                    Toggle("Chế độ xem tối giản (ẩn nút phụ)", isOn: $app.shortsDefaults.cleanMode)
                        .tint(app.theme.filledAccentColor)
                } header: {
                    Label("Phim ngắn (Shorts)", systemImage: "play.rectangle.on.rectangle.angled")
                }
            }

            // 2) Music & Lyrics Defaults
            if selectedSection == .all || selectedSection == .audio {
                Section {
                    Picker("Giao diện phát dọc", selection: $app.audioPlayerTemplate) {
                        ForEach(AudioPlayerTemplate.allCases) { tpl in
                            Text(tpl.title).tag(tpl)
                        }
                    }

                    Picker("Giao diện xoay ngang", selection: $app.audioLandscapeTemplate) {
                        ForEach(AudioLandscapeTemplate.allCases) { tpl in
                            Text(tpl.title).tag(tpl)
                        }
                    }

                    Picker("Âm thanh không gian", selection: $app.audioSpatialMode) {
                        ForEach(SpatialAudioMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    Picker("Tốc độ & hiệu ứng nhạc", selection: $app.audioSpeedPreset) {
                        ForEach(AudioSpeedPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Chuyển bài mượt (Crossfade)")
                            Spacer()
                            Text(app.audioCrossfade <= 0.1 ? "Tắt" : "\(Int(app.audioCrossfade)) giây")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.audioCrossfade, in: 0...12, step: 1)
                            .tint(app.theme.filledAccentColor)
                    }

                    Toggle("Phát liền mạch (Gapless)", isOn: $app.audioGaplessEnabled)
                        .tint(app.theme.filledAccentColor)

                    Toggle("Cân bằng âm lượng (ReplayGain)", isOn: $app.audioReplayGainEnabled)
                        .tint(app.theme.filledAccentColor)

                    Toggle("AutoMix chuyển nhịp thông minh", isOn: $app.audioAutomixEnabled)
                        .tint(app.theme.filledAccentColor)

                    Picker("Hiệu ứng lời bài hát", selection: $app.audioLyricDisplayStyle) {
                        ForEach(LyricDisplayStyle.effectStyles) { style in
                            Text(style.title).tag(style)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Cỡ chữ lời bài hát")
                            Spacer()
                            Text(String(format: "%.0f%%", app.audioLyricFontScale * 100))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.audioLyricFontScale, in: 0.85...1.35, step: 0.05)
                            .tint(app.theme.filledAccentColor)
                    }

                    Picker("Ngôn ngữ dịch lời bài hát", selection: $app.lyricTranslationLanguage) {
                        ForEach(LyricTranslationLanguage.allCases) { lang in
                            Text(lang.title).tag(lang)
                        }
                    }
                } header: {
                    Label("Trình phát Nhạc & Lời bài hát", systemImage: "music.note.list")
                }
            }

            // 3) Manga Reader & OCR Translation Defaults
            if selectedSection == .all || selectedSection == .manga {
                Section {
                    Picker("Kiểu đọc mặc định", selection: $app.mangaReaderDefaults.readingMode) {
                        ForEach(ReadingMode.allCases, id: \.self) { mode in
                            Text(mode.accessibilityName).tag(mode)
                        }
                    }

                    Picker("Vùng chạm chuyển trang", selection: $app.mangaReaderDefaults.tapZonePreset) {
                        ForEach(TapZonePreset.allCases, id: \.self) { zone in
                            Text(zone.accessibilityName).tag(zone)
                        }
                    }

                    Picker("Màu nền đọc truyện", selection: $app.mangaReaderDefaults.backgroundRaw) {
                        ForEach(MangaReaderBackground.allCases) { bg in
                            Text(bg.label).tag(bg.rawValue)
                        }
                    }

                    Picker("Khóa hướng màn hình", selection: $app.mangaReaderDefaults.orientationLock) {
                        ForEach(MangaOrientationLock.allCases) { lock in
                            Text(lock.accessibilityName).tag(lock)
                        }
                    }

                    Stepper(value: $app.mangaReaderDefaults.preloadPagesAhead, in: 2...16) {
                        HStack {
                            Text("Số trang tải trước (Komikku)")
                            Spacer()
                            Text("\(app.mangaReaderDefaults.preloadPagesAhead) trang")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Khoảng cách trang Webtoon")
                            Spacer()
                            Text("\(Int(app.mangaReaderDefaults.webtoonGap)) pt")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.mangaReaderDefaults.webtoonGap, in: 0...24, step: 2)
                            .tint(app.theme.filledAccentColor)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Lề hai bên trang")
                            Spacer()
                            Text("\(Int(app.mangaReaderDefaults.horizontalPadding)) pt")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.mangaReaderDefaults.horizontalPadding, in: 0...48, step: 2)
                            .tint(app.theme.filledAccentColor)
                    }

                    Toggle("Đảo màu thông minh ban đêm", isOn: $app.mangaReaderDefaults.smartInvert)
                        .tint(app.theme.filledAccentColor)
                    Toggle("Làm nét ảnh truyện (Unsharp)", isOn: $app.mangaReaderDefaults.enhanceUnsharp)
                        .tint(app.theme.filledAccentColor)
                    Toggle("Tự cắt viền trắng", isOn: $app.mangaReaderDefaults.autoCrop)
                        .tint(app.theme.filledAccentColor)
                    Toggle("Giữ màn hình luôn sáng khi đọc", isOn: $app.mangaReaderDefaults.keepScreenAwake)
                        .tint(app.theme.filledAccentColor)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Tốc độ tự cuộn truyện tranh")
                            Spacer()
                            Text("\(Int(app.mangaReaderDefaults.autoScrollSpeed)) pt/s")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.mangaReaderDefaults.autoScrollSpeed, in: 20...180, step: 5)
                            .tint(app.theme.filledAccentColor)
                    }
                } header: {
                    Label("Trình đọc Truyện tranh", systemImage: "book.pages")
                }

                Section {
                    Toggle("Tự bật dịch ảnh khi mở truyện", isOn: $app.mangaTranslationSettings.enabled)
                        .tint(app.theme.filledAccentColor)

                    Picker("Bộ dịch mặc định", selection: $app.mangaTranslationSettings.backendRaw) {
                        Text("AI Gateway (theo bối cảnh & bảng tên)").tag("aiGateway")
                        Text("Google Dịch miễn phí (nhanh)").tag("googleFree")
                    }

                    Picker("Tốc độ nhận diện OCR", selection: $app.mangaTranslationSettings.ocrSpeedRaw) {
                        Text("Chuẩn xác (Khuyên dùng)").tag("accurate")
                        Text("Siêu tốc").tag("fast")
                    }

                    Picker("Ngôn ngữ truyện gốc", selection: $app.mangaTranslationSettings.sourceLanguage) {
                        ForEach(MangaSourceLanguage.allCases) { lang in
                            Text(lang.label).tag(lang)
                        }
                    }

                    Picker("Kiểu che chữ thoại", selection: $app.mangaTranslationSettings.maskStyle) {
                        ForEach(MangaMaskStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }

                    if app.mangaTranslationSettings.maskStyle == .tightTextFit {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Độ mở rộng viền che chữ")
                                Spacer()
                                Text(String(format: "+%.1f px", app.mangaTranslationSettings.maskBorderPaddingPx))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                            Slider(value: $app.mangaTranslationSettings.maskBorderPaddingPx, in: 1.0...4.0, step: 0.5)
                                .tint(app.theme.filledAccentColor)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Cỡ chữ bản dịch")
                            Spacer()
                            Text(String(format: "%.0f%%", app.mangaTranslationSettings.fontSizeScale * 100))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.mangaTranslationSettings.fontSizeScale, in: 0.75...1.30, step: 0.05)
                            .tint(app.theme.filledAccentColor)
                    }

                    Toggle("AI tự chọn Font theo ngữ cảnh thoại", isOn: $app.mangaTranslationSettings.autoSelectRoleFonts)
                        .tint(app.theme.filledAccentColor)
                    Toggle("Dịch trước 2 trang kế tiếp", isOn: $app.mangaTranslationSettings.lookaheadEnabled)
                        .tint(app.theme.filledAccentColor)
                    Toggle("Hiển thị dịch hiệu ứng âm thanh (SFX)", isOn: $app.mangaTranslationSettings.showSFX)
                        .tint(app.theme.filledAccentColor)

                    Button {
                        HapticTap.light()
                        showFontStudio = true
                    } label: {
                        Label("Quản lý Font chữ & Vai trò thoại", systemImage: "textformat.abc")
                    }
                } header: {
                    Label("Dịch Truyện tranh OCR & Font AI", systemImage: "character.bubble")
                } footer: {
                    Text("Chế độ Che sát chữ +1–2px chỉ phủ gọn đúng vùng chữ OCR mà không làm mất tranh nền. Bảng tên & Bảng sửa lỗi nhân vật lưu riêng theo từng bộ truyện ngay trong thanh công cụ dịch.")
                }
            }

            // 4) Novel Reader & TTS Defaults
            if selectedSection == .all || selectedSection == .novel {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Cỡ chữ truyện chữ")
                            Spacer()
                            Text("\(Int(app.novelReaderDefaults.fontScale)) pt")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.novelReaderDefaults.fontScale, in: 14...30, step: 1)
                            .tint(app.theme.filledAccentColor)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Giãn dòng")
                            Spacer()
                            Text("\(Int(app.novelReaderDefaults.lineSpacing)) pt")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.novelReaderDefaults.lineSpacing, in: 2...22, step: 1)
                            .tint(app.theme.filledAccentColor)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Độ đậm văn bản")
                            Spacer()
                            Text("\(Int(app.novelReaderDefaults.textOpacity * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.novelReaderDefaults.textOpacity, in: 0.55...1.0, step: 0.05)
                            .tint(app.theme.filledAccentColor)
                    }

                    Toggle("Lật trang ngang (tắt = Cuộn liên tục Wattpad)", isOn: $app.novelReaderDefaults.pageMode)
                        .tint(app.theme.filledAccentColor)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Tốc độ tự cuộn truyện chữ")
                            Spacer()
                            Text("\(Int(app.novelReaderDefaults.autoScrollSpeed)) pt/s")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.novelReaderDefaults.autoScrollSpeed, in: 12...160, step: 4)
                            .tint(app.theme.filledAccentColor)
                    }

                    Picker("Công cụ dịch mặc định", selection: $app.novelReaderDefaults.translateEngineRaw) {
                        Text("AI Gateway").tag("aiGateway")
                        Text("Google Dịch").tag("googleWeb")
                        Text("DeepL").tag("deepLFree")
                        Text("Apple Offline").tag("appleOffline")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Tốc độ đọc giọng nói (TTS)")
                            Spacer()
                            Text(String(format: "%.2fx", app.novelReaderDefaults.ttsSpeed))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.novelReaderDefaults.ttsSpeed, in: 0.5...2.2, step: 0.05)
                            .tint(app.theme.filledAccentColor)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Cao độ giọng đọc (TTS Pitch)")
                            Spacer()
                            Text(String(format: "%.2fx", app.novelReaderDefaults.ttsPitch))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.novelReaderDefaults.ttsPitch, in: 0.6...1.5, step: 0.05)
                            .tint(app.theme.filledAccentColor)
                    }

                    Toggle("Tự biến điệu giọng khi đọc lời thoại", isOn: $app.novelReaderDefaults.ttsDialogueModulation)
                        .tint(app.theme.filledAccentColor)
                    Toggle("Trộn nhạc nền khi đọc TTS", isOn: $app.novelReaderDefaults.ttsMixMusic)
                        .tint(app.theme.filledAccentColor)
                    Toggle("Ưu tiên giọng đọc AI Cloud (TTS)", isOn: $app.novelReaderDefaults.ttsUseGateway)
                        .tint(app.theme.filledAccentColor)

                    Picker("Âm thanh môi trường khi đọc", selection: $app.novelAmbientSound) {
                        ForEach(NovelAmbientSound.allCases) { amb in
                            Text(amb.title).tag(amb)
                        }
                    }
                } header: {
                    Label("Trình đọc Truyện chữ & Giọng đọc TTS", systemImage: "text.book.closed")
                }
            }

            // 4.5) AI Dịch & Giọng đọc (TTS) Defaults
            if selectedSection == .all {
                Section {
                    if app.textCapableAIProviders.isEmpty {
                        NavigationLink(value: SettingsRoute.ai) {
                            Label("Chưa có AI dịch — chạm để thêm AI Provider", systemImage: "sparkles")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Picker("AI dịch văn bản mặc định", selection: Binding(
                            get: {
                                app.textCapableAIProviders.first(where: { $0.id == app.activeAIProviderID })?.id
                                    ?? app.textCapableAIProviders.first?.id
                                    ?? ""
                            },
                            set: { app.selectActiveAIProvider($0) }
                        )) {
                            ForEach(app.textCapableAIProviders) { prov in
                                Text("\(prov.label) · \(prov.effectiveTextModel)").tag(prov.id)
                            }
                        }
                    }

                    if app.ttsCapableAIProviders.isEmpty {
                        NavigationLink(value: SettingsRoute.ai) {
                            Label("Chưa có AI TTS — chạm để thêm model giọng đọc", systemImage: "waveform")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Picker("AI giọng đọc (TTS) mặc định", selection: Binding(
                            get: { app.activeTTSProviderInstance?.id ?? app.ttsCapableAIProviders.first?.id ?? "" },
                            set: { app.selectActiveTTSProvider($0) }
                        )) {
                            ForEach(app.ttsCapableAIProviders) { prov in
                                Text("\(prov.label) · \(prov.effectiveSpeechModel)").tag(prov.id)
                            }
                        }
                    }

                    let offlineVoices = AppModel.availableOfflineVoices()
                    Picker("Giọng Offline (iOS)", selection: $app.offlineTTSVoiceID) {
                        Text("Tự động (Tiếng Việt)").tag("")
                        ForEach(offlineVoices, id: \.identifier) { voice in
                            Text("\(voice.name) (\(voice.language))").tag(voice.identifier)
                        }
                    }
                } header: {
                    Label("AI Dịch & Giọng đọc (TTS)", systemImage: "sparkles.rectangle.stack")
                } footer: {
                    Text("Chọn nhanh AI dịch văn bản / phụ đề / lời nhạc và giọng đọc AI hoặc Offline mặc định cho toàn ứng dụng.")
                }
            }

            // 5) Explicit Save & Reset Controls
            Section {
                Button {
                    HapticTap.success()
                    app.persistSoon(immediate: true)
                    app.showHUD("Đã lưu toàn bộ cài đặt trình phát & trình đọc")
                } label: {
                    Label("Lưu ngay cài đặt trình phát & trình đọc", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.semibold))
                }

                Button(role: .destructive) {
                    confirmReset = true
                } label: {
                    Label("Khôi phục mặc định tất cả trình phát", systemImage: "arrow.counterclockwise")
                }
            } footer: {
                Text("Mọi thay đổi đều tự động lưu vào bộ nhớ thiết bị và đồng bộ ngay cho lần mở trình phát/trình đọc tiếp theo.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(MetallicCanvasBackground(animated: false))
        .navigationTitle("Trình phát & Trình đọc")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onAppear {
            guard !didLoadTorr else { return }
            didLoadTorr = true
            torrURLDraft = app.torrServerConfig.baseURL
            torrUserDraft = app.torrServerConfig.username
            torrPassDraft = TorrServerEngine.loadSavedPassword() ?? ""
        }
        .onChange(of: persistSnapshot) { _, _ in
            app.persistSoon()
        }
        .sheet(isPresented: $showFontStudio) {
            MangaFontRoleStudioSheet()
        }
        .confirmationDialog("Khôi phục mặc định tất cả cài đặt trình phát & trình đọc?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Khôi phục mặc định", role: .destructive) {
                app.cinemaDefaults = CinemaPlayerDefaults()
                app.mangaReaderDefaults = MangaReaderDefaults()
                app.novelReaderDefaults = NovelReaderDefaults()
                app.shortsDefaults = ShortsPlayerDefaults()
                app.mangaTranslationSettings = MangaTranslationSettings()
                app.cinemaAudioMode = .standard
                app.cinemaVolumeBoost = 1.0
                app.cinemaHLSAdBlockEnabled = true
                app.audioPlayerTemplate = .appleMusic
                app.audioLandscapeTemplate = .splitStudio
                app.audioSpatialMode = .normal
                app.audioSpeedPreset = .normal
                app.audioCrossfade = 3
                app.audioGaplessEnabled = true
                app.audioReplayGainEnabled = true
                app.audioAutomixEnabled = false
                app.audioLyricDisplayStyle = .standard
                app.audioLyricFontScale = 1.0
                app.lyricTranslationLanguage = .vi
                app.novelAmbientSound = .off
                app.offlineTTSVoiceID = ""
                app.persistSoon(immediate: true)
                app.showHUD("Đã khôi phục mặc định trình phát & trình đọc")
            }
            Button("Hủy", role: .cancel) {}
        }
    }

    private func testTorrServerConnection() {
        let cfg = TorrServerConfig(
            baseURL: torrURLDraft,
            username: torrUserDraft,
            autoPreload: app.torrServerConfig.autoPreload,
            preferVLC: app.torrServerConfig.preferVLC
        )
        let pass = torrPassDraft
        torrTesting = true
        torrTestStatus = nil
        Task {
            do {
                let ver = try await TorrServerEngine.ping(config: cfg, password: pass)
                torrTestStatus = "Kết nối thành công · \(ver)"
            } catch {
                torrTestStatus = "Lỗi: \(error.localizedDescription)"
            }
            torrTesting = false
        }
    }

    private func saveTorrServerSettings() {
        app.torrServerConfig.baseURL = torrURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        app.torrServerConfig.username = torrUserDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        TorrServerEngine.savePassword(torrPassDraft)
        app.persistSoon(immediate: true)
        HapticTap.success()
        torrTestStatus = app.torrServerConfig.isConfigured ? "Đã lưu cấu hình TorrServer" : "Đã xoá máy chủ TorrServer"
        app.showHUD(app.torrServerConfig.isConfigured ? "Đã lưu TorrServer" : "Đã xoá TorrServer")
    }

    private struct PersistSnapshot: Equatable {
        var cinema: CinemaPlayerDefaults
        var manga: MangaReaderDefaults
        var mangaTrans: MangaTranslationSettings
        var novel: NovelReaderDefaults
        var shorts: ShortsPlayerDefaults
        var cinemaAudioMode: CinemaAudioMode
        var cinemaVolumeBoost: Double
        var cinemaHLSAdBlock: Bool
        var audioTemplate: AudioPlayerTemplate
        var audioLandscape: AudioLandscapeTemplate
        var audioSpatial: SpatialAudioMode
        var audioSpeed: AudioSpeedPreset
        var audioCrossfade: Double
        var audioGapless: Bool
        var audioReplayGain: Bool
        var audioAutomix: Bool
        var lyricStyle: LyricDisplayStyle
        var lyricScale: Double
        var lyricLang: LyricTranslationLanguage
        var novelAmbient: NovelAmbientSound
        var torrServer: TorrServerConfig
        var offlineVoiceID: String
    }

    private var persistSnapshot: PersistSnapshot {
        PersistSnapshot(
            cinema: app.cinemaDefaults,
            manga: app.mangaReaderDefaults,
            mangaTrans: app.mangaTranslationSettings,
            novel: app.novelReaderDefaults,
            shorts: app.shortsDefaults,
            cinemaAudioMode: app.cinemaAudioMode,
            cinemaVolumeBoost: app.cinemaVolumeBoost,
            cinemaHLSAdBlock: app.cinemaHLSAdBlockEnabled,
            audioTemplate: app.audioPlayerTemplate,
            audioLandscape: app.audioLandscapeTemplate,
            audioSpatial: app.audioSpatialMode,
            audioSpeed: app.audioSpeedPreset,
            audioCrossfade: app.audioCrossfade,
            audioGapless: app.audioGaplessEnabled,
            audioReplayGain: app.audioReplayGainEnabled,
            audioAutomix: app.audioAutomixEnabled,
            lyricStyle: app.audioLyricDisplayStyle,
            lyricScale: app.audioLyricFontScale,
            lyricLang: app.lyricTranslationLanguage,
            novelAmbient: app.novelAmbientSound,
            torrServer: app.torrServerConfig,
            offlineVoiceID: app.offlineTTSVoiceID
        )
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
