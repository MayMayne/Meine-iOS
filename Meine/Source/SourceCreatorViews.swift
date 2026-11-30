import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Fixed Curated Local Source Templates (Người dùng setup nguồn Local cá nhân siêu nhanh)

enum LocalSourceTemplate: String, CaseIterable, Identifiable, Sendable {
    case musicLossless
    case mangaShelf
    case novelLibrary
    case cinemaVault
    case universalPersonal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .musicLossless: return "Nhạc & Lời Lossless"
        case .mangaShelf: return "Kệ Truyện Tranh"
        case .novelLibrary: return "Tủ Tiểu Thuyết"
        case .cinemaVault: return "Rạp Phim Nội Bộ"
        case .universalPersonal: return "Kho Cá Nhân Tổng Hợp"
        }
    }

    var subtitle: String {
        switch self {
        case .musicLossless: return "MP3/M4A/FLAC/WAV · Tự ghép .lrc/.yrc/.krc/.qrc/.ttml & bìa"
        case .mangaShelf: return "CBZ/ZIP/Ảnh · Lưới 3 cột đọc trực tiếp không giải nén"
        case .novelLibrary: return "EPUB/TXT · Tách chương thông minh + dịch AI theo thể loại"
        case .cinemaVault: return "MP4/MKV/MOV · Tự gom tập SxxEyy & phụ đề ASS/SRT"
        case .universalPersonal: return "Gom toàn bộ nhạc, truyện, phim trong cùng thư mục"
        }
    }

    var symbol: String {
        switch self {
        case .musicLossless: return "music.note.list"
        case .mangaShelf: return "book.pages.fill"
        case .novelLibrary: return "books.vertical.fill"
        case .cinemaVault: return "film.stack.fill"
        case .universalPersonal: return "sparkles.rectangle.stack.fill"
        }
    }

    var eyebrow: String {
        switch self {
        case .musicLossless: return "LOCAL AUDIO · LOSSLESS & LYRICS"
        case .mangaShelf: return "LOCAL MANGA · ZERO-EXTRACT CBZ"
        case .novelLibrary: return "LOCAL NOVEL · EPUB & AI STUDIO"
        case .cinemaVault: return "LOCAL CINEMA · HDR & SUBTITLES"
        case .universalPersonal: return "LOCAL PERSONAL HUB"
        }
    }

    var accentHex: String {
        switch self {
        case .musicLossless: return "#5A67D8"
        case .mangaShelf: return "#B5656A"
        case .novelLibrary: return "#9B7634"
        case .cinemaVault: return "#4A5568"
        case .universalPersonal: return "#177A94"
        }
    }

    var defaultLayout: String {
        switch self {
        case .musicLossless: return "trackList"
        case .mangaShelf: return "grid3"
        case .novelLibrary: return "editorial"
        case .cinemaVault: return "grid2"
        case .universalPersonal: return "auto"
        }
    }

    var fontStyle: String {
        switch self {
        case .novelLibrary: return "editorialSerif"
        case .musicLossless: return "cleanSans"
        case .mangaShelf: return "rounded"
        case .cinemaVault: return "cleanSans"
        case .universalPersonal: return "editorialSerif"
        }
    }

    var preferredMediaKind: MediaKind? {
        switch self {
        case .musicLossless: return .music
        case .mangaShelf: return .manga
        case .novelLibrary: return .novel
        case .cinemaVault: return .cinema
        case .universalPersonal: return nil
        }
    }

    func makeDesignTheme(customTagline: String? = nil) -> SourceDesignTheme {
        SourceDesignTheme(
            eyebrow: eyebrow,
            tagline: (customTagline?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? customTagline?.trimmingCharacters(in: .whitespacesAndNewlines)
                : subtitle,
            iconSymbol: symbol,
            accentHex: accentHex,
            fontStyle: fontStyle,
            cardStyle: "glass",
            defaultLayout: defaultLayout,
            cornerRadius: 22
        )
    }
}

// MARK: - Complete Authoring Markdown Guide (API, Web Scraper, Drive / Cloud Storage, SDUI)

enum MeineSourceMarkdownGuide {
    static let fileName = "MEINE_SOURCE_GUIDE.md"

    static let fullMarkdown: String = """
    # Hướng dẫn tạo nguồn cho Meine iOS (v2.4)

    Meine hỗ trợ nạp nguồn **độc lập hoàn toàn** (mỗi nguồn giữ giao diện thiết kế riêng) từ **REST API**, **Web Scraper HTML**, **Google Drive**, **OneDrive / Dropbox / Cloudflare R2 / S3 / WebDAV / NAS**, hoặc **thư mục Local** trên iPhone/iPad.

    ---

    ## 1. Cấu trúc tệp `source.json` chuẩn (REST API / Direct Storage / R2 / S3 / WebDAV)

    Chỉ cần đặt tệp JSON này lên GitHub Gist, Cloudflare Pages, VPS hoặc bất kỳ đường dẫn HTTPS nào rồi dán link vào mục **Nạp nguồn → URL**.

    ```json
    {
      "id": "vn.my-music-hub",
      "name": "Kho Nhạc Ánh Kim",
      "version": "1.0.0",
      "updateURL": "https://example.com/meine/source.json",
      "passwordProtected": false,
      "design": {
        "eyebrow": "LOSSLESS · HI-RES AUDIO",
        "tagline": "Nhạc chất lượng cao kèm lời từng chữ YRC/TTML",
        "iconSymbol": "music.note.list",
        "accentHex": "#5A67D8",
        "fontStyle": "editorialSerif",
        "cardStyle": "glass",
        "defaultLayout": "trackList",
        "cornerRadius": 22
      },
      "upstreams": [
        {
          "id": "primary-cdn",
          "kind": "rest",
          "config": {
            "url": "https://r2.example.com/audio/"
          }
        }
      ],
      "mirrors": [
        "https://backup-cdn.example.com/audio/"
      ],
      "catalog": [
        {
          "id": "track-001",
          "title": "Đêm Mưa Thành Phố",
          "subtitle": "Nghệ sĩ Demo · Album Ánh Kim",
          "kind": "music",
          "symbol": "music.note",
          "artist": "Nghệ sĩ Demo",
          "album": "Ánh Kim",
          "duration": 214,
          "badge": "FLAC",
          "streamURL": "https://r2.example.com/audio/dem-mua.flac",
          "coverURL": "https://r2.example.com/audio/cover.jpg",
          "lyricsURL": "https://r2.example.com/audio/dem-mua.yrc",
          "lyricOptions": [
            {
              "id": "opt-yrc",
              "label": "YRC · Từng chữ",
              "formatRaw": "yrc",
              "url": "https://r2.example.com/audio/dem-mua.yrc",
              "isEmbedded": false
            },
            {
              "id": "opt-lrc",
              "label": "LRC · Theo câu (VI)",
              "formatRaw": "lrc",
              "url": "https://r2.example.com/audio/dem-mua.vi.lrc",
              "isEmbedded": false
            }
          ],
          "tags": ["Nhạc", "Lossless", "YRC"],
          "mirrors": [
            "https://backup-cdn.example.com/audio/dem-mua.flac"
          ]
        }
      ]
    }
    ```

    ---

    ## 2. Nguồn từ Google Drive / OneDrive / WebDAV / Lưu trữ đám mây bất kỳ

    - **Google Drive Công Khai**: Chia sẻ thư mục ở chế độ *"Bất kỳ ai có đường liên kết đều có thể xem"*, rồi dán thẳng link `https://drive.google.com/drive/folders/<FOLDER_ID>` vào tab **Nạp nhanh**. Meine tự quét, tự ghép lời `.lrc/.elrc/.yrc/.krc/.qrc/.ttml/.ass/.srt` trùng tên bài hát và tự gắn `cover.jpg` làm ảnh bìa!
    - **Cloudflare R2 / AWS S3 / Backblaze B2 / NAS WebDAV / BunnyCDN**: Trỏ `streamURL`, `coverURL`, `lyricsURL` tới URL HTTPS trực tiếp (hỗ trợ HTTP `Range` để tua mượt không cần tải toàn tệp).
    - **Dự phòng link chết**: Thêm mảng `"mirrors": ["https://mirror1...", "https://mirror2..."]` vào từng mục để Meine tự động chuyển mirror nếu link chính lỗi `403/404/5xx`.

    ---

    ## 3. Nguồn Web HTML Scraper (không cần API riêng)

    Khai báo `upstream` loại `"scraper"` kèm regex trích xuất mục từ trang web bất kỳ:

    ```json
    {
      "id": "vn.web-novel-demo",
      "name": "Trang Truyện Web",
      "version": "1.0",
      "upstreams": [
        {
          "id": "web-html",
          "kind": "scraper",
          "config": {
            "url": "https://example.com/truyen-moi",
            "itemPattern": "<a class=\\"story\\" href=\\"([^\\"]+)\\">([^<]+)</a>",
            "hrefGroup": 1,
            "titleGroup": 2
          }
        }
      ],
      "catalog": []
    }
    ```

    ---

    ## 4. Tự do thiết kế giao diện chủ nguồn (SDUI JSON)

    Chủ nguồn có thể chèn trường `"home"` để tự dựng bố cục riêng (`vStack`, `hStack`, `heroCarousel`, `segmentedPills`, `filterSheetTrigger`, `parallaxBanner`, `glassCard`, `grid`, `mediaCard`, `text`, `divider`):

    ```json
    "home": {
      "type": "vStack",
      "children": [
        { "type": "segmentedPills", "categories": ["Tất cả", "Nhạc", "Phim", "Truyện chữ"] },
        { "type": "heroCarousel", "itemIDs": ["track-001"], "aspectRatio": 1.65 },
        { "type": "grid", "columns": 2, "children": [{ "type": "mediaCard", "itemID": "track-001" }] }
      ]
    }
    ```

    ---

    ## 5. Quy ước đặt tên tệp Local & Cloud để tự nhận siêu tốc

    | Loại | Quy ước đặt tên |
    |---|---|
    | **Nhạc + Lời nhiều định dạng** | `01 - Ten Bai.flac` + `01 - Ten Bai.yrc` + `01 - Ten Bai.vi.lrc` + `Ten Bai.ttml` |
    | **Ảnh bìa chung thư mục** | `cover.jpg`, `folder.jpg`, `album.png` (hoặc bìa nhúng sẵn trong MP3/M4A/FLAC) |
    | **Phim bộ / Anime** | `Ten Phim S01E01.mkv` + `Ten Phim S01E01.ass` (hoặc `.srt`, `.vtt`) |
    | **Truyện tranh** | Tệp `.cbz` / `.zip` chứa ảnh theo thứ tự (đọc trực tiếp không giải nén) |
    | **Tiểu thuyết** | Tệp `.epub` hoặc `.txt` (tự nhận Quyển / Chương) |

    > **Mẹo**: Bạn có thể thiết kế giao diện trực quan ngay trong ứng dụng qua nút **Thiết kế** ở đầu mỗi nguồn, rồi bấm **Sao chép Manifest JSON** để chia sẻ hoặc đăng tải cho người khác nạp bằng URL / QR!
    """

    static let sampleStarterJSON: String = """
    {
      "id": "vn.meine.starter-template",
      "name": "Nguồn Mẫu API & Cloud",
      "version": "1.0",
      "passwordProtected": false,
      "design": {
        "eyebrow": "STARTER TEMPLATE · API / R2 / DRIVE",
        "tagline": "Nguồn mẫu tạo từ Hướng dẫn .md — chỉnh sửa tự do trong Thiết kế nguồn",
        "iconSymbol": "sparkles",
        "accentHex": "#5A67D8",
        "fontStyle": "editorialSerif",
        "cardStyle": "glass",
        "defaultLayout": "trackList",
        "cornerRadius": 22
      },
      "upstreams": [
        {
          "id": "demo-rest",
          "kind": "rest",
          "config": { "url": "https://example.com/api/catalog" }
        }
      ],
      "mirrors": [],
      "catalog": [
        {
          "id": "starter-audio-1",
          "title": "Ánh Kim Đêm Mưa (Bản mẫu)",
          "subtitle": "Meine Starter · Demo Synced Lyrics",
          "kind": "music",
          "symbol": "music.note",
          "artist": "Meine Studio",
          "badge": "LRC",
          "tags": ["Nhạc", "Demo", "LRC"],
          "lyrics": "[00:01.00]Ánh đèn phố khẽ trôi trong làn mưa\\n[00:05.20]Tiếng nhạc ngân vang giữa khoảng trời yên\\n[00:09.60]Từng giai điệu mượt mà không tạp âm"
        }
      ]
    }
    """
}

// MARK: - Unified 2-Pillar Source Creator Sheet (Local Templates + .md Guide + Quick Import)

struct SourceImportSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    enum CreatorTab: String, CaseIterable, Identifiable {
        case localTemplate = "Nguồn Local"
        case markdownGuide = "Hướng dẫn .md"
        case quickImport = "Nạp có sẵn"
        var id: String { rawValue }
    }

    private enum ActivePicker: Identifiable {
        case qr
        case jsonFile
        case localFolder
        case quickFolder
        case shareGuide(URL)

        var id: String {
            switch self {
            case .qr: return "qr"
            case .jsonFile: return "jsonFile"
            case .localFolder: return "localFolder"
            case .quickFolder: return "quickFolder"
            case .shareGuide: return "shareGuide"
            }
        }
    }

    @State private var selectedTab: CreatorTab = .localTemplate
    @State private var activePicker: ActivePicker?

    // Pillar 1: Local Source Template Creator
    @State private var selectedTemplate: LocalSourceTemplate = .musicLossless
    @State private var localSourceName: String = ""
    @State private var localSourceTagline: String = ""
    @State private var localAccentHex: String = "#5A67D8"
    @State private var restrictToTemplateKind: Bool = false

    // Pillar 3: Quick Import
    @State private var urlText = ""
    @State private var jsonText = ""
    @State private var driveFolderLink = ""
    @State private var driveSourceName = ""
    @State private var busy = false
    @State private var inlineError: String?

    private let metallicAccentChoices: [(name: String, hex: String)] = [
        ("Ngọc Trai", "#5A67D8"),
        ("Vàng Hồng", "#B5656A"),
        ("Sâm-panh", "#9B7634"),
        ("Bạc", "#4A5568"),
        ("Xanh Ngọc", "#177A94")
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Chế độ tạo nguồn", selection: $selectedTab) {
                    ForEach(CreatorTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if let inlineError {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(inlineError)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.primary)
                        Spacer()
                        Button {
                            self.inlineError = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                }

                SheetFeedbackBanner()
                    .padding(.horizontal, 16)

                switch selectedTab {
                case .localTemplate:
                    localTemplateCreatorBody
                case .markdownGuide:
                    markdownGuideBody
                case .quickImport:
                    quickImportBody
                }
            }
            .background(MetallicCanvasBackground(animated: false))
            .navigationTitle("Tạo & Nạp nguồn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .sheet(item: $activePicker) { picker in
                switch picker {
                case .qr:
                    QRScannerSheet { code in
                        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let manifest = try? SourceImporter.importQRPayload(trimmed) {
                            app.importManifest(manifest)
                            dismiss()
                        } else if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
                            selectedTab = .quickImport
                            if DrivePublicResolver.folderID(from: trimmed) != nil {
                                driveFolderLink = trimmed
                                importDrivePublic()
                            } else {
                                urlText = trimmed
                                Task { await loadURL() }
                            }
                        } else {
                            inlineError = "Mã QR không hợp lệ hoặc không đúng định dạng Meine."
                        }
                    }
                case .jsonFile:
                    DocumentPicker(contentTypes: [.json, .plainText, .data]) { url in
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        if let text = try? String(contentsOf: url, encoding: .utf8),
                           let manifest = try? SourceImporter.decode(text) {
                            app.importManifest(manifest)
                            dismiss()
                        } else {
                            inlineError = "Không đọc được tệp nguồn JSON/YAML."
                        }
                    }
                case .localFolder:
                    FolderPicker { folderURL in
                        var design = selectedTemplate.makeDesignTheme(customTagline: localSourceTagline)
                        design.accentHex = localAccentHex
                        let cleanName = localSourceName.trimmingCharacters(in: .whitespacesAndNewlines)
                        app.importLocalFolder(
                            folderURL,
                            customName: cleanName.isEmpty ? nil : cleanName,
                            templateDesign: design,
                            filterKind: restrictToTemplateKind ? selectedTemplate.preferredMediaKind : nil
                        )
                        dismiss()
                    }
                case .quickFolder:
                    FolderPicker { folderURL in
                        app.importLocalFolder(folderURL)
                        dismiss()
                    }
                case .shareGuide(let fileURL):
                    ShareSheet(items: [fileURL])
                }
            }
        }
    }

    // MARK: - Pillar 1: Personal Local Source Creator with Fixed Templates

    private var localTemplateCreatorBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tạo nguồn Local cá nhân")
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    Text("Chọn sẵn 1 trong 5 template cố định để Meine tự sắp xếp giao diện, ghép lời bài hát cùng thư mục và giữ quyền đọc bền vững.")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                .progressiveReveal(index: 0)

                // Live Preview Card
                let accent = Color(hex: localAccentHex)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: selectedTemplate.symbol)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(localSourceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? selectedTemplate.title : localSourceName)
                                .font(.headline)
                                .foregroundStyle(app.theme.inkColor)
                                .lineLimit(1)
                            Text(localSourceTagline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? selectedTemplate.subtitle : localSourceTagline)
                                .font(.caption)
                                .foregroundStyle(app.theme.secondaryInkColor)
                                .lineLimit(2)
                        }
                        Spacer()
                    }
                    HStack(spacing: 8) {
                        Label("Bố cục: \(selectedTemplate.defaultLayout)", systemImage: "rectangle.3.group")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(accent.opacity(0.14), in: Capsule())
                        if restrictToTemplateKind, let kind = selectedTemplate.preferredMediaKind {
                            Label("Chỉ lọc \(kind.accessibilityName)", systemImage: "line.3.horizontal.decrease.circle")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(app.theme.inkColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(app.theme.elevatedSurfaceColor, in: Capsule())
                        }
                    }
                }
                .padding(16)
                .liquidGlassCard(cornerRadius: 22, border: accent.opacity(0.35))
                .progressiveReveal(index: 1)

                // 5 Curated Fixed Templates
                VStack(alignment: .leading, spacing: 10) {
                    Text("1. Chọn Template nguồn Local")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)

                    ForEach(Array(LocalSourceTemplate.allCases.enumerated()), id: \.element.id) { idx, tpl in
                        let picked = selectedTemplate == tpl
                        let tplAccent = Color(hex: tpl.accentHex)
                        Button {
                            HapticTap.selection()
                            withAnimation(MeineMotion.quickState) {
                                selectedTemplate = tpl
                                localAccentHex = tpl.accentHex
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: tpl.symbol)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(picked ? .white : tplAccent)
                                    .frame(width: 42, height: 42)
                                    .background(picked ? tplAccent : tplAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tpl.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(app.theme.inkColor)
                                    Text(tpl.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(picked ? tplAccent : app.theme.secondaryInkColor.opacity(0.5))
                            }
                            .padding(12)
                            .frame(minHeight: 62)
                            .liquidGlassCard(
                                cornerRadius: 18,
                                border: picked ? tplAccent.opacity(0.65) : app.theme.hairlineBorderColor
                            )
                        }
                        .buttonStyle(.plain)
                        .catalogReveal(index: idx + 2)
                    }
                }

                // Personalization Inputs
                VStack(alignment: .leading, spacing: 12) {
                    Text("2. Tuỳ chỉnh nhanh nguồn của bạn")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)

                    TextField("Tên nguồn cá nhân (để trống sẽ lấy tên thư mục)", text: $localSourceName)
                        .padding(12)
                        .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    TextField("Mô tả ngắn (tuỳ chọn)", text: $localSourceTagline)
                        .padding(12)
                        .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(metallicAccentChoices, id: \.hex) { choice in
                                let picked = localAccentHex.uppercased() == choice.hex.uppercased()
                                Button {
                                    HapticTap.selection()
                                    localAccentHex = choice.hex
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(Color(hex: choice.hex))
                                            .frame(width: 14, height: 14)
                                        Text(choice.name)
                                            .font(.caption.weight(picked ? .bold : .medium))
                                    }
                                    .foregroundStyle(picked ? .white : app.theme.inkColor)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 40)
                                    .background(picked ? Color(hex: choice.hex) : app.theme.elevatedSurfaceColor, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if let kind = selectedTemplate.preferredMediaKind {
                        Toggle("Chỉ lấy tệp \(kind.accessibilityName) trong thư mục", isOn: $restrictToTemplateKind)
                            .font(.subheadline)
                            .tint(Color(hex: localAccentHex))
                    }
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)

                Button {
                    HapticTap.medium()
                    activePicker = .localFolder
                } label: {
                    Label("Chọn thư mục trên máy & Tạo nguồn ngay", systemImage: "folder.badge.plus")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: localAccentHex))
            }
            .padding(16)
        }
    }

    // MARK: - Pillar 2: Complete Source Authoring Guide (.md for API / Web / Drive / Any Cloud Storage)

    private var markdownGuideBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tài liệu tạo nguồn chuẩn (.md)")
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    Text("Hướng dẫn đầy đủ cách tạo nguồn từ REST API, Web HTML Scraper, Google Drive, Cloudflare R2, S3, WebDAV hay bất kỳ kho lưu trữ nào — kèm mẫu SDUI JSON tự do.")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)

                    HStack(spacing: 10) {
                        Button {
                            HapticTap.success()
                            UIPasteboard.general.string = MeineSourceMarkdownGuide.fullMarkdown
                            app.showHUD("Đã sao chép toàn bộ MEINE_SOURCE_GUIDE.md")
                        } label: {
                            Label("Chép .md", systemImage: "doc.on.doc")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            exportMarkdownGuideFile()
                        } label: {
                            Label("Xuất tệp .md", systemImage: "square.and.arrow.up")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentInkColor)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(app.theme.filledAccentColor)
                    }

                    Button {
                        HapticTap.medium()
                        if let manifest = try? SourceImporter.decode(MeineSourceMarkdownGuide.sampleStarterJSON) {
                            app.importManifest(manifest)
                            dismiss()
                        }
                    } label: {
                        Label("Nạp thử Nguồn Mẫu từ tài liệu ngay", systemImage: "sparkles")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(app.theme.filledAccentColor)
                }
                .padding(16)
                .liquidGlassCard(cornerRadius: 22, border: app.theme.hairlineBorderColor)
                .progressiveReveal(index: 0)

                // Structured Markdown Sections rendered natively with copyable code blocks
                guideSectionCard(
                    index: 1,
                    icon: "network",
                    title: "1. Nguồn REST API / Cloud R2 / S3 / WebDAV",
                    summary: "Đặt tệp JSON lên GitHub Gist, Cloudflare Pages, R2, S3 hoặc VPS bất kỳ. Hỗ trợ HTTP Range tua tức thì, nhiều mirror dự phòng và nhiều định dạng lời nhạc song song.",
                    codeTitle: "source.json (REST / Direct Storage)",
                    code: MeineSourceMarkdownGuide.sampleStarterJSON
                )

                guideSectionCard(
                    index: 2,
                    icon: "globe",
                    title: "2. Nguồn Web HTML Scraper (không cần API)",
                    summary: "Khai báo upstream loại \"scraper\" kèm biểu thức regex để trích xuất tiêu đề và liên kết trực tiếp từ trang web bất kỳ.",
                    codeTitle: "scraper-source.json",
                    code: """
                    {
                      "id": "vn.web-scraper-demo",
                      "name": "Nguồn Web HTML",
                      "version": "1.0",
                      "upstreams": [{
                        "id": "html",
                        "kind": "scraper",
                        "config": {
                          "url": "https://example.com/list",
                          "itemPattern": "<a href=\\"([^\\"]+)\\">([^<]+)</a>",
                          "hrefGroup": 1,
                          "titleGroup": 2
                        }
                      }],
                      "catalog": []
                    }
                    """
                )

                guideSectionCard(
                    index: 3,
                    icon: "externaldrive.badge.icloud",
                    title: "3. Google Drive, OneDrive & Quy ước ghép Lời / Bìa",
                    summary: """
                    • Google Drive: Chia sẻ thư mục Công khai rồi dán thẳng link vào tab "Nạp có sẵn".
                    • Ghép lời tự động: Đặt trùng tên với file nhạc (ví dụ `01 - Song.flac` + `01 - Song.yrc` + `Song.vi.lrc` + `Song.ttml`). Hỗ trợ đầy đủ LRC, ELRC, YRC, KRC (kể cả krc1 mã hoá), QRC, TTML, ASS, SRT.
                    • Ảnh bìa chung: Đặt `cover.jpg` / `folder.jpg` cùng thư mục hoặc nhúng trực tiếp vào thẻ ID3/MP4/FLAC.
                    • Tự do thiết kế (SDUI JSON): Dùng nút "Thiết kế" ở đầu nguồn để chỉnh trực quan rồi xuất Manifest JSON chia sẻ qua URL hoặc mã QR!
                    """,
                    codeTitle: "Xem toàn văn MEINE_SOURCE_GUIDE.md",
                    code: nil
                )

                // Raw Markdown Preview block for developers
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(MeineSourceMarkdownGuide.fileName, systemImage: "doc.plaintext")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(app.theme.filledAccentColor)
                        Spacer()
                        Button("Sao chép") {
                            UIPasteboard.general.string = MeineSourceMarkdownGuide.fullMarkdown
                            app.showHUD("Đã sao chép Markdown")
                        }
                        .font(.caption.weight(.semibold))
                    }
                    Text(MeineSourceMarkdownGuide.fullMarkdown)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(app.theme.inkColor.opacity(0.86))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 18, border: app.theme.hairlineBorderColor)
                .scrollReveal()
            }
            .padding(16)
        }
    }

    private func guideSectionCard(
        index: Int,
        icon: String,
        title: String,
        summary: String,
        codeTitle: String,
        code: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(width: 34, height: 34)
                    .background(app.theme.filledAccentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(app.theme.inkColor)
            }
            Text(summary)
                .font(.caption)
                .foregroundStyle(app.theme.secondaryInkColor)
                .fixedSize(horizontal: false, vertical: true)

            if let code {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(codeTitle)
                            .font(.system(.caption2, design: .monospaced).weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                        Spacer()
                        Button {
                            HapticTap.light()
                            UIPasteboard.general.string = code
                            app.showHUD("Đã chép mẫu JSON")
                        } label: {
                            Label("Chép mẫu", systemImage: "doc.on.doc")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(code)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(app.theme.inkColor.opacity(0.9))
                            .textSelection(.enabled)
                    }
                }
                .padding(12)
                .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .padding(14)
        .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)
        .catalogReveal(index: index)
    }

    // MARK: - Tab 3: Quick Import Existing Source (URL / Drive / JSON / QR / File)

    private var quickImportBody: some View {
        Form {
            Section("Nạp qua URL (GitHub / Gist / Cloudflare / VPS / API)") {
                TextField("https://…/source.json", text: $urlText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button(busy ? "Đang tải…" : "Tải & Nạp nguồn") { Task { await loadURL() } }
                    .disabled(busy || urlText.isEmpty)
            }

            Section("Google Drive Public Folder") {
                TextField("Tên nguồn riêng (VD: Kho Nhạc Lossless)", text: $driveSourceName)
                TextField("https://drive.google.com/drive/folders/…", text: $driveFolderLink)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Tạo nguồn Google Drive Public") { importDrivePublic() }
                    .disabled(driveFolderLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Section("Dán JSON / YAML trực tiếp") {
                TextEditor(text: $jsonText).frame(minHeight: 110)
                Button("Nạp JSON / YAML") { importJSON() }
                    .disabled(jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Section("Tệp, Thư mục nhanh & QR") {
                Button { activePicker = .qr } label: { Label("Quét mã QR", systemImage: "qrcode.viewfinder") }
                Button { activePicker = .jsonFile } label: { Label("Chọn tệp .json từ Files", systemImage: "doc") }
                Button { activePicker = .quickFolder } label: { Label("Chọn nhanh thư mục máy", systemImage: "folder") }
                Button { paste() } label: { Label("Dán từ Clipboard", systemImage: "doc.on.clipboard") }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func exportMarkdownGuideFile() {
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent(MeineSourceMarkdownGuide.fileName)
        do {
            try MeineSourceMarkdownGuide.fullMarkdown.write(to: outURL, atomically: true, encoding: .utf8)
            activePicker = .shareGuide(outURL)
        } catch {
            inlineError = "Không tạo được tệp hướng dẫn .md: \(error.localizedDescription)"
        }
    }

    private func loadURL() async {
        inlineError = nil
        let raw = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw) else {
            inlineError = "URL không hợp lệ."
            return
        }
        busy = true
        defer { busy = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            let http = response as? HTTPURLResponse
            let code = http?.statusCode ?? 200
            guard (200..<300).contains(code), let text = String(data: data, encoding: .utf8) else {
                inlineError = "Không tải được nguồn (HTTP \(code))."
                return
            }
            var manifest = try SourceImporter.decode(text)
            if manifest.updateURL == nil { manifest.updateURL = url }
            manifest.etag = http?.value(forHTTPHeaderField: "ETag")
            app.importManifest(manifest)
            dismiss()
        } catch {
            inlineError = "Không tải được nguồn từ URL: \(error.localizedDescription)"
        }
    }

    private func importDrivePublic() {
        inlineError = nil
        let raw = driveFolderLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let folderID = DrivePublicResolver.folderID(from: raw) ?? (raw.count > 10 ? raw : nil) else {
            inlineError = "Liên kết Google Drive không hợp lệ."
            return
        }
        let customTitle = driveSourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = customTitle.isEmpty ? "Drive \(folderID.prefix(6))" : customTitle
        let manifest = SourceManifest(
            id: SourceID(rawValue: "gdrive.\(folderID.prefix(12))"),
            name: title,
            version: "1.0",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "GOOGLE DRIVE · DIRECT STREAM",
                iconSymbol: "cloud.fill",
                accentHex: "#5A67D8",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [UpstreamDescriptor(id: "drive", kind: .googleDrivePublic, config: .object(["folderID": .string(folderID)]))],
            mirrors: [],
            home: nil,
            catalog: []
        )
        app.importManifest(manifest)
        dismiss()
    }

    private func importJSON() {
        inlineError = nil
        do {
            let manifest = try SourceImporter.decode(jsonText)
            app.importManifest(manifest)
            dismiss()
        } catch {
            inlineError = "JSON / YAML nguồn không hợp lệ: \(error.localizedDescription)"
        }
    }

    private func paste() {
        inlineError = nil
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            inlineError = "Clipboard đang trống."
            return
        }
        if text.hasPrefix("http://") || text.hasPrefix("https://") {
            if DrivePublicResolver.folderID(from: text) != nil {
                driveFolderLink = text
            } else {
                urlText = text
            }
        } else {
            jsonText = text
        }
    }
}
