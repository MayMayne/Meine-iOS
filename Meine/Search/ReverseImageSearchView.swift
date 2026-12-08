import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - Native Reverse Image Search Studio (Hentai-Park Inspired)

struct ReverseImageSearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    let initialImage: UIImage?
    let initialTitle: String?
    let onTriggerMeineSearch: ((String) -> Void)?

    @State private var normalizedImage: UIImage?
    @State private var croppedPreviewImage: UIImage?
    @State private var normalizedCropRect: CGRect? = nil
    @State private var sourceImageURL: URL? = nil

    @State private var photoPickerItem: PhotosPickerItem? = nil
    @State private var showFileImporter = false
    @State private var showURLInput = false
    @State private var imageURLDraft = ""
    @State private var isLoadingInputImage = false
    @State private var inputError: String? = nil

    @State private var selectedCategory: ReverseSearchCategory = .gallery
    @State private var enabledEngines: Set<ReverseSearchEngineID> = Set(
        ReverseSearchEngineID.allCases.filter(\.defaultEnabled)
    )
    @State private var resultsByEngine: [ReverseSearchEngineID: ReverseEngineState] = [:]
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>? = nil

    // Single modal router (Zero sibling .sheet collisions!)
    private enum ActiveSheet: Identifiable {
        case crop
        case sauceNAOKey
        case hitDetail(ReverseSearchHit)
        case interactiveWeb(URL, String)

        var id: String {
            switch self {
            case .crop: return "crop"
            case .sauceNAOKey: return "saucenao-key"
            case .hitDetail(let h): return "hit-\(h.id)"
            case .interactiveWeb(let u, _): return "web-\(u.absoluteString)"
            }
        }
    }

    @State private var activeSheet: ActiveSheet? = nil
    @State private var sauceNAOKeyDraft: String = ""

    init(
        initialImage: UIImage? = nil,
        initialTitle: String? = nil,
        onTriggerMeineSearch: ((String) -> Void)? = nil
    ) {
        self.initialImage = initialImage
        self.initialTitle = initialTitle
        self.onTriggerMeineSearch = onTriggerMeineSearch
    }

    private var displayedImage: UIImage? {
        croppedPreviewImage ?? normalizedImage
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    imageStageCard
                    sourcePickerRow
                    if showURLInput {
                        urlInputBar
                    }
                    if let inputError {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(inputError)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .meineSurface(.card, cornerRadius: 14, border: Color.orange.opacity(0.42))
                    }
                    engineSelectorSection
                    searchActionBar
                    resultsSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .background(Color.clear)
            .navigationTitle(initialTitle ?? "Tìm kiếm bằng hình ảnh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") {
                        searchTask?.cancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        sauceNAOKeyDraft = ReverseSearchCredentialsStore.loadSauceNAOKey()
                        activeSheet = .sauceNAOKey
                    } label: {
                        Image(systemName: "key.fill")
                    }
                    .accessibilityLabel("Cấu hình SauceNAO API Key")
                }
            }
        }
        .meineSheetPresentation()
        .onAppear {
            if let initialImage, normalizedImage == nil {
                loadFromUIImage(initialImage, autoSearch: true)
            }
        }
        .onDisappear {
            searchTask?.cancel()
        }
        .onChange(of: photoPickerItem) { _, newItem in
            guard let newItem else { return }
            photoPickerItem = nil
            isLoadingInputImage = true
            inputError = nil
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    loadFromRawData(data, sourceURL: nil, autoSearch: false)
                } else {
                    isLoadingInputImage = false
                    inputError = "Không đọc được ảnh từ Thư viện."
                }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                isLoadingInputImage = true
                inputError = nil
                Task {
                    let data: Data? = await Task.detached(priority: .userInitiated) {
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        return try? Data(contentsOf: url)
                    }.value
                    if let data {
                        loadFromRawData(data, sourceURL: nil, autoSearch: false)
                    } else {
                        isLoadingInputImage = false
                        inputError = "Không mở được tệp ảnh đã chọn."
                    }
                }
            case .failure(let err):
                inputError = err.localizedDescription
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .crop:
                if let base = normalizedImage {
                    ReverseImageCropSheet(
                        image: base,
                        initialCropRect: normalizedCropRect
                    ) { newRect in
                        normalizedCropRect = newRect
                        applyCropPreview()
                    }
                }
            case .sauceNAOKey:
                sauceNAOKeySheet
            case .hitDetail(let hit):
                hitMetadataSheet(hit)
            case .interactiveWeb(let url, let title):
                ReverseSearchInteractiveWebView(url: url, title: title)
            }
        }
    }

    // MARK: - Image Stage & Input Sources

    private var imageStageCard: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .frame(height: 220)

                if let img = displayedImage {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 212)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(6)
                } else if isLoadingInputImage {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Đang chuẩn hóa ảnh (EXIF)…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(app.theme.filledAccentColor)
                        Text("Chọn ảnh, dán ảnh hoặc nhập URL để tìm nguồn")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Text("Hỗ trợ cắt khung hình & tra cứu song song 9 công cụ")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 20)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if normalizedImage != nil {
                    HStack(spacing: 8) {
                        Button {
                            HapticTap.light()
                            activeSheet = .crop
                        } label: {
                            Label(normalizedCropRect == nil ? "Cắt ảnh" : "Đã cắt", systemImage: "crop")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color.black.opacity(0.68), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticTap.light()
                            clearInputImage()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(Color.black.opacity(0.68), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Xóa ảnh hiện tại")
                    }
                    .padding(12)
                }
            }
        }
        .meineSurface(.card, cornerRadius: 22, border: app.theme.hairlineBorderColor)
    }

    private var sourcePickerRow: some View {
        HStack(spacing: 8) {
            PhotosPicker(selection: $photoPickerItem, matching: .images) {
                sourceActionChip(symbol: "photo.on.rectangle", title: "Thư viện")
            }
            .buttonStyle(.plain)

            Button {
                HapticTap.light()
                showFileImporter = true
            } label: {
                sourceActionChip(symbol: "folder", title: "Tệp")
            }
            .buttonStyle(.plain)

            // Explicit paste button — NEVER auto-reads UIPasteboard on appear!
            Button {
                HapticTap.light()
                pasteFromClipboardExplicit()
            } label: {
                sourceActionChip(symbol: "doc.on.clipboard", title: "Dán ảnh")
            }
            .buttonStyle(.plain)

            Button {
                HapticTap.light()
                withAnimation(MeineMotion.quickState) {
                    showURLInput.toggle()
                }
            } label: {
                sourceActionChip(symbol: "link", title: "URL ảnh", active: showURLInput)
            }
            .buttonStyle(.plain)
        }
    }

    private func sourceActionChip(symbol: String, title: String, active: Bool = false) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
            Text(title)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(active ? app.theme.filledAccentInkColor : app.theme.hsbInkColor)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(active ? app.theme.filledAccentColor : Color.primary.opacity(0.06))
        )
    }

    private var urlInputBar: some View {
        HStack(spacing: 8) {
            TextField("https://example.com/image.jpg", text: $imageURLDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onSubmit { loadFromURLDraft() }

            Button {
                loadFromURLDraft()
            } label: {
                Text("Tải")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(app.theme.filledAccentInkColor)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(app.theme.filledAccentColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(imageURLDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    // MARK: - 4-Category Hentai-Park Engine Picker

    private var engineSelectorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Công cụ tìm kiếm (\(enabledEngines.count)/\(ReverseSearchEngineID.allCases.count))")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Button(enabledEngines.count == ReverseSearchEngineID.allCases.count ? "Mặc định" : "Chọn tất cả") {
                    HapticTap.selection()
                    if enabledEngines.count == ReverseSearchEngineID.allCases.count {
                        enabledEngines = Set(ReverseSearchEngineID.allCases.filter(\.defaultEnabled))
                    } else {
                        enabledEngines = Set(ReverseSearchEngineID.allCases)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(app.theme.filledAccentColor)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ReverseSearchCategory.allCases) { cat in
                        let selected = selectedCategory == cat
                        let countInCat = cat.engines.filter { enabledEngines.contains($0) }.count
                        Button {
                            HapticTap.selection()
                            selectedCategory = cat
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: cat.symbol)
                                    .font(.caption.weight(.semibold))
                                Text(cat.rawValue)
                                    .font(.caption.weight(.semibold))
                                if countInCat > 0 {
                                    Text("\(countInCat)")
                                        .font(.caption2.monospacedDigit().weight(.bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(
                                            Capsule().fill(selected ? Color.white.opacity(0.24) : app.theme.filledAccentColor.opacity(0.18))
                                        )
                                }
                            }
                            .foregroundStyle(selected ? app.theme.filledAccentInkColor : app.theme.hsbInkColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(selected ? app.theme.filledAccentColor : Color.primary.opacity(0.07))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8)], spacing: 8) {
                ForEach(selectedCategory.engines) { eng in
                    let isOn = enabledEngines.contains(eng)
                    Button {
                        HapticTap.selection()
                        if isOn {
                            enabledEngines.remove(eng)
                        } else {
                            enabledEngines.insert(eng)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: eng.symbol)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(isOn ? Color(hex: eng.accentHex) : .secondary)
                                .frame(width: 24, height: 24)
                                .background(
                                    Circle().fill(isOn ? Color(hex: eng.accentHex).opacity(0.16) : Color.primary.opacity(0.06))
                                )
                            VStack(alignment: .leading, spacing: 1) {
                                Text(eng.displayName)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(eng.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                .font(.subheadline)
                                .foregroundStyle(isOn ? Color(hex: eng.accentHex) : Color.secondary.opacity(0.45))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(isOn ? Color(hex: eng.accentHex).opacity(0.10) : Color.primary.opacity(0.04))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(isOn ? Color(hex: eng.accentHex).opacity(0.42) : Color.primary.opacity(0.08), lineWidth: 0.9)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var searchActionBar: some View {
        Button {
            HapticTap.medium()
            runSearch()
        } label: {
            HStack(spacing: 8) {
                if isSearching {
                    ProgressView()
                        .tint(app.theme.filledAccentInkColor)
                        .controlSize(.small)
                } else {
                    Image(systemName: "magnifyingglass")
                        .font(.body.weight(.bold))
                }
                Text(isSearching ? "Đang tra cứu song song…" : "Tìm nguồn ảnh ngay")
                    .font(.headline.weight(.bold))
            }
            .foregroundStyle(app.theme.filledAccentInkColor)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        (displayedImage == nil || enabledEngines.isEmpty)
                            ? Color.secondary.opacity(0.35)
                            : app.theme.filledAccentColor
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(displayedImage == nil || enabledEngines.isEmpty)
    }

    // MARK: - Streaming Results List

    @ViewBuilder
    private var resultsSection: some View {
        let orderedEngines = ReverseSearchEngineID.allCases.filter { resultsByEngine[$0] != nil }
        if !orderedEngines.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Kết quả tra cứu")
                    .font(.headline.weight(.bold))

                ForEach(orderedEngines) { eng in
                    if let state = resultsByEngine[eng] {
                        engineResultCard(engine: eng, state: state)
                    }
                }
            }
        }
    }

    private func engineResultCard(engine: ReverseSearchEngineID, state: ReverseEngineState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: engine.symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(hex: engine.accentHex))
                Text(engine.displayName)
                    .font(.subheadline.weight(.bold))
                Spacer()
                switch state {
                case .loading:
                    ProgressView().controlSize(.small)
                case .results(let hits):
                    Text("\(hits.count) kết quả")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                case .interactiveRequired:
                    Text("Trình duyệt tương tác")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                case .empty:
                    Text("Trống")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                case .failed:
                    Text("Lỗi")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.red)
                case .idle:
                    EmptyView()
                }
            }

            switch state {
            case .idle, .loading:
                Text("Đang gửi ảnh tới \(engine.displayName)…")
                    .font(.caption)
                    .foregroundStyle(.secondary)

            case .empty(let msg):
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.secondary)

            case .failed(let msg):
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.red.opacity(0.88))

            case .interactiveRequired(let url, let reason):
                VStack(alignment: .leading, spacing: 10) {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button {
                        HapticTap.light()
                        activeSheet = .interactiveWeb(url, engine.displayName)
                    } label: {
                        Label("Mở \(engine.displayName) trong WebView", systemImage: "safari.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Color(hex: engine.accentHex), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

            case .results(let hits):
                VStack(spacing: 10) {
                    ForEach(hits) { hit in
                        hitRow(hit)
                    }
                }
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    private func hitRow(_ hit: ReverseSearchHit) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let thumb = hit.thumbnailURL, !thumb.isEmpty {
                CachedCoverImage(urlString: thumb, fallbackSymbol: hit.engine.symbol)
                    .frame(width: 68, height: 86)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(hex: hit.engine.accentHex).opacity(0.14))
                    Image(systemName: hit.engine.symbol)
                        .font(.title3)
                        .foregroundStyle(Color(hex: hit.engine.accentHex))
                }
                .frame(width: 56, height: 64)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top, spacing: 6) {
                    Text(hit.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if let sim = hit.similarity {
                        let badgeColor: Color = sim >= 85 ? .green : (sim >= 65 ? .orange : .secondary)
                        Text(String(format: "%.1f%%", sim))
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(badgeColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(badgeColor.opacity(0.15), in: Capsule())
                    }
                }

                if let sub = hit.subtitle, !sub.isEmpty {
                    Text(sub)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 8) {
                    Button {
                        HapticTap.medium()
                        triggerMeineCrossSearch(query: hit.searchableQuery)
                    } label: {
                        Label("Tìm trong Meine", systemImage: "magnifyingglass")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(app.theme.filledAccentColor, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    if let page = hit.pageURL, let url = URL(string: page) {
                        Button {
                            HapticTap.light()
                            activeSheet = .interactiveWeb(url, hit.engine.displayName)
                        } label: {
                            Label("Mở nguồn", systemImage: "arrow.up.right.square")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    if !hit.extraMetadata.isEmpty {
                        Button {
                            HapticTap.light()
                            activeSheet = .hitDetail(hit)
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .background(Color.primary.opacity(0.06), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Xem thông tin chi tiết")
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Auxiliary Sheets

    private var sauceNAOKeySheet: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Nhập SauceNAO API Key (tùy chọn)", text: $sauceNAOKeyDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                } header: {
                    Text("SauceNAO API Key")
                } footer: {
                    Text("Lưu an toàn trong Keychain của thiết bị. Để trống để dùng hạn mức miễn phí công khai.")
                }
            }
            .navigationTitle("Cài đặt tìm ảnh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { activeSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        ReverseSearchCredentialsStore.saveSauceNAOKey(sauceNAOKeyDraft)
                        app.showHUD(sauceNAOKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Đã xóa SauceNAO API Key" : "Đã lưu SauceNAO API Key")
                        activeSheet = nil
                    }
                }
            }
        }
        .meineSheetPresentation()
    }

    private func hitMetadataSheet(_ hit: ReverseSearchHit) -> some View {
        NavigationStack {
            List {
                Section("Kết quả từ \(hit.engine.displayName)") {
                    LabeledContent("Tiêu đề", value: hit.title)
                    if let sub = hit.subtitle { LabeledContent("Phụ đề", value: sub) }
                    if let sim = hit.similarity { LabeledContent("Độ khớp", value: String(format: "%.1f%%", sim)) }
                    if let page = hit.pageURL { LabeledContent("Liên kết", value: page) }
                }
                Section("Metadata chi tiết") {
                    ForEach(hit.extraMetadata.sorted(by: { $0.key < $1.key }), id: \.key) { key, val in
                        LabeledContent(key, value: val)
                    }
                }
            }
            .navigationTitle("Thông tin ảnh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { activeSheet = nil }
                }
            }
        }
        .meineSheetPresentation()
    }

    // MARK: - Input & Search Actions

    private func loadFromUIImage(_ raw: UIImage, autoSearch: Bool) {
        isLoadingInputImage = true
        inputError = nil
        sourceImageURL = nil
        normalizedCropRect = nil
        croppedPreviewImage = nil
        Task {
            let norm = await Task.detached(priority: .userInitiated) {
                ReverseImagePreprocessor.normalizeOrientation(raw)
            }.value
            normalizedImage = norm
            isLoadingInputImage = false
            if autoSearch {
                runSearch()
            }
        }
    }

    private func loadFromRawData(_ data: Data, sourceURL: URL?, autoSearch: Bool) {
        isLoadingInputImage = true
        inputError = nil
        sourceImageURL = sourceURL
        normalizedCropRect = nil
        croppedPreviewImage = nil
        Task {
            let norm = await Task.detached(priority: .userInitiated) {
                ReverseImagePreprocessor.normalizeImageData(data)
            }.value
            if let norm {
                normalizedImage = norm
                isLoadingInputImage = false
                if autoSearch { runSearch() }
            } else {
                isLoadingInputImage = false
                inputError = "Dữ liệu không phải định dạng ảnh hợp lệ."
            }
        }
    }

    private func pasteFromClipboardExplicit() {
        inputError = nil
        if let img = UIPasteboard.general.image {
            loadFromUIImage(img, autoSearch: false)
            return
        }
        if let str = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           let u = URL(string: str), ["http", "https"].contains(u.scheme?.lowercased() ?? "") {
            imageURLDraft = str
            showURLInput = true
            loadFromURLDraft()
            return
        }
        inputError = "Bộ nhớ tạm chưa có ảnh hoặc URL ảnh."
    }

    private func loadFromURLDraft() {
        let trimmed = imageURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            inputError = "URL ảnh phải bắt đầu bằng http:// hoặc https://."
            return
        }
        isLoadingInputImage = true
        inputError = nil
        Task {
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            if let (data, _) = try? await MeineNetwork.imageSession.data(for: req), !data.isEmpty {
                loadFromRawData(data, sourceURL: url, autoSearch: false)
            } else {
                isLoadingInputImage = false
                inputError = "Không tải được ảnh từ URL này."
            }
        }
    }

    private func applyCropPreview() {
        guard let base = normalizedImage else { return }
        let rect = normalizedCropRect
        Task {
            let cropped = await Task.detached(priority: .userInitiated) {
                ReverseImagePreprocessor.cropAndEncodeJPEG(normalizedImage: base, normalizedCropRect: rect)?.image
            }.value
            croppedPreviewImage = cropped
        }
    }

    private func clearInputImage() {
        searchTask?.cancel()
        isSearching = false
        normalizedImage = nil
        croppedPreviewImage = nil
        normalizedCropRect = nil
        sourceImageURL = nil
        resultsByEngine = [:]
        inputError = nil
    }

    private func runSearch() {
        guard let base = normalizedImage, !enabledEngines.isEmpty else { return }
        searchTask?.cancel()
        let selected = ReverseSearchEngineID.allCases.filter { enabledEngines.contains($0) }
        let crop = normalizedCropRect
        let imgURL = (crop == nil) ? sourceImageURL : nil
        let sauceKey = ReverseSearchCredentialsStore.loadSauceNAOKey()

        isSearching = true
        resultsByEngine = Dictionary(uniqueKeysWithValues: selected.map { ($0, ReverseEngineState.loading) })

        searchTask = Task {
            let preparedOpt = await Task.detached(priority: .userInitiated) {
                ReverseImagePreprocessor.cropAndEncodeJPEG(normalizedImage: base, normalizedCropRect: crop)
            }.value
            guard let prepared = preparedOpt else {
                isSearching = false
                inputError = "Không thể nén ảnh sang JPEG để tìm kiếm."
                return
            }
            guard !Task.isCancelled else { return }

            await withTaskGroup(of: (ReverseSearchEngineID, ReverseEngineState).self) { group in
                for eng in selected {
                    group.addTask {
                        let res = await ReverseImageSearchEngine.search(
                            engine: eng,
                            jpegData: prepared.jpegData,
                            sourceImageURL: imgURL,
                            sauceNAOKey: sauceKey
                        )
                        return (eng, res)
                    }
                }
                for await (eng, state) in group {
                    if Task.isCancelled { break }
                    resultsByEngine[eng] = state
                }
            }
            if !Task.isCancelled {
                isSearching = false
            }
        }
    }

    private func triggerMeineCrossSearch(query: String) {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        searchTask?.cancel()
        app.pendingCrossSourceSearch = cleaned
        dismiss()
        onTriggerMeineSearch?(cleaned)
    }
}

// MARK: - Interactive Crop Studio (Hentai-Park CropPicture Motif)

private struct ReverseImageCropSheet: View {
    @Environment(\.dismiss) private var dismiss

    let image: UIImage
    let initialCropRect: CGRect?
    let onApply: (CGRect?) -> Void

    @State private var cropRect: CGRect
    @State private var dragStartRect: CGRect? = nil

    init(image: UIImage, initialCropRect: CGRect?, onApply: @escaping (CGRect?) -> Void) {
        self.image = image
        self.initialCropRect = initialCropRect
        self.onApply = onApply
        self._cropRect = State(initialValue: initialCropRect ?? CGRect(x: 0.08, y: 0.08, width: 0.84, height: 0.84))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                GeometryReader { geo in
                    let fitted = fittedImageFrame(imageSize: image.size, in: geo.size)
                    ZStack(alignment: .topLeading) {
                        Color.black.ignoresSafeArea()

                        Image(uiImage: image)
                            .resizable()
                            .frame(width: fitted.width, height: fitted.height)
                            .position(x: fitted.midX, y: fitted.midY)

                        // Dimming mask outside the active crop rectangle
                        let absCrop = CGRect(
                            x: fitted.minX + cropRect.minX * fitted.width,
                            y: fitted.minY + cropRect.minY * fitted.height,
                            width: cropRect.width * fitted.width,
                            height: cropRect.height * fitted.height
                        )
                        CropDimOverlay(bounds: geo.size, hole: absCrop)
                            .allowsHitTesting(false)

                        // Crop frame + rule-of-thirds + draggable body & 4 corner handles
                        ZStack {
                            Rectangle()
                                .strokeBorder(Color.white, lineWidth: 1.8)
                            // Rule of thirds lines
                            Path { p in
                                let w = absCrop.width
                                let h = absCrop.height
                                p.move(to: CGPoint(x: w / 3, y: 0)); p.addLine(to: CGPoint(x: w / 3, y: h))
                                p.move(to: CGPoint(x: 2 * w / 3, y: 0)); p.addLine(to: CGPoint(x: 2 * w / 3, y: h))
                                p.move(to: CGPoint(x: 0, y: h / 3)); p.addLine(to: CGPoint(x: w, y: h / 3))
                                p.move(to: CGPoint(x: 0, y: 2 * h / 3)); p.addLine(to: CGPoint(x: w, y: 2 * h / 3))
                            }
                            .stroke(Color.white.opacity(0.35), lineWidth: 0.7)
                        }
                        .frame(width: absCrop.width, height: absCrop.height)
                        .position(x: absCrop.midX, y: absCrop.midY)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture()
                                .onChanged { val in
                                    let base = dragStartRect ?? cropRect
                                    if dragStartRect == nil { dragStartRect = base }
                                    let dx = val.translation.width / max(fitted.width, 1)
                                    let dy = val.translation.height / max(fitted.height, 1)
                                    let newX = min(max(base.minX + dx, 0), 1 - base.width)
                                    let newY = min(max(base.minY + dy, 0), 1 - base.height)
                                    cropRect = CGRect(x: newX, y: newY, width: base.width, height: base.height)
                                }
                                .onEnded { _ in dragStartRect = nil }
                        )

                        cornerHandle(at: CGPoint(x: absCrop.minX, y: absCrop.minY), fitted: fitted, corner: .topLeading)
                        cornerHandle(at: CGPoint(x: absCrop.maxX, y: absCrop.minY), fitted: fitted, corner: .topTrailing)
                        cornerHandle(at: CGPoint(x: absCrop.minX, y: absCrop.maxY), fitted: fitted, corner: .bottomLeading)
                        cornerHandle(at: CGPoint(x: absCrop.maxX, y: absCrop.maxY), fitted: fitted, corner: .bottomTrailing)
                    }
                }

                HStack(spacing: 10) {
                    presetButton("Toàn ảnh") { cropRect = CGRect(x: 0, y: 0, width: 1, height: 1) }
                    presetButton("1:1") { applyAspectPreset(1.0) }
                    presetButton("3:4") { applyAspectPreset(0.75) }
                    presetButton("16:9") { applyAspectPreset(16.0 / 9.0) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .background(Color.black)
            .navigationTitle("Cắt khung tìm kiếm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Áp dụng") {
                        let isFull = cropRect.minX <= 0.01 && cropRect.minY <= 0.01 && cropRect.width >= 0.98 && cropRect.height >= 0.98
                        onApply(isFull ? nil : cropRect)
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }

    private enum Corner { case topLeading, topTrailing, bottomLeading, bottomTrailing }

    private func cornerHandle(at point: CGPoint, fitted: CGRect, corner: Corner) -> some View {
        Circle()
            .fill(Color.white)
            .frame(width: 24, height: 24)
            .shadow(color: .black.opacity(0.45), radius: 4)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(point)
            .gesture(
                DragGesture()
                    .onChanged { val in
                        let base = dragStartRect ?? cropRect
                        if dragStartRect == nil { dragStartRect = base }
                        let dx = val.translation.width / max(fitted.width, 1)
                        let dy = val.translation.height / max(fitted.height, 1)
                        let minSize: CGFloat = 0.12
                        var minX = base.minX
                        var minY = base.minY
                        var maxX = base.maxX
                        var maxY = base.maxY
                        switch corner {
                        case .topLeading:
                            minX = min(max(0, base.minX + dx), maxX - minSize)
                            minY = min(max(0, base.minY + dy), maxY - minSize)
                        case .topTrailing:
                            maxX = max(min(1, base.maxX + dx), minX + minSize)
                            minY = min(max(0, base.minY + dy), maxY - minSize)
                        case .bottomLeading:
                            minX = min(max(0, base.minX + dx), maxX - minSize)
                            maxY = max(min(1, base.maxY + dy), minY + minSize)
                        case .bottomTrailing:
                            maxX = max(min(1, base.maxX + dx), minX + minSize)
                            maxY = max(min(1, base.maxY + dy), minY + minSize)
                        }
                        cropRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                    }
                    .onEnded { _ in dragStartRect = nil }
            )
    }

    private func presetButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            withAnimation(.easeOut(duration: 0.18)) { action() }
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func applyAspectPreset(_ targetRatio: CGFloat) {
        let imgRatio = max(image.size.width, 1) / max(image.size.height, 1)
        let normRatio = targetRatio / imgRatio
        let w: CGFloat
        let h: CGFloat
        if normRatio >= 1 {
            w = 0.88
            h = min(0.88, w / normRatio)
        } else {
            h = 0.88
            w = min(0.88, h * normRatio)
        }
        cropRect = CGRect(x: (1 - w) * 0.5, y: (1 - h) * 0.5, width: w, height: h)
    }

    private func fittedImageFrame(imageSize: CGSize, in container: CGSize) -> CGRect {
        let pad: CGFloat = 20
        let availW = max(container.width - pad * 2, 1)
        let availH = max(container.height - pad * 2, 1)
        let imgAspect = max(imageSize.width, 1) / max(imageSize.height, 1)
        let boxAspect = availW / availH
        let w: CGFloat
        let h: CGFloat
        if imgAspect > boxAspect {
            w = availW
            h = availW / imgAspect
        } else {
            h = availH
            w = availH * imgAspect
        }
        return CGRect(
            x: (container.width - w) * 0.5,
            y: (container.height - h) * 0.5,
            width: w,
            height: h
        )
    }
}

private struct CropDimOverlay: View {
    let bounds: CGSize
    let hole: CGRect

    var body: some View {
        Path { path in
            path.addRect(CGRect(origin: .zero, size: bounds))
            path.addRect(hole)
        }
        .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
    }
}

// MARK: - Non-Persistent Interactive WebView (Zero Cookie Sync / Zero CAPTCHA Bypass)

private struct ReverseSearchInteractiveWebView: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    let title: String

    var body: some View {
        NavigationStack {
            NonPersistentWebRepresentable(url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Đóng") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Link(destination: url) {
                            Image(systemName: "safari")
                        }
                    }
                }
        }
        .meineSheetPresentation()
    }
}

private struct NonPersistentWebRepresentable: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        // Explicitly non-persistent data store: never leaks Google/Yandex cookies into WebViewCookieBridge!
        cfg.websiteDataStore = .nonPersistent()
        cfg.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: cfg)
        webView.customUserAgent = LiveMangaSourceEngine.browserUA
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
