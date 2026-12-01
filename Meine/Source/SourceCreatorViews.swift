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

    static let sampleDynamicAPIJSON: String = """
    {
      "id": "vn.meine.itunes-dynamic-api",
      "name": "iTunes Music (API Động + Tìm kiếm)",
      "version": "1.0",
      "design": {
        "eyebrow": "DYNAMIC API · LIVE SEARCH",
        "tagline": "Map trường JSON động & tìm kiếm trực tiếp qua REST API",
        "iconSymbol": "magnifyingglass.circle.fill",
        "accentHex": "#177A94",
        "fontStyle": "cleanSans",
        "cardStyle": "glass",
        "defaultLayout": "trackList",
        "cornerRadius": 22
      },
      "upstreams": [
        {
          "id": "itunes-api",
          "kind": "rest",
          "config": {
            "listURL": "https://itunes.apple.com/search?term=vpop&entity=song&limit=25",
            "searchURL": "https://itunes.apple.com/search?term={query}&entity=song&limit=30",
            "method": "GET",
            "defaultKind": "music",
            "itemsPath": "results",
            "mapping": {
              "id": "trackId",
              "title": "trackName",
              "subtitle": "artistName",
              "artist": "artistName",
              "album": "collectionName",
              "streamURL": "previewUrl",
              "coverURL": "artworkUrl100",
              "duration": "trackTimeMillis",
              "badge": "primaryGenreName"
            }
          }
        }
      ],
      "catalog": []
    }
    """

    static let fullMarkdown: String = """
    # Hướng dẫn tạo nguồn cho Meine iOS (v4.0)

    Meine hỗ trợ nạp nguồn **độc lập hoàn toàn** (mỗi chủ nguồn tự quyết định màu nền, chữ, thẻ, bố cục SDUI v2 và gom bộ tác phẩm) từ **REST API Map Động + Tìm kiếm trực tiếp**, **Web Scraper HTML**, **Google Drive**, **OneDrive / Dropbox / Cloudflare R2 / S3 / WebDAV / NAS**, hoặc **thư mục Local** trên iPhone/iPad.

    ---

    ## 1. Nguồn API Động (Dynamic JSON Mapping + Gom bộ tác phẩm + Chi tiết `detailURL`)

    Khai báo `kind: "rest"` kèm `listURL`, `searchURL` (hỗ trợ `{query}`, `{q}`, `{keyword}`, `{page}`), tùy chọn `detailURL` (hỗ trợ `{id}` để nạp danh sách tập/chương + tóm tắt + diễn viên khi bấm vào 1 bộ), `itemsPath`, và `mapping` (hỗ trợ dot-path `a.b.0.c` và chuỗi dự phòng `poster_url|thumb_url|cover`):

    ```json
    {
      "id": "vn.my-film-api",
      "name": "Kho Phim API Động",
      "version": "2.0",
      "upstreams": [
        {
          "id": "film-rest",
          "kind": "rest",
          "config": {
            "listURL": "https://api.example.com/v1/movies?page={page}",
            "searchURL": "https://api.example.com/v1/search?keyword={query}&page={page}",
            "detailURL": "https://api.example.com/v1/movie/{id}",
            "method": "GET",
            "headers": {
              "Accept": "application/json"
            },
            "defaultKind": "cinema",
            "itemsPath": "data.items",
            "coverBaseURL": "https://img.example.com/",
            "mapping": {
              "id": "_id|slug",
              "title": "name|title",
              "subtitle": "origin_name|year",
              "seriesID": "slug|_id",
              "seriesTitle": "name|title",
              "coverURL": "poster_url|thumb_url",
              "backdropURL": "backdrop_url|thumb_url",
              "streamURL": "episodes.0.link_m3u8|stream_url",
              "synopsis": "content|overview|description",
              "director": "director.0|director",
              "cast": "actor|cast",
              "genres": "category|genres",
              "year": "year",
              "status": "episode_current|status",
              "badge": "quality|episode_current",
              "rating": "tmdb.vote_average"
            }
          }
        }
      ],
      "catalog": []
    }
    ```

    ---

    ## 2. Cấu trúc `source.json` tĩnh + Giao diện Chủ Nguồn 100% Tự Do

    Chủ nguồn có thể tùy biến toàn bộ bản sắc trong `"design"`:
    - **Màu sắc riêng**: `backgroundHex` (màu nền canvas), `surfaceHex` (màu bề mặt thẻ), `inkHex` (màu chữ), `accentHex`, `secondaryAccentHex`, `colorScheme` (`"auto" | "dark" | "light"`).
    - **Hình ảnh & Header**: `heroBannerURL`, `headerStyle` (`"floating" | "heroBanner" | "magazine" | "compact" | "minimal"`), `fontStyle` (`"editorialSerif" | "cleanSans" | "rounded" | "monoTech"`).
    - **Thẻ & Lưới**: `cardStyle` (`"glass" | "posterBleed" | "editorial" | "outlined" | "compactList" | "minimal"`), `defaultLayout` (`"auto" | "sdui" | "grid2" | "grid3" | "editorial" | "trackList"`), `gridColumns` (`2..4`), `posterAspect` (`"poster" | "landscape" | "square" | "wide"`), `cornerRadius`.
    - **Gom tác phẩm (Work-First)**: Phim bộ, truyện tranh hoặc tiểu thuyết dùng chung `seriesID` + `seriesTitle` sẽ tự động gom thành **1 thẻ duy nhất** ngoài trang chủ; khi bấm vào sẽ mở trang chi tiết gồm tóm tắt (`synopsis`), diễn viên (`cast`), đạo diễn/tác giả (`director`/`author`), thể loại (`genres`) và danh sách tập/chương bên trong!

    ```json
    {
      "id": "vn.my-cinema-studio",
      "name": "Rạp Phim Ánh Kim",
      "version": "2.0.0",
      "updateURL": "https://example.com/meine/source.json",
      "passwordProtected": false,
      "design": {
        "eyebrow": "CINEMA STUDIO · 4K HDR",
        "tagline": "Phim tuyển chọn với giao diện chủ nguồn riêng",
        "iconSymbol": "film.stack.fill",
        "accentHex": "#E11D48",
        "secondaryAccentHex": "#FB7185",
        "backgroundHex": "#09090D",
        "surfaceHex": "#16161F",
        "inkHex": "#F8FAFC",
        "colorScheme": "dark",
        "headerStyle": "heroBanner",
        "fontStyle": "cleanSans",
        "cardStyle": "posterBleed",
        "defaultLayout": "sdui",
        "gridColumns": 3,
        "posterAspect": "poster",
        "cornerRadius": 18
      },
      "upstreams": [],
      "mirrors": [
        "https://backup-cdn.example.com/media/"
      ],
      "catalog": [
        {
          "id": "ep-01",
          "title": "Tập 1 — Khởi Hành",
          "subtitle": "Rạp Ánh Kim · 4K",
          "kind": "cinema",
          "symbol": "film",
          "seriesID": "hanh-trinh-anh-sang",
          "seriesTitle": "Hành Trình Ánh Sáng",
          "season": 1,
          "episode": 1,
          "year": "2025",
          "status": "Đang phát hành",
          "director": "Nguyễn Minh",
          "cast": ["Linh Đan", "Quốc Huy"],
          "genres": ["Viễn tưởng", "Phiêu lưu"],
          "synopsis": "Chuyến du hành vượt dải ngân hà để tìm lại tín hiệu cổ xưa.",
          "duration": 2640,
          "badge": "4K",
          "streamURL": "https://r2.example.com/film/ep01.m3u8",
          "coverURL": "https://r2.example.com/film/poster.jpg",
          "backdropURL": "https://r2.example.com/film/backdrop.jpg",
          "tags": ["Phim", "4K"]
        },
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
            }
          ],
          "tags": ["Nhạc", "Lossless"]
        }
      ]
    }
    ```

    ---

    ## 3. Nguồn từ Google Drive / OneDrive / WebDAV / Lưu trữ đám mây bất kỳ

    - **Google Drive Công Khai**: Chia sẻ thư mục ở chế độ *"Bất kỳ ai có đường liên kết đều có thể xem"*, rồi dán thẳng link `https://drive.google.com/drive/folders/<FOLDER_ID>` vào tab **Nạp nhanh**. Meine tự quét, tự ghép lời `.lrc/.elrc/.yrc/.krc/.qrc/.ttml/.ass/.srt` trùng tên bài hát và tự gắn `cover.jpg` làm ảnh bìa.
    - **OneDrive / Cloudflare R2 / AWS S3 / Backblaze B2 / NAS WebDAV / BunnyCDN**: Trỏ `streamURL`, `coverURL`, `lyricsURL` tới URL HTTPS trực tiếp (hỗ trợ HTTP `Range`).
    - **Dự phòng link chết**: Thêm mảng `"mirrors": ["https://mirror1...", "https://mirror2..."]` vào từng mục để tự chuyển mirror khi link chính lỗi.

    ---

    ## 4. Nguồn Web HTML Scraper (hỗ trợ cả Tìm kiếm web)

    Khai báo `upstream` loại `"scraper"` kèm regex trích xuất mục từ trang web bất kỳ (`itemPattern`, `hrefGroup`, `titleGroup`, tùy chọn `searchURL`):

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
            "searchURL": "https://example.com/tim-kiem?q={query}",
            "kind": "novel",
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

    ## 5. Tự do sáng tạo 100% bố cục chủ nguồn (SDUI v2)

    Chủ nguồn có thể dựng trang chủ riêng hoàn toàn bằng `"home"` với các khối SDUI v2 mới:
    - `spotlightHero`: Banner sân khấu toàn chiều ngang kèm nút phát nhanh (`itemID`, `height`).
    - `sourceTabs`: Nhiều tab con do chủ nguồn tự đặt tên (`tabs: [{ title, symbol, children }]`).
    - `bentoShowcase`: Lưới Bento 1 ô lớn + 2 ô nhỏ (`itemIDs`).
    - `workShelf`: Kệ tác phẩm cuộn ngang tự động gom bộ (`title`, `kind`, `tag`, `limit`).
    - `workGrid`: Lưới tác phẩm tự động gom bộ (`columns`, `kind`, `tag`, `limit`).
    - `continueRail`: Dải tiếp tục xem/đọc từ lịch sử của nguồn (`title`).
    - `customBanner`: Banner quảng bá tùy biến màu/ảnh/chữ (`title`, `subtitle`, `imageURL`, `accentHex`, `actionItemID`).
    - `genreStrip`: Dải thể loại bấm để lọc tức thì (`genres`).
    - Cùng toàn bộ khối SDUI v1 (`vStack`, `hStack`, `heroCarousel`, `deckCarousel`, `trackList`, `editorialHeader`, `sectionHeader`, `statBar`, `segmentedPills`, `parallaxBanner`, `glassCard`, `grid`, `mediaCard`, `divider`).

    ```json
    {
      "home": {
        "type": "vStack",
        "spacing": 18,
        "children": [
          { "type": "spotlightHero", "itemID": "ep-01", "height": 290 },
          { "type": "genreStrip", "genres": ["Tất cả", "Viễn tưởng", "Phiêu lưu", "Nhạc"] },
          { "type": "continueRail", "title": "Tiếp tục" },
          {
            "type": "sourceTabs",
            "tabs": [
              {
                "title": "Nổi bật",
                "symbol": "sparkles",
                "children": [
                  { "type": "bentoShowcase", "itemIDs": ["ep-01", "track-001"] },
                  { "type": "workShelf", "title": "Phim tuyển chọn", "kind": "cinema", "limit": 10 }
                ]
              },
              {
                "title": "Danh mục",
                "symbol": "square.grid.2x2",
                "children": [
                  { "type": "workGrid", "columns": 3, "limit": 24 }
                ]
              }
            ]
          },
          {
            "type": "customBanner",
            "title": "Bộ sưu tập cuối tuần",
            "subtitle": "Cập nhật mỗi thứ Sáu",
            "accentHex": "#E11D48",
            "actionItemID": "ep-01"
          }
        ]
      }
    }
    ```

    ---

    ## 6. Định dạng tệp Local & Cloud hỗ trợ

    | Loại | Định dạng hỗ trợ |
    |---|---|
    | **Phim / Video** | `MP4, M4V, MOV, MKV, AVI, WEBM, FLV, WMV, TS, M2TS, MTS, MPG, MPEG, VOB, RMVB, 3GP, OGV, M3U8, MPD` |
    | **Nhạc & Lời** | `MP3, M4A, FLAC, WAV, AAC, ALAC, AIFF, CAF, OGG, OPUS, WMA, APE, WV, DSF, DFF, AC3, DTS` + `.lrc, .elrc, .yrc, .krc, .qrc, .ttml, .ass, .srt` |
    | **Phụ đề phim** | `.srt, .vtt, .ass, .ssa, .sbv, .smi, .sami, .sub, .ttml, .dfxp` |
    | **Truyện tranh** | `.cbz, .zip, .pdf` + thư mục ảnh `JPG, PNG, WEBP, HEIC, AVIF, GIF, BMP, TIFF` |
    | **Tiểu thuyết / Sách** | `.epub, .txt, .md, .docx, .fb2, .rtf, .html, .xhtml, .pdf` |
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

// MARK: - Unified Source Creator Sheet (Local Templates + Dynamic API Mapper + .md Guide + Quick Import)

struct SourceImportSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    enum CreatorTab: String, CaseIterable, Identifiable {
        case localTemplate = "Local"
        case dynamicAPI = "API Động"
        case markdownGuide = "Hướng dẫn"
        case quickImport = "Nạp nhanh"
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

    // Pillar 2: Interactive Dynamic API Mapper & Live API Search Builder
    @State private var apiSourceName: String = ""
    @State private var apiDefaultKind: MediaKind = .cinema
    @State private var apiListURL: String = ""
    @State private var apiSearchURL: String = ""
    @State private var apiItemsPath: String = ""
    @State private var apiSearchItemsPath: String = ""
    @State private var apiCoverBaseURL: String = ""
    @State private var apiStreamBaseURL: String = ""
    @State private var apiMapID: String = ""
    @State private var apiMapTitle: String = ""
    @State private var apiMapSubtitle: String = ""
    @State private var apiMapStream: String = ""
    @State private var apiMapCover: String = ""
    @State private var apiMapBadge: String = ""
    @State private var apiMapArtist: String = ""
    @State private var apiMapSubtitleURL: String = ""
    @State private var apiHeadersText: String = ""
    @State private var apiTestQuery: String = ""
    @State private var apiTesting: Bool = false
    @State private var apiTestResult: DynamicAPITestResult?

    // Pillar 4: Quick Import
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
                case .dynamicAPI:
                    dynamicAPIBuilderBody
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
                    DocumentPicker(contentTypes: [.item, .json, .plainText, .data]) { url in
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        do {
                            let data = try Data(contentsOf: url)
                            guard let text = TextEncodingDecoder.decode(data) else {
                                inlineError = "Không giải mã được văn bản từ tệp \(url.lastPathComponent)."
                                return
                            }
                            let manifest = try SourceImporter.decode(text)
                            app.importManifest(manifest)
                            dismiss()
                        } catch {
                            inlineError = error.localizedDescription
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
                                    .frame(minHeight: 44)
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
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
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

    // MARK: - Pillar 2: Interactive Dynamic API Mapper & Live API Search Builder

    private var dynamicAPIBuilderBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Map API Động & Tìm kiếm qua API")
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    Text("Kết nối bất kỳ REST API JSON nào: tự map khóa `data.items`, trường con `a.b.0.c` hoặc dự phòng `poster_url|thumb_url`, và bật tìm kiếm trực tiếp `{query}` ngay trên thanh tìm kiếm.")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }

                // Quick Live Presets
                VStack(alignment: .leading, spacing: 8) {
                    Text("Mẫu điền nhanh để thử ngay")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.secondaryInkColor)
                    HStack(spacing: 8) {
                        Button {
                            HapticTap.selection()
                            applyITunesLivePreset()
                        } label: {
                            Label("iTunes Music (Live)", systemImage: "music.note.list")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: "#177A94"))

                        Button {
                            HapticTap.selection()
                            applyFilmRESTTemplatePreset()
                        } label: {
                            Label("Mẫu Phim REST", systemImage: "film.stack")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 18, border: app.theme.hairlineBorderColor)

                // Basic Info & Endpoints
                VStack(alignment: .leading, spacing: 10) {
                    Text("1. Thông tin nguồn & Endpoint")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)

                    TextField("Tên nguồn API (VD: Kho Phim API, Nhạc iTunes)", text: $apiSourceName)
                        .padding(10)
                        .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Picker("Loại mặc định", selection: $apiDefaultKind) {
                        ForEach([MediaKind.cinema, .music, .manga, .novel, .shorts], id: \.self) { k in
                            Text(k.accessibilityName).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField("List URL (hỗ trợ {page}): https://api…/list?page={page}", text: $apiListURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                        .padding(10)
                        .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    TextField("Search URL (hỗ trợ {query}, {page}): https://api…/search?q={query}", text: $apiSearchURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                        .padding(10)
                        .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    HStack(spacing: 8) {
                        TextField("itemsPath (VD: data.items)", text: $apiItemsPath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))
                            .padding(10)
                            .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        TextField("searchItemsPath (tuỳ chọn)", text: $apiSearchItemsPath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))
                            .padding(10)
                            .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    HStack(spacing: 8) {
                        TextField("coverBaseURL (tuỳ chọn)", text: $apiCoverBaseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))
                            .padding(10)
                            .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        TextField("streamBaseURL (tuỳ chọn)", text: $apiStreamBaseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))
                            .padding(10)
                            .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)

                // Dynamic JSON Field Mapping
                VStack(alignment: .leading, spacing: 10) {
                    Text("2. Map trường JSON động (để trống = tự nhận)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    Text("Hỗ trợ đường dẫn lồng nhau `a.b.0.c` và fallback ngăn cách bằng `|` (VD: `poster_url|thumb_url`).")
                        .font(.caption2)
                        .foregroundStyle(app.theme.secondaryInkColor)

                    apiMapRow("id", placeholder: "_id|slug|trackId", text: $apiMapID)
                    apiMapRow("title", placeholder: "name|title|trackName", text: $apiMapTitle)
                    apiMapRow("subtitle", placeholder: "origin_name|artistName", text: $apiMapSubtitle)
                    apiMapRow("streamURL", placeholder: "episodes.0.link_m3u8|previewUrl", text: $apiMapStream)
                    apiMapRow("coverURL", placeholder: "poster_url|artworkUrl100", text: $apiMapCover)
                    apiMapRow("badge", placeholder: "quality|primaryGenreName", text: $apiMapBadge)
                    apiMapRow("artist", placeholder: "artistName|author", text: $apiMapArtist)
                    apiMapRow("subtitleURL", placeholder: "subtitle_url|lyrics_url", text: $apiMapSubtitleURL)

                    Text("Headers tuỳ chọn (mỗi dòng `Key: Value`)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .padding(.top, 4)
                    TextField("Authorization: Bearer …", text: $apiHeadersText, axis: .vertical)
                        .lineLimit(2...4)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                        .padding(10)
                        .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)

                // Live Test & Preview Panel
                VStack(alignment: .leading, spacing: 10) {
                    Text("3. Chạy thử & Kiểm tra Map trực tiếp")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)

                    HStack(spacing: 8) {
                        TextField("Từ khóa test search (tuỳ chọn)", text: $apiTestQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(10)
                            .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Button {
                            Task { await runDynamicAPITest() }
                        } label: {
                            if apiTesting {
                                ProgressView().frame(minWidth: 74, minHeight: 44)
                            } else {
                                Label("Test", systemImage: "play.circle.fill")
                                    .font(.caption.weight(.bold))
                                    .frame(minWidth: 74, minHeight: 44)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(app.theme.filledAccentColor)
                        .disabled(apiTesting || (apiListURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && apiSearchURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    }

                    if let res = apiTestResult {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: res.items.isEmpty ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                    .foregroundStyle(res.items.isEmpty ? .orange : .green)
                                Text(res.items.isEmpty ? (res.errorMessage ?? "Chưa map được mục nào") : "HTTP \(res.statusCode) · Map thành công \(res.items.count) mục!")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(app.theme.inkColor)
                            }

                            if !res.detectedItemKeys.isEmpty {
                                Text("Khóa JSON phát hiện: \(res.detectedItemKeys.prefix(12).joined(separator: ", "))")
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(app.theme.secondaryInkColor)
                                    .textSelection(.enabled)
                            }

                            ForEach(res.items.prefix(3)) { item in
                                HStack(spacing: 8) {
                                    Image(systemName: item.symbol)
                                        .foregroundStyle(app.theme.filledAccentColor)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                        Text(item.streamURL ?? item.subtitle)
                                            .font(.caption2)
                                            .foregroundStyle(app.theme.secondaryInkColor)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(8)
                                .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                        .padding(10)
                        .background((res.items.isEmpty ? Color.orange : Color.green).opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)

                HStack(spacing: 10) {
                    Button {
                        HapticTap.light()
                        let manifest = buildDynamicAPIManifest()
                        if let data = try? JSONEncoder().encode(manifest),
                           let pretty = try? JSONSerialization.jsonObject(with: data),
                           let out = try? JSONSerialization.data(withJSONObject: pretty, options: [.prettyPrinted, .sortedKeys]),
                           let str = String(data: out, encoding: .utf8) {
                            UIPasteboard.general.string = str
                            app.showHUD("Đã sao chép JSON nguồn API Động")
                        }
                    } label: {
                        Label("Chép JSON", systemImage: "doc.on.doc")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 50)
                            .padding(.horizontal, 14)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        HapticTap.medium()
                        saveDynamicAPISource()
                    } label: {
                        Label("Tạo & Nạp nguồn API Động", systemImage: "bolt.horizontal.circle.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(app.theme.filledAccentColor)
                    .disabled(apiListURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && apiSearchURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(16)
        }
    }

    private func apiMapRow(_ key: String, placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            Text(key)
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .foregroundStyle(app.theme.filledAccentColor)
                .frame(width: 86, alignment: .leading)
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(.caption, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func applyITunesLivePreset() {
        apiSourceName = "iTunes Music (API Động)"
        apiDefaultKind = .music
        apiListURL = "https://itunes.apple.com/search?term=vpop&entity=song&limit=25"
        apiSearchURL = "https://itunes.apple.com/search?term={query}&entity=song&limit=30"
        apiItemsPath = "results"
        apiSearchItemsPath = "results"
        apiCoverBaseURL = ""
        apiStreamBaseURL = ""
        apiMapID = "trackId"
        apiMapTitle = "trackName"
        apiMapSubtitle = "artistName"
        apiMapStream = "previewUrl"
        apiMapCover = "artworkUrl100"
        apiMapBadge = "primaryGenreName"
        apiMapArtist = "artistName"
        apiMapSubtitleURL = ""
        apiHeadersText = ""
        apiTestQuery = "Son Tung"
        apiTestResult = nil
    }

    private func applyFilmRESTTemplatePreset() {
        apiSourceName = "Kho Phim API Động"
        apiDefaultKind = .cinema
        apiListURL = "https://api.example.com/v1/movies?page={page}"
        apiSearchURL = "https://api.example.com/v1/search?keyword={query}&page={page}"
        apiItemsPath = "data.items"
        apiSearchItemsPath = "data.items"
        apiCoverBaseURL = "https://img.example.com/"
        apiStreamBaseURL = ""
        apiMapID = "_id|slug"
        apiMapTitle = "name|title"
        apiMapSubtitle = "origin_name|year"
        apiMapStream = "episodes.0.link_m3u8|stream_url"
        apiMapCover = "poster_url|thumb_url"
        apiMapBadge = "quality|episode_current"
        apiMapArtist = ""
        apiMapSubtitleURL = "subtitle_url"
        apiHeadersText = ""
        apiTestQuery = ""
        apiTestResult = nil
    }

    private func buildDynamicAPIConfig() -> DynamicAPIConfig {
        var mapping: [String: String] = [:]
        func add(_ k: String, _ v: String) {
            let clean = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty { mapping[k] = clean }
        }
        add("id", apiMapID)
        add("title", apiMapTitle)
        add("subtitle", apiMapSubtitle)
        add("streamURL", apiMapStream)
        add("coverURL", apiMapCover)
        add("badge", apiMapBadge)
        add("artist", apiMapArtist)
        if apiDefaultKind == .music {
            add("lyricsURL", apiMapSubtitleURL)
        } else {
            add("subtitleURL", apiMapSubtitleURL)
        }

        var headers: [String: String] = [:]
        for line in apiHeadersText.split(whereSeparator: \.isNewline) {
            let raw = String(line).trimmingCharacters(in: .whitespaces)
            guard let colon = raw.firstIndex(of: ":") else { continue }
            let k = String(raw[..<colon]).trimmingCharacters(in: .whitespaces)
            let v = String(raw[raw.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if !k.isEmpty && !v.isEmpty { headers[k] = v }
        }

        return DynamicAPIConfig(
            listURL: apiListURL.trimmingCharacters(in: .whitespacesAndNewlines),
            searchURL: apiSearchURL.trimmingCharacters(in: .whitespacesAndNewlines),
            detailURL: nil,
            method: "GET",
            headers: headers,
            bodyTemplate: nil,
            itemsPath: apiItemsPath.trimmingCharacters(in: .whitespacesAndNewlines),
            searchItemsPath: apiSearchItemsPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : apiSearchItemsPath.trimmingCharacters(in: .whitespacesAndNewlines),
            defaultKind: apiDefaultKind,
            coverBaseURL: apiCoverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : apiCoverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            streamBaseURL: apiStreamBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : apiStreamBaseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            mapping: mapping
        )
    }

    private func buildDynamicAPIManifest() -> SourceManifest {
        let cfg = buildDynamicAPIConfig()
        let rawName = apiSourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = rawName.isEmpty ? "Nguồn API \(apiDefaultKind.accessibilityName)" : rawName
        let slug = finalName
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let sourceID = SourceID(rawValue: "api.\(slug.isEmpty ? String(UUID().uuidString.prefix(8)) : slug)")

        return SourceManifest(
            id: sourceID,
            name: finalName,
            version: "1.0",
            design: SourceDesignTheme(
                eyebrow: cfg.searchURL?.isEmpty == false ? "DYNAMIC API · LIVE SEARCH" : "DYNAMIC REST API",
                tagline: cfg.searchURL?.isEmpty == false ? "Hỗ trợ map JSON động & tìm kiếm trực tiếp qua API" : "Nguồn dữ liệu đồng bộ trực tiếp từ REST API",
                iconSymbol: apiDefaultKind.symbol,
                accentHex: "#177A94",
                fontStyle: "cleanSans",
                cardStyle: "glass",
                defaultLayout: apiDefaultKind == .music ? "trackList" : "grid2",
                cornerRadius: 20
            ),
            upstreams: [
                UpstreamDescriptor(id: "dynamic-rest", kind: .rest, config: cfg.toJSONValue())
            ],
            catalog: []
        )
    }

    private func runDynamicAPITest() async {
        inlineError = nil
        apiTesting = true
        defer { apiTesting = false }
        let cfg = buildDynamicAPIConfig()
        let q = apiTestQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let res = await UpstreamRunner.testDynamicAPI(config: cfg, testQuery: q.isEmpty ? nil : q)
        apiTestResult = res
    }

    private func saveDynamicAPISource() {
        inlineError = nil
        let manifest = buildDynamicAPIManifest()
        app.importManifest(manifest)
        dismiss()
    }

    // MARK: - Tab 4: Quick Import Existing Source (URL / Drive / JSON / QR / File)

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

            Section {
                TextEditor(text: $jsonText)
                    .font(.system(.caption, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 130)
                HStack(spacing: 12) {
                    Button("Nạp JSON / YAML") { importJSON() }
                        .disabled(jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Spacer()
                    Button("Dán từ Clipboard") { paste() }
                        .foregroundStyle(app.theme.filledAccentColor)
                }
            } header: {
                Text("Dán JSON / YAML trực tiếp")
            } footer: {
                Text("Tự động làm sạch ngoặc kép thông minh (“ ”), khung ```json, chú thích // và dấu phẩy thừa khi dán từ hướng dẫn hoặc Notes.")
            }

            Section("Tệp, Thư mục nhanh & QR") {
                Button { activePicker = .qr } label: { Label("Quét mã QR", systemImage: "qrcode.viewfinder") }
                Button { activePicker = .jsonFile } label: { Label("Chọn tệp .json / .yaml / .meine từ Files", systemImage: "doc") }
                Button { activePicker = .quickFolder } label: { Label("Chọn nhanh thư mục máy", systemImage: "folder") }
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
            inlineError = error.localizedDescription
        }
    }

    private func paste() {
        inlineError = nil
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            inlineError = "Clipboard đang trống."
            return
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            if DrivePublicResolver.folderID(from: trimmed) != nil {
                driveFolderLink = trimmed
            } else {
                urlText = trimmed
            }
        } else {
            jsonText = text
        }
    }
}
