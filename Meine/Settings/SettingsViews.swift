import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Global Settings Root (Strictly 4 Items per Section 1.3)

struct SettingsRootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Cài đặt")
                        .font(.system(.largeTitle, design: .serif, weight: .bold))
                        .foregroundStyle(app.theme.inkColor)
                        .padding(.top, 10)
                        .progressiveReveal(index: 0)

                    settingsRow(
                        symbol: "antenna.radiowaves.left.and.right",
                        tooltip: "Quản lý danh mục Nguồn",
                        detail: "\(app.sources.count) nguồn",
                        index: 1
                    ) { SourceManagerView() }

                    settingsRow(
                        symbol: "sparkles",
                        tooltip: "Universal AI Gateway",
                        detail: app.aiConfig.provider.title,
                        index: 2
                    ) { AIGatewaySettingsView() }

                    settingsRow(
                        symbol: "internaldrive",
                        tooltip: "Bộ nhớ đệm & Dịch ngầm",
                        detail: String(format: "%.1f GB", app.cacheQuotaGB),
                        index: 3
                    ) { CacheQuotaView() }

                    settingsRow(
                        symbol: "archivebox",
                        tooltip: "Sao lưu & Phục hồi (.meinebackup)",
                        detail: ".meinebackup",
                        index: 4
                    ) { BackupRestoreView() }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .background(app.theme.backgroundColor.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func settingsRow<Dest: View>(
        symbol: String,
        tooltip: String,
        detail: String,
        index: Int,
        @ViewBuilder dest: () -> Dest
    ) -> some View {
        NavigationLink {
            dest()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .symbolRenderingMode(.hierarchical)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(app.theme.activeColor)
                    .frame(width: 52, height: 52)
                    .background(app.theme.primaryColor.opacity(0.24), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                Text(detail)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(app.theme.secondaryInkColor)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(app.theme.secondaryInkColor)
            }
            .padding(12)
            .frame(minHeight: 74)
            .liquidGlassCard(cornerRadius: 24, border: app.theme.hairlineBorderColor)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(tooltip), \(detail)")
        .progressiveReveal(index: index)
    }
}

// MARK: - 1. Source Manager (URL, JSON/YAML, QR Scanner, File, Local Folder Bookmark, Face ID & Password)

struct SourceManagerView: View {
    @Environment(AppModel.self) private var app
    @State private var showImport = false
    @State private var showQR = false
    @State private var showFolderPicker = false
    @State private var passwordTarget: SourceID?
    @State private var passwordModeUnlock = false
    @State private var passwordDraft = ""

    var body: some View {
        List {
            Section("Kênh nạp nguồn nhanh") {
                Button {
                    showImport = true
                } label: {
                    Label("URL / JSON / YAML / Tệp .json", systemImage: "link.badge.plus")
                }
                Button {
                    showQR = true
                } label: {
                    Label("Quét mã QR nguồn", systemImage: "qrcode.viewfinder")
                }
                Button {
                    showFolderPicker = true
                } label: {
                    Label("Quét thư mục máy (Security-Scoped Bookmark)", systemImage: "folder.badge.plus")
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
                                    .foregroundStyle(isUnlocked ? app.theme.activeColor : .orange)
                                    .accessibilityLabel(isUnlocked ? "Đã mở khóa" : "Đang khóa")
                            }
                        }

                        HStack(spacing: 8) {
                            Button("Đặt mật khẩu") {
                                passwordTarget = source.id
                                passwordModeUnlock = false
                                passwordDraft = ""
                            }
                            if source.passwordProtected {
                                if isUnlocked {
                                    Button("Khóa lại") { app.lock(source.id) }
                                } else {
                                    Button("Mở khóa") {
                                        passwordTarget = source.id
                                        passwordModeUnlock = true
                                        passwordDraft = ""
                                    }
                                    if BiometricAuth.isAvailable {
                                        Button {
                                            Task { _ = await app.unlockWithBiometrics(sourceID: source.id) }
                                        } label: {
                                            Image(systemName: BiometricAuth.symbolName)
                                        }
                                        .accessibilityLabel("Mở bằng Face ID / Touch ID")
                                    }
                                }
                            }
                            Spacer()
                            Button("Xóa", role: .destructive) { app.removeSource(source.id) }
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 6)
                }
            }

            if !app.localBookmarks.isEmpty {
                Section("Thư mục cục bộ đã cấp quyền vĩnh viễn") {
                    ForEach(app.localBookmarks) { bm in
                        HStack {
                            Image(systemName: "folder.fill").foregroundStyle(app.theme.activeColor)
                            Text(bm.name).font(.subheadline)
                            Spacer()
                            Text("Bookmark Keychain").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Nguồn")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                IconButton(systemName: "plus", tooltip: "Nạp nguồn") { showImport = true }
            }
        }
        .sheet(isPresented: $showImport) { SourceImportSheet() }
        .sheet(isPresented: $showQR) {
            QRScannerSheet { code in
                handleQRCode(code)
            }
        }
        .sheet(isPresented: $showFolderPicker) {
            FolderPicker { folderURL in
                app.importLocalFolder(folderURL)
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
                    else { app.showHUD("Sai mật khẩu nguồn") }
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
                    app.showHUD("Không tải được nguồn từ mã QR")
                }
            }
            return
        }
        if let manifest = try? SourceImporter.importQRPayload(trimmed) {
            app.importManifest(manifest)
        } else {
            app.showHUD("Mã QR không phải định dạng nguồn Meine")
        }
    }
}

struct SourceImportSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var jsonText = ""
    @State private var driveFolderLink = ""
    @State private var showFile = false
    @State private var showQR = false
    @State private var showFolder = false
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Nạp qua URL (GitHub / Gist / Cloudflare / VPS)") {
                    TextField("https://…/source.json", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(busy ? "Đang tải…" : "Tải & Nạp nguồn") { Task { await loadURL() } }
                        .disabled(busy || urlText.isEmpty)
                }

                Section("Google Drive Public Folder (Không OAuth 60p)") {
                    TextField("https://drive.google.com/drive/folders/…", text: $driveFolderLink)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Tạo nguồn Google Drive Public") { importDrivePublic() }
                        .disabled(driveFolderLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section("Dán JSON / YAML trực tiếp") {
                    TextEditor(text: $jsonText).frame(minHeight: 120)
                    Button("Nạp JSON / YAML") { importJSON() }
                        .disabled(jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section("Tệp, Thư mục & QR") {
                    Button { showQR = true } label: { Label("Quét mã QR", systemImage: "qrcode.viewfinder") }
                    Button { showFile = true } label: { Label("Chọn tệp .json từ Files", systemImage: "doc") }
                    Button { showFolder = true } label: { Label("Chọn thư mục máy (Phim/Nhạc/Manga/EPUB)", systemImage: "folder") }
                    Button { paste() } label: { Label("Dán từ Clipboard", systemImage: "doc.on.clipboard") }
                }
            }
            .navigationTitle("Nạp nguồn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .sheet(isPresented: $showFile) {
                DocumentPicker(contentTypes: [.json, .plainText, .data]) { url in
                    if let manifest = try? SourceImporter.importFile(url) {
                        app.importManifest(manifest)
                        dismiss()
                    } else {
                        app.showHUD("Tệp không phải nguồn Meine hợp lệ")
                    }
                }
            }
            .sheet(isPresented: $showFolder) {
                FolderPicker { folderURL in
                    app.importLocalFolder(folderURL)
                    dismiss()
                }
            }
            .sheet(isPresented: $showQR) {
                QRScannerSheet { code in
                    if let manifest = try? SourceImporter.importQRPayload(code) {
                        app.importManifest(manifest)
                        dismiss()
                    } else if code.hasPrefix("http") {
                        urlText = code
                        Task { await loadURL() }
                    } else {
                        app.showHUD("Mã QR không hợp lệ")
                    }
                }
            }
        }
    }

    private func importDrivePublic() {
        let raw = driveFolderLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let folderID = DrivePublicResolver.folderID(from: raw) ?? (raw.count > 10 ? raw : nil) else {
            app.showHUD("Không tìm thấy Folder ID Google Drive")
            return
        }
        let manifest = SourceManifest(
            id: SourceID(rawValue: "gdrive.\(folderID.prefix(10))"),
            name: "Google Drive Public",
            version: "1.0",
            upstreams: [UpstreamDescriptor(id: "drive", kind: .googleDrivePublic, config: .object(["folderID": .string(folderID)]))]
        )
        app.importManifest(manifest)
        dismiss()
    }

    private func importJSON() {
        do {
            let manifest = try SourceImporter.importRawJSON(jsonText)
            app.importManifest(manifest)
            dismiss()
        } catch {
            app.showHUD("JSON / YAML nguồn không hợp lệ")
        }
    }

    private func paste() {
        guard let text = UIPasteboard.general.string else { return }
        jsonText = text
        if let manifest = ClipboardSourceDetector.detect(text) ?? (try? SourceImporter.importRawJSON(text)) {
            app.importManifest(manifest)
            dismiss()
        }
    }

    private func loadURL() async {
        guard let url = URL(string: urlText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            app.showHUD("URL không hợp lệ")
            return
        }
        busy = true
        defer { busy = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            let http = response as? HTTPURLResponse
            let code = http?.statusCode ?? 0
            guard (200..<300).contains(code), let text = String(data: data, encoding: .utf8) else {
                app.showHUD("Không tải được nguồn (HTTP \(code))")
                return
            }
            var manifest = try SourceImporter.importRawJSON(text)
            if manifest.updateURL == nil { manifest.updateURL = url }
            manifest.etag = http?.value(forHTTPHeaderField: "ETag")
            app.importManifest(manifest)
            dismiss()
        } catch {
            app.showHUD("Không tải được nguồn")
        }
    }
}

// MARK: - 2. Universal AI Gateway (BYOK & LAN Localhost + Live Test)

struct AIGatewaySettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var testing = false
    @State private var testResult: String?

    var body: some View {
        @Bindable var app = app
        Form {
            Section("Mẫu nhanh (OpenAI / DeepSeek / Groq / Ollama LAN / Gemini / Claude)") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        quickPreset("OpenAI", .openAICompatible, "https://api.openai.com", "gpt-4o-mini")
                        quickPreset("DeepSeek", .openAICompatible, "https://api.deepseek.com", "deepseek-chat")
                        quickPreset("Groq", .openAICompatible, "https://api.groq.com/openai", "llama-3.3-70b-versatile")
                        quickPreset("Ollama LAN", .openAICompatible, "http://192.168.1.10:11434", "qwen2.5:14b")
                        quickPreset("Gemini", .gemini, "https://generativelanguage.googleapis.com", "gemini-2.5-flash")
                        quickPreset("Claude", .claude, "https://api.anthropic.com", "claude-sonnet-4-20250514")
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("Cấu hình chính (Keychain bảo mật)") {
                Picker("Nhà cung cấp", selection: $app.aiConfig.provider) {
                    ForEach(ProviderKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .onChange(of: app.aiConfig.provider) { _, next in
                    app.aiConfig.baseURL = next.defaultBaseURL
                    app.aiConfig.model = next.defaultModel
                }

                TextField("Base URL hoặc IP LAN Localhost", text: $app.aiConfig.baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Model ID", text: $app.aiConfig.model)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("API Key (để trống nếu dùng Localhost LAN)", text: $app.aiConfig.apiKey)
                TextField("Voice ID (cho TTS Cloud / Local)", text: $app.aiConfig.ttsVoiceID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section("Dịch thường không cần AI (Tùy chọn)") {
                SecureField("DeepL Free API Key (tùy chọn)", text: $app.aiConfig.deepLApiKey)
            }

            Section {
                Text("Minh bạch lỗi tuyệt đối: khi gặp HTTP 429 (Hết hạn ngạch), HTTP 401 (Sai API Key) hoặc mất kết nối Localhost, Meine dừng ngay và báo lỗi chi tiết — KHÔNG tự ý chuyển ngầm sang provider khác.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Button {
                    app.applyAIConfig()
                    app.showHUD("Đã lưu AI Gateway vào Keychain")
                } label: {
                    Label("Lưu vào Keychain", systemImage: "key.fill")
                }

                Button {
                    Task { await runConnectionTest() }
                } label: {
                    Label(testing ? "Đang kiểm tra kết nối…" : "Kiểm tra kết nối ngay", systemImage: "bolt.horizontal.circle")
                }
                .disabled(testing)

                if let testResult {
                    Text(testResult)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(app.theme.activeColor)
                }
            }
        }
        .navigationTitle("AI Gateway")
    }

    private func quickPreset(_ label: String, _ kind: ProviderKind, _ url: String, _ model: String) -> some View {
        Button(label) {
            HapticTap.selection()
            app.aiConfig.provider = kind
            app.aiConfig.baseURL = url
            app.aiConfig.model = model
        }
        .buttonStyle(.bordered)
        .font(.caption)
    }

    private func runConnectionTest() async {
        app.applyAIConfig()
        testing = true
        defer { testing = false }
        do {
            let msg = try await AIGatewayClient.shared.testConnection()
            testResult = msg
        } catch let err as AIGatewayError {
            testResult = err.hudText
            app.showHUD(err.hudText)
        } catch {
            testResult = "Lỗi: \(error.localizedDescription)"
        }
    }
}

// MARK: - 3. LRU Storage Quota & Background Batch Translate Switch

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
                        usedBytes = await LRUDiskCache.shared.usageBytes()
                        app.showHUD("Đã giải phóng bộ nhớ đệm")
                    }
                }
            }

            Section("Dịch hàng loạt chạy ngầm (BGProcessingTaskRequest)") {
                Toggle("Cho phép dịch hàng loạt chạy ngầm", isOn: $app.allowBackgroundTranslate)
                    .tint(app.theme.activeColor)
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
            usedBytes = await LRUDiskCache.shared.usageBytes()
        }
    }
}

// MARK: - 4. Encrypted .meinebackup Export & Restore (Native SwiftUI Dialog)

struct BackupRestoreView: View {
    @Environment(AppModel.self) private var app
    @State private var pin = ""
    @State private var exportURL: URL?
    @State private var showShare = false
    @State private var showImport = false
    @State private var incomingData: Data?
    @State private var showRestoreChoice = false

    var body: some View {
        Form {
            Section("Mã hóa AES-GCM-256 (.meinebackup)") {
                SecureField("PIN sao lưu (tối thiểu 4 ký tự)", text: $pin)
                Toggle("Kèm khóa API trong bản sao lưu", isOn: Bindable(app).includeSecretsInBackup)
                    .tint(app.theme.activeColor)
            }

            Section {
                Button {
                    exportNow()
                } label: {
                    Label("Xuất hồ sơ .meinebackup", systemImage: "square.and.arrow.up")
                }

                Button {
                    showImport = true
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
        .navigationTitle("Sao lưu")
        .sheet(isPresented: $showShare) {
            if let exportURL { ShareSheet(items: [exportURL]) }
        }
        .sheet(isPresented: $showImport) {
            DocumentPicker(contentTypes: [.data, .item]) { url in
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    incomingData = data
                    showRestoreChoice = true
                } else {
                    app.showHUD("Không đọc được tệp sao lưu")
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
            app.showHUD("PIN tối thiểu 4 ký tự")
            return
        }
        do {
            let data = try app.makeBackup(pin: pin)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Meine-v2-\(Int(Date().timeIntervalSince1970)).meinebackup")
            try data.write(to: url)
            exportURL = url
            showShare = true
        } catch {
            app.showHUD("Không xuất được bản sao lưu")
        }
    }

    private func restore(_ data: Data, merge: Bool) {
        guard pin.count >= 4 else {
            app.showHUD("Nhập mã PIN trước khi khôi phục")
            return
        }
        do {
            try app.restoreBackup(data, pin: pin, merge: merge)
            app.showHUD("Đã khôi phục toàn bộ hồ sơ")
        } catch {
            app.showHUD("PIN sai hoặc tệp .meinebackup bị hỏng")
        }
    }
}
