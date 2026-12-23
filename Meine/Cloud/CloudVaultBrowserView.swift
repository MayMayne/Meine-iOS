import SwiftUI
import UniformTypeIdentifiers

// MARK: - Unified Cloud Storage Vault & PikPak Torrent-to-Stream Browser

struct CloudVaultBrowserView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.openURL) private var openURL

    @State private var selectedProfileID: String?
    @State private var pathStack: [(title: String, path: String)] = [("Gốc", "")]
    @State private var items: [CloudStorageItem] = []
    @State private var quota: CloudStorageQuota?
    @State private var isLoading = false
    @State private var errorMessage: String?

    // PikPak Torrent-to-Stream state
    @State private var magnetInput: String = ""
    @State private var isSubmittingMagnet = false
    @State private var pikpakTasks: [PikPakOfflineTask] = []
    @State private var showPikPakSignIn = false
    @State private var showTorrentPicker = false
    @State private var showUploadPicker = false
    @State private var isUploadingLocalFile = false
    @State private var uploadProgress: Double = 0

    // Folder & Item management sheets/alerts
    @State private var showManageStorageSheet = false
    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var itemToRename: CloudStorageItem?
    @State private var renameDraft = ""
    @State private var itemToDelete: CloudStorageItem?

    // Extended Tools, Cross-Server Transfer & Local Checksum sheets
    @ObservedObject private var wifiServer = LocalWiFiWebDAVServer.shared
    @ObservedObject private var trashManager = LocalTrashManager.shared
    @State private var activeToolSheet: CloudToolSheet?
    @State private var crossServerCopyTarget: CrossServerTransferRequest?
    @State private var checksumTarget: LocalChecksumRequest?

    private enum CloudToolSheet: String, Identifiable {
        case wifiServer
        case localFiles
        case trash

        var id: String { rawValue }
    }

    private struct CrossServerTransferRequest: Identifiable {
        let id = UUID()
        let item: CloudStorageItem
        let profile: LinkedStorageProfile
    }

    private struct LocalChecksumRequest: Identifiable {
        let id = UUID()
        let url: URL
    }

    private var selectedProfile: LinkedStorageProfile? {
        if let id = selectedProfileID,
           let match = app.linkedStorageProfiles.first(where: { $0.id == id }) {
            return match
        }
        return app.activeLinkedStorageProfile ?? app.linkedStorageProfiles.first
    }

    private var currentPath: String {
        pathStack.last?.path ?? ""
    }

    private var isPikPakSelected: Bool {
        selectedProfile?.kind == .pikpak
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 1. Storage Account Selector Strip + Quick Add Button
            storageSelectorStrip

            // 1b. Quick Server & Local File Tool Shortcuts (Wi-Fi WebDAV, Local File Manager, 30-Day Trash)
            fileToolsToolbarStrip

            // 2. Always-accessible PikPak Torrent / Magnet Drop Card (when PikPak selected OR signed in)
            if isPikPakSelected || PikPakAuthSession.shared.hasSignedInSession {
                pikpakTorrentDropCard
            }

            // 3. Active Cloud Account Browser or Empty Onboarding
            if let profile = selectedProfile {
                activeProfileHeader(profile)

                if isPikPakSelected && !PikPakAuthSession.shared.hasSignedInSession {
                    pikpakSignInPromptCard
                } else {
                    breadcrumbAndActionsBar(profile)
                    fileListBody(profile)
                }

                if isPikPakSelected && !pikpakTasks.isEmpty {
                    pikpakOfflineQueueCard
                }
            } else {
                emptyCloudVaultCard
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Menu {
                    Button {
                        HapticTap.light()
                        activeToolSheet = .wifiServer
                    } label: {
                        Label(
                            wifiServer.isRunning ? "Máy chủ Wi-Fi / WebDAV (Đang bật)" : "Máy chủ Wi-Fi / WebDAV",
                            systemImage: wifiServer.isRunning ? "wifi" : "wifi.router"
                        )
                    }

                    Button {
                        HapticTap.light()
                        activeToolSheet = .localFiles
                    } label: {
                        Label("Quản lý File cục bộ", systemImage: "folder.badge.gearshape")
                    }

                    Button {
                        HapticTap.light()
                        activeToolSheet = .trash
                    } label: {
                        Label(
                            trashManager.itemCount > 0 ? "Thùng rác (30 ngày · \(trashManager.itemCount))" : "Thùng rác (30 ngày)",
                            systemImage: "trash"
                        )
                    }
                } label: {
                    Image(systemName: wifiServer.isRunning ? "wifi.circle.fill" : "externaldrive.badge.wifi")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(wifiServer.isRunning ? app.theme.successColor : .primary)
                        .frame(minWidth: 38, minHeight: 38)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Công cụ tệp & máy chủ")
            }
        }
        .onAppear {
            if selectedProfileID == nil {
                selectedProfileID = app.activeLinkedStorageProfile?.id ?? app.linkedStorageProfiles.first?.id
            }
            Task { await reloadCurrentDirectory() }
        }
        .compatOnChange(of: selectedProfileID) { _, _ in
            pathStack = [("Gốc", "")]
            items = []
            quota = nil
            errorMessage = nil
            Task { await reloadCurrentDirectory() }
        }
        .compatOnChange(of: app.pendingMagnetURL, initial: true) { _, incoming in
            guard let incoming, !incoming.isEmpty else { return }
            magnetInput = incoming
            app.pendingMagnetURL = nil
            if let pikpak = app.linkedStorageProfiles.first(where: { $0.kind == .pikpak }) {
                selectedProfileID = pikpak.id
            }
        }
        .sheet(isPresented: $showManageStorageSheet, onDismiss: {
            if selectedProfileID == nil || !app.linkedStorageProfiles.contains(where: { $0.id == selectedProfileID }) {
                selectedProfileID = app.activeLinkedStorageProfile?.id ?? app.linkedStorageProfiles.first?.id
            }
            Task { await reloadCurrentDirectory() }
        }) {
            CompatNavigationStack {
                LinkedStorageSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("Xong") { showManageStorageSheet = false }
                                .compatFontWeight(.semibold)
                        }
                    }
            }
            .injectMeineEnvironment(app)
        }
        .sheet(item: $activeToolSheet, onDismiss: {
            Task { await reloadCurrentDirectory() }
        }) { tool in
            CompatNavigationStack {
                Group {
                    switch tool {
                    case .wifiServer:
                        WiFiWebDAVServerView()
                    case .localFiles:
                        LocalFileManagerView()
                    case .trash:
                        TrashBinView()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Đóng") { activeToolSheet = nil }
                            .compatFontWeight(.semibold)
                    }
                }
            }
            .injectMeineEnvironment(app)
        }
        .sheet(item: $crossServerCopyTarget, onDismiss: {
            Task { await reloadCurrentDirectory() }
        }) { req in
            CrossServerCopySheet(
                sourceEndpoint: .cloudProfile(req.profile),
                sourcePath: req.item.path,
                sourceExtraID: req.item.extraID,
                fileName: req.item.name,
                fileSize: req.item.sizeBytes
            )
            .injectMeineEnvironment(app)
        }
        .sheet(item: $checksumTarget) { req in
            FileChecksumSheet(fileURL: req.url)
                .injectMeineEnvironment(app)
        }
        .sheet(isPresented: $showPikPakSignIn) {
            if let pikpakStartURL = URL(string: "https://mypikpak.com/drive/all") {
                PikPakWebAuthSheet(
                    title: "Đăng nhập PikPak",
                    subtitle: "Đăng nhập PikPak",
                    startURL: pikpakStartURL
                ) { succeeded in
                    guard succeeded else { return }
                    let label = PikPakAuthSession.shared.currentSession()?.emailOrLabel
                    ensurePikPakProfileExists(email: label)
                    Task { await reloadCurrentDirectory() }
                }
            }
        }
        .fileImporter(
            isPresented: $showTorrentPicker,
            allowedContentTypes: [
                UTType(filenameExtension: "torrent") ?? .data,
                .data
            ],
            allowsMultipleSelection: false
        ) { result in
            handlePickedTorrentFile(result)
        }
        .fileImporter(
            isPresented: $showUploadPicker,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            handleUploadPickedFile(result)
        }
        .alert("Tạo thư mục mới", isPresented: $showNewFolderAlert) {
            TextField("Tên thư mục", text: $newFolderName)
            Button("Tạo") {
                let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
                newFolderName = ""
                guard !name.isEmpty, let profile = selectedProfile else { return }
                Task { await performCreateFolder(name: name, profile: profile) }
            }
            Button("Huỷ", role: .cancel) { newFolderName = "" }
        }
        .alert("Đổi tên mục", isPresented: Binding(
            get: { itemToRename != nil },
            set: { if !$0 { itemToRename = nil } }
        )) {
            TextField("Tên mới", text: $renameDraft)
            Button("Lưu") {
                guard let target = itemToRename, let profile = selectedProfile else { return }
                let nextName = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                itemToRename = nil
                guard !nextName.isEmpty else { return }
                Task { await performRename(item: target, to: nextName, profile: profile) }
            }
            Button("Huỷ", role: .cancel) { itemToRename = nil }
        }
        .alert(selectedProfile?.kind == .localDocuments ? "Chuyển vào Thùng rác?" : "Xoá khỏi kho đám mây?", isPresented: Binding(
            get: { itemToDelete != nil },
            set: { if !$0 { itemToDelete = nil } }
        )) {
            Button(selectedProfile?.kind == .localDocuments ? "Chuyển vào Thùng rác" : "Xoá", role: .destructive) {
                guard let target = itemToDelete, let profile = selectedProfile else { return }
                itemToDelete = nil
                Task { await performDelete(item: target, profile: profile) }
            }
            Button("Huỷ", role: .cancel) { itemToDelete = nil }
        } message: {
            if selectedProfile?.kind == .localDocuments {
                Text("Chuyển \"\(itemToDelete?.name ?? "")\" vào Thùng rác (có thể khôi phục trong 30 ngày)?")
            } else {
                Text("Xoá \"\(itemToDelete?.name ?? "")\" khỏi \(selectedProfile?.name ?? "kho đám mây")?")
            }
        }
    }

    // MARK: - 1. Storage Account Switcher

    private var fileToolsToolbarStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    HapticTap.light()
                    activeToolSheet = .wifiServer
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: wifiServer.isRunning ? "wifi" : "wifi.router")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(wifiServer.isRunning ? app.theme.successColor : app.theme.filledAccentColor)
                        Text("Máy chủ Wi-Fi / WebDAV")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.inkColor)
                            .lineLimit(1)
                        if wifiServer.isRunning {
                            Circle()
                                .fill(app.theme.successColor)
                                .frame(width: 7, height: 7)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(app.theme.surfaceCardFill, in: app.theme.pillShape())
                    .overlay(
                        app.theme.pillShape()
                            .strokeBorder(wifiServer.isRunning ? app.theme.successColor.opacity(0.45) : app.theme.hairlineBorderColor, lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    HapticTap.light()
                    activeToolSheet = .localFiles
                } label: {
                    Label("Quản lý File cục bộ", systemImage: "folder.badge.gearshape")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(app.theme.surfaceCardFill, in: app.theme.pillShape())
                        .overlay(app.theme.pillShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                }
                .buttonStyle(.plain)

                Button {
                    HapticTap.light()
                    activeToolSheet = .trash
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(trashManager.itemCount > 0 ? .orange : app.theme.secondaryInkColor)
                        Text("Thùng rác (30 ngày)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.inkColor)
                            .lineLimit(1)
                        if trashManager.itemCount > 0 {
                            Text("\(trashManager.itemCount)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Color.orange, in: Capsule())
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(app.theme.surfaceCardFill, in: app.theme.pillShape())
                    .overlay(app.theme.pillShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var storageSelectorStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(app.linkedStorageProfiles) { profile in
                    let isSelected = selectedProfile?.id == profile.id
                    Button {
                        HapticTap.light()
                        selectedProfileID = profile.id
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: profile.kind.symbol)
                                .font(.caption.weight(.semibold))
                            Text(profile.name)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 38)
                        .background(
                            isSelected ? AnyShapeStyle(app.theme.filledAccentColor) : AnyShapeStyle(app.theme.surfaceCardFill),
                            in: app.theme.pillShape()
                        )
                        .overlay(
                            app.theme.pillShape()
                                .strokeBorder(isSelected ? Color.clear : app.theme.hairlineBorderColor, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }

                // Quick 1-tap PikPak Login chip if not yet linked
                if !app.linkedStorageProfiles.contains(where: { $0.kind == .pikpak }) {
                    Button {
                        HapticTap.medium()
                        showPikPakSignIn = true
                    } label: {
                        Label("Kết nối PikPak", systemImage: "bolt.shield.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 38)
                            .background(app.theme.filledAccentColor.opacity(0.14), in: app.theme.pillShape())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    HapticTap.light()
                    showManageStorageSheet = true
                } label: {
                    Label("Thêm / Quản lý kho", systemImage: "plus.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 38)
                        .background(app.theme.surfaceCardFill, in: app.theme.pillShape())
                        .overlay(app.theme.pillShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 2. PikPak Torrent-to-Stream & Cloud Save Card

    private var pikpakTorrentDropCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.shield.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(app.theme.filledAccentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("PikPak Torrent")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(app.theme.inkColor)
                }
                Spacer(minLength: 4)
            }

            HStack(spacing: 8) {
                TextField("Dán magnet:?xt=urn:btih:… hoặc link tải", text: $magnetInput)
                    .font(.caption)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                    .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))

                Button {
                    HapticTap.light()
                    if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !clip.isEmpty {
                        magnetInput = clip
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.subheadline)
                        .foregroundStyle(app.theme.inkColor)
                        .frame(width: 40, height: 40)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                        .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dán từ bộ nhớ tạm")

                Button {
                    HapticTap.light()
                    showTorrentPicker = true
                } label: {
                    Image(systemName: "doc.badge.plus")
                        .font(.subheadline)
                        .foregroundStyle(app.theme.inkColor)
                        .frame(width: 40, height: 40)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                        .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chọn tệp .torrent")
            }

            HStack(spacing: 8) {
                Button {
                    HapticTap.medium()
                    Task { await submitPikPakMagnet(playImmediately: true) }
                } label: {
                    HStack(spacing: 6) {
                        if isSubmittingMagnet {
                            ProgressView().controlSize(.mini).tint(app.theme.filledAccentInkColor)
                        } else {
                            Image(systemName: "play.fill").font(.caption)
                        }
                        Text("Xem ngay")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(app.theme.filledAccentInkColor)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(app.theme.filledAccentColor, in: app.theme.pillShape())
                }
                .buttonStyle(.plain)
                .disabled(isSubmittingMagnet || magnetInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    HapticTap.light()
                    Task { await submitPikPakMagnet(playImmediately: false) }
                } label: {
                    Label("Lưu vào PikPak", systemImage: "icloud.and.arrow.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.pillShape())
                        .overlay(app.theme.pillShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .disabled(isSubmittingMagnet || magnetInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 20, border: app.theme.filledAccentColor.opacity(0.28))
    }

    // MARK: - 3. Active Profile Header & Quota Bar

    private func activeProfileHeader(_ profile: LinkedStorageProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: profile.kind.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(width: 38, height: 38)
                    .background(app.theme.filledAccentColor.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(app.theme.inkColor)
                    Text(profile.summarySubtitle)
                        .font(.caption2)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if profile.kind == .pikpak {
                    Button {
                        showPikPakSignIn = true
                    } label: {
                        Text(PikPakAuthSession.shared.hasSignedInSession ? "Tài khoản" : "Đăng nhập")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        HapticTap.light()
                        mountFolderAsSource(profile: profile)
                    } label: {
                        Label("Làm nguồn", systemImage: "plus.rectangle.on.folder")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if let quota, let total = quota.totalBytes, total > 0 {
                let ratio = min(1.0, max(0.0, Double(quota.usedBytes) / Double(total)))
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: ratio)
                        .tint(ratio > 0.9 ? .orange : app.theme.filledAccentColor)
                    HStack {
                        Text("Đã dùng \(OfflineDownloadManager.formatBytes(quota.usedBytes)) / \(OfflineDownloadManager.formatBytes(total))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(app.theme.secondaryInkColor)
                        Spacer()
                        if let acct = quota.accountLabel, !acct.isEmpty {
                            Text(acct)
                                .font(.caption2)
                                .foregroundStyle(app.theme.secondaryInkColor)
                                .lineLimit(1)
                        }
                    }
                }
            }

            if isUploadingLocalFile {
                HStack(spacing: 8) {
                    ProgressView(value: uploadProgress)
                        .tint(app.theme.filledAccentColor)
                    Text("Đang tải lên \(Int((uploadProgress * 100).rounded()))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(app.theme.filledAccentColor)
                }
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 20, border: app.theme.hairlineBorderColor)
    }

    // MARK: - 4. Breadcrumbs & Folder Actions

    private func breadcrumbAndActionsBar(_ profile: LinkedStorageProfile) -> some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(pathStack.enumerated()), id: \.offset) { idx, crumb in
                        if idx > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(app.theme.secondaryInkColor)
                        }
                        Button {
                            HapticTap.light()
                            pathStack = Array(pathStack.prefix(idx + 1))
                            Task { await reloadCurrentDirectory() }
                        } label: {
                            Text(crumb.title)
                                .font(.caption.weight(idx == pathStack.count - 1 ? .bold : .medium))
                                .foregroundStyle(idx == pathStack.count - 1 ? app.theme.filledAccentColor : app.theme.secondaryInkColor)
                                .padding(.horizontal, 6)
                                .frame(minHeight: 34)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if profile.kind != .pikpak {
                Button {
                    HapticTap.light()
                    showUploadPicker = true
                } label: {
                    Image(systemName: "arrow.up.doc")
                        .font(.subheadline)
                        .foregroundStyle(app.theme.inkColor)
                        .frame(width: 36, height: 36)
                        .background(app.theme.surfaceCardFill, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tải tệp lên kho")
            }

            Button {
                HapticTap.light()
                showNewFolderAlert = true
            } label: {
                Image(systemName: "folder.badge.plus")
                    .font(.subheadline)
                    .foregroundStyle(app.theme.inkColor)
                    .frame(width: 36, height: 36)
                    .background(app.theme.surfaceCardFill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thư mục mới")

            Button {
                HapticTap.light()
                Task { await reloadCurrentDirectory() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline)
                    .foregroundStyle(app.theme.inkColor)
                    .frame(width: 36, height: 36)
                    .background(app.theme.surfaceCardFill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Làm mới thư mục")
        }
    }

    // MARK: - 5. Cloud Files List

    @ViewBuilder
    private func fileListBody(_ profile: LinkedStorageProfile) -> some View {
        if isLoading && items.isEmpty {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Đang tải danh sách từ \(profile.name)…")
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
        } else if let errorMessage {
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.icloud")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(.orange)
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .multilineTextAlignment(.center)
                Button("Thử lại") {
                    Task { await reloadCurrentDirectory() }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(app.theme.filledAccentInkColor)
                .padding(.horizontal, 16)
                .frame(minHeight: 36)
                .background(app.theme.filledAccentColor, in: Capsule())
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .meineSurface(.scrollCard, cornerRadius: 20, border: app.theme.hairlineBorderColor)
        } else if items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 32, weight: .ultraLight))
                    .foregroundStyle(app.theme.secondaryInkColor)
                Text("Thư mục trống")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(app.theme.inkColor)
                Text(profile.kind == .pikpak
                     ? "Dán link magnet:? hoặc mở .torrent."
                     : "Chưa có tệp nào.")
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
        } else {
            LazyVStack(spacing: 8) {
                ForEach(items) { item in
                    cloudItemRow(item, profile: profile)
                }
            }
        }
    }

    private func cloudItemRow(_ item: CloudStorageItem, profile: LinkedStorageProfile) -> some View {
        HStack(spacing: 12) {
            Button {
                HapticTap.light()
                if item.isFolder {
                    pathStack.append((item.name, item.path))
                    Task { await reloadCurrentDirectory() }
                } else {
                    openCloudItem(item, profile: profile)
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(item.isFolder ? app.theme.filledAccentColor.opacity(0.16) : app.theme.elevatedSurfaceColor)
                        if let thumb = item.thumbnailURL, !thumb.isEmpty {
                            CachedCoverImage(urlString: thumb, fallbackSymbol: symbolForItem(item), maxPixelSize: 120)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        } else {
                            Image(systemName: symbolForItem(item))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(item.isFolder ? app.theme.filledAccentColor : app.theme.inkColor)
                        }
                    }
                    .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(app.theme.inkColor)
                            .lineLimit(2)
                        HStack(spacing: 6) {
                            Text(item.isFolder ? "Thư mục" : OfflineDownloadManager.formatBytes(item.sizeBytes))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(app.theme.secondaryInkColor)
                            if let kind = item.inferredMediaKind {
                                Text(kind.accessibilityName)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(app.theme.filledAccentColor.opacity(0.12), in: Capsule())
                            }
                        }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: item.isFolder ? "chevron.right" : "play.circle.fill")
                        .font(item.isFolder ? .caption.weight(.semibold) : .title3)
                        .foregroundStyle(item.isFolder ? app.theme.secondaryInkColor : app.theme.filledAccentColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                if !item.isFolder {
                    Button {
                        openCloudItem(item, profile: profile)
                    } label: {
                        Label("Phát / Mở ngay", systemImage: "play.fill")
                    }

                    Button {
                        HapticTap.light()
                        crossServerCopyTarget = CrossServerTransferRequest(item: item, profile: profile)
                    } label: {
                        Label("Sao chép / Di chuyển tới Server khác...", systemImage: "arrow.left.arrow.right.circle")
                    }

                    if profile.kind == .localDocuments || profile.kind == .localBookmark {
                        Button {
                            HapticTap.light()
                            Task { await openChecksumForLocalItem(item, profile: profile) }
                        } label: {
                            Label("Kiểm tra mã băm (Checksum)", systemImage: "checkmark.shield")
                        }
                    }
                } else {
                    Button {
                        mountFolderAsSource(profile: profile, customPath: item.path, customName: item.name)
                    } label: {
                        Label("Gắn thư mục này làm Nguồn", systemImage: "plus.rectangle.on.folder")
                    }
                }
                Button {
                    renameDraft = item.name
                    itemToRename = item
                } label: {
                    Label("Đổi tên", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    itemToDelete = item
                } label: {
                    Label(profile.kind == .localDocuments ? "Chuyển vào Thùng rác" : "Xoá khỏi kho", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .frame(width: 34, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .meineSurface(.scrollCard, cornerRadius: 16, border: app.theme.hairlineBorderColor)
    }

    private var pikpakOfflineQueueCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tác vụ tải đám mây PikPak (\(pikpakTasks.count))")
                .font(.caption.weight(.bold))
                .foregroundStyle(app.theme.secondaryInkColor)
            ForEach(pikpakTasks.prefix(8)) { task in
                HStack(spacing: 10) {
                    Image(systemName: task.isComplete ? "checkmark.circle.fill" : (task.isFailed ? "exclamationmark.triangle.fill" : "arrow.down.circle"))
                        .foregroundStyle(task.isComplete ? .green : (task.isFailed ? .orange : app.theme.filledAccentColor))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.fileName.isEmpty ? task.name : task.fileName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.inkColor)
                            .lineLimit(1)
                        Text(task.isComplete ? "Hoàn tất · \(OfflineDownloadManager.formatBytes(task.fileSize))" : "\(task.progress)% · \(task.message.isEmpty ? task.phase : task.message)")
                            .font(.caption2)
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(10)
                .meineSurface(.scrollCard, cornerRadius: 14, border: app.theme.hairlineBorderColor)
            }
        }
    }

    private var pikpakSignInPromptCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "bolt.shield.fill")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(app.theme.filledAccentColor)
            Text("Đăng nhập PikPak Cloud")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(app.theme.inkColor)
            Text("Đăng nhập PikPak để tải và xem torrent.")
                .font(.caption)
                .foregroundStyle(app.theme.secondaryInkColor)
                .multilineTextAlignment(.center)
            Button {
                HapticTap.medium()
                showPikPakSignIn = true
            } label: {
                Label("Đăng nhập PikPak", systemImage: "person.badge.key.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentInkColor)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 42)
                    .background(app.theme.filledAccentColor, in: app.theme.pillShape())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .meineSurface(.scrollCard, cornerRadius: 20, border: app.theme.hairlineBorderColor)
    }

    private var emptyCloudVaultCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "externaldrive.badge.icloud")
                .font(.system(size: 40, weight: .ultraLight))
                .foregroundStyle(app.theme.filledAccentColor)
            Text("Kết nối Kho Lưu Trữ Đám Mây")
                .font(.headline.weight(.bold))
                .foregroundStyle(app.theme.inkColor)
            Text("Drive, OneDrive, Dropbox, PikPak, WebDAV, S3, SFTP, FTP, NFS…")
                .font(.caption)
                .foregroundStyle(app.theme.secondaryInkColor)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button {
                    HapticTap.medium()
                    showManageStorageSheet = true
                } label: {
                    Label("Thêm Drive / Cloud", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 42)
                        .background(app.theme.filledAccentColor, in: app.theme.pillShape())
                }
                .buttonStyle(.plain)

                Button {
                    HapticTap.light()
                    showPikPakSignIn = true
                } label: {
                    Label("PikPak Torrent", systemImage: "bolt.shield.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 42)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.pillShape())
                        .overlay(app.theme.pillShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .meineSurface(.scrollCard, cornerRadius: 22, border: app.theme.hairlineBorderColor)
    }

    // MARK: - Actions

    private func symbolForItem(_ item: CloudStorageItem) -> String {
        if item.isFolder { return "folder.fill" }
        switch item.inferredMediaKind {
        case .cinema, .shortFilm, .shorts: return "film.fill"
        case .music: return "music.note"
        case .manga: return "book.pages.fill"
        case .novel: return "doc.text.fill"
        case nil: return "doc.fill"
        }
    }

    private func reloadCurrentDirectory() async {
        guard let profile = selectedProfile else { return }
        if profile.kind == .pikpak && !PikPakAuthSession.shared.hasSignedInSession {
            items = []
            return
        }
        isLoading = true
        errorMessage = nil
        let secret = LinkedStorageVault.load(for: profile.id)
        do {
            async let listTask = CloudStorageRouter.shared.list(path: currentPath, profile: profile, secret: secret)
            async let quotaTask = CloudStorageRouter.shared.quota(profile: profile, secret: secret)
            let fetched = try await listTask
            let q = await quotaTask
            items = fetched
            quota = q
            if profile.kind == .pikpak {
                pikpakTasks = (try? await PikPakEngine.shared.listOfflineTasks(limit: 20)) ?? []
            } else {
                pikpakTasks = []
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func openCloudItem(_ item: CloudStorageItem, profile: LinkedStorageProfile) {
        let kind = item.inferredMediaKind ?? .cinema
        let deferredURL: String
        if profile.kind == .pikpak {
            deferredURL = PikPakEngine.deferredURL(fileID: item.extraID ?? item.id, preferredName: item.name)
        } else {
            deferredURL = CloudStorageRouter.deferredLinkedURL(
                profileID: profile.id,
                remotePath: item.path,
                extraID: item.extraID,
                name: item.name
            )
        }
        let catalogItem = CatalogItem(
            id: "cloud-\(profile.id)-\(item.id)",
            title: item.name,
            subtitle: "\(profile.name) · \(OfflineDownloadManager.formatBytes(item.sizeBytes))",
            kind: kind,
            symbol: symbolForItem(item),
            streamURL: deferredURL,
            coverURL: item.thumbnailURL
        )
        app.openTransientCloudItem(catalogItem, titlePrefix: profile.name)
    }

    private func submitPikPakMagnet(playImmediately: Bool) async {
        let raw = magnetInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        guard PikPakAuthSession.shared.hasSignedInSession else {
            showPikPakSignIn = true
            return
        }
        isSubmittingMagnet = true
        defer { isSubmittingMagnet = false }
        do {
            if playImmediately {
                app.showHUD("PikPak đang tải torrent lên mây…")
                let resolved = try await PikPakEngine.shared.resolveMagnetToStream(magnetURI: raw)
                let item = CatalogItem(
                    id: "pikpak-\(resolved.fileItem.id)",
                    title: resolved.fileItem.name,
                    subtitle: "PikPak Cloud · \(OfflineDownloadManager.formatBytes(resolved.fileItem.sizeBytes))",
                    kind: CloudStorageItem.classifyMediaKind(name: resolved.fileItem.name, mimeType: resolved.fileItem.mimeType) ?? .cinema,
                    symbol: "bolt.shield.fill",
                    streamURL: PikPakEngine.deferredURL(fileID: resolved.fileItem.id, preferredName: resolved.fileItem.name),
                    coverURL: resolved.fileItem.thumbnailURL
                )
                magnetInput = ""
                app.openTransientCloudItem(item, titlePrefix: "PikPak")
                await reloadCurrentDirectory()
            } else {
                let task = try await PikPakEngine.shared.addOfflineDownload(magnetOrURL: raw, parentID: isPikPakSelected ? currentPath : "")
                magnetInput = ""
                app.showHUD("Đã gửi vào PikPak: \(task.fileName.isEmpty ? task.name : task.fileName)")
                await reloadCurrentDirectory()
            }
        } catch {
            app.showHUD(error.localizedDescription)
        }
    }

    private func handlePickedTorrentFile(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let fileURL = urls.first else { return }
        let accessed = fileURL.startAccessingSecurityScopedResource()
        defer { if accessed { fileURL.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: fileURL)
            let parsed = try TorrentBencodeParser.parse(data: data)
            magnetInput = parsed.magnetURI
            app.showHUD("Đã đọc torrent: \(parsed.displayName)")
        } catch {
            app.showHUD("Không đọc được tệp .torrent: \(error.localizedDescription)")
        }
    }

    private func handleUploadPickedFile(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let fileURL = urls.first, let profile = selectedProfile else { return }
        Task {
            isUploadingLocalFile = true
            uploadProgress = 0.05
            defer { isUploadingLocalFile = false }
            let accessed = fileURL.startAccessingSecurityScopedResource()
            defer { if accessed { fileURL.stopAccessingSecurityScopedResource() } }
            do {
                let rel = currentPath.isEmpty ? fileURL.lastPathComponent : "\(currentPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(fileURL.lastPathComponent)"
                let secret = LinkedStorageVault.load(for: profile.id)
                _ = try await LinkedStorageExporter.shared.upload(
                    localFileURL: fileURL,
                    relativePath: rel,
                    profile: profile,
                    secret: secret,
                    onProgress: { ratio in
                        Task { @MainActor in uploadProgress = ratio }
                    }
                )
                app.showHUD("Đã tải lên \(fileURL.lastPathComponent)")
                await reloadCurrentDirectory()
            } catch {
                app.showHUD("Tải lên thất bại: \(error.localizedDescription)")
            }
        }
    }

    private func performCreateFolder(name: String, profile: LinkedStorageProfile) async {
        do {
            let secret = LinkedStorageVault.load(for: profile.id)
            try await CloudStorageRouter.shared.createFolder(name: name, inPath: currentPath, profile: profile, secret: secret)
            app.showHUD("Đã tạo thư mục \(name)")
            await reloadCurrentDirectory()
        } catch {
            app.showHUD(error.localizedDescription)
        }
    }

    private func performRename(item: CloudStorageItem, to newName: String, profile: LinkedStorageProfile) async {
        do {
            let secret = LinkedStorageVault.load(for: profile.id)
            try await CloudStorageRouter.shared.rename(item: item, to: newName, profile: profile, secret: secret)
            app.showHUD("Đã đổi tên thành \(newName)")
            await reloadCurrentDirectory()
        } catch {
            app.showHUD(error.localizedDescription)
        }
    }

    private func performDelete(item: CloudStorageItem, profile: LinkedStorageProfile) async {
        do {
            let secret = LinkedStorageVault.load(for: profile.id)
            try await CloudStorageRouter.shared.delete(item: item, profile: profile, secret: secret)
            if profile.kind == .localDocuments {
                app.showHUD("Đã chuyển \"\(item.name)\" vào Thùng rác (30 ngày)")
            } else {
                app.showHUD("Đã xoá \(item.name)")
            }
            await reloadCurrentDirectory()
        } catch {
            app.showHUD(error.localizedDescription)
        }
    }

    private func openChecksumForLocalItem(_ item: CloudStorageItem, profile: LinkedStorageProfile) async {
        do {
            let secret = LinkedStorageVault.load(for: profile.id)
            let ticket = try await CloudStorageRouter.shared.resolveStream(item: item, profile: profile, secret: secret)
            guard ticket.url.isFileURL else {
                app.showHUD("Chỉ hỗ trợ tính mã băm trực tiếp cho tệp cục bộ.")
                return
            }
            checksumTarget = LocalChecksumRequest(url: ticket.url)
        } catch {
            app.showHUD(error.localizedDescription)
        }
    }

    private func ensurePikPakProfileExists(email: String?) {
        if let existing = app.linkedStorageProfiles.first(where: { $0.kind == .pikpak }) {
            var updated = existing
            if let email, !email.isEmpty { updated.accountEmail = email }
            app.saveLinkedStorageProfile(updated, secret: nil, activate: false)
            selectedProfileID = updated.id
        } else {
            let profile = LinkedStorageProfile(
                name: "PikPak Cloud",
                kind: .pikpak,
                policy: .mirror,
                remoteBasePath: "/",
                autoUploadOnDownload: false,
                accountEmail: email
            )
            app.saveLinkedStorageProfile(profile, secret: nil, activate: app.activeLinkedStorageProfile == nil)
            selectedProfileID = profile.id
        }
    }

    private func mountFolderAsSource(profile: LinkedStorageProfile, customPath: String? = nil, customName: String? = nil) {
        let folderPath = customPath ?? (currentPath.isEmpty ? profile.remoteBasePath : currentPath)
        let title = customName ?? profile.name
        let upstream: UpstreamDescriptor
        if profile.kind == .pikpak {
            upstream = UpstreamDescriptor(
                id: "pikpak-\(UUID().uuidString.prefix(8))",
                kind: .pikpak,
                config: .object(["folderID": .string(folderPath), "name": .string(title)]),
                name: title,
                category: "PikPak Cloud"
            )
        } else {
            let kind: UpstreamKind = {
                switch profile.kind {
                case .googleDrive: return .googleDrivePublic
                case .oneDrive: return .oneDrive
                case .dropbox: return .dropbox
                case .yandexDisk: return .yandexDisk
                case .pcloud: return .pcloudPublic
                case .nextcloud: return .nextcloudPublic
                case .alist, .megaAlist: return .alist
                case .s3: return .s3Public
                case .webdav, .sftp, .ftp, .nfs: return .webdav
                case .localDocuments, .localBookmark: return .local
                case .pikpak: return .pikpak
                }
            }()
            var cfg: [String: JSONValue] = [
                "linkedProfileID": .string(profile.id),
                "path": .string(folderPath),
                "name": .string(title)
            ]
            if let endpoint = profile.endpointURL, !endpoint.isEmpty {
                cfg["url"] = .string(endpoint)
            }
            upstream = UpstreamDescriptor(
                id: "cloud-\(UUID().uuidString.prefix(8))",
                kind: kind,
                config: .object(cfg),
                name: title,
                category: profile.kind.shortTitle
            )
        }
        let manifest = SourceManifest(
            id: SourceID(rawValue: "cloud.\(UUID().uuidString.prefix(8).lowercased())"),
            name: title,
            version: "1",
            design: SourceDesignTheme(eyebrow: profile.kind.shortTitle, iconSymbol: profile.kind.symbol),
            upstreams: [upstream]
        )
        app.importManifest(manifest)
        app.showHUD("Đã thêm \"\(title)\" vào tab Nguồn")
    }
}
