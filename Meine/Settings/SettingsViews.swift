import AVFoundation
import Darwin
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Global Settings Root

enum SettingsRoute: Hashable {
    case sources
    case sourceDetail(SourceID)
    case network
    case history
    case appearance
    case tabMenuOrder
    case appIcons
    case playerReader
    case ai
    case localAI
    case security
    case cache
    case trash
    case wifiServer
    case performance
    case toolsHub
    case backup
    case linkedStorage
}

struct SettingsRootView: View {
    @Environment(AppModel.self) private var app
    @State private var settingsPath: [SettingsRoute] = []
    @State private var localAI: LocalAIModelManager?
    @State private var trashManager: LocalTrashManager?
    @State private var wifiServer: LocalWiFiWebDAVServer?
    @State private var thermalGovernor: ThermalGovernor?
    @State private var currentAppIconName: String?
    @State private var networkSummary: String = "Mặc định"
    @State private var securityAuditClean: Bool = true

    private var activeAppIcon: MeineAlternateAppIcon {
        guard let name = currentAppIconName else { return .primary }
        return MeineAlternateAppIcon(rawValue: name) ?? .primary
    }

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
                        route: .network,
                        symbol: "network.badge.shield.half.filled",
                        title: "Mạng (DNS & VPN)",
                        detail: networkSummary
                    )

                    settingsRow(
                        route: .history,
                        symbol: "clock.arrow.circlepath",
                        title: "Lịch sử & Tiến trình",
                        detail: app.progressByKey.isEmpty ? "Trống" : "\(app.progressByKey.count) mục"
                    )

                    settingsRow(
                        route: .appearance,
                        symbol: "sparkles.rectangle.stack",
                        title: "Giao diện & Chất liệu",
                        detail: app.theme.uiTemplate.title
                    )

                    settingsRow(
                        route: .tabMenuOrder,
                        symbol: "rectangle.3.group.bubble.left",
                        title: "Thứ tự & Ẩn/Hiện Tab chính",
                        detail: "\(app.orderedVisibleRootTabs.count)/\(MeineRootTab.allCases.count) tab"
                    )

                    settingsRow(
                        route: .appIcons,
                        symbol: "app.dashed",
                        title: "Biểu tượng ứng dụng",
                        detail: activeAppIcon.displayName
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
                        route: .localAI,
                        symbol: "cpu.fill",
                        title: "AI Cục bộ (Offline)",
                        detail: "\(localAI?.installedPackIDs.count ?? 0)/\(LocalAIModelCatalog.allPacks.count) mô hình"
                    )
                }
                .meineGlassListRow()

                Section("Công cụ, Tệp & Hệ thống") {
                    settingsRow(
                        route: .toolsHub,
                        symbol: "wrench.and.screwdriver.fill",
                        title: "Hộp công cụ Offline",
                        detail: app.hiddenRootTabs.contains(.tools) ? "Tab đang ẩn" : "16 công cụ",
                        subtitle: app.hiddenRootTabs.contains(.tools)
                            ? "Đang ẩn trên thanh Tab · Mở nhanh 16 công cụ cục bộ"
                            : "Ảnh, PDF, Video, Audio, QR, JSON, Markdown & SQLite"
                    )

                    settingsRow(
                        route: .trash,
                        symbol: "trash.fill",
                        title: "Thùng rác (30 ngày)",
                        detail: (trashManager?.itemCount ?? 0) > 0 ? (trashManager?.formattedTotalSize ?? "") : "",
                        subtitle: "\(trashManager?.itemCount ?? 0) mục · Tự dọn sau 30 ngày"
                    )

                    settingsRow(
                        route: .wifiServer,
                        symbol: "wifi",
                        title: "Máy chủ Wi-Fi / WebDAV",
                        detail: (wifiServer?.isRunning ?? false) ? "Đang bật" : "",
                        subtitle: wifiServer?.serverURLString ?? "Truyền file không dây qua trình duyệt & WebDAV"
                    )

                    settingsRow(
                        route: .performance,
                        symbol: "gauge.with.dots.needle.67percent",
                        title: "Hiệu năng, Nhiệt độ & RAM",
                        detail: thermalGovernor?.userMode.title ?? "Tự động"
                    )

                    settingsRow(
                        route: .cache,
                        symbol: "internaldrive",
                        title: "Bộ nhớ đệm",
                        detail: app.activeLinkedStorageProfile.map { "Kho: \($0.name)" }
                            ?? String(format: "%.1f GB", app.cacheQuotaGB)
                    )

                    settingsRow(
                        route: .security,
                        symbol: "lock.shield.fill",
                        title: "Bảo mật & Toàn vẹn",
                        detail: securityAuditClean ? "Đã bảo vệ" : "Cảnh báo"
                    )

                    settingsRow(
                        route: .backup,
                        symbol: "archivebox",
                        title: "Sao lưu",
                        detail: "Xuất & Khôi phục"
                    )
                }
                .meineGlassListRow()

                Section("Thông tin ứng dụng") {
                    HStack(spacing: 14) {
                        MeineIconBadge(
                            systemName: "app.badge.checkmark.fill",
                            tint: app.theme.filledAccentColor,
                            size: 32,
                            cornerRadius: app.theme.controlCornerRadius
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Phiên bản hiện tại")
                                .font(.body.weight(.medium))
                            Text(MeineAppVersionInfo.runtimeSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(MeineAppVersionInfo.displayString)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    .padding(.vertical, 2)
                }
                .meineGlassListRow()
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .meineTransparentNavigation()
            .contentMargins(.bottom, app.activeAudioItem != nil ? 156 : 96, for: .scrollContent)
            .trackTabBarScroll()
            .onScrollPhaseChange { _, phase in
                ScrollMotionGate.shared.isScrolling = phase.isScrolling
            }
            .onDisappear {
                ScrollMotionGate.shared.isScrolling = false
            }
            .onAppear {
                if localAI == nil { localAI = LocalAIModelManager.shared }
                if trashManager == nil { trashManager = LocalTrashManager.shared }
                if wifiServer == nil { wifiServer = LocalWiFiWebDAVServer.shared }
                if thermalGovernor == nil { thermalGovernor = ThermalGovernor.shared }
                networkSummary = MeineNetworkRoutingManager.shared.statusSummary()
                currentAppIconName = UIApplication.shared.alternateIconName
                securityAuditClean = MeineSecurityHardening.runAudit().isClean
            }
            .onReceive(NotificationCenter.default.publisher(for: MeineNetworkRoutingManager.didChangeNotification)) { _ in
                networkSummary = MeineNetworkRoutingManager.shared.statusSummary()
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: SettingsRoute.self) { route in
                SettingsDestinationRouterView(route: route)
            }
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private struct SettingsDestinationRouterView: View {
        let route: SettingsRoute

        var body: some View {
            switch route {
            case .sources:
                SourceManagerView()
            case .sourceDetail(let sourceID):
                SourceDetailManagementView(sourceID: sourceID)
            case .network:
                NetworkRoutingSettingsView()
                    .hidesMeineTabBar()
            case .history:
                HistoryPrivacySettingsView()
                    .hidesMeineTabBar()
            case .appearance:
                AppearanceMaterialSettingsView()
            case .tabMenuOrder:
                TabMenuOrderSettingsView()
            case .appIcons:
                AlternateAppIconsSettingsView()
            case .playerReader:
                PlayerReaderSettingsView()
            case .ai:
                ManageProvidersView()
                    .hidesMeineTabBar()
            case .localAI:
                LocalAIModelsView()
                    .hidesMeineTabBar()
            case .security:
                SecurityHardeningSettingsView()
                    .hidesMeineTabBar()
            case .cache:
                CacheQuotaView()
            case .trash:
                TrashBinView()
            case .wifiServer:
                WiFiWebDAVServerView()
            case .performance:
                PerformanceThermalSettingsView()
            case .toolsHub:
                MeineToolsHubBuilder.makeView(embedInNavigationStack: false)
                    .hidesMeineTabBar()
            case .backup:
                BackupRestoreView()
            case .linkedStorage:
                LinkedStorageSettingsView()
            }
        }
    }

    private func settingsRow(
        route: SettingsRoute,
        symbol: String,
        title: String,
        detail: String,
        subtitle: String? = nil
    ) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 14) {
                MeineIconBadge(
                    systemName: symbol,
                    tint: app.theme.filledAccentColor,
                    size: 36,
                    cornerRadius: app.theme.controlCornerRadius
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(.body, design: app.theme.uiTemplate.labelFontDesign).weight(.medium))
                        .foregroundStyle(app.theme.inkColor)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 6)

                if !detail.isEmpty {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 6)
            .frame(minHeight: 48)
        }
        .accessibilityLabel(subtitle.map { "\(title), \($0)" } ?? "\(title), \(detail)")
    }
}

private struct AppearanceMaterialSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var currentIconName: String? = UIApplication.shared.alternateIconName

    private var activeAppIcon: MeineAlternateAppIcon {
        guard let name = currentIconName else { return .primary }
        return MeineAlternateAppIcon(rawValue: name) ?? .primary
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                NavigationLink(value: SettingsRoute.appIcons) {
                    HStack(spacing: 14) {
                        Image(activeAppIcon.previewAssetName)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 46, height: 46)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Biểu tượng ứng dụng")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(app.theme.inkColor)
                            Text("Đang dùng: \(activeAppIcon.displayName) · \(MeineAlternateAppIcon.allCases.count) phong cách")
                                .font(.caption)
                                .foregroundStyle(app.theme.secondaryInkColor)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(app.theme.secondaryInkColor.opacity(0.75))
                    }
                    .padding(14)
                    .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
                }
                .buttonStyle(.plain)

                MeineAppearanceStudioView(showTitleHeader: false)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .navigationTitle("Giao diện & Chất liệu")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onAppear {
            currentIconName = UIApplication.shared.alternateIconName
        }
    }
}

// MARK: - 1. Source Manager (Per-Source Health, Individual Updates, URL/QR/Folder/ZIP)

private enum SourceManagerSheet: Identifiable {
    case creator

    var id: String { "creator" }
}

struct SourceManagerView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(ClipboardAutoImportCoordinator.autoImportStorageKey) private var autoImportClipboardOnForeground: Bool = true
    @State private var activeSheet: SourceManagerSheet?
    @State private var updatingAll = false
    @State private var pastingClipboard = false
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
        @Bindable var app = app
        List {
            Section("Nội dung") {
                Toggle(isOn: $app.showNSFWContent) {
                    Label("Hiện nội dung 18+ (NSFW)", systemImage: "eye.trianglebadge.exclamationmark")
                }
                .tint(app.theme.filledAccentColor)
            }

            Section {
                Toggle(isOn: $autoImportClipboardOnForeground) {
                    Label("Tự nạp từ bộ nhớ tạm", systemImage: "clipboard.fill")
                }
                .tint(app.theme.filledAccentColor)

                Button {
                    guard !pastingClipboard else { return }
                    HapticTap.medium()
                    pastingClipboard = true
                    Task {
                        await ClipboardAutoImportCoordinator.shared.pasteAndImportManually(app: app)
                        pastingClipboard = false
                    }
                } label: {
                    HStack {
                        Label("Dán nhiều nguồn từ bộ nhớ tạm", systemImage: "doc.on.clipboard.fill")
                        Spacer()
                        if pastingClipboard { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(pastingClipboard)
            } header: {
                Text("Bộ nhớ tạm")
            }

            Section("Nguồn") {
                Button {
                    activeSheet = .creator
                } label: {
                    Label("Thêm nguồn", systemImage: "sparkles.rectangle.stack.badge.plus")
                }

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

                    VStack(alignment: .leading, spacing: 6) {
                        NavigationLink(value: SettingsRoute.sourceDetail(source.id)) {
                            HStack(spacing: 12) {
                                Image(systemName: iconSym)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .background(Color(hex: accentHex), in: app.theme.controlShape())
                                    .opacity(runtime.isPaused ? 0.45 : 1.0)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(source.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(runtime.isPaused ? .secondary : .primary)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)

                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(healthColor(for: runtime))
                                            .frame(width: 7, height: 7)
                                        let displayCount: Int = {
                                            if case .healthy(_, let hc) = runtime.health {
                                                return max(source.catalog.count, hc)
                                            }
                                            return source.catalog.count
                                        }()
                                        Text(runtime.isPaused ? "Tạm dừng" : "\(displayCount) mục · \(methodLabel)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .layoutPriority(1)
                                        if source.hasNSFWUpstreams {
                                            Text("18+")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.red)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.red.opacity(0.14), in: Capsule())
                                                .fixedSize()
                                        }
                                        if source.passwordProtected {
                                            Image(systemName: app.unlocked.contains(source.id.rawValue) ? "lock.open.fill" : "lock.fill")
                                                .font(.caption2)
                                                .foregroundStyle(app.theme.warningColor)
                                                .fixedSize()
                                        }
                                    }

                                    if !runtime.isPaused, !runtime.health.isHealthy,
                                       let err = runtime.lastError ?? runtime.health.detailMessage, !err.isEmpty {
                                        Text("\(runtime.health.shortLabel) · \(err)")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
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
                                            .frame(width: 44, height: 44)
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(app.theme.filledAccentColor)
                                            .frame(width: 34, height: 34)
                                            .background(app.theme.filledAccentColor.opacity(0.12), in: Circle())
                                            .frame(width: 44, height: 44)
                                            .contentShape(Rectangle())
                                    }
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Cập nhật \(source.name)")
                            }
                            .padding(.vertical, 3)
                        }

                    }
                }
            } header: {
                Text("Quản lý tất cả nguồn (\(app.sources.count))")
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
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(app.theme.filledAccentColor)
                                .accessibilityLabel("Quét lại \(bm.name)")
                            }
                            Button(role: .destructive) {
                                app.deleteLocalBookmark(bm.id)
                            } label: {
                                Image(systemName: "trash")
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                            .accessibilityLabel("Gỡ \(bm.name)")
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .navigationTitle("Nguồn")
        .hidesMeineTabBar()
        .refreshable {
            _ = await app.syncDocumentsLibrarySources(force: true)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .creator:
                SourceImportSheet()
            }
        }
    }
}

// MARK: - 1B. Dedicated Per-Source Manager & Individual Updater (`SourceDetailManagementView` — Grouped by Upstream Method)

private enum SourceDetailModal: Identifiable {
    case webView(URL)
    case jsonEditor
    case apiPicker
    case googleDriveAuth
    case personalSourceAdd

    var id: String {
        switch self {
        case .webView(let u): return "web:\(u.absoluteString)"
        case .jsonEditor: return "jsonEditor"
        case .apiPicker: return "apiPicker"
        case .googleDriveAuth: return "googleDriveAuth"
        case .personalSourceAdd: return "personalSourceAdd"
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
        let urlOrServer = cfg["scriptURL"]?.string ?? cfg["torrServerURL"]?.string ?? cfg["url"]?.string ?? cfg["serverURL"]?.string
        if upstream.kind == .hentaiPark || upstream.kind == .vaxJS || upstream.kind == .meineMusic {
            self.primaryURL = cfg["scriptURL"]?.string ?? listOrBase ?? urlOrServer ?? ""
        } else {
            self.primaryURL = listOrBase ?? urlOrServer ?? ""
        }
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
        let scopedKey = cfg["authKeychainID"]?.string ?? (sourceIDRaw.isEmpty ? "" : "\(sourceIDRaw)::\(upstream.id)")
        let creds = (scopedKey.isEmpty ? nil : CloudHTTPAuthRegistry.loadCredentials(forKey: scopedKey))
            ?? (sourceIDRaw.isEmpty ? nil : CloudHTTPAuthRegistry.loadCredentials(forKey: sourceIDRaw))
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

        case .hentaiPark, .vaxJS, .meineMusic:
            if !pURL.isEmpty { dict["scriptURL"] = .string(pURL) }
            setOrRemove(&dict, key: "homepage", value: sourceURL)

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
                let scopedKey = "\(sourceIDRaw)::\(id)"
                CloudHTTPAuthRegistry.saveCredentials(
                    CloudAuthCredentials(username: u.isEmpty ? nil : u, password: p.isEmpty ? nil : p),
                    forKey: scopedKey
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
                    let scopedKey = "\(sourceIDRaw)::\(id)"
                    CloudHTTPAuthRegistry.saveCredentials(
                        CloudAuthCredentials(
                            username: u.isEmpty ? nil : u,
                            password: p.isEmpty ? nil : p,
                            token: t.isEmpty ? nil : t
                        ),
                        forKey: scopedKey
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
    @State private var googleDriveSignedIn = GoogleDriveAuthSession.shared.hasSignedInSession

    // Password dialog & 1-tap link swap dialog
    @State private var showPasswordAlert = false
    @State private var passwordModeUnlock = false
    @State private var passwordDraft = ""
    @State private var confirmDelete = false
    @State private var confirmClearSourceHistory = false
    @State private var showExcludeSourceHistoryDialog = false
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
            googleDriveSignedIn = GoogleDriveAuthSession.shared.hasSignedInSession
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
            case .apiPicker:
                if let src = source {
                    AddOrEditAPISheetView(source: src, app: app) {
                        if let updated = self.source {
                            didLoadFields = false
                            loadFields(from: updated)
                            didLoadFields = true
                        }
                    }
                }
            case .googleDriveAuth:
                GoogleDriveSignInSheet {
                    Task { @MainActor in
                        googleDriveSignedIn = GoogleDriveAuthSession.shared.hasSignedInSession
                        await DrivePublicResolver.invalidateAllCachedDirectURLs()
                        app.showHUD("Đã đăng nhập Google Drive — tăng hạn mức phát video & nhạc")
                    }
                }
            case .personalSourceAdd:
                PersonalSourceBuilderSheet(existingSourceID: sourceID) { _ in
                    if let updated = self.source {
                        didLoadFields = false
                        loadFields(from: updated)
                        didLoadFields = true
                    }
                }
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
            if let uid = swapUpstreamID,
               source?.upstreams.first(where: { $0.id == uid })?.hasUserDomainOverride == true {
                Button("Khôi phục link gốc") {
                    app.resetUpstreamURL(sourceID: sourceID, upstreamID: uid)
                    if let updated = source {
                        loadFields(from: updated)
                    }
                }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Nhập tên miền hoặc URL mới.")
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
        .confirmationDialog("Xoá toàn bộ lịch sử của nguồn này?", isPresented: $confirmClearSourceHistory, titleVisibility: .visible) {
            Button("Xoá lịch sử", role: .destructive) {
                app.clearProgressCompletely(forSource: sourceID)
                app.showHUD("Đã xoá lịch sử nguồn này")
            }
            Button("Huỷ", role: .cancel) {}
        }
        .confirmationDialog("Xoá luôn lịch sử cũ của nguồn này?", isPresented: $showExcludeSourceHistoryDialog, titleVisibility: .visible) {
            let count = app.progressCount(forSource: sourceID)
            Button("Xoá luôn (\(count))", role: .destructive) {
                app.setSourceExcludeFromHistory(sourceID, excluded: true, clearExisting: true)
                app.showHUD("Đã chặn lưu và xoá lịch sử cũ")
            }
            Button("Chỉ chặn lưu mới") {
                app.setSourceExcludeFromHistory(sourceID, excluded: true, clearExisting: false)
                app.showHUD("Đã chặn lưu lịch sử mới")
            }
            Button("Huỷ", role: .cancel) {}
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
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        Image(systemName: source.design?.iconSymbol ?? source.upstreams.first?.kind.symbol ?? "antenna.radiowaves.left.and.right")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 50, height: 50)
                            .background(Color(hex: source.design?.accentHex ?? "#177A94"), in: app.theme.controlShape())

                        VStack(alignment: .leading, spacing: 4) {
                            Text(source.name)
                                .font(.headline)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 6) {
                                Circle().fill(healthColor).frame(width: 8, height: 8)
                                Text(runtime.isPaused ? "Đang tạm dừng" : runtime.health.shortLabel)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(healthColor)
                                    .lineLimit(1)
                                if !source.upstreams.isEmpty {
                                    Text("· \(activeCount)/\(source.upstreams.count) đang bật")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            HStack(spacing: 6) {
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
                            .lineLimit(1)
                        }
                    }

                    let displayError = (runtime.lastError?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                        ? runtime.lastError
                        : runtime.health.detailMessage
                    if !runtime.isPaused, let err = displayError, !err.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(.orange)
                                Text(err)
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            HStack {
                                Spacer()
                                Button {
                                    guard !updating else { return }
                                    HapticTap.light()
                                    updating = true
                                    Task {
                                        _ = await app.updateSource(source.id)
                                        updating = false
                                    }
                                } label: {
                                    Label(updating ? "Đang thử lại…" : "Thử lại", systemImage: "arrow.clockwise")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                                }
                                .buttonStyle(.borderless)
                                .disabled(updating)
                            }
                        }
                        .padding(10)
                        .background(
                            Color.orange.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.orange.opacity(0.24), lineWidth: 0.75)
                        )
                    }
                }
                .padding(.vertical, 4)
            }

            // 2) Simple Quick Controls
            Section("Điều khiển nhanh") {
                Button {
                    HapticTap.medium()
                    activeModal = .personalSourceAdd
                } label: {
                    HStack {
                        Label("Thêm thể loại / nguồn (Đa nền tảng)", systemImage: "sparkles.rectangle.stack.badge.plus")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    HapticTap.medium()
                    activeModal = .apiPicker
                } label: {
                    HStack {
                        Label("Thêm / Đổi API", systemImage: "plus.app.fill")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }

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
                    "Tạm dừng nguồn",
                    isOn: Binding(
                        get: { runtime.isPaused },
                        set: { paused in
                            app.setSourcePaused(source.id, paused: paused)
                        }
                    )
                )
                .tint(app.theme.filledAccentColor)

                Toggle(
                    "Không lưu lịch sử xem",
                    isOn: Binding(
                        get: { app.isSourceExcludedFromHistory(source.id) },
                        set: { excluded in
                            if excluded && app.progressCount(forSource: source.id) > 0 {
                                showExcludeSourceHistoryDialog = true
                            } else {
                                app.setSourceExcludeFromHistory(source.id, excluded: excluded)
                            }
                        }
                    )
                )
                .tint(app.theme.filledAccentColor)

                Button(role: .destructive) {
                    HapticTap.light()
                    confirmClearSourceHistory = true
                } label: {
                    HStack {
                        Label("Xoá lịch sử nguồn này", systemImage: "clock.badge.xmark")
                        Spacer()
                        let count = app.progressCount(forSource: source.id)
                        if count > 0 {
                            Text("\(count)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Button {
                    HapticTap.light()
                    app.clearCacheForSource(source.id)
                } label: {
                    Label("Xóa bộ nhớ đệm chi tiết & ảnh", systemImage: "sparkles.rectangle.stack")
                }
            }

            if source.upstreams.contains(where: { $0.kind == .googleDrivePublic }) {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: googleDriveSignedIn ? "checkmark.shield.fill" : "person.crop.circle.badge.exclamationmark")
                            .foregroundStyle(googleDriveSignedIn ? .green : .orange)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(googleDriveSignedIn ? "Đã đăng nhập Google Drive" : "Chế độ ẩn danh")
                                .font(.subheadline.weight(.semibold))
                            Text(
                                googleDriveSignedIn
                                    ? "Lưu trong Keychain · tăng hạn mức 24 giờ."
                                    : "Đăng nhập để tăng hạn mức tải 24 giờ."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)

                    Button {
                        HapticTap.medium()
                        activeModal = .googleDriveAuth
                    } label: {
                        Label(
                            googleDriveSignedIn ? "Đổi tài khoản Google Drive" : "Đăng nhập Google Drive",
                            systemImage: "person.crop.circle.badge.checkmark"
                        )
                        .font(.subheadline.weight(.semibold))
                    }

                    if googleDriveSignedIn {
                        Button(role: .destructive) {
                            HapticTap.light()
                            Task {
                                await GoogleDriveWebDataStoreHelper.clearWebDataStoreAndSignOut()
                                await DrivePublicResolver.invalidateAllCachedDirectURLs()
                                googleDriveSignedIn = false
                                app.showHUD("Đã đăng xuất Google Drive")
                            }
                        } label: {
                            Label("Đăng xuất Google Drive", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    }
                } header: {
                    Text("Tài khoản Google Drive")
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
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(app.theme.filledAccentColor.opacity(0.12), in: app.theme.pillShape())
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.borderless)
                            }

                            let siteExcluded = app.isSourceExcludedFromHistory(source.id)
                                || app.isUpstreamExcludedFromHistory(sourceID: source.id, upstreamID: up.id)
                            Button {
                                HapticTap.light()
                                if app.isSourceExcludedFromHistory(source.id) {
                                    app.showHUD("Nguồn đang bật không lưu lịch sử")
                                    return
                                }
                                let next = !app.isUpstreamExcludedFromHistory(sourceID: source.id, upstreamID: up.id)
                                app.setUpstreamExcludeFromHistory(sourceID: source.id, upstreamID: up.id, excluded: next)
                                app.showHUD(next ? "Đã tắt lưu lịch sử: \(up.displayTitle)" : "Đã bật lưu lịch sử: \(up.displayTitle)")
                            } label: {
                                Image(systemName: siteExcluded ? "clock.badge.xmark" : "clock")
                                    .font(.subheadline)
                                    .foregroundStyle(siteExcluded ? Color.orange : Color.secondary)
                                    .frame(width: 38, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(siteExcluded ? "Bật lưu lịch sử \(up.displayTitle)" : "Tắt lưu lịch sử \(up.displayTitle)")

                            Button(role: .destructive) {
                                HapticTap.light()
                                app.removeUpstream(sourceID: source.id, upstreamID: up.id)
                                if let updated = self.source { loadFields(from: updated) }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.subheadline)
                                    .foregroundStyle(.red)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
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
                            Label("Thêm API (REST/JSON)", systemImage: "bolt.horizontal.circle")
                        }
                        Button { addUpstream(kind: .vbookJS) } label: {
                            Label("Thêm tiện ích vBook (.zip)", systemImage: "puzzlepiece.extension")
                        }
                        Button { addUpstream(kind: .iptvM3U) } label: {
                            Label("Thêm IPTV M3U/M3U8", systemImage: "tv.and.mediabox")
                        }
                        Button { addUpstream(kind: .xtreamCodes) } label: {
                            Label("Thêm Xtream Codes", systemImage: "antenna.radiowaves.left.and.right")
                        }
                        Button { addUpstream(kind: .torrServer) } label: {
                            Label("Thêm TorrServer", systemImage: "externaldrive.connected.to.line.below")
                        }
                        Button { addUpstream(kind: .directMedia) } label: {
                            Label("Thêm Link Phát trực tiếp", systemImage: "play.circle")
                        }
                    } label: {
                        Label("Thêm luồng", systemImage: "plus.circle")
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
                    ClipboardAutoImportCoordinator.copyToPasteboard(rawJSONDraft)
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
        .background(Color.clear)
        .meineTransparentNavigation()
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

            case .hentaiPark, .vaxJS, .meineMusic:
                monoField("URL script plugin (.js)", text: binding.primaryURL)
                monoField("Trang web gốc (homepage)", text: binding.sourceURL)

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
    @State private var selectedSection: SettingsSection = .cinema
    @State private var showFontStudio = false
    @State private var confirmReset = false

    @State private var torrURLDraft = ""
    @State private var torrUserDraft = ""
    @State private var torrPassDraft = ""
    @State private var torrTesting = false
    @State private var torrTestStatus: String? = nil
    @State private var didLoadTorr = false

    enum SettingsSection: String, CaseIterable, Identifiable {
        case cinema = "Phim"
        case audio = "Nhạc"
        case manga = "Truyện"
        case novel = "Chữ"
        var id: String { rawValue }
    }

    private let cinemaRates: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    private let holdToSpeedRates: [Float] = [1.25, 1.5, 2.0, 2.5, 3.0, 4.0]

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

            Section {
                if app.textCapableAIProviders.isEmpty {
                    NavigationLink {
                        ManageProvidersView()
                    } label: {
                        Label("Kết nối AI dịch & tóm tắt…", systemImage: "sparkles")
                    }
                } else {
                    Picker("AI dịch mặc định", selection: Binding(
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

                    if let activeProv = app.textCapableAIProviders.first(where: { $0.id == app.activeAIProviderID }) ?? app.textCapableAIProviders.first,
                       activeProv.textModels.count > 1 {
                        Picker("Model AI", selection: Binding(
                            get: { activeProv.effectiveTextModel },
                            set: { nextModel in
                                var updated = activeProv
                                updated.selectedModel = nextModel
                                app.upsertAIProvider(updated, setActiveIfFirst: false)
                            }
                        )) {
                            ForEach(activeProv.textModels, id: \.self) { m in
                                Text(m).tag(m)
                            }
                        }
                    }

                    NavigationLink {
                        ManageProvidersView()
                    } label: {
                        Label("Quản lý AI & Giọng nói (OAuth / API Key / TTS)", systemImage: "slider.horizontal.3")
                            .font(.subheadline)
                    }
                }
            } header: {
                Label("AI Dịch & Giọng đọc đang dùng", systemImage: "sparkles")
            }

            // 1) Cinema & IPTV Defaults
            if selectedSection == .cinema {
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

                    Picker("Tốc độ nhấn giữ", selection: $app.cinemaDefaults.holdToSpeedRate) {
                        ForEach(holdToSpeedRates, id: \.self) { rate in
                            Text(String(format: "%.2gx", rate)).tag(rate)
                        }
                    }

                    Picker("Âm thanh rạp (DSP / EQ)", selection: $app.cinemaAudioMode) {
                        ForEach(CinemaAudioMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    Picker("Chế độ phụ đề", selection: $app.cinemaDefaults.subtitleDisplayModeRaw) {
                        ForEach(SubtitleDisplayMode.allCases) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }

                    Toggle("Phụ đề HDR", isOn: $app.cinemaDefaults.hdrSubtitleEnabled)
                        .tint(app.theme.filledAccentColor)

                    Picker("Tốc độ khung hình MicroDVD (.sub)", selection: $app.cinemaDefaults.microDVDFPSRaw) {
                        ForEach(MicroDVDFPSOption.allCases) { opt in
                            Text(opt.title).tag(opt.rawValue)
                        }
                    }

                    Toggle("Nhớ tốc độ phát theo từng phim", isOn: $app.cinemaDefaults.rememberPerSeriesPlaybackSpeed)
                        .tint(app.theme.filledAccentColor)

                    Toggle("Nhớ lựa chọn phụ đề", isOn: $app.cinemaDefaults.rememberSubtitleSelection)
                        .tint(app.theme.filledAccentColor)

                    Toggle("Lọc quảng cáo HLS", isOn: $app.cinemaHLSAdBlockEnabled)
                        .tint(app.theme.filledAccentColor)

                    Toggle("Tự bỏ qua Intro & chuyển tập", isOn: $app.cinemaDefaults.smartSkipEnabled)
                        .tint(app.theme.filledAccentColor)

                    DisclosureGroup("Tuỳ chỉnh phụ đề, IPTV & nâng cao") {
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

                        Toggle("Ưu tiên VLC cho kênh IPTV Live", isOn: $app.cinemaDefaults.iptvPreferVLCForLive)
                            .tint(app.theme.filledAccentColor)

                        Toggle("Tự kết nối lại IPTV khi mất luồng", isOn: $app.cinemaDefaults.iptvAutoReconnect)
                            .tint(app.theme.filledAccentColor)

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

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Vị trí hiển thị phụ đề (từ đáy)")
                                Spacer()
                                Text("\(Int(app.cinemaDefaults.subtitleVerticalOffsetPercent))%")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $app.cinemaDefaults.subtitleVerticalOffsetPercent, in: 2...85, step: 1)
                                .tint(app.theme.filledAccentColor)
                        }

                        Toggle("Shorts: Tự chuyển video kế tiếp", isOn: $app.shortsDefaults.autoScrollNext)
                            .tint(app.theme.filledAccentColor)
                        Toggle("Shorts: Chế độ xem tối giản", isOn: $app.shortsDefaults.cleanMode)
                            .tint(app.theme.filledAccentColor)
                    }
                } header: {
                    Label("Trình phát Phim & IPTV", systemImage: "film.stack")
                }

                Section {
                    Toggle("Bật thuyết minh phụ đề mặc định", isOn: $app.cinemaDefaults.subtitleDubbingEnabled)
                        .tint(app.theme.filledAccentColor)

                    Picker("Nguồn giọng thuyết minh", selection: $app.cinemaDefaults.subtitleDubbingUseAI) {
                        Text("Giọng thường (Offline iOS)").tag(false)
                        Text("Giọng AI").tag(true)
                    }

                    if app.cinemaDefaults.subtitleDubbingUseAI {
                        if app.ttsCapableAIProviders.isEmpty {
                            NavigationLink {
                                ManageProvidersView()
                            } label: {
                                Label("Thêm nhà cung cấp giọng AI (TTS)…", systemImage: "sparkles")
                                    .font(.subheadline)
                            }
                        } else {
                            Picker("Nhà cung cấp giọng AI", selection: Binding(
                                get: { app.activeTTSProviderInstance?.id ?? app.ttsCapableAIProviders.first?.id ?? "" },
                                set: { app.selectActiveTTSProvider($0) }
                            )) {
                                ForEach(app.ttsCapableAIProviders) { prov in
                                    Text("\(prov.label) · \(prov.effectiveSpeechModel)").tag(prov.id)
                                }
                            }
                            if let activeTTS = app.activeTTSProviderInstance {
                                let presets = AIVoicePreset.presets(forInstance: activeTTS)
                                if !presets.isEmpty {
                                    Picker("Giọng AI thuyết minh", selection: Binding(
                                        get: {
                                            let cur = app.cinemaDefaults.subtitleDubbingAIVoiceOverride.trimmingCharacters(in: .whitespacesAndNewlines)
                                            return cur.isEmpty ? activeTTS.ttsVoiceID : cur
                                        },
                                        set: { next in
                                            app.cinemaDefaults.subtitleDubbingAIVoiceOverride = next
                                            if activeTTS.vendor == .localOnDevice {
                                                LocalAIModelManager.shared.preferredLocalTTSVoice = next
                                            }
                                            app.persistSoon()
                                        }
                                    )) {
                                        ForEach(presets) { p in
                                            Text("\(p.name) · \(p.subtitle)").tag(p.id)
                                        }
                                    }
                                }
                            }
                        }
                    } else {
                        let offlineVoices = AppModel.availableOfflineVoices()
                        Picker("Giọng thường (iOS)", selection: $app.offlineTTSVoiceID) {
                            Text("Tự động (Tiếng Việt)").tag("")
                            ForEach(offlineVoices, id: \.identifier) { voice in
                                Text("\(voice.name) (\(voice.language))").tag(voice.identifier)
                            }
                        }
                    }

                    DisclosureGroup("Nâng cao thuyết minh (TTS)") {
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
                    }
                } header: {
                    Label("Thuyết minh Phụ đề (AI & Giọng thường)", systemImage: "waveform.and.mic")
                }

                Section {
                    DisclosureGroup("TorrServer P2P") {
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
                    }
                } footer: {
                    Text("Dùng cho torrent, magnet và Stremio.")
                }
            }

            // 2) Music & Lyrics Defaults
            if selectedSection == .audio {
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
                            Text("Crossfade")
                            Spacer()
                            Text(app.audioCrossfade <= 0.1 ? "Tắt" : "\(Int(app.audioCrossfade)) giây")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $app.audioCrossfade, in: 0...12, step: 1)
                            .tint(app.theme.filledAccentColor)
                    }

                    Toggle("Phát liên tục (Gapless)", isOn: $app.audioGaplessEnabled)
                        .tint(app.theme.filledAccentColor)

                    Toggle("Cân bằng âm lượng", isOn: $app.audioReplayGainEnabled)
                        .tint(app.theme.filledAccentColor)

                    Toggle("AutoMix", isOn: $app.audioAutomixEnabled)
                        .tint(app.theme.filledAccentColor)

                    DisclosureGroup("Tuỳ chỉnh lời bài hát") {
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
                    }
                } header: {
                    Label("Trình phát Nhạc & Lời bài hát", systemImage: "music.note.list")
                }
            }

            // 3) Manga Reader & OCR Translation Defaults
            if selectedSection == .manga {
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

                    DisclosureGroup("Nâng cao hiển thị & tự cuộn") {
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

                        Toggle("Đảo màu ban đêm", isOn: $app.mangaReaderDefaults.smartInvert)
                            .tint(app.theme.filledAccentColor)
                        Toggle("Làm nét ảnh", isOn: $app.mangaReaderDefaults.enhanceUnsharp)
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
                    }
                } header: {
                    Label("Trình đọc Truyện tranh", systemImage: "book.pages")
                }

                Section {
                    Toggle("Tự bật dịch ảnh khi mở truyện", isOn: $app.mangaTranslationSettings.enabled)
                        .tint(app.theme.filledAccentColor)

                    Picker("Bộ dịch mặc định", selection: $app.mangaTranslationSettings.backendRaw) {
                        Text("AI Gateway").tag("aiGateway")
                        Text("Google Dịch").tag("googleFree")
                    }

                    Picker("Tốc độ nhận diện OCR", selection: $app.mangaTranslationSettings.ocrSpeedRaw) {
                        Text("Chuẩn xác").tag("accurate")
                        Text("Siêu tốc").tag("fast")
                    }

                    Picker("Ngôn ngữ truyện gốc", selection: $app.mangaTranslationSettings.sourceLanguage) {
                        ForEach(MangaSourceLanguage.allCases) { lang in
                            Text(lang.label).tag(lang)
                        }
                    }

                    Button {
                        HapticTap.light()
                        showFontStudio = true
                    } label: {
                        Label("Quản lý Font chữ & Vai trò thoại", systemImage: "textformat.abc")
                    }

                    DisclosureGroup("Chi tiết OCR & Che chữ") {
                        Picker("Kiểu che chữ thoại", selection: $app.mangaTranslationSettings.maskStyle) {
                            ForEach(MangaMaskStyle.uiChoices) { style in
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
                    }
                } header: {
                    Label("Dịch Truyện tranh OCR & Font AI", systemImage: "character.bubble")
                }
            }

            // 4) Novel Reader & TTS Defaults
            if selectedSection == .novel {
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

                    Toggle("Lật trang ngang", isOn: $app.novelReaderDefaults.pageMode)
                        .tint(app.theme.filledAccentColor)

                    Picker("Công cụ dịch mặc định", selection: $app.novelReaderDefaults.translateEngineRaw) {
                        Text("AI Gateway").tag("aiGateway")
                        Text("QuickTrans").tag("quickTrans")
                        Text("Google Dịch").tag("googleWeb")
                        Text("DeepL").tag("deepLFree")
                        Text("Apple Offline").tag("appleOffline")
                    }

                    Picker("Âm thanh môi trường khi đọc", selection: $app.novelAmbientSound) {
                        ForEach(NovelAmbientSound.allCases) { amb in
                            Text(amb.title).tag(amb)
                        }
                    }

                    DisclosureGroup("Giãn dòng, lề trang, độ đậm & tự cuộn") {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Lề ngang")
                                Spacer()
                                Text("\(Int(app.novelReaderDefaults.horizontalMargin)) pt")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $app.novelReaderDefaults.horizontalMargin, in: 8...56, step: 2)
                                .tint(app.theme.filledAccentColor)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Lề dọc")
                                Spacer()
                                Text("\(Int(app.novelReaderDefaults.verticalMargin)) pt")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $app.novelReaderDefaults.verticalMargin, in: 8...64, step: 2)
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
                    }

                    DisclosureGroup("Nâng cao giọng đọc (TTS)") {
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
                    }
                } header: {
                    Label("Trình đọc Truyện chữ & Giọng đọc TTS", systemImage: "text.book.closed")
                }
            }

            // 5) Reset Controls (Mọi thay đổi tự động lưu tức thì)
            Section {
                Button(role: .destructive) {
                    confirmReset = true
                } label: {
                    Label("Khôi phục mặc định tất cả trình phát", systemImage: "arrow.counterclockwise")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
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
                                } ?? "WebDAV, Nextcloud, Alist, S3/R2, SFTP/FTP/NFS hoặc Tệp iPhone"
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
        }
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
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
    @State private var editingProfileID: String? = nil
    @State private var draftKind: LinkedStorageTargetKind = .googleDrive
    @State private var draftName: String = ""
    @State private var draftPolicy: LinkedStoragePolicy = .mirror
    @State private var draftEndpoint: String = ""
    @State private var draftPort: String = ""
    @State private var draftTLSMode: String = "explicitTLS"
    @State private var draftShareName: String = ""
    @State private var draftBasePath: String = "/MeineDownloads"
    @State private var draftBucket: String = ""
    @State private var draftRegion: String = "auto"
    @State private var draftS3VirtualHosted: Bool = false
    @State private var draftUsername: String = ""
    @State private var draftPassword: String = ""
    @State private var draftPrivateKeyPEM: String = ""
    @State private var draftKeyPassphrase: String = ""
    @State private var draftToken: String = ""
    @State private var draftRefreshToken: String = ""
    @State private var draftTokenExpiresAt: Date? = nil
    @State private var draftOAuthClientID: String = ""
    @State private var draftAccountEmail: String = ""
    @State private var draftProviderRegion: String = "us"
    @State private var draftAccessKey: String = ""
    @State private var draftSecretKey: String = ""
    @State private var draftBookmarkBase64: String? = nil
    @State private var draftBookmarkLabel: String? = nil
    @State private var draftAutoUpload: Bool = true
    @State private var authorizingOAuth = false
    @State private var showPikPakSignIn = false
    @State private var testing = false
    @State private var testFeedback: (ok: Bool, message: String)? = nil
    @State private var lanDiscovery = NearbySMBDiscoveryService()

    var body: some View {
        Form {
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
                                HapticTap.light()
                                beginEditing(profile)
                            } label: {
                                Image(systemName: "pencil.circle")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Sửa \(profile.name)")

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
                HStack {
                    Label("Thiết bị SMB / WebDAV gần đây (Mạng LAN)", systemImage: "bonjour")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        HapticTap.light()
                        if lanDiscovery.isScanning {
                            lanDiscovery.stopScanning()
                        } else {
                            lanDiscovery.startScanning()
                        }
                    } label: {
                        Text(lanDiscovery.isScanning ? "Dừng quét" : "Quét mạng LAN")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                    .buttonStyle(.plain)
                }

                if lanDiscovery.devices.isEmpty {
                    HStack(spacing: 8) {
                        if lanDiscovery.isScanning {
                            ProgressView().controlSize(.small)
                        }
                        Text(lanDiscovery.isScanning ? "Đang dò NAS / Mac / Windows trong cùng Wi-Fi…" : "Bấm \"Quét mạng LAN\" để tự tìm NAS, Mac hoặc máy tính chia sẻ SMB/WebDAV.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(lanDiscovery.devices) { device in
                        Button {
                            HapticTap.selection()
                            resetDraft()
                            draftName = device.name
                            draftKind = device.serviceType == "_smb._tcp" ? .sftp : .webdav
                            draftEndpoint = device.serviceType == "_smb._tcp" ? device.suggestedHost : "http://\(device.suggestedHost):\(device.defaultPort)"
                            draftPort = "\(device.defaultPort)"
                            showAddForm = true
                            app.showHUD("Đã điền máy chủ \(device.name) (\(device.suggestedHost))")
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: device.serviceType == "_smb._tcp" ? "externaldrive.connected.to.line.below" : "server.rack")
                                    .foregroundStyle(app.theme.filledAccentColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("\(device.protocolBadge) · \(device.suggestedHost)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("Điền nhanh")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            } footer: {
                Text("Tự động phát hiện các thiết bị quảng bá Bonjour `_smb._tcp` và `_webdav._tcp` trong mạng Wi-Fi cục bộ.")
            }

            Section {
                Button {
                    HapticTap.light()
                    if showAddForm {
                        showAddForm = false
                        resetDraft()
                    } else {
                        resetDraft()
                        showAddForm = true
                    }
                } label: {
                    Label(
                        showAddForm ? (editingProfileID == nil ? "Thu gọn biểu mẫu thêm kho" : "Hủy sửa kho") : "Thêm kho Drive / Cloud / NAS mới",
                        systemImage: showAddForm ? "chevron.up.circle" : "plus.circle.fill"
                    )
                }
            }

            if showAddForm {
                Section(editingProfileID == nil ? "Loại kho lưu trữ" : "Chỉnh sửa kho lưu trữ") {
                    Picker("Dịch vụ / Giao thức", selection: $draftKind) {
                        ForEach(LinkedStorageTargetKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    .onChange(of: draftKind) { _, nextKind in
                        applyKindDefaults(nextKind)
                    }
                    TextField("Tên gợi nhớ (VD: Google Drive, NAS SFTP, FTP, NFS)", text: $draftName)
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
                    case .googleDrive, .oneDrive, .dropbox:
                        TextField("Thư mục lưu trên mây (VD: /MeineDownloads)", text: $draftBasePath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("OAuth Client ID / App Key (PKCE)", text: $draftOAuthClientID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            runOAuthPKCESignIn()
                        } label: {
                            HStack(spacing: 8) {
                                if authorizingOAuth {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "person.badge.key.fill")
                                }
                                Text(draftToken.isEmpty ? "Đăng nhập \(draftKind.shortTitle) (OAuth PKCE)" : "Đăng nhập lại \(draftKind.shortTitle)")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(authorizingOAuth || draftOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if !draftAccountEmail.isEmpty {
                            Label("Tài khoản: \(draftAccountEmail)", systemImage: "checkmark.seal.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                        SecureField("Hoặc dán Bearer Access Token thủ công", text: $draftToken)
                        SecureField("Refresh Token (tuỳ chọn, tự gia hạn)", text: $draftRefreshToken)

                    case .pikpak:
                        HStack(spacing: 10) {
                            Image(systemName: PikPakAuthSession.shared.hasSignedInSession ? "checkmark.circle.fill" : "bolt.shield")
                                .foregroundStyle(PikPakAuthSession.shared.hasSignedInSession ? .green : .orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(PikPakAuthSession.shared.hasSignedInSession ? "Đã kết nối PikPak" : "Chưa đăng nhập PikPak")
                                    .font(.subheadline.weight(.semibold))
                                Text(PikPakAuthSession.shared.accountDisplayLabel)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Button {
                            HapticTap.light()
                            showPikPakSignIn = true
                        } label: {
                            Label(
                                PikPakAuthSession.shared.hasSignedInSession ? "Đổi tài khoản / Xác minh PikPak" : "Đăng nhập PikPak (Torrent & Stream)",
                                systemImage: "person.crop.circle.badge.checkmark"
                            )
                            .fontWeight(.semibold)
                        }
                        TextField("Thư mục mặc định (mặc định: /MeineDownloads)", text: $draftBasePath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                    case .yandexDisk:
                        TextField("Endpoint (mặc định: https://webdav.yandex.com)", text: $draftEndpoint)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Thư mục đích (VD: /MeineDownloads)", text: $draftBasePath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Email / Tài khoản Yandex (cho WebDAV)", text: $draftUsername)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Mật khẩu ứng dụng Yandex", text: $draftPassword)
                        SecureField("Hoặc Yandex OAuth Token (REST API)", text: $draftToken)

                    case .pcloud:
                        Picker("Khu vực máy chủ pCloud", selection: $draftProviderRegion) {
                            Text("US (webdav.pcloud.com)").tag("us")
                            Text("EU (ewebdav.pcloud.com)").tag("eu")
                        }
                        .onChange(of: draftProviderRegion) { _, reg in
                            draftEndpoint = reg == "eu" ? "https://ewebdav.pcloud.com" : "https://webdav.pcloud.com"
                        }
                        TextField("Endpoint WebDAV", text: $draftEndpoint)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Thư mục đích (VD: /MeineDownloads)", text: $draftBasePath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Email pCloud", text: $draftUsername)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Mật khẩu pCloud", text: $draftPassword)
                        SecureField("Hoặc Access Token (REST API)", text: $draftToken)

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
                        TextField(
                            draftKind == .nextcloud ? "URL Nextcloud (VD: https://cloud.domain — tự tìm DAV)" : "URL WebDAV (VD: https://nas.domain/dav)",
                            text: $draftEndpoint
                        )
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

                    case .alist, .megaAlist:
                        TextField("URL Alist / OpenList (VD: https://drive.example.com)", text: $draftEndpoint)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField(
                            draftKind == .megaAlist ? "Đường dẫn mount (VD: /mega hoặc /terabox)" : "Thư mục đích trên Alist (VD: /MeineDownloads)",
                            text: $draftBasePath
                        )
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
                        Toggle("Dùng Virtual-Hosted Style (bucket.endpoint)", isOn: $draftS3VirtualHosted)
                            .tint(app.theme.filledAccentColor)
                        TextField("Access Key ID", text: $draftAccessKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Secret Access Key", text: $draftSecretKey)

                    case .sftp:
                        TextField("Host / Địa chỉ IP (VD: 192.168.1.50 hoặc sftp.domain.com)", text: $draftEndpoint)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Cổng (mặc định: 22)", text: $draftPort)
                            .keyboardType(.numberPad)
                        TextField("Thư mục đích (VD: /MeineDownloads hoặc /)", text: $draftBasePath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Tên đăng nhập SSH (VD: root, ubuntu)", text: $draftUsername)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Mật khẩu SSH (tuỳ chọn nếu dùng Private Key)", text: $draftPassword)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Private Key PEM (OpenSSH / Ed25519 — tuỳ chọn)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextEditor(text: $draftPrivateKeyPEM)
                                .font(.system(.caption2, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .frame(minHeight: 78)
                                .padding(6)
                                .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        SecureField("Passphrase của Private Key (tuỳ chọn)", text: $draftKeyPassphrase)

                    case .ftp:
                        TextField("Host / Địa chỉ IP (VD: 192.168.1.50 hoặc ftp.domain.com)", text: $draftEndpoint)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Picker("Chế độ bảo mật TLS", selection: $draftTLSMode) {
                            Text("Plain").tag("plain")
                            Text("Explicit FTPS").tag("explicitTLS")
                            Text("Implicit FTPS").tag("implicitTLS")
                        }
                        .onChange(of: draftTLSMode) { oldMode, newMode in
                            guard editingProfileID == nil else { return }
                            let oldDefault = oldMode == "implicitTLS" ? "990" : "21"
                            if draftPort.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draftPort == oldDefault {
                                draftPort = newMode == "implicitTLS" ? "990" : "21"
                            }
                        }
                        TextField("Cổng (mặc định: \(draftTLSMode == "implicitTLS" ? "990" : "21"))", text: $draftPort)
                            .keyboardType(.numberPad)
                        TextField("Thư mục đích (VD: /MeineDownloads hoặc /)", text: $draftBasePath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Tên đăng nhập (để trống: anonymous)", text: $draftUsername)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Mật khẩu FTP", text: $draftPassword)

                    case .nfs:
                        TextField("Host / Địa chỉ IP NAS (VD: 192.168.1.50)", text: $draftEndpoint)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Cổng NFSv3 (mặc định: 2049)", text: $draftPort)
                            .keyboardType(.numberPad)
                        TextField("Đường dẫn Export / Share (VD: /volume1/media)", text: $draftShareName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Thư mục con đích (VD: /MeineDownloads)", text: $draftBasePath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        HStack(spacing: 12) {
                            TextField("UID (mặc định: 0)", text: $draftUsername)
                                .keyboardType(.numberPad)
                            TextField("GID (mặc định: 0)", text: $draftPassword)
                                .keyboardType(.numberPad)
                        }
                    }

                    if editingProfileID != nil {
                        Text("Để trống mật khẩu / khóa để giữ thông tin cũ.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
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
                                Text("Kiểm tra kết nối")
                            }
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                        .disabled(testing)

                        Button {
                            saveDraftProfile()
                        } label: {
                            Text(editingProfileID == nil ? "Lưu & Kích hoạt" : "Cập nhật kho")
                        }
                        .buttonStyle(MeineButtonStyle(.primary, compact: true))
                        .disabled(testing)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .navigationTitle("Kho lưu trữ liên kết")
        .hidesMeineTabBar()
        .onDisappear {
            lanDiscovery.stopScanning()
        }
        .sheet(isPresented: $showPikPakSignIn) {
            PikPakWebAuthSheet(
                title: "Đăng nhập PikPak",
                subtitle: "Đăng nhập tài khoản PikPak để hỗ trợ Torrent & Kho Cloud",
                startURL: URL(string: "https://mypikpak.com/drive/all")!
            ) { ok in
                if ok {
                    let email = PikPakAuthSession.shared.currentSession()?.emailOrLabel ?? ""
                    if !email.isEmpty { draftAccountEmail = email }
                    if draftName.isEmpty { draftName = "PikPak" }
                    testFeedback = (true, "Đã đồng bộ phiên PikPak (\(PikPakAuthSession.shared.accountDisplayLabel))")
                }
            }
        }
    }

    private func applyKindDefaults(_ kind: LinkedStorageTargetKind) {
        guard editingProfileID == nil else { return }
        switch kind {
        case .yandexDisk:
            if draftEndpoint.isEmpty { draftEndpoint = "https://webdav.yandex.com" }
        case .pcloud:
            draftProviderRegion = "us"
            if draftEndpoint.isEmpty { draftEndpoint = "https://webdav.pcloud.com" }
        case .megaAlist:
            if draftBasePath == "/MeineDownloads" { draftBasePath = "/mega" }
        case .sftp:
            draftPort = "22"
        case .ftp:
            draftTLSMode = "explicitTLS"
            draftPort = "21"
        case .nfs:
            draftPort = "2049"
            if draftShareName.isEmpty { draftShareName = "/export" }
        default:
            break
        }
    }

    private func beginEditing(_ profile: LinkedStorageProfile) {
        editingProfileID = profile.id
        draftKind = profile.kind
        draftName = profile.name
        draftPolicy = profile.policy
        draftEndpoint = profile.endpointURL ?? ""
        draftPort = profile.port.map(String.init) ?? ""
        draftTLSMode = profile.tlsMode ?? "explicitTLS"
        draftShareName = profile.shareName ?? ""
        draftBasePath = profile.remoteBasePath
        draftBucket = profile.bucket ?? ""
        draftRegion = profile.region ?? "auto"
        draftS3VirtualHosted = profile.s3VirtualHostedStyle
        draftOAuthClientID = profile.oauthClientID ?? ""
        draftAccountEmail = profile.accountEmail ?? ""
        draftProviderRegion = profile.providerRegion ?? "us"
        draftBookmarkBase64 = profile.bookmarkBase64
        draftBookmarkLabel = profile.bookmarkBase64 != nil ? profile.name : nil
        draftAutoUpload = profile.autoUploadOnDownload
        let existingSec = LinkedStorageVault.load(for: profile.id)
        draftUsername = existingSec?.username ?? ""
        draftPassword = ""
        draftPrivateKeyPEM = ""
        draftKeyPassphrase = ""
        draftToken = ""
        draftRefreshToken = ""
        draftTokenExpiresAt = existingSec?.tokenExpiresAt
        draftAccessKey = existingSec?.accessKeyID ?? ""
        draftSecretKey = ""
        testFeedback = nil
        showAddForm = true
    }

    private func runOAuthPKCESignIn() {
        authorizingOAuth = true
        testFeedback = nil
        let kind = draftKind
        let clientID = draftOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { @MainActor in
            defer { authorizingOAuth = false }
            do {
                let res = try await CloudOAuthPKCECoordinator.shared.authorize(kind: kind, clientID: clientID)
                draftToken = res.accessToken
                if let r = res.refreshToken, !r.isEmpty { draftRefreshToken = r }
                draftTokenExpiresAt = res.expiresAt
                if let em = res.accountEmail, !em.isEmpty {
                    draftAccountEmail = em
                    if draftName.isEmpty { draftName = "\(kind.shortTitle) (\(em))" }
                }
                testFeedback = (true, "Đăng nhập \(kind.shortTitle) thành công!")
            } catch {
                testFeedback = (false, error.localizedDescription)
            }
        }
    }

    private func buildDraft() -> (LinkedStorageProfile, LinkedStorageSecret) {
        let cleanName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        let existingSecret = editingProfileID.flatMap { LinkedStorageVault.load(for: $0) }
        let effectiveEndpoint: String? = {
            let trimmed = draftEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            if draftKind == .yandexDisk { return "https://webdav.yandex.com" }
            if draftKind == .pcloud { return draftProviderRegion == "eu" ? "https://ewebdav.pcloud.com" : "https://webdav.pcloud.com" }
            return nil
        }()
        let isRemoteProtocol = (draftKind == .sftp || draftKind == .ftp || draftKind == .nfs)
        let parsedPort: Int? = {
            guard isRemoteProtocol else { return nil }
            let trimmed = draftPort.trimmingCharacters(in: .whitespacesAndNewlines)
            if let explicit = Int(trimmed), (1...65_535).contains(explicit) {
                return explicit
            }
            switch draftKind {
            case .sftp: return 22
            case .ftp: return draftTLSMode == "implicitTLS" ? 990 : 21
            case .nfs: return 2049
            default: return nil
            }
        }()
        let cleanShareName: String? = {
            guard draftKind == .nfs else { return nil }
            let trimmed = draftShareName.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }()
        let cleanPrivateKey = draftPrivateKeyPEM.trimmingCharacters(in: .whitespacesAndNewlines)

        let profile = LinkedStorageProfile(
            id: editingProfileID ?? UUID().uuidString,
            name: cleanName.isEmpty ? draftKind.shortTitle : cleanName,
            kind: draftKind,
            policy: draftPolicy,
            endpointURL: (draftKind.requiresEndpoint || draftKind == .yandexDisk || draftKind == .pcloud) ? effectiveEndpoint : nil,
            remoteBasePath: draftBasePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "/MeineDownloads" : draftBasePath,
            bucket: draftKind == .s3 ? draftBucket.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            region: draftKind == .s3 ? (draftRegion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "auto" : draftRegion) : nil,
            relativeDocumentsSubpath: draftKind == .localDocuments ? draftBasePath.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) : nil,
            bookmarkBase64: draftKind == .localBookmark ? draftBookmarkBase64 : nil,
            autoUploadOnDownload: draftAutoUpload,
            s3VirtualHostedStyle: draftKind == .s3 ? draftS3VirtualHosted : false,
            oauthClientID: draftOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : draftOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines),
            accountEmail: draftAccountEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : draftAccountEmail.trimmingCharacters(in: .whitespacesAndNewlines),
            providerRegion: draftKind == .pcloud ? draftProviderRegion : nil,
            port: parsedPort,
            tlsMode: draftKind == .ftp ? draftTLSMode : nil,
            shareName: cleanShareName
        )
        let secret = LinkedStorageSecret(
            username: draftUsername.isEmpty ? existingSecret?.username : draftUsername,
            password: draftPassword.isEmpty ? existingSecret?.password : draftPassword,
            token: draftToken.isEmpty ? existingSecret?.token : draftToken,
            accessKeyID: draftAccessKey.isEmpty ? existingSecret?.accessKeyID : draftAccessKey,
            secretAccessKey: draftSecretKey.isEmpty ? existingSecret?.secretAccessKey : draftSecretKey,
            refreshToken: draftRefreshToken.isEmpty ? existingSecret?.refreshToken : draftRefreshToken,
            tokenExpiresAt: draftTokenExpiresAt ?? existingSecret?.tokenExpiresAt,
            oauthClientID: draftOAuthClientID.isEmpty ? existingSecret?.oauthClientID : draftOAuthClientID,
            privateKeyPEM: cleanPrivateKey.isEmpty ? existingSecret?.privateKeyPEM : cleanPrivateKey,
            keyPassphrase: draftKeyPassphrase.isEmpty ? existingSecret?.keyPassphrase : draftKeyPassphrase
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
            testFeedback = (false, "Nhập Host / URL máy chủ.")
            return
        }
        if profile.kind == .localBookmark, profile.bookmarkBase64 == nil {
            testFeedback = (false, "Chọn một thư mục.")
            return
        }
        if profile.kind == .s3 {
            if (profile.bucket ?? "").isEmpty {
                testFeedback = (false, "Nhập tên Bucket.")
                return
            }
            if (secret.accessKeyID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (secret.secretAccessKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                testFeedback = (false, "Nhập Access Key và Secret Key.")
                return
            }
        }
        if profile.kind == .sftp {
            if (secret.username ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                testFeedback = (false, "Nhập tên đăng nhập SSH cho SFTP.")
                return
            }
        }
        if profile.kind == .nfs {
            if (profile.shareName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                testFeedback = (false, "Nhập đường dẫn Export / Share cho NFS (VD: /volume1/media).")
                return
            }
        }
        if profile.kind == .pikpak && !PikPakAuthSession.shared.hasSignedInSession {
            testFeedback = (false, "Cần đăng nhập PikPak.")
            return
        }
        app.saveLinkedStorageProfile(profile, secret: secret, activate: true)
        app.showHUD(editingProfileID == nil ? "Đã liên kết kho \(profile.name)" : "Đã cập nhật kho \(profile.name)")
        showAddForm = false
        resetDraft()
    }

    private func resetDraft() {
        editingProfileID = nil
        draftName = ""
        draftEndpoint = ""
        draftPort = ""
        draftTLSMode = "explicitTLS"
        draftShareName = ""
        draftBasePath = "/MeineDownloads"
        draftBucket = ""
        draftRegion = "auto"
        draftS3VirtualHosted = false
        draftUsername = ""
        draftPassword = ""
        draftPrivateKeyPEM = ""
        draftKeyPassphrase = ""
        draftToken = ""
        draftRefreshToken = ""
        draftTokenExpiresAt = nil
        draftOAuthClientID = ""
        draftAccountEmail = ""
        draftProviderRegion = "us"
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
                Text("Chỉ sao lưu Kho riêng tư khi đã mở khóa.")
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
        .background(Color.clear)
        .meineTransparentNavigation()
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
        }
    }

    private func exportNow() {
        guard pin.count >= 6 else {
            app.showError("Mã PIN tối thiểu 6 ký tự.")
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

// MARK: - Promoted Thêm / Đổi API Sheet (Zero-Typing JSON Key-Picker + Scoped Keychain Credentials)

private struct AddOrEditAPISheetView: View {
    let source: SourceManifest
    let app: AppModel
    var onApplied: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var selectedUpstreamID: String = "__new__"
    @State private var upstreamName = ""
    @State private var upstreamCategory = ""
    @State private var defaultKind: MediaKind = .cinema
    @State private var endpointURL = ""
    @State private var searchURL = ""
    @State private var itemsPath = ""
    @State private var titleKey = "name|title"
    @State private var coverKey = "poster_url|cover|thumb_url"
    @State private var streamKey = "url|stream_url|link_m3u8"
    @State private var detailKey = "slug|detail_url"
    @State private var bearerToken = ""
    @State private var customHeaderLine = ""
    @State private var coverBaseURL = ""
    @State private var probing = false
    @State private var probeResult: DynamicAPIProbeResult? = nil
    @State private var didSeed = false

    private var restUpstreams: [UpstreamDescriptor] {
        source.upstreams.filter {
            $0.kind == .rest || $0.kind == .graphql || $0.kind == .mangadex || $0.kind == .cuutruyen || $0.kind == .otruyen || $0.kind == .suwayomi
        }
    }

    private func detectedNativeMangaKind(for rawURL: String) -> UpstreamKind? {
        let cleaned = rawURL
            .replacingOccurrences(of: "{", with: "")
            .replacingOccurrences(of: "}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = cleaned.lowercased()
        let host = URL(string: cleaned)?.host?.lowercased() ?? ""
        if host == "mangadex.org" || host.hasSuffix(".mangadex.org") || lower.contains("api.mangadex.org") {
            return .mangadex
        }
        if host.contains("cuutruyen") || lower.contains("cuutruyen.net") || lower.contains("hetcuutruyen.net") {
            return .cuutruyen
        }
        if host == "otruyenapi.com" || host == "otruyen.cc" || host.hasSuffix(".otruyen.cc") {
            return .otruyen
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if !restUpstreams.isEmpty {
                    Section("Chế độ") {
                        Picker("Mục tiêu API", selection: $selectedUpstreamID) {
                            Text("Thêm API mới vào nguồn này").tag("__new__")
                            ForEach(restUpstreams, id: \.id) { up in
                                Text("Đổi: \(up.displayTitle)").tag(up.id)
                            }
                        }
                        .onChange(of: selectedUpstreamID) { _, nextID in
                            loadUpstream(id: nextID)
                        }
                    }
                }

                Section("Điểm cuối JSON / REST API") {
                    TextField("Tên hiển thị (ví dụ: KKPhim / MangaDex / API Dự phòng)", text: $upstreamName)
                    TextField("Nhóm mục (ví dụ: Phim · Truyện tranh · Nhạc)", text: $upstreamCategory)
                    Picker("Loại nội dung mặc định", selection: $defaultKind) {
                        ForEach(MediaKind.allCases) { k in
                            Text(k.accessibilityName).tag(k)
                        }
                    }
                    TextField("List URL (https://api.example.com/list?page={page})", text: $endpointURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.system(.caption, design: .monospaced))
                    TextField("Search URL (tùy chọn · hỗ trợ {query})", text: $searchURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                    TextField("Cover Base URL (tùy chọn · https://cdn...)", text: $coverBaseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))

                    Button {
                        runProbe()
                    } label: {
                        HStack {
                            Label(probing ? "Đang dò cấu trúc JSON…" : "Kiểm tra & Gợi ý khóa JSON", systemImage: "wand.and.stars")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if probing { ProgressView().controlSize(.small) }
                        }
                    }
                    .disabled(probing || endpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if let probe = probeResult {
                    Section("Kết quả dò API") {
                        if let err = probe.errorMessage {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        } else {
                            HStack {
                                Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                                Text("HTTP \(probe.httpStatus) · Nhận diện \(probe.sampleCount) mục mẫu")
                                    .font(.caption.weight(.semibold))
                            }
                        }

                        if !probe.detectedTopKeys.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Chọn khóa danh sách (itemsPath)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(probe.detectedTopKeys, id: \.self) { key in
                                            keyChip(key, isSelected: itemsPath == key) {
                                                itemsPath = key
                                                runProbe(usingPath: key)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        if !probe.detectedItemKeys.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                chipPickerRow(label: "Tiêu đề (title)", keys: probe.detectedItemKeys, selection: $titleKey)
                                chipPickerRow(label: "Ảnh bìa (coverURL)", keys: probe.detectedItemKeys, selection: $coverKey)
                                chipPickerRow(label: "Link phát (streamURL)", keys: probe.detectedItemKeys, selection: $streamKey)
                                chipPickerRow(label: "Trang chi tiết (detailURL)", keys: probe.detectedItemKeys, selection: $detailKey)
                            }
                        }
                    }
                }

                Section("Ánh xạ trường dữ liệu") {
                    TextField("itemsPath (ví dụ: data.items)", text: $itemsPath)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                    TextField("title (ví dụ: name|title)", text: $titleKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                    TextField("coverURL", text: $coverKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                    TextField("streamURL", text: $streamKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                    TextField("detailURL", text: $detailKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                }

                Section("Xác thực riêng cho API này (Keychain)") {
                    SecureField("Bearer Token / API Key (lưu riêng theo nguồn & API)", text: $bearerToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Header tùy chỉnh (Authorization: Bearer ...)", text: $customHeaderLine)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                }
            }
            .navigationTitle("Thêm / Đổi API")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu & Tải") {
                        applyAndHydrate()
                    }
                    .fontWeight(.semibold)
                    .disabled(endpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                guard !didSeed else { return }
                didSeed = true
                defaultKind = source.catalog.first?.kind
                    ?? (source.upstreams.contains(where: { $0.kind == .mangadex || $0.kind == .cuutruyen || $0.kind == .wpManga }) ? .manga : .cinema)
                upstreamCategory = defaultKind.accessibilityName
                if let firstRest = restUpstreams.first {
                    selectedUpstreamID = firstRest.id
                    loadUpstream(id: firstRest.id)
                }
            }
        }
    }

    @ViewBuilder
    private func keyChip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            action()
        } label: {
            Text(title)
                .font(.caption2.monospaced().weight(isSelected ? .bold : .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .foregroundStyle(isSelected ? .white : .primary)
                .background(
                    isSelected ? AnyShapeStyle(app.theme.filledAccentColor) : AnyShapeStyle(Color.secondary.opacity(0.14)),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func chipPickerRow(label: String, keys: [String], selection: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(keys, id: \.self) { k in
                        keyChip(k, isSelected: selection.wrappedValue == k) {
                            selection.wrappedValue = k
                        }
                    }
                }
            }
        }
    }

    private func loadUpstream(id: String) {
        guard id != "__new__", let up = source.upstreams.first(where: { $0.id == id }) else {
            upstreamName = ""
            endpointURL = ""
            searchURL = ""
            itemsPath = ""
            bearerToken = ""
            return
        }
        let cfg = up.config.object ?? [:]
        upstreamName = up.name ?? cfg["name"]?.string ?? cfg["sourceName"]?.string ?? ""
        upstreamCategory = up.category ?? cfg["category"]?.string ?? defaultKind.accessibilityName
        endpointURL = cfg["listURL"]?.string ?? cfg["baseURL"]?.string ?? cfg["serverURL"]?.string ?? cfg["url"]?.string ?? ""
        searchURL = cfg["searchURL"]?.string ?? ""
        itemsPath = cfg["itemsPath"]?.string ?? ""
        coverBaseURL = cfg["coverBaseURL"]?.string ?? ""
        if let dk = cfg["defaultKind"]?.string.flatMap(MediaKind.parseFlexible) {
            defaultKind = dk
        } else if up.kind == .mangadex || up.kind == .cuutruyen || up.kind == .otruyen || up.kind == .suwayomi {
            defaultKind = .manga
        }
        if let m = cfg["mapping"]?.object {
            titleKey = m["title"]?.string ?? titleKey
            coverKey = m["coverURL"]?.string ?? coverKey
            streamKey = m["streamURL"]?.string ?? streamKey
            detailKey = m["detailURL"]?.string ?? detailKey
        }
        let scoped = CloudHTTPAuthRegistry.loadCredentials(forKey: "\(source.id.rawValue)::\(up.id)")
        bearerToken = scoped?.token ?? ""
    }

    private func parsedHeaders() -> [String: String] {
        var hdrs: [String: String] = [:]
        let tok = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tok.isEmpty {
            hdrs["Authorization"] = tok.lowercased().hasPrefix("bearer ") ? tok : "Bearer \(tok)"
        }
        for line in customHeaderLine.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let idx = trimmed.firstIndex(of: ":") else { continue }
            let k = String(trimmed[..<idx]).trimmingCharacters(in: .whitespaces)
            let v = String(trimmed[trimmed.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
            if !k.isEmpty && !v.isEmpty { hdrs[k] = v }
        }
        return hdrs
    }

    private func runProbe(usingPath overridePath: String? = nil) {
        let raw = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        probing = true
        let hdrs = parsedHeaders()
        Task {
            let res = await DynamicAPIMapper.probeEndpoint(urlString: raw, headers: hdrs, preferredItemsPath: overridePath)
            await MainActor.run {
                probing = false
                probeResult = res
                if overridePath == nil, let suggested = res.suggestedItemsPath, itemsPath.isEmpty {
                    itemsPath = suggested
                }
            }
        }
    }

    private func applyAndHydrate() {
        let cleanEndpoint = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanEndpoint.isEmpty else { return }
        let existingUpstream = (selectedUpstreamID == "__new__")
            ? nil
            : source.upstreams.first(where: { $0.id == selectedUpstreamID })
        let upID = existingUpstream?.id ?? "api-\(UUID().uuidString.prefix(6).lowercased())"
        let hostTitle = URL(string: cleanEndpoint.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: ""))?.host ?? "Custom API"
        let displayName = upstreamName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? hostTitle : upstreamName.trimmingCharacters(in: .whitespacesAndNewlines)

        let inferredKind: UpstreamKind = {
            if let native = detectedNativeMangaKind(for: cleanEndpoint) {
                return native
            }
            if let existing = existingUpstream, existing.kind == .suwayomi {
                return .suwayomi
            }
            return .rest
        }()
        let effectiveKind: MediaKind = (inferredKind == .mangadex || inferredKind == .cuutruyen || inferredKind == .otruyen || inferredKind == .suwayomi)
            ? .manga
            : defaultKind
        let cat = upstreamCategory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? effectiveKind.accessibilityName : upstreamCategory.trimmingCharacters(in: .whitespacesAndNewlines)

        var cfg: [String: JSONValue] = existingUpstream?.config.object ?? [:]
        cfg["name"] = .string(displayName)
        cfg["sourceName"] = .string(displayName)
        cfg["category"] = .string(cat)
        cfg["defaultKind"] = .string(effectiveKind.rawValue)
        cfg["authKeychainID"] = .string("\(source.id.rawValue)::\(upID)")

        switch inferredKind {
        case .mangadex:
            cfg["baseURL"] = .string(LiveMangaSourceEngine.normalizedMangaDexAPIBase(cleanEndpoint))
            if cfg["lang"]?.string?.isEmpty != false { cfg["lang"] = .string("vi") }
        case .cuutruyen:
            cfg["baseURL"] = .string(LiveMangaSourceEngine.normalizedCuuTruyenAPIBase(cleanEndpoint))
            if cfg["lang"]?.string?.isEmpty != false { cfg["lang"] = .string("vi") }
        case .otruyen:
            cfg["baseURL"] = .string(cleanEndpoint)
            if cfg["lang"]?.string?.isEmpty != false { cfg["lang"] = .string("vi") }
        case .suwayomi:
            cfg["serverURL"] = .string(cleanEndpoint)
        default:
            cfg["listURL"] = .string(cleanEndpoint)
            cfg["mapping"] = .object([
                "id": .string("slug|id|_id"),
                "title": .string(titleKey.trimmingCharacters(in: .whitespacesAndNewlines)),
                "coverURL": .string(coverKey.trimmingCharacters(in: .whitespacesAndNewlines)),
                "streamURL": .string(streamKey.trimmingCharacters(in: .whitespacesAndNewlines)),
                "detailURL": .string(detailKey.trimmingCharacters(in: .whitespacesAndNewlines))
            ])
            let cleanItems = itemsPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanItems.isEmpty { cfg["itemsPath"] = .string(cleanItems) }
            let cleanSearch = searchURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanSearch.isEmpty { cfg["searchURL"] = .string(cleanSearch) }
            let cleanCoverBase = coverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanCoverBase.isEmpty { cfg["coverBaseURL"] = .string(cleanCoverBase) }
        }

        let hdrs = parsedHeaders()
        let tok = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tok.isEmpty || !hdrs.isEmpty {
            let scopedKey = "\(source.id.rawValue)::\(upID)"
            let extraHdrs = hdrs.filter { $0.key.lowercased() != "authorization" }
            CloudHTTPAuthRegistry.saveCredentials(
                CloudAuthCredentials(
                    token: tok.isEmpty ? nil : tok,
                    customHeaders: extraHdrs.isEmpty ? nil : extraHdrs
                ),
                forKey: scopedKey
            )
            if !extraHdrs.isEmpty {
                cfg["headers"] = .object(extraHdrs.mapValues { .string($0) })
            }
        }

        let descriptor = UpstreamDescriptor(
            id: upID,
            kind: inferredKind,
            config: .object(cfg),
            name: displayName,
            category: cat,
            isNSFW: existingUpstream?.isNSFW ?? false,
            enabled: true
        )

        var updatedSource = source
        if let idx = updatedSource.upstreams.firstIndex(where: { $0.id == upID }) {
            updatedSource.upstreams[idx] = descriptor
        } else {
            updatedSource.upstreams.append(descriptor)
        }
        app.updateSourceManifest(updatedSource)
        app.clearBrowseStates(for: updatedSource.id)
        var selectedSet = app.effectiveUpstreamIDs(for: updatedSource)
        selectedSet.insert(upID)
        app.setSelectedUpstreamIDs(selectedSet, for: updatedSource.id, autoHydrate: false)
        HapticTap.success()
        dismiss()
        onApplied()
        let targetIDs = selectedSet
        Task {
            await BrowsePageCache.shared.clear(sourceID: updatedSource.id.rawValue)
            await SourceGenreCache.shared.clear(sourceID: updatedSource.id.rawValue)
            if UpstreamRunner.supportsBrowseTabs(for: updatedSource, includeNSFW: app.effectiveShowNSFW(for: updatedSource.id), upstreamIDs: targetIDs) {
                await app.loadBrowseTabAndWait(sourceID: updatedSource.id, upstreamIDs: targetIDs, reset: true)
            } else {
                await app.rehydrateSource(updatedSource.id, force: true, upstreamIDs: Set([upID]))
            }
        }
    }
}

// MARK: - History & Per-Source/Site Exclusion Settings

struct HistoryPrivacySettingsView: View {
    private struct HistoryClearTarget: Identifiable {
        let id = UUID()
        let sourceID: SourceID
        let upstreamID: String?
        let title: String
        let count: Int
    }

    private struct HistoryExcludePrompt: Identifiable {
        let id = UUID()
        let sourceID: SourceID
        let upstreamID: String?
        let title: String
        let existingCount: Int
    }

    @Environment(AppModel.self) private var app
    @State private var searchQuery: String = ""
    @State private var confirmClearAll = false
    @State private var pendingClearTarget: HistoryClearTarget? = nil
    @State private var pendingExcludePrompt: HistoryExcludePrompt? = nil
    @State private var expandedSourceIDs: Set<String> = []

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var sourcesWithHistory: [(source: SourceManifest, count: Int)] {
        app.sources.compactMap { src in
            let count = app.progressCount(forSource: src.id)
            return count > 0 ? (src, count) : nil
        }
    }

    private var filteredSources: [SourceManifest] {
        let q = trimmedQuery
        guard !q.isEmpty else { return app.sources }
        return app.sources.filter { src in
            src.name.localizedCaseInsensitiveContains(q)
                || src.upstreams.contains { $0.enabled && $0.displayTitle.localizedCaseInsensitiveContains(q) }
        }
    }

    private var excludedSummary: String {
        var sourceCount = 0
        var siteCount = 0
        for src in app.sources {
            if app.isSourceExcludedFromHistory(src.id) {
                sourceCount += 1
            } else {
                let excluded = app.sourceRuntimeByID[src.id.rawValue]?.historyExcludedUpstreamIDs ?? []
                siteCount += src.upstreams.filter { excluded.contains($0.id) }.count
            }
        }
        var parts: [String] = ["\(app.progressByKey.count) mục đã lưu"]
        if sourceCount > 0 { parts.append("\(sourceCount) nguồn tắt lưu") }
        if siteCount > 0 { parts.append("\(siteCount) trang tắt lưu") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        List {
            clearHistorySection
            exclusionSection
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .contentMargins(.bottom, app.activeAudioItem != nil ? 156 : 48, for: .scrollContent)
        .navigationTitle("Lịch sử & Tiến trình")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Xoá sạch toàn bộ lịch sử xem/đọc?",
            isPresented: $confirmClearAll,
            titleVisibility: .visible
        ) {
            Button("Xoá sạch tất cả", role: .destructive) {
                app.clearAllProgressCompletely()
                app.showHUD("Đã xoá sạch lịch sử")
            }
            Button("Huỷ", role: .cancel) {}
        }
        .confirmationDialog(
            pendingClearTarget.map { "Xoá toàn bộ lịch sử của \($0.title)?" } ?? "",
            isPresented: Binding(
                get: { pendingClearTarget != nil },
                set: { if !$0 { pendingClearTarget = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingClearTarget
        ) { target in
            Button(target.count > 0 ? "Xoá (\(target.count))" : "Xoá lịch sử", role: .destructive) {
                app.clearProgressCompletely(forSource: target.sourceID, upstreamID: target.upstreamID)
                app.showHUD("Đã xoá lịch sử \(target.title)")
                pendingClearTarget = nil
            }
            Button("Huỷ", role: .cancel) {
                pendingClearTarget = nil
            }
        }
        .confirmationDialog(
            pendingExcludePrompt.map {
                $0.upstreamID == nil
                    ? "Xoá luôn lịch sử cũ của nguồn này?"
                    : "Xoá luôn lịch sử cũ của \($0.title)?"
            } ?? "",
            isPresented: Binding(
                get: { pendingExcludePrompt != nil },
                set: { if !$0 { pendingExcludePrompt = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingExcludePrompt
        ) { prompt in
            Button("Xoá luôn (\(prompt.existingCount))", role: .destructive) {
                applyExclude(prompt, clearExisting: true)
                pendingExcludePrompt = nil
            }
            Button("Chỉ chặn lưu mới") {
                applyExclude(prompt, clearExisting: false)
                pendingExcludePrompt = nil
            }
            Button("Huỷ", role: .cancel) {
                pendingExcludePrompt = nil
            }
        }
    }

    private var clearHistorySection: some View {
        let withHistory = sourcesWithHistory
        return Section("Xoá lịch sử") {
            HStack(spacing: 12) {
                MeineIconBadge(
                    systemName: "clock.arrow.circlepath",
                    tint: app.theme.filledAccentColor,
                    size: 36,
                    cornerRadius: app.theme.controlCornerRadius
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tiến trình xem & đọc")
                        .font(.subheadline.weight(.semibold))
                    Text(excludedSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 2)

            Button(role: .destructive) {
                HapticTap.light()
                confirmClearAll = true
            } label: {
                Label("Xoá sạch toàn bộ lịch sử", systemImage: "trash.fill")
                    .font(.subheadline.weight(.semibold))
            }

            if !withHistory.isEmpty {
                Menu {
                    ForEach(withHistory, id: \.source.id) { entry in
                        Button(role: .destructive) {
                            HapticTap.light()
                            pendingClearTarget = HistoryClearTarget(
                                sourceID: entry.source.id,
                                upstreamID: nil,
                                title: entry.source.name,
                                count: entry.count
                            )
                        } label: {
                            Text("\(entry.source.name) (\(entry.count))")
                        }
                    }
                } label: {
                    HStack {
                        Label("Xoá nhanh theo nguồn", systemImage: "line.3.horizontal.decrease.circle")
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("\(withHistory.count) nguồn")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .meineGlassListRow()
    }

    private var exclusionSection: some View {
        let list = filteredSources
        let q = trimmedQuery
        return Section {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Tìm nguồn hoặc trang web", text: $searchQuery)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Xoá từ khoá")
                }
            }

            if list.isEmpty {
                Text(q.isEmpty ? "Chưa có nguồn nào." : "Không tìm thấy nguồn phù hợp.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(list) { source in
                    sourceExclusionBlock(for: source, query: q)
                }
            }
        } header: {
            Text("Không lưu lịch sử theo nguồn")
        } footer: {
            Text("Khi bật, tiến trình xem/đọc mới và widget của nguồn hoặc trang đó sẽ không được lưu lại.")
        }
        .meineGlassListRow()
    }

    @ViewBuilder
    private func sourceExclusionBlock(for source: SourceManifest, query: String) -> some View {
        let sourceExcluded = app.isSourceExcludedFromHistory(source.id)
        let sourceCount = app.progressCount(forSource: source.id)
        let enabledUpstreams = source.upstreams.filter(\.enabled)
        let matchingUpstreams: [UpstreamDescriptor] = {
            guard !query.isEmpty else { return enabledUpstreams }
            if source.name.localizedCaseInsensitiveContains(query) {
                return enabledUpstreams
            }
            return enabledUpstreams.filter { $0.displayTitle.localizedCaseInsensitiveContains(query) }
        }()
        let forceExpand = !query.isEmpty && !source.name.localizedCaseInsensitiveContains(query) && !matchingUpstreams.isEmpty

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle(
                    isOn: Binding(
                        get: { app.isSourceExcludedFromHistory(source.id) },
                        set: { excluded in
                            handleSourceToggle(source: source, excluded: excluded)
                        }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Không lưu: \(source.name)")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if sourceCount > 0 {
                            Text("\(sourceCount) mục đang lưu")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .tint(app.theme.filledAccentColor)

                if sourceCount > 0 {
                    Button(role: .destructive) {
                        HapticTap.light()
                        pendingClearTarget = HistoryClearTarget(
                            sourceID: source.id,
                            upstreamID: nil,
                            title: source.name,
                            count: sourceCount
                        )
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Xoá lịch sử \(source.name)")
                }
            }

            if source.upstreams.count > 1 && !matchingUpstreams.isEmpty {
                DisclosureGroup(
                    isExpanded: disclosureBinding(for: source.id.rawValue, forceExpanded: forceExpand)
                ) {
                    VStack(spacing: 6) {
                        ForEach(matchingUpstreams, id: \.id) { up in
                            upstreamExclusionRow(source: source, upstream: up, sourceExcluded: sourceExcluded)
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    let mutedSites = enabledUpstreams.filter {
                        sourceExcluded || app.isUpstreamExcludedFromHistory(sourceID: source.id, upstreamID: $0.id)
                    }.count
                    Text(mutedSites > 0 ? "Tuỳ chỉnh từng trang (\(mutedSites)/\(enabledUpstreams.count) tắt lưu)" : "Tuỳ chỉnh từng trang (\(enabledUpstreams.count))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func upstreamExclusionRow(
        source: SourceManifest,
        upstream: UpstreamDescriptor,
        sourceExcluded: Bool
    ) -> some View {
        let upCount = app.progressCount(forSource: source.id, upstreamID: upstream.id)
        let isExcluded = sourceExcluded || app.isUpstreamExcludedFromHistory(sourceID: source.id, upstreamID: upstream.id)
        return HStack(spacing: 8) {
            Toggle(
                isOn: Binding(
                    get: { isExcluded },
                    set: { excluded in
                        guard !sourceExcluded else { return }
                        handleUpstreamToggle(source: source, upstream: upstream, excluded: excluded)
                    }
                )
            ) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(upstream.displayTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(sourceExcluded ? .secondary : .primary)
                        .lineLimit(1)
                    if sourceExcluded {
                        Text("Đang chặn toàn bộ nguồn")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if upCount > 0 {
                        Text("\(upCount) mục · Không lưu lịch sử")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Không lưu lịch sử")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(sourceExcluded)
            .tint(app.theme.filledAccentColor)

            Button(role: .destructive) {
                HapticTap.light()
                pendingClearTarget = HistoryClearTarget(
                    sourceID: source.id,
                    upstreamID: upstream.id,
                    title: upstream.displayTitle,
                    count: upCount
                )
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
                    .foregroundStyle(upCount > 0 ? Color.red : Color.secondary.opacity(0.6))
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Xoá lịch sử \(upstream.displayTitle)")
        }
        .padding(.leading, 4)
    }

    private func disclosureBinding(for sourceIDRaw: String, forceExpanded: Bool) -> Binding<Bool> {
        Binding(
            get: { forceExpanded || expandedSourceIDs.contains(sourceIDRaw) },
            set: { isOpen in
                if isOpen {
                    expandedSourceIDs.insert(sourceIDRaw)
                } else {
                    expandedSourceIDs.remove(sourceIDRaw)
                }
            }
        )
    }

    private func handleSourceToggle(source: SourceManifest, excluded: Bool) {
        if excluded {
            let count = app.progressCount(forSource: source.id)
            if count > 0 {
                pendingExcludePrompt = HistoryExcludePrompt(
                    sourceID: source.id,
                    upstreamID: nil,
                    title: source.name,
                    existingCount: count
                )
                return
            }
        }
        app.setSourceExcludeFromHistory(source.id, excluded: excluded)
    }

    private func handleUpstreamToggle(source: SourceManifest, upstream: UpstreamDescriptor, excluded: Bool) {
        if excluded {
            let count = app.progressCount(forSource: source.id, upstreamID: upstream.id)
            if count > 0 {
                pendingExcludePrompt = HistoryExcludePrompt(
                    sourceID: source.id,
                    upstreamID: upstream.id,
                    title: upstream.displayTitle,
                    existingCount: count
                )
                return
            }
        }
        app.setUpstreamExcludeFromHistory(sourceID: source.id, upstreamID: upstream.id, excluded: excluded)
    }

    private func applyExclude(_ prompt: HistoryExcludePrompt, clearExisting: Bool) {
        if let upstreamID = prompt.upstreamID {
            app.setUpstreamExcludeFromHistory(sourceID: prompt.sourceID, upstreamID: upstreamID, excluded: true, clearExisting: clearExisting)
        } else {
            app.setSourceExcludeFromHistory(prompt.sourceID, excluded: true, clearExisting: clearExisting)
        }
        app.showHUD(clearExisting ? "Đã chặn lưu và xoá lịch sử cũ" : "Đã chặn lưu lịch sử mới")
    }
}

// MARK: - 11. Customizable Root Tab Menu Order & Visibility (`TabMenuOrderSettingsView`)

struct TabMenuOrderSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.editMode) private var editMode

    private var normalizedOrder: [MeineRootTab] {
        var seen = Set<MeineRootTab>()
        var result: [MeineRootTab] = []
        for t in app.rootTabOrder where seen.insert(t).inserted {
            result.append(t)
        }
        for t in MeineRootTab.defaultOrder where seen.insert(t).inserted {
            result.append(t)
        }
        return result
    }

    var body: some View {
        @Bindable var app = app
        let ordered = normalizedOrder
        let visible = app.orderedVisibleRootTabs

        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Xem trước thanh Tab (\(visible.count) mục)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(app.theme.secondaryInkColor)

                    HStack(spacing: 4) {
                        ForEach(visible) { tab in
                            VStack(spacing: 4) {
                                Image(systemName: tab.activeSymbol)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(app.theme.filledAccentColor)
                                Text(tab.title)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(app.theme.inkColor)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .meineGlassListRow()

            Section {
                ForEach(Array(ordered.enumerated()), id: \.element.id) { index, tab in
                    let isVisible = !app.hiddenRootTabs.contains(tab)
                    HStack(spacing: 12) {
                        MeineIconBadge(
                            systemName: tab.activeSymbol,
                            tint: isVisible ? app.theme.filledAccentColor : app.theme.secondaryInkColor,
                            size: 34,
                            cornerRadius: app.theme.controlCornerRadius
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(tab.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(app.theme.inkColor)
                                if !tab.canBeHidden {
                                    Image(systemName: "lock.fill")
                                        .font(.caption2)
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                }
                            }
                            Text(
                                !tab.canBeHidden
                                    ? "Tab cố định · Luôn hiển thị để giữ điều hướng"
                                    : (isVisible ? "Đang hiện trên thanh Tab chính" : "Đang ẩn · Vẫn mở được trong Menu & Cài đặt")
                            )
                            .font(.caption2)
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .lineLimit(2)
                        }

                        Spacer(minLength: 4)

                        if editMode?.wrappedValue.isEditing != true {
                            HStack(spacing: 4) {
                                Button {
                                    moveTab(from: index, offset: -1)
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.caption.weight(.bold))
                                        .frame(width: 28, height: 28)
                                        .background(app.theme.chipUnselectedFill, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .disabled(index == 0)
                                .opacity(index == 0 ? 0.35 : 1.0)
                                .accessibilityLabel("Đưa \(tab.title) lên trên")

                                Button {
                                    moveTab(from: index, offset: 1)
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.caption.weight(.bold))
                                        .frame(width: 28, height: 28)
                                        .background(app.theme.chipUnselectedFill, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .disabled(index >= ordered.count - 1)
                                .opacity(index >= ordered.count - 1 ? 0.35 : 1.0)
                                .accessibilityLabel("Đưa \(tab.title) xuống dưới")
                            }
                        }

                        Toggle(isOn: Binding(
                            get: { !app.hiddenRootTabs.contains(tab) },
                            set: { show in
                                guard tab.canBeHidden else { return }
                                HapticTap.selection()
                                var nextHidden = app.hiddenRootTabs
                                if show {
                                    nextHidden.remove(tab)
                                } else {
                                    nextHidden.insert(tab)
                                }
                                app.hiddenRootTabs = nextHidden
                            }
                        )) {
                            EmptyView()
                        }
                        .labelsHidden()
                        .tint(app.theme.filledAccentColor)
                        .disabled(!tab.canBeHidden)
                        .accessibilityLabel("Hiển thị tab \(tab.title)")
                    }
                    .padding(.vertical, 3)
                }
                .onMove { source, destination in
                    var updated = ordered
                    updated.move(fromOffsets: source, toOffset: destination)
                    app.rootTabOrder = updated
                    HapticTap.selection()
                }
            } header: {
                Text("Thứ tự & Hiển thị Tab chính")
            } footer: {
                Text("Nhấn Sửa để kéo thả sắp xếp trực tiếp, hoặc dùng mũi tên lên/xuống. Tab Nguồn và Cài đặt được khóa cố định để bạn luôn có thể điều hướng.")
            }
            .meineGlassListRow()

            Section {
                Toggle(isOn: $app.rememberLastOpenedTab) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nhớ tab mở gần nhất")
                            .font(.subheadline.weight(.medium))
                        Text("Tự động mở lại tab bạn đang dùng ở phiên trước khi khởi chạy ứng dụng.")
                            .font(.caption2)
                            .foregroundStyle(app.theme.secondaryInkColor)
                    }
                }
                .tint(app.theme.filledAccentColor)

                Button {
                    HapticTap.success()
                    app.rootTabOrder = MeineRootTab.defaultOrder
                    app.hiddenRootTabs = []
                    app.rememberLastOpenedTab = true
                    app.showHUD("Đã khôi phục thứ tự Tab mặc định")
                } label: {
                    Label("Khôi phục thứ tự mặc định", systemImage: "arrow.counterclockwise")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
            } header: {
                Text("Hành vi khởi động")
            }
            .meineGlassListRow()
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .navigationTitle("Thứ tự & Ẩn/Hiện Tab")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
        .hidesMeineTabBar()
    }

    private func moveTab(from index: Int, offset: Int) {
        var updated = normalizedOrder
        let target = index + offset
        guard updated.indices.contains(index), updated.indices.contains(target) else { return }
        updated.swapAt(index, target)
        app.rootTabOrder = updated
        HapticTap.selection()
    }
}

// MARK: - 12. Alternate App Icons Picker (`AlternateAppIconsSettingsView`)

struct AlternateAppIconsSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var activeIconName: String? = UIApplication.shared.alternateIconName
    @State private var isApplying = false
    @State private var statusMessage: String? = nil
    @State private var errorMessage: String? = nil

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    MeineIconBadge(
                        systemName: "app.dashed",
                        tint: app.theme.filledAccentColor,
                        size: 42,
                        cornerRadius: app.theme.controlCornerRadius + 2
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Tùy biến biểu tượng màn hình chính")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(app.theme.inkColor)
                        Text("Chọn 1 trong \(MeineAlternateAppIcon.allCases.count) phong cách biểu tượng cho Meine trên Màn hình chính iOS.")
                            .font(.caption)
                            .foregroundStyle(app.theme.secondaryInkColor)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

                if let statusMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(app.theme.successColor)
                        Text(statusMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(app.theme.inkColor)
                        Spacer()
                    }
                    .padding(12)
                    .meineSurface(.scrollCard, cornerRadius: 14, border: app.theme.successColor.opacity(0.45))
                }

                if let errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(app.theme.warningColor)
                        Text(errorMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(app.theme.inkColor)
                        Spacer()
                    }
                    .padding(12)
                    .meineSurface(.scrollCard, cornerRadius: 14, border: app.theme.warningColor.opacity(0.45))
                }

                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(MeineAlternateAppIcon.allCases) { icon in
                        let isSelected = activeIconName == icon.alternateIconName
                        Button {
                            applyIcon(icon)
                        } label: {
                            VStack(spacing: 10) {
                                ZStack(alignment: .topTrailing) {
                                    Image(icon.previewAssetName)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 82, height: 82)
                                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .strokeBorder(
                                                    isSelected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor,
                                                    lineWidth: isSelected ? 2.2 : 0.8
                                                )
                                        )
                                        .shadow(color: Color.black.opacity(0.18), radius: 8, y: 4)

                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.title3)
                                            .foregroundStyle(app.theme.filledAccentColor)
                                            .background(Circle().fill(.ultraThinMaterial))
                                            .offset(x: 6, y: -6)
                                    }
                                }
                                .padding(.top, 4)

                                Text(icon.displayName)
                                    .font(.subheadline.weight(isSelected ? .bold : .semibold))
                                    .foregroundStyle(isSelected ? app.theme.filledAccentColor : app.theme.inkColor)
                                    .lineLimit(1)

                                Text(isSelected ? "Đang sử dụng" : "Chạm để áp dụng")
                                    .font(.caption2)
                                    .foregroundStyle(app.theme.secondaryInkColor)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .padding(.horizontal, 10)
                            .meineSurface(
                                .scrollCard,
                                cornerRadius: app.theme.cardCornerRadius,
                                border: isSelected ? app.theme.filledAccentColor.opacity(0.75) : app.theme.hairlineBorderColor
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isApplying)
                        .accessibilityLabel("\(icon.displayName)\(isSelected ? ", đang sử dụng" : "")")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .navigationTitle("Biểu tượng ứng dụng")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onAppear {
            activeIconName = UIApplication.shared.alternateIconName
        }
    }

    private func applyIcon(_ icon: MeineAlternateAppIcon) {
        guard !isApplying else { return }
        guard UIApplication.shared.supportsAlternateIcons else {
            HapticTap.warning()
            statusMessage = nil
            errorMessage = "Thiết bị hoặc cấu hình hiện tại không hỗ trợ đổi biểu tượng ứng dụng."
            return
        }
        if activeIconName == icon.alternateIconName {
            HapticTap.selection()
            statusMessage = "Đang dùng biểu tượng \"\(icon.displayName)\"."
            errorMessage = nil
            return
        }
        isApplying = true
        errorMessage = nil
        Task { @MainActor in
            defer { isApplying = false }
            do {
                try await UIApplication.shared.setAlternateIconName(icon.alternateIconName)
                activeIconName = UIApplication.shared.alternateIconName
                statusMessage = "Đã đổi biểu tượng thành \"\(icon.displayName)\"."
                HapticTap.success()
                app.showHUD("Đã đổi biểu tượng: \(icon.displayName)")
            } catch {
                statusMessage = nil
                errorMessage = "Không thể đổi biểu tượng: \(error.localizedDescription)"
                HapticTap.warning()
            }
        }
    }
}

// MARK: - 13. Performance, Thermal & RAM Settings (`PerformanceThermalSettingsView`)

struct PerformanceThermalSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var governor = ThermalGovernor.shared
    @State private var memoryFootprintBytes: Int64 = Self.measureMemoryFootprintBytes()
    @State private var totalPhysicalBytes: Int64 = Int64(min(ProcessInfo.processInfo.physicalMemory, UInt64(Int64.max)))
    @State private var isPurging = false
    @State private var lastPurgeFeedback: String? = nil

    private var tierMeta: (title: String, subtitle: String, symbol: String, color: Color) {
        switch governor.tier {
        case .nominal:
            return ("Mát mẻ · Bình thường", "Hiệu ứng & bộ đệm hoạt động ở mức tiêu chuẩn", "thermometer.low", app.theme.successColor)
        case .moderate:
            return ("Ấm nhẹ · Giảm tải nền", "Đã tự hạ nhịp nền và giới hạn tải ảnh song song", "thermometer.medium", .yellow)
        case .throttled:
            return ("Nóng · Tự động hạ xung", "Đang giới hạn FPS lời bài hát & cắt bớt cache HLS", "thermometer.high", app.theme.warningColor)
        case .critical:
            return ("Quá nhiệt · Bảo vệ khẩn cấp", "Ưu tiên giữ ứng dụng ổn định, dừng tác vụ nền nặng", "flame.fill", app.theme.destructiveColor)
        }
    }

    private var memoryRatio: Double {
        guard totalPhysicalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(memoryFootprintBytes) / Double(totalPhysicalBytes)))
    }

    var body: some View {
        @Bindable var governor = governor
        let meta = tierMeta

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Live Thermal & RAM Status Card
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(meta.color.opacity(0.16))
                                .frame(width: 48, height: 48)
                            Image(systemName: meta.symbol)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(meta.color)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(meta.title)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(app.theme.inkColor)
                            Text(meta.subtitle)
                                .font(.caption)
                                .foregroundStyle(app.theme.secondaryInkColor)
                        }
                        Spacer(minLength: 0)
                    }

                    Divider()

                    HStack(spacing: 10) {
                        statusChip(
                            symbol: governor.isLowPowerMode ? "battery.25percent" : "bolt.fill",
                            label: governor.isLowPowerMode ? "Nguồn điện thấp: BẬT" : "Nguồn điện thấp: TẮT",
                            tint: governor.isLowPowerMode ? app.theme.warningColor : app.theme.successColor
                        )
                        statusChip(
                            symbol: "photo.stack",
                            label: "Tải ảnh: \(ThermalGovernor.maxConcurrentCoverLoads) luồng",
                            tint: app.theme.filledAccentColor
                        )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("RAM ứng dụng đang dùng", systemImage: "memorychip")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.inkColor)
                            Spacer()
                            Text("\(OfflineDownloadManager.formatBytes(memoryFootprintBytes)) / \(OfflineDownloadManager.formatBytes(totalPhysicalBytes))")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                        ProgressView(value: memoryRatio)
                            .tint(memoryRatio > 0.35 ? app.theme.warningColor : app.theme.filledAccentColor)
                    }
                }
                .padding(16)
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: meta.color.opacity(0.35))

                // User Thermal Mode Picker
                VStack(alignment: .leading, spacing: 12) {
                    Text("Chế độ hiệu năng & tản nhiệt")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(app.theme.inkColor)

                    Picker("Chế độ nhiệt độ", selection: $governor.userMode) {
                        Text("Tự động").tag(ThermalGovernor.UserThermalMode.auto)
                        Text("Mát máy").tag(ThermalGovernor.UserThermalMode.coolSaver)
                        Text("Hiệu năng").tag(ThermalGovernor.UserThermalMode.performance)
                    }
                    .pickerStyle(.segmented)

                    VStack(spacing: 8) {
                        ForEach(ThermalGovernor.UserThermalMode.allCases) { mode in
                            let selected = governor.userMode == mode
                            Button {
                                HapticTap.selection()
                                governor.userMode = mode
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selected ? app.theme.filledAccentColor : app.theme.secondaryInkColor)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(modeDisplayTitle(mode))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(app.theme.inkColor)
                                        Text(mode.subtitle)
                                            .font(.caption2)
                                            .foregroundStyle(app.theme.secondaryInkColor)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer()
                                }
                                .padding(10)
                                .background(
                                    selected ? app.theme.filledAccentColor.opacity(0.12) : app.theme.chipUnselectedFill,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(
                                            selected ? app.theme.filledAccentColor.opacity(0.6) : Color.clear,
                                            lineWidth: 1.0
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

                // Instant RAM & Cache Purge Card
                VStack(alignment: .leading, spacing: 10) {
                    Text("Dọn bộ nhớ tức thì")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(app.theme.inkColor)
                    Text("Xóa ảnh đã giải mã trong RAM, phân đoạn HLS nóng, bộ đệm proxy cục bộ và thông báo các mô-đun đang nghỉ giải phóng tài nguyên.")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)

                    Button {
                        purgeMemoryNow()
                    } label: {
                        HStack(spacing: 8) {
                            if isPurging {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(app.theme.filledAccentInkColor)
                            } else {
                                Image(systemName: "sparkles.rectangle.stack")
                            }
                            Text("Giải phóng bộ nhớ RAM & Cache ngay")
                                .font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(app.theme.filledAccentColor, in: app.theme.pillShape())
                    }
                    .buttonStyle(.plain)
                    .disabled(isPurging)

                    if let lastPurgeFeedback {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(app.theme.successColor)
                            Text(lastPurgeFeedback)
                                .font(.caption)
                                .foregroundStyle(app.theme.secondaryInkColor)
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(16)
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .navigationTitle("Hiệu năng, Nhiệt độ & RAM")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .task {
            while !Task.isCancelled {
                governor.refreshSystemState()
                memoryFootprintBytes = Self.measureMemoryFootprintBytes()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func modeDisplayTitle(_ mode: ThermalGovernor.UserThermalMode) -> String {
        switch mode {
        case .auto: return "Tự động"
        case .coolSaver: return "Tiết kiệm pin & Mát máy"
        case .performance: return "Hiệu năng tối đa"
        }
    }

    private func statusChip(symbol: String, label: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.caption2.weight(.bold))
            Text(label)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(tint.opacity(0.14), in: Capsule())
    }

    private func purgeMemoryNow() {
        guard !isPurging else { return }
        isPurging = true
        let before = Self.measureMemoryFootprintBytes()
        HapticTap.medium()
        ThermalGovernor.shared.purgeAllMemoryNow()
        URLCache.shared.removeAllCachedResponses()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            let after = Self.measureMemoryFootprintBytes()
            memoryFootprintBytes = after
            let freed = max(0, before - after)
            if freed > 0 {
                lastPurgeFeedback = "Đã giải phóng ~\(OfflineDownloadManager.formatBytes(freed)) · Còn \(OfflineDownloadManager.formatBytes(after))"
            } else {
                lastPurgeFeedback = "Đã dọn sạch bộ đệm RAM · Đang dùng \(OfflineDownloadManager.formatBytes(after))"
            }
            HapticTap.success()
            app.showHUD("Đã giải phóng bộ nhớ RAM & Cache")
            isPurging = false
        }
    }

    private static func measureMemoryFootprintBytes() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) { infoPtr in
            infoPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard kerr == KERN_SUCCESS else { return 0 }
        return Int64(min(info.phys_footprint, UInt64(Int64.max)))
    }
}



