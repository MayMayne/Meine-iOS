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

    var accentHex: String {
        switch self {
        case .musicLossless: return "#5A67D8"
        case .mangaShelf: return "#A15056"
        case .novelLibrary: return "#8A6524"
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

    var layoutDisplayTitle: String {
        switch self {
        case .musicLossless: return "Danh sách nhạc"
        case .mangaShelf: return "Lưới 3 cột"
        case .novelLibrary: return "Tạp chí chữ"
        case .cinemaVault: return "Lưới 2 cột"
        case .universalPersonal: return "Tự động"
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
            eyebrow: nil,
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        case shareGuide(URL)

        var id: String {
            switch self {
            case .qr: return "qr"
            case .jsonFile: return "jsonFile"
            case .shareGuide: return "shareGuide"
            }
        }
    }

    @State private var selectedTab: CreatorTab = .localTemplate
    @State private var activePicker: ActivePicker?
    @State private var showRawMarkdown = false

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
    @State private var rawLargeJSONPayload: String? = nil
    @State private var driveFolderLink = ""
    @State private var driveSourceName = ""
    @State private var busy = false
    @State private var inlineError: String?

    private let metallicAccentChoices: [(name: String, hex: String)] = [
        ("Ngọc Trai", "#5A67D8"),
        ("Vàng Hồng", "#A15056"),
        ("Sâm-panh", "#8A6524"),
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
                            .foregroundStyle(app.theme.warningColor)
                        Text(inlineError)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.primary)
                        Spacer()
                        Button {
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeOut(duration: 0.2)) {
                                self.inlineError = nil
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Đóng thông báo lỗi")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(app.theme.warningColor.opacity(0.14), in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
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
                        importSourceFile(url)
                    }
                case .shareGuide(let fileURL):
                    ShareSheet(items: [fileURL])
                }
            }
        }
        .task(id: inlineError) {
            guard inlineError != nil else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeOut(duration: 0.22)) {
                inlineError = nil
            }
        }
        .onAppear { app.isSourceImportSheetPresented = true }
        .onDisappear { app.isSourceImportSheetPresented = false }
    }

    private func presentLocalFolderPicker(forTemplate: Bool) {
        activePicker = nil
        app.isPresentingSystemPicker = true
        UIKitFolderPickerPresenter.shared.presentFolderPicker(
            onPick: { folderURL in
                app.isPresentingSystemPicker = false
                if forTemplate {
                    var design = selectedTemplate.makeDesignTheme(customTagline: localSourceTagline)
                    design.accentHex = localAccentHex
                    let cleanName = localSourceName.trimmingCharacters(in: .whitespacesAndNewlines)
                    app.importLocalFolder(
                        folderURL,
                        customName: cleanName.isEmpty ? nil : cleanName,
                        templateDesign: design,
                        filterKind: restrictToTemplateKind ? selectedTemplate.preferredMediaKind : nil
                    )
                } else {
                    app.importLocalFolder(folderURL)
                }
                dismiss()
            },
            onCancel: {
                app.isPresentingSystemPicker = false
            }
        )
    }

    // MARK: - Pillar 1: Personal Local Source Creator with Fixed Templates

    private var localTemplateCreatorBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Thư mục trên máy")
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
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
                        Label(selectedTemplate.layoutDisplayTitle, systemImage: "rectangle.3.group")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(app.theme.chipUnselectedFill, in: Capsule())
                        if restrictToTemplateKind, let kind = selectedTemplate.preferredMediaKind {
                            Label("Chỉ lọc \(kind.accessibilityName)", systemImage: "line.3.horizontal.decrease.circle")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(app.theme.inkColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(app.theme.chipUnselectedFill, in: Capsule())
                        }
                    }
                }
                .padding(16)
                .liquidGlassCard(cornerRadius: 22, border: accent.opacity(0.35))
                .progressiveReveal(index: 1)

                // 5 Curated Fixed Templates
                VStack(alignment: .leading, spacing: 10) {
                    Text("1. Chọn mẫu giao diện")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)

                    ForEach(Array(LocalSourceTemplate.allCases.enumerated()), id: \.element.id) { idx, tpl in
                        let picked = selectedTemplate == tpl
                        let tplAccent = Color(hex: tpl.accentHex)
                        Button {
                            HapticTap.selection()
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.quickState) {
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
                    Text("2. Tuỳ chỉnh nhanh")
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
                                    .background(
                                        picked ? Color(hex: choice.hex) : app.theme.chipUnselectedFill,
                                        in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                            .strokeBorder(picked ? Color(hex: choice.hex) : app.theme.hairlineBorderColor, lineWidth: picked ? 1 : 0.65)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if let kind = selectedTemplate.preferredMediaKind {
                        Toggle("Chỉ lấy tệp \(kind.accessibilityName) trong thư mục", isOn: $restrictToTemplateKind)
                            .font(.subheadline)
                            .tint(app.theme.filledAccentColor)
                    }
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)

                Button {
                    HapticTap.medium()
                    presentLocalFolderPicker(forTemplate: true)
                } label: {
                    Label("Chọn thư mục & Tạo nguồn", systemImage: "folder.badge.plus")
                }
                .buttonStyle(MeineButtonStyle(.primary))
            }
            .padding(16)
        }
    }

    // MARK: - Pillar 2: Complete Source Authoring Guide (.md for API / Web / Drive / Any Cloud Storage)

    private var markdownGuideBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Tài liệu tạo nguồn (.md)")
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)

                    HStack(spacing: 10) {
                        Button {
                            HapticTap.success()
                            UIPasteboard.general.string = MeineSourceMarkdownGuide.fullMarkdown
                            app.showHUD("Đã sao chép toàn bộ MEINE_SOURCE_GUIDE.md")
                        } label: {
                            Label("Chép .md", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                        Button {
                            exportMarkdownGuideFile()
                        } label: {
                            Label("Xuất tệp .md", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(MeineButtonStyle(.primary, compact: true))
                    }

                    Button {
                        HapticTap.medium()
                        if let manifest = try? SourceImporter.decode(MeineSourceMarkdownGuide.sampleStarterJSON) {
                            app.importManifest(manifest)
                            dismiss()
                        }
                    } label: {
                        Label("Nạp thử nguồn mẫu", systemImage: "sparkles")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, compact: true))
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
                    • Google Drive: Chia sẻ thư mục Công khai rồi dán thẳng link vào tab "Nạp nhanh".
                    • Ghép lời tự động: Đặt trùng tên với file nhạc (ví dụ `01 - Song.flac` + `01 - Song.yrc` + `Song.vi.lrc` + `Song.ttml`). Hỗ trợ đầy đủ LRC, ELRC, YRC, KRC, QRC, TTML, ASS, SRT.
                    • Ảnh bìa chung: Đặt `cover.jpg` / `folder.jpg` cùng thư mục hoặc nhúng trực tiếp vào thẻ ID3/MP4/FLAC.
                    • Tự do thiết kế (SDUI JSON): Dùng nút "Thiết kế" ở đầu nguồn để chỉnh trực quan rồi xuất Manifest JSON chia sẻ qua URL hoặc mã QR!
                    """,
                    codeTitle: "Xem toàn văn MEINE_SOURCE_GUIDE.md",
                    code: nil
                )

                // Collapsed raw Markdown source (avoids duplicating the 3 summary cards above)
                DisclosureGroup(isExpanded: $showRawMarkdown) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Spacer()
                            Button("Sao chép toàn văn") {
                                UIPasteboard.general.string = MeineSourceMarkdownGuide.fullMarkdown
                                app.showHUD("Đã sao chép Markdown")
                            }
                            .buttonStyle(MeineButtonStyle(.subtle, fullWidth: false, compact: true))
                        }
                        Text(MeineSourceMarkdownGuide.fullMarkdown)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(app.theme.inkColor.opacity(0.86))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.top, 8)
                } label: {
                    Label("Xem mã nguồn \(MeineSourceMarkdownGuide.fileName)", systemImage: "doc.plaintext")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(app.theme.filledAccentColor)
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
                        }
                        .buttonStyle(MeineButtonStyle(.subtle, fullWidth: false, compact: true))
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
                Text("Nguồn API trực tuyến")
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)

                // Quick Live Presets
                VStack(alignment: .leading, spacing: 8) {
                    Text("Mẫu điền nhanh")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.secondaryInkColor)
                    HStack(spacing: 8) {
                        Button {
                            HapticTap.selection()
                            applyITunesLivePreset()
                        } label: {
                            Label("iTunes Music", systemImage: "music.note.list")
                        }
                        .buttonStyle(MeineButtonStyle(.primary, compact: true))

                        Button {
                            HapticTap.selection()
                            applyFilmRESTTemplatePreset()
                        } label: {
                            Label("Mẫu nguồn phim", systemImage: "film.stack")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                    }
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

                // Basic Info & Endpoints
                VStack(alignment: .leading, spacing: 10) {
                    Text("1. Địa chỉ nguồn")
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
                    Text("3. Chạy thử & Kiểm tra Map")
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
                                ProgressView().controlSize(.small).tint(app.theme.filledAccentInkColor)
                            } else {
                                Label("Test", systemImage: "play.circle.fill")
                            }
                        }
                        .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                        .disabled(apiTesting || (apiListURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && apiSearchURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    }

                    if let res = apiTestResult {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: res.items.isEmpty ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                    .foregroundStyle(res.items.isEmpty ? app.theme.warningColor : app.theme.successColor)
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
                        .background((res.items.isEmpty ? app.theme.warningColor : app.theme.successColor).opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false))

                    Button {
                        HapticTap.medium()
                        saveDynamicAPISource()
                    } label: {
                        Label("Tạo nguồn API", systemImage: "bolt.horizontal.circle.fill")
                    }
                    .buttonStyle(MeineButtonStyle(.primary))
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
                eyebrow: nil,
                tagline: cfg.searchURL?.isEmpty == false ? "Nguồn API có tìm kiếm trực tiếp" : "Nguồn đồng bộ từ API",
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
        let hasPayload = rawLargeJSONPayload != nil || !jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 1) URL Import
                VStack(alignment: .leading, spacing: 10) {
                    Text("Nạp qua URL")
                        .font(.subheadline.weight(.semibold))
                    TextField("https://…/source.json", text: $urlText)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        Task { await loadURL() }
                    } label: {
                        Label(busy ? "Đang tải…" : "Tải & Nạp nguồn", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(MeineButtonStyle(.primary))
                    .disabled(busy || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)

                // 2) Google Drive Public Folder
                VStack(alignment: .leading, spacing: 10) {
                    Text("Google Drive")
                        .font(.subheadline.weight(.semibold))
                    TextField("Tên nguồn riêng", text: $driveSourceName)
                        .textFieldStyle(.roundedBorder)
                    TextField("https://drive.google.com/drive/folders/…", text: $driveFolderLink)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        importDrivePublic()
                    } label: {
                        Label("Tạo nguồn Google Drive", systemImage: "cloud.fill")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary))
                    .disabled(driveFolderLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)

                // 3) Paste JSON / YAML (TextKit 1 fixed-height editor — zero Form layout hang!)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Dán JSON / YAML")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if let large = rawLargeJSONPayload {
                            Text("\(max(1, large.utf8.count / 1024)) KB")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                    }

                    FastCodeTextView(
                        text: Binding(
                            get: { jsonText },
                            set: { newVal in
                                jsonText = newVal
                                if rawLargeJSONPayload != nil {
                                    rawLargeJSONPayload = nil
                                }
                            }
                        ),
                        placeholder: "{ \"id\": \"...\", \"name\": \"...\", \"catalog\": [...] }",
                        onLargePaste: { largeText in
                            applyLargePastedPayload(largeText)
                        }
                    )
                    .frame(height: 164)
                    .background(app.theme.surfaceCardFill, in: app.theme.controlShape())
                    .overlay(app.theme.controlShape().strokeBorder(app.theme.chipBorderColor, lineWidth: app.theme.uiTemplate.borderWidth))

                    HStack(spacing: 10) {
                        Button {
                            paste()
                        } label: {
                            Label("Dán nhanh", systemImage: "doc.on.clipboard")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                        Button {
                            importJSON()
                        } label: {
                            Label(busy ? "Đang nạp…" : "Nạp nguồn", systemImage: "checkmark.circle.fill")
                        }
                        .buttonStyle(MeineButtonStyle(.primary, compact: true))
                        .disabled(busy || !hasPayload)
                    }
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)

                // 4) Local File & QR (Personal folder creation lives in Tab 1 "Local")
                VStack(alignment: .leading, spacing: 10) {
                    Text("Tệp & Mã QR")
                        .font(.subheadline.weight(.semibold))

                    HStack(spacing: 10) {
                        Button {
                            HapticTap.light()
                            activePicker = .jsonFile
                        } label: {
                            Label("Chọn tệp", systemImage: "doc")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                        Button {
                            HapticTap.light()
                            activePicker = .qr
                        } label: {
                            Label("Quét QR", systemImage: "qrcode.viewfinder")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                    }
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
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
            guard (200..<300).contains(code) else {
                inlineError = "Không tải được nguồn (HTTP \(code))."
                return
            }
            let etag = http?.value(forHTTPHeaderField: "ETag")
            var manifest = try await Task.detached(priority: .userInitiated) {
                try SourceImporter.decode(data: data)
            }.value
            if manifest.updateURL == nil { manifest.updateURL = url }
            manifest.etag = etag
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
                eyebrow: nil,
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
        guard !busy else { return }
        inlineError = nil
        let payload = rawLargeJSONPayload ?? jsonText
        guard !payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            inlineError = "Chưa có nội dung JSON / YAML để nạp."
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                let manifest = try await Task.detached(priority: .userInitiated) {
                    try SourceImporter.decode(payload)
                }.value
                app.importManifest(manifest)
                dismiss()
            } catch {
                inlineError = error.localizedDescription
            }
        }
    }

    private func importSourceFile(_ url: URL) {
        guard !busy else { return }
        inlineError = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                let manifest = try await Task.detached(priority: .userInitiated) { () throws -> SourceManifest in
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    let data = try Data(contentsOf: url)
                    return try SourceImporter.decode(data: data)
                }.value
                app.importManifest(manifest)
                dismiss()
            } catch {
                inlineError = error.localizedDescription
            }
        }
    }

    private func applyLargePastedPayload(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        rawLargeJSONPayload = text
        let kb = max(1, text.utf8.count / 1024)
        let preview = String(trimmed.prefix(1_200))
        jsonText = "// Đã dán trọn vẹn \(kb) KB dữ liệu nguồn — nhấn \"Nạp nguồn\" để xử lý ngay.\n\n\(preview)\n…"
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
            return
        }
        // Protect UI responsiveness for massive (>64 KB) manifests while preserving 100% of pasted bytes
        if text.utf8.count > 65_536 {
            applyLargePastedPayload(text)
        } else {
            rawLargeJSONPayload = nil
            jsonText = text
        }
    }
}

/// TextKit 1 fixed-height scrollable code editor immune to SwiftUI Form/TextEditor AND direct context-menu multi-KB paste freezes.
private final class LargePasteGuardedTextView: UITextView {
    var onLargePaste: ((String) -> Void)?

    override func paste(_ sender: Any?) {
        if let pasted = UIPasteboard.general.string, pasted.utf8.count > 65_536 {
            onLargePaste?(pasted)
            return
        }
        super.paste(sender)
    }
}

private struct FastCodeTextView: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String = ""
    var onLargePaste: ((String) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> LargePasteGuardedTextView {
        let tv = LargePasteGuardedTextView(usingTextLayoutManager: false)
        tv.delegate = context.coordinator
        tv.onLargePaste = onLargePaste
        tv.isScrollEnabled = true
        tv.isEditable = true
        tv.backgroundColor = .clear
        tv.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.textColor = .label
        tv.autocorrectionType = .no
        tv.autocapitalizationType = .none
        tv.spellCheckingType = .no
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.smartInsertDeleteType = .no
        tv.inlinePredictionType = .no
        tv.dataDetectorTypes = []
        tv.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        tv.text = text
        return tv
    }

    func updateUIView(_ uiView: LargePasteGuardedTextView, context: Context) {
        context.coordinator.parent = self
        uiView.onLargePaste = onLargePaste
        if uiView.text != text && !context.coordinator.isEditingInternal {
            uiView.text = text
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: FastCodeTextView
        var isEditingInternal = false
        init(parent: FastCodeTextView) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            isEditingInternal = true
            parent.text = textView.text ?? ""
            isEditingInternal = false
        }
    }
}
