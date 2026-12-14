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
        case api = "Nhập nhanh"
        case web = "Kho tiện ích"
        case iptvAndLinks = "IPTV & Link"
        case filesCloud = "Tệp & Cloud"
        var id: String { rawValue }
    }

    enum IPTVSubMode: String, CaseIterable, Identifiable {
        case m3u = "IPTV M3U"
        case xtream = "Xtream"
        case directLinks = "Link Phát"
        case torrServer = "TorrServer"
        var id: String { rawValue }
    }

    private enum ActivePicker: Identifiable {
        case qr
        case jsonFile
        case vbookZipFile
        case multiMediaFiles
        case guide
        case shareGuide(URL)
        case keiyoushiBrowser(MihonRepoIndex)
        case vbookBrowser(VBookRepoIndex)
        case hentaiParkBrowser(HentaiParkRepoIndex)
        case vaxBrowser(VaxRepoIndex)
        case meineMusicBrowser(MeineMusicRepoIndex)
        case installPicker(SourceManifest)
        case personalSourceBuilder

        var id: String {
            switch self {
            case .qr: return "qr"
            case .jsonFile: return "jsonFile"
            case .vbookZipFile: return "vbookZipFile"
            case .multiMediaFiles: return "multiMediaFiles"
            case .guide: return "guide"
            case .shareGuide: return "shareGuide"
            case .keiyoushiBrowser(let repo): return "keiyoushi:\(repo.repoURL)"
            case .vbookBrowser(let repo): return "vbook:\(repo.repoURL)"
            case .hentaiParkBrowser(let repo): return "hentaipark:\(repo.repoURL)"
            case .vaxBrowser(let repo): return "vax:\(repo.id)"
            case .meineMusicBrowser(let repo): return "meinemusic:\(repo.id)"
            case .installPicker(let m): return "installPicker:\(m.id.rawValue)"
            case .personalSourceBuilder: return "personalSourceBuilder"
            }
        }
    }

    @State private var selectedTab: CreatorTab = .api
    @State private var apiSubMode: Int = 0
    @State private var iptvSubMode: IPTVSubMode = .m3u
    @State private var filesSubMode: Int = 0
    @State private var activePicker: ActivePicker?
    @State private var pendingKeiyoushiRepo: MihonRepoIndex?
    @State private var pendingVBookRepo: VBookRepoIndex?
    @State private var pendingInstallManifest: SourceManifest?
    @State private var showRawMarkdown = false

    // Tab 1: API & Universal Import (Dynamic REST/GraphQL + JSON/YAML/QR)
    @State private var apiSourceName: String = ""
    @State private var apiDefaultKind: MediaKind = .cinema
    @State private var apiMethod: String = "GET"
    @State private var apiDetailMethod: String = "GET"
    @State private var apiBodyTemplate: String = ""
    @State private var apiListURL: String = ""
    @State private var apiSearchURL: String = ""
    @State private var apiDetailURL: String = ""
    @State private var apiPopularURL: String = ""
    @State private var apiLatestURL: String = ""
    @State private var apiGenreURL: String = ""
    @State private var apiGenresURL: String = ""
    @State private var apiItemsPath: String = ""
    @State private var apiSearchItemsPath: String = ""
    @State private var apiCoverBaseURL: String = ""
    @State private var apiStreamBaseURL: String = ""
    @State private var apiLyricsURL: String = ""
    @State private var apiMapID: String = ""
    @State private var apiMapSlug: String = ""
    @State private var apiMapTitle: String = ""
    @State private var apiMapSubtitle: String = ""
    @State private var apiMapStream: String = ""
    @State private var apiMapCover: String = ""
    @State private var apiMapBadge: String = ""
    @State private var apiMapArtist: String = ""
    @State private var apiMapSubtitleURL: String = ""
    @State private var apiMapSynopsis: String = ""
    @State private var apiMapGenres: String = ""
    @State private var apiMapEpisodes: String = ""
    @State private var apiMapPageURLs: String = ""
    @State private var apiHeadersText: String = ""
    @State private var showAPIAdvanced: Bool = false
    @State private var apiTestQuery: String = ""
    @State private var apiTesting: Bool = false
    @State private var apiTestResult: DynamicAPITestResult?

    // Tab 2: vBook / Mihon / Anikku Extension Repos
    @State private var vbookRepoURL: String = ""
    @State private var vbookLoading: Bool = false
    @State private var mihonRepoURL: String = ""

    // Tab 3: IPTV M3U/M3U8, Xtream Codes API & Direct Player Links / TorrServer
    @State private var iptvName: String = ""
    @State private var iptvURL: String = ""
    @State private var iptvRawM3U: String = ""
    @State private var iptvEPGURL: String = ""
    @State private var iptvUserAgent: String = ""
    @State private var iptvReferer: String = ""
    @State private var iptvTesting: Bool = false
    @State private var iptvTestSummary: String? = nil
    @State private var iptvPreviewItems: [CatalogItem] = []

    @State private var xtreamName: String = ""
    @State private var xtreamServerURL: String = ""
    @State private var xtreamUsername: String = ""
    @State private var xtreamPassword: String = ""
    @State private var xtreamIncludeVOD: Bool = true
    @State private var xtreamIncludeSeries: Bool = true
    @State private var xtreamTesting: Bool = false
    @State private var xtreamTestSummary: String? = nil
    @State private var xtreamPreviewItems: [CatalogItem] = []

    @State private var directName: String = ""
    @State private var directKind: MediaKind = .cinema
    @State private var directLinksText: String = ""
    @State private var directUserAgent: String = ""
    @State private var directReferer: String = ""

    @State private var torrName: String = ""
    @State private var torrServerURL: String = ""
    @State private var torrUsername: String = ""
    @State private var torrPassword: String = ""
    @State private var torrMagnetInput: String = ""
    @State private var torrTesting: Bool = false
    @State private var torrStatusMessage: String? = nil
    @State private var torrTestOK: Bool = false

    // Tab 4: Cloud Drives, NAS & Local Folder / ZIP / Managed Meine Folders
    @State private var selectedTemplate: LocalSourceTemplate = .musicLossless
    @State private var localSourceName: String = ""
    @State private var localSourceTagline: String = ""
    @State private var localAccentHex: String = "#5A67D8"
    @State private var restrictToTemplateKind: Bool = false
    @State private var managedFolders: [(name: String, url: URL, relativeSubpath: String)] = []
    @State private var zipProgress: ZIPExtractionProgress? = nil

    @State private var urlText = ""
    @State private var jsonText = ""
    @State private var rawLargeJSONPayload: String? = nil
    @State private var cloudProviderOverride: UpstreamKind? = nil
    @State private var cloudURL = ""
    @State private var cloudSourceName = ""
    @State private var cloudUsername = ""
    @State private var cloudPassword = ""
    @State private var cloudToken = ""
    @State private var cloudSubpath = ""
    @State private var showCloudAdvanced = false
    @State private var cloudTesting = false
    @State private var cloudTestSummary: String? = nil
    @State private var cloudTestSucceeded = false
    @State private var cloudPreviewItems: [CatalogItem] = []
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
                Picker("Phương pháp nguồn", selection: $selectedTab) {
                    ForEach(CreatorTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 6)

                HStack(spacing: 8) {
                    Button {
                        HapticTap.light()
                        activePicker = .personalSourceBuilder
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles.rectangle.stack.badge.plus")
                                .font(.caption.weight(.bold))
                            Text("Tạo Nguồn Cá Nhân")
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .padding(.horizontal, 10)
                        .background(app.theme.filledAccentColor, in: app.theme.pillShape())
                    }
                    .buttonStyle(.plain)

                    Button {
                        HapticTap.light()
                        app.pendingVaultTabRequest = "cloud"
                        app.activeRootTab = 1
                        dismiss()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "externaldrive.badge.icloud")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                            Text("Kho Cloud & PikPak")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(app.theme.inkColor)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .padding(.horizontal, 10)
                        .background(app.theme.surfaceCardFill, in: app.theme.pillShape())
                        .overlay(app.theme.pillShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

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
                    .background(app.theme.warningColor.opacity(0.14), in: app.theme.controlShape())
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }

                if inlineError == nil {
                    SheetFeedbackBanner()
                        .padding(.horizontal, 16)
                }

                switch selectedTab {
                case .api:
                    apiHubBody
                case .web:
                    webAndVBookBody
                case .iptvAndLinks:
                    iptvAndDirectLinksBody
                case .filesCloud:
                    filesAndCloudBody
                }
            }
            .background(MetallicCanvasBackground(animated: false))
            .navigationTitle("Tạo & Nạp nguồn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        HapticTap.light()
                        activePicker = .guide
                    } label: {
                        Image(systemName: "book.pages")
                    }
                    .accessibilityLabel("Hướng dẫn tạo nguồn")
                }
            }
            .sheet(item: $activePicker, onDismiss: {
                if let repo = pendingKeiyoushiRepo {
                    pendingKeiyoushiRepo = nil
                    activePicker = .keiyoushiBrowser(repo)
                } else if let vRepo = pendingVBookRepo {
                    pendingVBookRepo = nil
                    activePicker = .vbookBrowser(vRepo)
                } else if let pending = pendingInstallManifest {
                    pendingInstallManifest = nil
                    activePicker = .installPicker(pending)
                }
            }) { picker in
                switch picker {
                case .qr:
                    QRScannerSheet { code in
                        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let manifest = try? SourceImporter.importQRPayload(trimmed) {
                            presentOrImport(manifest)
                        } else if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.lowercased().hasPrefix("webdav") {
                            urlText = trimmed
                            Task { await loadURL() }
                        } else {
                            inlineError = "Mã QR không hợp lệ hoặc không đúng định dạng Meine."
                        }
                    }
                case .jsonFile:
                    DocumentPicker(contentTypes: [.item, .json, .plainText, .data]) { url in
                        importSourceFile(url)
                    }
                case .vbookZipFile:
                    DocumentPicker(contentTypes: [.zip, .archive, .data, .item]) { url in
                        importLocalVBookPluginZip(url)
                    }
                case .multiMediaFiles:
                    MultiDocumentPicker(
                        contentTypes: [.movie, .video, .audio, .mp3, .mpeg4Movie, .pdf, .zip, .plainText, .image, .data, .item],
                        asCopy: true
                    ) { urls in
                        importPickedMediaFiles(urls)
                    }
                case .guide:
                    NavigationStack {
                        markdownGuideBody
                            .navigationTitle("Hướng dẫn cấu trúc nguồn")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button("Đóng") { activePicker = nil }
                                }
                            }
                    }
                case .shareGuide(let fileURL):
                    ShareSheet(items: [fileURL])
                case .keiyoushiBrowser(let repo):
                    KeiyoushiRepoBrowserSheet(
                        repo: repo,
                        targetMergeSourceID: app.defaultKeiyoushiMergeTargetID()
                    ) { shouldCloseAll in
                        if shouldCloseAll {
                            activePicker = nil
                            dismiss()
                        }
                    }
                case .vbookBrowser(let repo):
                    VBookRepoBrowserSheet(repo: repo) { manifest, shouldCloseAll in
                        app.importManifest(manifest)
                        if shouldCloseAll {
                            activePicker = nil
                            dismiss()
                        }
                    }
                case .hentaiParkBrowser(let repo):
                    HentaiParkRepoBrowserSheet(
                        repo: repo,
                        targetMergeSourceID: app.defaultHentaiParkMergeTargetID()
                    ) { shouldCloseAll in
                        if shouldCloseAll {
                            activePicker = nil
                            dismiss()
                        }
                    }
                case .vaxBrowser(let repo):
                    VaxRepoBrowserSheet(
                        repo: repo,
                        targetMergeSourceID: app.defaultVaxMergeTargetID(for: repo.category)
                    ) { shouldCloseAll in
                        if shouldCloseAll {
                            activePicker = nil
                            dismiss()
                        }
                    }
                case .meineMusicBrowser(let repo):
                    MeineMusicRepoBrowserSheet(
                        repo: repo,
                        targetMergeSourceID: app.defaultMeineMusicMergeTargetID()
                    ) { shouldCloseAll in
                        if shouldCloseAll {
                            activePicker = nil
                            dismiss()
                        }
                    }
                case .installPicker(let manifest):
                    SourceInstallPickerSheet(manifest: manifest) { filteredManifest in
                        app.importManifest(filteredManifest)
                        activePicker = nil
                        dismiss()
                    }
                case .personalSourceBuilder:
                    PersonalSourceBuilderSheet { _ in
                        activePicker = nil
                        dismiss()
                    }
                }
            }
        }
        .task(id: inlineError) {
            guard inlineError != nil else { return }
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? MeineMotion.reducedFade : .easeOut(duration: 0.22)) {
                inlineError = nil
            }
        }
        .onAppear {
            app.isSourceImportSheetPresented = true
            managedFolders = LocalFolderManager.existingManagedFolders()
            if torrServerURL.isEmpty { torrServerURL = app.torrServerConfig.baseURL }
            if torrUsername.isEmpty { torrUsername = app.torrServerConfig.username }
            if torrPassword.isEmpty { torrPassword = app.loadTorrServerPassword() }
        }
        .onDisappear { app.isSourceImportSheetPresented = false }
    }

    private func buildLocalTemplateDesign() -> SourceDesignTheme {
        var design = selectedTemplate.makeDesignTheme(customTagline: localSourceTagline)
        design.accentHex = localAccentHex
        return design
    }

    private func presentLocalFolderPicker(forTemplate: Bool) {
        activePicker = nil
        inlineError = nil
        app.isPresentingSystemPicker = true
        UIKitFolderPickerPresenter.shared.presentFolderPicker(
            onPick: { picked in
                app.isPresentingSystemPicker = false
                busy = true
                let cleanName = localSourceName.trimmingCharacters(in: .whitespacesAndNewlines)
                app.importLocalFolder(
                    picked.url,
                    preAccessed: picked.accessed,
                    preBookmarkData: picked.bookmarkData,
                    customName: (forTemplate && !cleanName.isEmpty) ? cleanName : nil,
                    templateDesign: forTemplate ? buildLocalTemplateDesign() : nil,
                    filterKind: (forTemplate && restrictToTemplateKind) ? selectedTemplate.preferredMediaKind : nil,
                    completion: { ok, errMsg in
                        busy = false
                        if ok {
                            dismiss()
                        } else if let errMsg {
                            inlineError = errMsg
                        }
                    }
                )
            },
            onCancel: {
                app.isPresentingSystemPicker = false
            }
        )
    }

    private func presentZIPFolderPicker(forTemplate: Bool) {
        activePicker = nil
        inlineError = nil
        app.isPresentingSystemPicker = true
        UIKitFolderPickerPresenter.shared.presentZIPPicker(
            onPick: { zipURL in
                app.isPresentingSystemPicker = false
                busy = true
                zipProgress = nil
                let cleanName = localSourceName.trimmingCharacters(in: .whitespacesAndNewlines)
                app.importZIPFolderSource(
                    zipURL: zipURL,
                    deleteSourceZIPAfterExtract: true,
                    customName: (forTemplate && !cleanName.isEmpty) ? cleanName : nil,
                    templateDesign: forTemplate ? buildLocalTemplateDesign() : nil,
                    filterKind: (forTemplate && restrictToTemplateKind) ? selectedTemplate.preferredMediaKind : nil,
                    onProgress: { prog in
                        zipProgress = prog
                    },
                    completion: { ok, errMsg in
                        busy = false
                        zipProgress = nil
                        managedFolders = LocalFolderManager.existingManagedFolders()
                        if ok {
                            dismiss()
                        } else if let errMsg {
                            inlineError = errMsg
                        }
                    }
                )
            },
            onCancel: {
                app.isPresentingSystemPicker = false
            }
        )
    }

    private func createAndLinkManagedMeineFolder() {
        inlineError = nil
        let cleanName = localSourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetName = cleanName.isEmpty ? selectedTemplate.title : cleanName
        guard let created = LocalFolderManager.createManagedFolder(named: targetName) else {
            inlineError = "Không tạo được thư mục trong Bộ nhớ Meine."
            return
        }
        managedFolders = LocalFolderManager.existingManagedFolders()
        busy = true
        app.importLocalFolder(
            created.url,
            relativeDocumentsSubpath: created.relativeSubpath,
            customName: targetName,
            templateDesign: buildLocalTemplateDesign(),
            filterKind: restrictToTemplateKind ? selectedTemplate.preferredMediaKind : nil,
            allowEmpty: true,
            completion: { ok, errMsg in
                busy = false
                if ok {
                    app.showHUD("Đã tạo thư mục tại Tệp › Trên iPhone › Meine › \(created.relativeSubpath)")
                    dismiss()
                } else if let errMsg {
                    inlineError = errMsg
                }
            }
        )
    }

    private func linkExistingManagedFolder(_ folder: (name: String, url: URL, relativeSubpath: String)) {
        inlineError = nil
        busy = true
        let cleanName = localSourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        app.importLocalFolder(
            folder.url,
            relativeDocumentsSubpath: folder.relativeSubpath,
            customName: cleanName.isEmpty ? folder.name : cleanName,
            templateDesign: buildLocalTemplateDesign(),
            filterKind: restrictToTemplateKind ? selectedTemplate.preferredMediaKind : nil,
            allowEmpty: true,
            completion: { ok, errMsg in
                busy = false
                if ok {
                    dismiss()
                } else if let errMsg {
                    inlineError = errMsg
                }
            }
        )
    }

    private func importPickedMediaFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        inlineError = nil
        busy = true
        let cleanName = localSourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let folderName = cleanName.isEmpty ? selectedTemplate.title : cleanName
        let design = buildLocalTemplateDesign()
        let filter = restrictToTemplateKind ? selectedTemplate.preferredMediaKind : nil

        // If user selected a single .zip archive containing a media folder, stream-extract it directly!
        if urls.count == 1, urls[0].pathExtension.lowercased() == "zip" {
            let singleURL = urls[0]
            Task {
                let summary = await Task.detached(priority: .userInitiated) {
                    ZIPStreamArchive.inspectArchiveContentKind(at: singleURL)
                }.value
                if summary?.isFolderArchive == true {
                    app.importZIPFolderSource(
                        zipURL: singleURL,
                        deleteSourceZIPAfterExtract: true,
                        customName: cleanName.isEmpty ? nil : cleanName,
                        templateDesign: design,
                        filterKind: filter,
                        onProgress: { prog in zipProgress = prog },
                        completion: { ok, errMsg in
                            busy = false
                            zipProgress = nil
                            managedFolders = LocalFolderManager.existingManagedFolders()
                            if ok {
                                dismiss()
                            } else if let errMsg {
                                inlineError = errMsg
                            }
                        }
                    )
                    return
                }
                await finishCopyPickedFiles(urls, folderName: folderName, design: design, filter: filter)
            }
            return
        }

        Task {
            await finishCopyPickedFiles(urls, folderName: folderName, design: design, filter: filter)
        }
    }

    private func finishCopyPickedFiles(_ urls: [URL], folderName: String, design: SourceDesignTheme, filter: MediaKind?) async {
        let copied = await Task.detached(priority: .userInitiated) {
            LocalFolderManager.copyPickedFiles(urls, intoFolderNamed: folderName)
        }.value
        guard let copied, copied.copiedCount > 0 else {
            busy = false
            inlineError = "Không thể sao chép tệp đã chọn vào thư mục Meine."
            return
        }
        managedFolders = LocalFolderManager.existingManagedFolders()
        app.importLocalFolder(
            copied.url,
            relativeDocumentsSubpath: copied.relativeSubpath,
            customName: folderName,
            templateDesign: design,
            filterKind: filter,
            allowEmpty: false,
            completion: { ok, errMsg in
                busy = false
                if ok {
                    dismiss()
                } else if let errMsg {
                    inlineError = errMsg
                }
            }
        )
    }

    // MARK: - Pillar 1: Personal Local Source Creator with Fixed Templates, ZIP Folder Import & Managed Folders

    private var localTemplateCreatorBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Thư mục trên máy")
                    .font(.system(.title3, design: app.theme.displayFontDesign).weight(.semibold))
                    .foregroundStyle(.primary)

                // Live Preview Card
                let accent = Color(hex: localAccentHex)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: selectedTemplate.symbol)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(accent, in: app.theme.controlShape())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(localSourceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? selectedTemplate.title : localSourceName)
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(localSourceTagline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? selectedTemplate.subtitle : localSourceTagline)
                                .font(.caption)
                                .foregroundStyle(.secondary)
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
                            .background(app.theme.chipUnselectedFill, in: app.theme.pillShape())
                        if restrictToTemplateKind, let kind = selectedTemplate.preferredMediaKind {
                            Label("Chỉ lọc \(kind.accessibilityName)", systemImage: "line.3.horizontal.decrease.circle")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(app.theme.chipUnselectedFill, in: app.theme.pillShape())
                        }
                    }
                }
                .padding(16)
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: accent.opacity(0.35))

                // Quick Primary Local Folder, ZIP Archive & Direct Media Import Actions
                VStack(alignment: .leading, spacing: 10) {
                    Text("Chọn nguồn trên thiết bị")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    Button {
                        HapticTap.medium()
                        presentLocalFolderPicker(forTemplate: true)
                    } label: {
                        Label(busy && zipProgress == nil ? "Đang quét thư mục…" : "Chọn thư mục từ Tệp (Files)", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(MeineButtonStyle(.primary))
                    .disabled(busy)

                    Button {
                        HapticTap.medium()
                        presentZIPFolderPicker(forTemplate: true)
                    } label: {
                        Label(zipProgress != nil ? "Đang giải nén thư mục ZIP…" : "Nhập thư mục nén (.ZIP)", systemImage: "doc.zipper")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary))
                    .disabled(busy)

                    if let progress = zipProgress {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Đang giải nén \(progress.completedFiles)/\(max(1, progress.totalFiles)) tệp")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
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
                        .padding(10)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                    }

                    Text("Mẹo: Chạm vào thư mục để mở bên trong rồi bấm Mở ở góc phải, hoặc nén thư mục thành .ZIP để nhập ngay 1 chạm.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        Button {
                            HapticTap.light()
                            createAndLinkManagedMeineFolder()
                        } label: {
                            Label("Tạo thư mục Meine", systemImage: "iphone.gen3")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                        .disabled(busy)

                        Button {
                            HapticTap.light()
                            activePicker = .multiMediaFiles
                        } label: {
                            Label("Chọn nhiều tệp", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                        .disabled(busy)
                    }

                    Button {
                        HapticTap.light()
                        busy = true
                        Task {
                            let count = await app.syncDocumentsLibrarySources(force: true)
                            managedFolders = LocalFolderManager.existingManagedFolders()
                            busy = false
                            if count > 0 {
                                dismiss()
                            }
                        }
                    } label: {
                        Label("Quét tự động Thư viện Meine (Tệp › Meine)", systemImage: "arrow.triangle.2.circlepath.doc.on.clipboard")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                    .disabled(busy)

                    if !managedFolders.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Thư mục sẵn có trong Tệp › Trên iPhone › Meine")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(managedFolders, id: \.relativeSubpath) { folder in
                                        Button {
                                            HapticTap.selection()
                                            linkExistingManagedFolder(folder)
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: "folder.fill")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(accent)
                                                Text(folder.name)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                            }
                                            .padding(.horizontal, 12)
                                            .frame(minHeight: 44)
                                            .background(app.theme.chipUnselectedFill, in: app.theme.pillShape())
                                            .overlay(app.theme.pillShape().strokeBorder(app.theme.chipBorderColor, lineWidth: 0.7))
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(busy)
                                    }
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

                // 5 Curated Fixed Templates
                VStack(alignment: .leading, spacing: 10) {
                    Text("1. Chọn mẫu giao diện")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    ForEach(LocalSourceTemplate.allCases) { tpl in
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
                                    .frame(width: 44, height: 44)
                                    .background(picked ? tplAccent : tplAccent.opacity(0.14), in: app.theme.controlShape())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tpl.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(tpl.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(picked ? tplAccent : .secondary.opacity(0.5))
                            }
                            .padding(12)
                            .frame(minHeight: 62)
                            .meineSurface(
                                .scrollCard,
                                cornerRadius: app.theme.cardCornerRadius,
                                border: picked ? tplAccent.opacity(0.65) : app.theme.hairlineBorderColor
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Personalization Inputs
                VStack(alignment: .leading, spacing: 12) {
                    Text("2. Tuỳ chỉnh nhanh")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    TextField("Tên nguồn cá nhân (để trống sẽ lấy tên thư mục)", text: $localSourceName)
                        .padding(12)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())

                    TextField("Mô tả ngắn (tuỳ chọn)", text: $localSourceTagline)
                        .padding(12)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())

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
                                    .foregroundStyle(picked ? Color.contrastingInk(forHex: choice.hex) : .primary)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(
                                        picked ? Color(hex: choice.hex) : app.theme.chipUnselectedFill,
                                        in: app.theme.pillShape()
                                    )
                                    .overlay(
                                        app.theme.pillShape()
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
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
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
                        .font(.system(.title3, design: app.theme.displayFontDesign).weight(.semibold))
                        .foregroundStyle(.primary)

                    HStack(spacing: 10) {
                        Button {
                            HapticTap.success()
                            ClipboardAutoImportCoordinator.copyToPasteboard(MeineSourceMarkdownGuide.fullMarkdown)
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
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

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
                    title: "3. 13 Dịch vụ Cloud Drive, NAS WebDAV, Alist & S3",
                    summary: """
                    • Hỗ trợ tự nhận diện 13 nền tảng lưu trữ: Google Drive, OneDrive / SharePoint, Dropbox, WebDAV / NAS (Synology, QNAP, InfiniCLOUD, Koofr, TeraCloud), Nextcloud / OwnCloud, Alist / OpenList, S3 / Cloudflare R2 / Backblaze B2 / MinIO, HTTP Autoindex, pCloud, Pixeldrain, Gofile, Yandex Disk và MediaFire.
                    • Tự giữ nguyên cấu trúc thư mục con thành từng tác phẩm/phim riêng biệt + hỗ trợ kho Keiyoushi/Mihon (`index.pb`) và Stremio Addon (`manifest.json`).
                    • Ghép lời tự động: Đặt trùng tên file nhạc (`Song.flac` + `Song.yrc` / `Song.ttml` / `Song.vi.lrc`). Hỗ trợ LRC, ELRC, YRC, KRC, QRC, TTML, ASS, SRT.
                    • Các mã `kind` hợp lệ trong JSON: `googleDrivePublic`, `oneDrive`, `dropbox`, `webdav`, `nextcloud`, `alist`, `s3Public`, `httpIndex`, `pcloud`, `pixeldrain`, `gofile`, `yandexDisk`, `mediaFire`.
                    """,
                    codeTitle: "cloud-source.json (WebDAV / Alist / S3 / OneDrive)",
                    code: """
                    {
                      "id": "cloud.my-nas",
                      "name": "NAS Gia Đình",
                      "version": "1.0",
                      "upstreams": [{
                        "id": "nas",
                        "kind": "webdav",
                        "config": {
                          "url": "https://nas.example.com/dav/Media",
                          "path": "/Movies",
                          "maxDepth": 2
                        }
                      }],
                      "catalog": []
                    }
                    """
                )

                // Collapsed raw Markdown source (avoids duplicating the 3 summary cards above)
                DisclosureGroup(isExpanded: $showRawMarkdown) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Spacer()
                            Button("Sao chép toàn văn") {
                                ClipboardAutoImportCoordinator.copyToPasteboard(MeineSourceMarkdownGuide.fullMarkdown)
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
                            ClipboardAutoImportCoordinator.copyToPasteboard(code)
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
                Text("API")
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)

                // Quick Verified Live Presets
                VStack(alignment: .leading, spacing: 8) {
                    Text("Mẫu API sẵn")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.secondaryInkColor)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        Button {
                            HapticTap.selection()
                            applyKKPhimLivePreset()
                        } label: {
                            Label("KKPhim (Phim HLS)", systemImage: "film.stack")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(MeineButtonStyle(.primary, compact: true))

                        Button {
                            HapticTap.selection()
                            applyMangaDexLivePreset()
                        } label: {
                            Label("MangaDex (Truyện VI)", systemImage: "books.vertical")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(MeineButtonStyle(.primary, compact: true))

                        Button {
                            HapticTap.selection()
                            applyAudiusLivePreset()
                        } label: {
                            Label("Audius (Nhạc MP3)", systemImage: "music.note.list")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                        Button {
                            HapticTap.selection()
                            applyGutendexLivePreset()
                        } label: {
                            Label("Gutendex (Sách mở)", systemImage: "book.closed")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                        Button {
                            HapticTap.selection()
                            applyITunesLivePreset()
                        } label: {
                            Label("iTunes Preview", systemImage: "waveform")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(MeineButtonStyle(.subtle, compact: true))
                    }
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

                // Basic Info & Endpoints
                VStack(alignment: .leading, spacing: 10) {
                    Text("1. Địa chỉ Endpoint & Phương thức")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)

                    TextField("Tên nguồn API (VD: KKPhim, Kho Nhạc API)", text: $apiSourceName)
                        .padding(10)
                        .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Picker("Loại mặc định", selection: $apiDefaultKind) {
                        ForEach([MediaKind.cinema, .music, .manga, .novel, .shorts], id: \.self) { k in
                            Text(k.accessibilityName).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField("List URL ({page}, {offset}): https://api…/list?page={page}", text: $apiListURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                        .padding(10)
                        .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    TextField("Search URL ({query}, {page}): https://api…/search?q={query}", text: $apiSearchURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.caption, design: .monospaced))
                        .padding(10)
                        .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    TextField("Detail URL ({slug}, {id}): https://api…/detail/{slug}", text: $apiDetailURL)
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

                        TextField("streamBaseURL ({id} hoặc prefix)", text: $apiStreamBaseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))
                            .padding(10)
                            .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if apiDefaultKind == .music {
                        TextField("lyricsURL (tuỳ chọn, hỗ trợ {title}, {artist})", text: $apiLyricsURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.caption, design: .monospaced))
                            .padding(10)
                            .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    DisclosureGroup(isExpanded: $showAPIAdvanced) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Picker("Method", selection: $apiMethod) {
                                    Text("GET").tag("GET")
                                    Text("POST").tag("POST")
                                }
                                .pickerStyle(.segmented)

                                Picker("Detail", selection: $apiDetailMethod) {
                                    Text("Detail GET").tag("GET")
                                    Text("Detail POST").tag("POST")
                                }
                                .pickerStyle(.segmented)
                            }

                            if apiMethod == "POST" {
                                TextField("POST Body Template (VD: {\"q\":\"{query}\",\"page\":{page}})", text: $apiBodyTemplate, axis: .vertical)
                                    .lineLimit(2...4)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .font(.system(.caption, design: .monospaced))
                                    .padding(10)
                                    .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }

                            TextField("popularURL (tuỳ chọn, {page})", text: $apiPopularURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(.caption, design: .monospaced))
                                .padding(10)
                                .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            TextField("latestURL (tuỳ chọn, {page})", text: $apiLatestURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(.caption, design: .monospaced))
                                .padding(10)
                                .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            TextField("genreURL ({genre}, {genreSlug}, {page})", text: $apiGenreURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(.caption, design: .monospaced))
                                .padding(10)
                                .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            TextField("genresURL (danh sách thể loại JSON)", text: $apiGenresURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(.caption, design: .monospaced))
                                .padding(10)
                                .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .padding(.top, 6)
                    } label: {
                        Label("Nâng cao (Method · Body · Phổ biến · Thể loại)", systemImage: "slider.horizontal.3")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

                // Dynamic JSON Field Mapping
                VStack(alignment: .leading, spacing: 10) {
                    Text("2. Ánh xạ JSON động (hỗ trợ a.b, arr.*.field, a|b)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)

                    apiMapRow("id", placeholder: "_id|slug|id|trackId", text: $apiMapID)
                    apiMapRow("slug", placeholder: "slug|handle|code", text: $apiMapSlug)
                    apiMapRow("title", placeholder: "name|title|trackName", text: $apiMapTitle)
                    apiMapRow("subtitle", placeholder: "origin_name|user.name", text: $apiMapSubtitle)
                    apiMapRow("streamURL", placeholder: "episodes.0.link_m3u8|url", text: $apiMapStream)
                    apiMapRow("coverURL", placeholder: "poster_url|artwork.480x480", text: $apiMapCover)
                    apiMapRow("badge", placeholder: "episode_current|quality|genre", text: $apiMapBadge)
                    apiMapRow("artist", placeholder: "user.name|authors.0.name", text: $apiMapArtist)
                    apiMapRow("genres", placeholder: "category.*.name|genres", text: $apiMapGenres)
                    apiMapRow("synopsis", placeholder: "content|summaries.0|overview", text: $apiMapSynopsis)
                    apiMapRow("episodes", placeholder: "episodes|chapters (khi dùng detailURL)", text: $apiMapEpisodes)
                    apiMapRow("pageURLs", placeholder: "pages.*.image_url|images", text: $apiMapPageURLs)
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
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

                // Live Test & Preview Panel
                VStack(alignment: .leading, spacing: 10) {
                    Text("3. Chạy thử & Kiểm tra Ánh xạ")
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
                                Text(res.items.isEmpty ? (res.errorMessage ?? "Chưa map được mục nào") : "HTTP \(res.statusCode) · Ánh xạ thành công \(res.items.count) mục!")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(app.theme.inkColor)
                            }

                            if !res.detectedItemKeys.isEmpty {
                                Text("Khóa JSON phát hiện: \(res.detectedItemKeys.prefix(14).joined(separator: ", "))")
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
                                        Text(item.streamURL ?? item.detailURL ?? item.subtitle)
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
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

                HStack(spacing: 10) {
                    Button {
                        HapticTap.light()
                        let manifest = buildDynamicAPIManifest()
                        if let data = try? JSONEncoder().encode(manifest),
                           let pretty = try? JSONSerialization.jsonObject(with: data),
                           let out = try? JSONSerialization.data(withJSONObject: pretty, options: [.prettyPrinted, .sortedKeys]),
                           let str = String(data: out, encoding: .utf8) {
                            ClipboardAutoImportCoordinator.copyToPasteboard(str)
                            app.showHUD("Đã sao chép JSON API")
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

    private func clearOptionalAPIFields() {
        apiMethod = "GET"
        apiDetailMethod = "GET"
        apiBodyTemplate = ""
        apiDetailURL = ""
        apiPopularURL = ""
        apiLatestURL = ""
        apiGenreURL = ""
        apiGenresURL = ""
        apiMapSlug = ""
        apiMapSynopsis = ""
        apiMapGenres = ""
        apiMapEpisodes = ""
        apiMapPageURLs = ""
        apiLyricsURL = ""
        apiHeadersText = ""
        apiTestResult = nil
    }

    private func applyKKPhimLivePreset() {
        clearOptionalAPIFields()
        apiSourceName = "KKPhim Live (Phim HLS)"
        apiDefaultKind = .cinema
        apiListURL = "https://phimapi.com/danh-sach/phim-moi-cap-nhat?page={page}"
        apiPopularURL = "https://phimapi.com/v1/api/danh-sach/phim-bo?page={page}&limit=24"
        apiLatestURL = "https://phimapi.com/danh-sach/phim-moi-cap-nhat?page={page}"
        apiSearchURL = "https://phimapi.com/v1/api/tim-kiem?keyword={query}&page={page}&limit=24"
        apiDetailURL = "https://phimapi.com/phim/{slug}"
        apiGenresURL = "https://phimapi.com/the-loai"
        apiGenreURL = "https://phimapi.com/v1/api/the-loai/{genreSlug}?page={page}&limit=24"
        apiItemsPath = "items|data.items"
        apiSearchItemsPath = "data.items"
        apiCoverBaseURL = "https://phimimg.com"
        apiStreamBaseURL = ""
        apiMapID = "slug|_id"
        apiMapSlug = "slug"
        apiMapTitle = "name"
        apiMapSubtitle = "origin_name"
        apiMapStream = ""
        apiMapCover = "poster_url|thumb_url"
        apiMapBadge = "episode_current|quality|lang"
        apiMapArtist = ""
        apiMapGenres = "category.*.name"
        apiMapSubtitleURL = ""
        apiTestQuery = ""
    }

    private func applyAudiusLivePreset() {
        clearOptionalAPIFields()
        apiSourceName = "Audius Nhạc Miễn Phí"
        apiDefaultKind = .music
        apiListURL = "https://discoveryprovider.audius.co/v1/tracks/trending?app_name=Meine&limit=25"
        apiSearchURL = "https://discoveryprovider.audius.co/v1/tracks/search?query={query}&app_name=Meine"
        apiGenreURL = "https://discoveryprovider.audius.co/v1/tracks/trending?genre={genre}&app_name=Meine&limit=25"
        apiItemsPath = "data"
        apiSearchItemsPath = "data"
        apiCoverBaseURL = ""
        apiStreamBaseURL = "https://discoveryprovider.audius.co/v1/tracks/{id}/stream?app_name=Meine"
        apiMapID = "id"
        apiMapTitle = "title"
        apiMapSubtitle = "user.name"
        apiMapStream = ""
        apiMapCover = "artwork.480x480|artwork.1000x1000|artwork.150x150"
        apiMapBadge = "genre"
        apiMapArtist = "user.name"
        apiMapGenres = "genre"
        apiMapSynopsis = "description"
        apiMapSubtitleURL = ""
        apiLyricsURL = "https://lrclib.net/api/get?track_name={title}&artist_name={artist}"
        apiTestQuery = ""
    }

    private func applyGutendexLivePreset() {
        clearOptionalAPIFields()
        apiSourceName = "Thư Viện Sách Mở (Gutendex)"
        apiDefaultKind = .novel
        apiListURL = "https://gutendex.com/books/?page={page}"
        apiSearchURL = "https://gutendex.com/books/?search={query}&page={page}"
        apiGenreURL = "https://gutendex.com/books/?topic={genre}&page={page}"
        apiItemsPath = "results"
        apiSearchItemsPath = "results"
        apiCoverBaseURL = ""
        apiStreamBaseURL = ""
        apiMapID = "id"
        apiMapTitle = "title"
        apiMapSubtitle = "authors.0.name"
        apiMapStream = "formats['text/plain; charset=utf-8']|formats['application/epub+zip']|formats['text/html']"
        apiMapCover = "formats['image/jpeg']"
        apiMapBadge = "languages.0"
        apiMapArtist = "authors.0.name"
        apiMapGenres = "bookshelves|subjects"
        apiMapSynopsis = "summaries.0"
        apiMapSubtitleURL = ""
        apiTestQuery = ""
    }

    private func applyITunesLivePreset() {
        clearOptionalAPIFields()
        apiSourceName = "iTunes Music (API)"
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
        apiLyricsURL = "https://lrclib.net/api/get?track_name={title}&artist_name={artist}"
        apiTestQuery = "Son Tung"
    }

    private func applyMangaDexLivePreset() {
        clearOptionalAPIFields()
        apiSourceName = "MangaDex API (Truyện VI)"
        apiDefaultKind = .manga
        apiMethod = "GET"
        apiListURL = "https://api.mangadex.org/manga?limit=24&offset=0&availableTranslatedLanguage%5B%5D=vi&hasAvailableChapters=true&order%5Brating%5D=desc&includes%5B%5D=cover_art"
        apiSearchURL = "https://api.mangadex.org/manga?limit=24&title={query}&availableTranslatedLanguage%5B%5D=vi&hasAvailableChapters=true&includes%5B%5D=cover_art"
        apiDetailURL = ""
        apiItemsPath = "data"
        apiSearchItemsPath = "data"
        apiCoverBaseURL = ""
        apiStreamBaseURL = ""
        apiMapID = "id"
        apiMapTitle = "attributes.title"
        apiMapSubtitle = "attributes.status"
        apiMapStream = ""
        apiMapCover = ""
        apiMapBadge = "attributes.year"
        apiMapArtist = ""
        apiMapSynopsis = "attributes.description"
        apiMapSubtitleURL = ""
        apiLyricsURL = ""
        apiTestQuery = "One Piece"
    }

    private func buildDynamicAPIConfig() -> DynamicAPIConfig {
        var mapping: [String: String] = [:]
        func add(_ k: String, _ v: String) {
            let clean = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty { mapping[k] = clean }
        }
        add("id", apiMapID)
        add("slug", apiMapSlug)
        add("title", apiMapTitle)
        add("subtitle", apiMapSubtitle)
        add("streamURL", apiMapStream)
        add("coverURL", apiMapCover)
        add("badge", apiMapBadge)
        add("artist", apiMapArtist)
        add("genres", apiMapGenres)
        add("synopsis", apiMapSynopsis)
        add("episodes", apiMapEpisodes)
        add("pageURLs", apiMapPageURLs)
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

        func nonEmpty(_ s: String) -> String? {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }

        return DynamicAPIConfig(
            listURL: nonEmpty(apiListURL),
            searchURL: nonEmpty(apiSearchURL),
            detailURL: nonEmpty(apiDetailURL),
            method: apiMethod,
            detailMethod: apiDetailMethod == "GET" ? nil : apiDetailMethod,
            headers: headers,
            bodyTemplate: nonEmpty(apiBodyTemplate),
            detailBodyTemplate: nil,
            itemsPath: apiItemsPath.trimmingCharacters(in: .whitespacesAndNewlines),
            searchItemsPath: nonEmpty(apiSearchItemsPath),
            defaultKind: apiDefaultKind,
            coverBaseURL: nonEmpty(apiCoverBaseURL),
            streamBaseURL: nonEmpty(apiStreamBaseURL),
            mapping: mapping,
            popularURL: nonEmpty(apiPopularURL),
            latestURL: nonEmpty(apiLatestURL),
            genreURL: nonEmpty(apiGenreURL),
            genresURL: nonEmpty(apiGenresURL),
            webURL: nil,
            lyricsURL: nonEmpty(apiLyricsURL)
        )
    }

    private func buildDynamicAPIManifest() -> SourceManifest {
        let cfg = buildDynamicAPIConfig()
        let rawName = apiSourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = rawName.isEmpty ? "Nguồn API \(apiDefaultKind.accessibilityName)" : rawName
        let slug = GenreSlugHelper.slugify(finalName)
        let sourceID = SourceID(rawValue: "api.\(slug.isEmpty ? String(UUID().uuidString.prefix(8)) : slug)")

        let lowerList = (cfg.listURL ?? "").lowercased()
        let sanitizedList = lowerList.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        let listHost = URL(string: sanitizedList)?.host?.lowercased() ?? ""
        let upstream: UpstreamDescriptor = {
            if listHost == "mangadex.org" || listHost.hasSuffix(".mangadex.org") || lowerList.contains("api.mangadex.org") {
                let lang = (lowerList.contains("availabletranslatedlanguage[]=en") || lowerList.contains("availabletranslatedlanguage%5b%5d=en")) ? "en" : "vi"
                let base = LiveMangaSourceEngine.normalizedMangaDexAPIBase(
                    listHost.isEmpty ? "https://api.mangadex.org" : "https://\(listHost)"
                )
                return UpstreamDescriptor(
                    id: "mangadex-\(slug.isEmpty ? "vi" : slug)",
                    kind: .mangadex,
                    config: .object([
                        "baseURL": .string(base),
                        "lang": .string(lang),
                        "name": .string(finalName),
                        "sourceName": .string(finalName),
                        "category": .string("Truyện tranh")
                    ]),
                    name: finalName,
                    category: "Truyện tranh"
                )
            }
            if listHost.contains("cuutruyen") {
                return UpstreamDescriptor(
                    id: "cuutruyen-\(slug.isEmpty ? "vi" : slug)",
                    kind: .cuutruyen,
                    config: .object([
                        "baseURL": .string(LiveMangaSourceEngine.normalizedCuuTruyenAPIBase(sanitizedList)),
                        "mirrors": .array([.string("https://hetcuutruyen.net/api/v2")]),
                        "lang": .string("vi"),
                        "name": .string(finalName),
                        "sourceName": .string(finalName),
                        "category": .string("Truyện tranh")
                    ]),
                    name: finalName,
                    category: "Truyện tranh"
                )
            }
            return UpstreamDescriptor(id: "dynamic-rest", kind: .rest, config: cfg.toJSONValue(), name: finalName, category: apiDefaultKind.accessibilityName)
        }()

        return SourceManifest(
            id: sourceID,
            name: finalName,
            version: "1.0",
            design: SourceDesignTheme(
                eyebrow: nil,
                tagline: cfg.searchURL?.isEmpty == false ? "Nguồn API có tìm kiếm trực tiếp" : "Nguồn đồng bộ từ API",
                iconSymbol: apiDefaultKind.symbol,
                accentHex: upstream.kind == .mangadex ? "#FF6740" : "#177A94",
                fontStyle: "cleanSans",
                cardStyle: "glass",
                defaultLayout: apiDefaultKind == .music ? "trackList" : "grid2",
                cornerRadius: 20
            ),
            upstreams: [upstream],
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
        // Keep catalog empty instead of persisting `preview-` test IDs so live hydration populates cleanly with proper upstream tags.
        let manifest = buildDynamicAPIManifest()
        app.importManifest(manifest)
        dismiss()
    }

    // MARK: - Tab 4: Universal Cloud Drives & Quick Import (13 Cloud Storage Providers + Keiyoushi index.pb + Stremio + URL / JSON / QR / File)

    private var liveDetectedCloud: CloudDriveDetection? {
        let trimmed = cloudURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let override = cloudProviderOverride {
            let norm = CloudDriveDetector.normalizedHTTPURL(from: trimmed)?.absoluteString ?? trimmed
            return CloudDriveDetection(kind: override, canonicalURL: norm, suggestedName: override.displayName)
        }
        return CloudDriveDetector.detect(trimmed)
    }

    private func currentCloudCredentials() -> CloudAuthCredentials {
        var creds = CloudAuthCredentials()
        let u = cloudUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = cloudPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = cloudToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !u.isEmpty { creds.username = u }
        if !p.isEmpty { creds.password = p }
        if !t.isEmpty { creds.token = t }
        return creds
    }

    // MARK: - Tab 1: API & Universal Import (URL / JSON / YAML / QR + Dynamic REST/GraphQL Mapper)

    private var apiHubBody: some View {
        let hasPayload = rawLargeJSONPayload != nil || !jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let trimmedURLDraft = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        let extractedFromURLField: [MultiSourceTextExtractor.ExtractedSourceCandidate] = {
            guard !trimmedURLDraft.isEmpty, trimmedURLDraft.utf8.count <= 65_536 else { return [] }
            return MultiSourceTextExtractor.extract(from: trimmedURLDraft)
        }()
        let singleRemoteBrowseURL: String? = {
            guard extractedFromURLField.count == 1,
                  case .remoteURL(let singleURL, _, _) = extractedFromURLField[0] else {
                return nil
            }
            return singleURL
        }()

        return VStack(spacing: 0) {
            Picker("Chế độ API", selection: $apiSubMode) {
                Text("Nhập URL / JSON / QR").tag(0)
                Text("API").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            if apiSubMode == 1 {
                dynamicAPIBuilderBody
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Universal Multi-App & Multi-Source Paragraph Import (1-tap headless batch import + optional single-repo interactive picker!)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "link.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(app.theme.filledAccentColor)
                                Text("Nhập từ liên kết")
                                    .font(.subheadline.weight(.semibold))
                                if extractedFromURLField.count > 1 {
                                    Spacer()
                                    Text("Phát hiện \(extractedFromURLField.count) nguồn")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                                }
                            }
                            Text("Hỗ trợ dán 1 link hoặc cả đoạn văn chứa nhiều link JSON/YAML, Meine, Nhạc, vBook, Mihon, Stremio, OPDS, M3U, Xtream, RSS, Cloud.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            TextField(
                                "Dán 1 hoặc nhiều liên kết / cả đoạn văn chứa link nguồn…",
                                text: $urlText,
                                axis: .vertical
                            )
                            .lineLimit(1...5)
                            .padding(11)
                            .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                            .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                            HStack(spacing: 8) {
                                Button {
                                    Task { await loadURL() }
                                } label: {
                                    Label(busy ? "Đang phân tích & tải…" : "Tải & Nạp ngay", systemImage: "arrow.down.circle.fill")
                                }
                                .buttonStyle(MeineButtonStyle(.primary, compact: true))
                                .disabled(busy || trimmedURLDraft.isEmpty)

                                if let browseURL = singleRemoteBrowseURL {
                                    Button {
                                        Task { await browseSingleRepoURLInteractively(browseURL) }
                                    } label: {
                                        Label("Chọn lẻ trang…", systemImage: "checklist")
                                    }
                                    .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                                    .disabled(busy)
                                }
                            }
                        }
                        .padding(14)
                        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

                        // Paste JSON / YAML Manifest (TextKit 1 fixed-height editor — zero paste freeze!)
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
                                placeholder: "{ \"id\": \"...\", \"name\": \"...\", \"upstreams\": [...] }",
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
                        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

                        // File & QR Quick Actions
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Tệp nguồn & Mã QR")
                                .font(.subheadline.weight(.semibold))
                            HStack(spacing: 10) {
                                Button {
                                    HapticTap.light()
                                    activePicker = .jsonFile
                                } label: {
                                    Label("Chọn tệp nguồn", systemImage: "doc")
                                }
                                .buttonStyle(MeineButtonStyle(.secondary, compact: true))

                                Button {
                                    HapticTap.light()
                                    activePicker = .qr
                                } label: {
                                    Label("Quét mã QR", systemImage: "qrcode.viewfinder")
                                }
                                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                            }
                        }
                        .padding(14)
                        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    // MARK: - Tab 2: vBook JS Extension Engine + Mihon / Anikku / Aidoku Repos

    private var webAndVBookBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 1) vBook Extension Ecosystem (Native JavaScriptCore Runtime + plugin.json / video_plugin.json / audio.json / plugin.zip!)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "puzzlepiece.extension.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                        Text("Tiện ích vBook (.json / .zip)")
                            .font(.subheadline.weight(.semibold))
                    }
                    Text("Chạy plugin vBook (Truyện, Video, Audio) trực tiếp trên iOS.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    TextField("Link plugin.json hoặc plugin.zip…", text: $vbookRepoURL)
                        .padding(11)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                        .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    HStack(spacing: 10) {
                        Button {
                            Task { await openVBookRepo() }
                        } label: {
                            if vbookLoading {
                                ProgressView().controlSize(.small)
                            } else {
                                Label("Mở kho / Nạp link", systemImage: "tray.and.arrow.down.fill")
                            }
                        }
                        .buttonStyle(MeineButtonStyle(.primary, compact: true))
                        .disabled(vbookLoading || vbookRepoURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button {
                            HapticTap.light()
                            activePicker = .vbookZipFile
                        } label: {
                            Label("File .zip", systemImage: "doc.zipper")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                    }
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)

                // 2) Generic Plugin / Repo Browser (User-pasted index.json / index.pb / tachiyomi:// repos — zero built-in default repo)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "books.vertical.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(app.theme.filledAccentColor)
                        Text("Kho nguồn tiện ích (JSON / PB)")
                            .font(.subheadline.weight(.semibold))
                    }
                    Text("Dán URL kho nguồn bên thứ ba (index.json, index.pb hoặc tachiyomi://) để tự duyệt và chọn trang bạn muốn cài.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !app.savedMihonRepos.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Kho đã lưu")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                            ForEach(app.savedMihonRepos) { saved in
                                HStack(spacing: 8) {
                                    Button {
                                        Task { await openMihonRepo(overrideURL: saved.repoURL) }
                                    } label: {
                                        HStack(spacing: 8) {
                                            Text(saved.shortName)
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(app.theme.filledAccentColor)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(saved.name)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text(URL(string: saved.repoURL)?.host ?? saved.repoURL)
                                                    .font(.caption2.monospaced())
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.secondary)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(busy)

                                    Button {
                                        HapticTap.light()
                                        app.removeMihonRepo(id: saved.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .frame(width: 30, height: 30)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Xoá kho \(saved.name)")
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.6))
                            }
                        }
                    }

                    TextField("https://.../index.json, index.pb hoặc tachiyomi://…", text: $mihonRepoURL)
                        .padding(11)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                        .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        Task { await openMihonRepo() }
                    } label: {
                        Label(busy ? "Đang mở kho…" : "Thêm & Duyệt kho từ link", systemImage: "arrow.down.doc.fill")
                    }
                    .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                    .disabled(busy || mihonRepoURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Tab 3: IPTV M3U/M3U8, Xtream Codes API & Direct Player Links / Podcast RSS

    private var iptvAndDirectLinksBody: some View {
        VStack(spacing: 0) {
            Picker("Loại luồng phát", selection: $iptvSubMode) {
                ForEach(IPTVSubMode.allCases) { sub in
                    Text(sub.rawValue).tag(sub)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch iptvSubMode {
                    case .m3u:
                        iptvM3UCard
                    case .xtream:
                        xtreamCodesCard
                    case .directLinks:
                        directPlayerLinksCard
                    case .torrServer:
                        torrServerSetupCard
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var torrServerSetupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "externaldrive.connected.to.line.below")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                Text("TorrServer MatriX")
                    .font(.subheadline.weight(.semibold))
            }

            TextField("Tên nguồn (tuỳ chọn, VD: TorrServer Nhà)", text: $torrName)
                .padding(11)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))

            TextField("Địa chỉ TorrServer (VD: http://192.168.1.10:8090)", text: $torrServerURL)
                .padding(11)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            HStack(spacing: 8) {
                TextField("Username (tuỳ chọn)", text: $torrUsername)
                    .padding(10)
                    .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption)
                SecureField("Password (tuỳ chọn)", text: $torrPassword)
                    .padding(10)
                    .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                    .font(.caption)
            }

            if let msg = torrStatusMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: torrTestOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(torrTestOK ? app.theme.successColor : app.theme.warningColor)
                    Text(msg)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(10)
                .background(
                    (torrTestOK ? app.theme.successColor : app.theme.warningColor).opacity(0.12),
                    in: app.theme.controlShape()
                )
            }

            HStack(spacing: 10) {
                Button {
                    Task { await testTorrServerConnection() }
                } label: {
                    if torrTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Kiểm tra", systemImage: "bolt.horizontal.circle")
                    }
                }
                .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                .disabled(torrTesting || torrServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    saveTorrServerGlobalAndSource()
                } label: {
                    Label("Lưu & Thêm nguồn", systemImage: "externaldrive.connected.to.line.below")
                }
                .buttonStyle(MeineButtonStyle(.primary, compact: true))
                .disabled(torrServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Divider().padding(.vertical, 2)

            Text("Thêm Magnet Link:")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField("magnet:?xt=urn:btih:...", text: $torrMagnetInput)
                    .padding(10)
                    .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption.monospaced())
                Button {
                    Task { await pushMagnetToTorrServer() }
                } label: {
                    Label("Nạp Magnet", systemImage: "plus.circle.fill")
                }
                .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                .disabled(torrTesting || torrMagnetInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || torrServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private var iptvM3UCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "tv.and.mediabox")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                Text("Danh sách kênh IPTV (.m3u / .m3u8)")
                    .font(.subheadline.weight(.semibold))
            }
            Text("Hỗ trợ link .m3u/.m3u8 và lịch phát sóng EPG (XMLTV).")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField("Tên nguồn IPTV (VD: Truyền hình VN)", text: $iptvName)
                .padding(11)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))

            TextField("URL danh sách .m3u / .m3u8 (hoặc dán nội dung bên dưới)", text: $iptvURL)
                .padding(11)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            TextField("URL lịch phát sóng EPG XMLTV (tuỳ chọn)", text: $iptvEPGURL)
                .padding(11)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            HStack(spacing: 8) {
                TextField("User-Agent (tuỳ chọn)", text: $iptvUserAgent)
                    .padding(10)
                    .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption)
                TextField("Referer (tuỳ chọn)", text: $iptvReferer)
                    .padding(10)
                    .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption)
            }

            Text("Hoặc dán trực tiếp nội dung #EXTM3U:")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            FastCodeTextView(text: $iptvRawM3U, placeholder: "#EXTM3U\n#EXTINF:-1 group-title=\"VTV\",VTV1 HD\nhttps://...")
                .frame(height: 112)
                .background(app.theme.surfaceCardFill, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.chipBorderColor, lineWidth: 0.7))

            if let summary = iptvTestSummary {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: iptvPreviewItems.isEmpty ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(iptvPreviewItems.isEmpty ? app.theme.warningColor : app.theme.successColor)
                    Text(summary)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(10)
                .background(
                    (iptvPreviewItems.isEmpty ? app.theme.warningColor : app.theme.successColor).opacity(0.12),
                    in: app.theme.controlShape()
                )
            }

            HStack(spacing: 10) {
                Button {
                    Task { await testIPTVPlaylist() }
                } label: {
                    if iptvTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Kiểm tra kênh", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
                .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                .disabled(iptvTesting || (iptvURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && iptvRawM3U.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))

                Button {
                    Task { await saveIPTVSource() }
                } label: {
                    Label(busy ? "Đang nạp…" : "Tạo nguồn IPTV", systemImage: "tv.fill")
                }
                .buttonStyle(MeineButtonStyle(.primary, compact: true))
                .disabled(busy || (iptvURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && iptvRawM3U.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private var xtreamCodesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "play.tv.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                Text("Xtream Codes API")
                    .font(.subheadline.weight(.semibold))
            }

            TextField("Tên nguồn (VD: IPTV Nhà)", text: $xtreamName)
                .padding(11)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))

            TextField("Địa chỉ Server (VD: http://iptv.example.com:8080)", text: $xtreamServerURL)
                .padding(11)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            TextField("Username", text: $xtreamUsername)
                .padding(11)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            SecureField("Password", text: $xtreamPassword)
                .padding(11)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))

            Toggle("Nạp thêm kho phim lẻ (VOD)", isOn: $xtreamIncludeVOD)
                .font(.subheadline)
                .tint(app.theme.filledAccentColor)
            Toggle("Nạp thêm kho phim bộ (Series)", isOn: $xtreamIncludeSeries)
                .font(.subheadline)
                .tint(app.theme.filledAccentColor)

            if let summary = xtreamTestSummary {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: xtreamPreviewItems.isEmpty ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(xtreamPreviewItems.isEmpty ? app.theme.warningColor : app.theme.successColor)
                    Text(summary)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(10)
                .background(
                    (xtreamPreviewItems.isEmpty ? app.theme.warningColor : app.theme.successColor).opacity(0.12),
                    in: app.theme.controlShape()
                )
            }

            HStack(spacing: 10) {
                Button {
                    Task { await testXtreamAccount() }
                } label: {
                    if xtreamTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Kiểm tra", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
                .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                .disabled(xtreamTesting || xtreamServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    saveXtreamSource()
                } label: {
                    Label("Tạo nguồn Xtream", systemImage: "play.tv.fill")
                }
                .buttonStyle(MeineButtonStyle(.primary, compact: true))
                .disabled(xtreamServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private var directPlayerLinksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "play.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                Text("Link phát trực tiếp")
                    .font(.subheadline.weight(.semibold))
            }
            Text("Dán .m3u8, .mp4, .mkv, .mp3, .flac hoặc \"Tên | URL\".")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField("Tên nguồn phát (VD: Danh sách phát riêng)", text: $directName)
                .padding(11)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach([MediaKind.cinema, .music, .shorts], id: \.self) { kind in
                        MeineChoiceChip(title: kind.accessibilityName, isSelected: directKind == kind) {
                            directKind = kind
                        }
                    }
                }
            }

            FastCodeTextView(
                text: $directLinksText,
                placeholder: "Tập 1 | https://cdn.example.com/ep1.m3u8\nhttps://cdn.example.com/movie.mp4"
            )
            .frame(height: 136)
            .background(app.theme.surfaceCardFill, in: app.theme.controlShape())
            .overlay(app.theme.controlShape().strokeBorder(app.theme.chipBorderColor, lineWidth: 0.7))

            HStack(spacing: 8) {
                TextField("User-Agent (tuỳ chọn)", text: $directUserAgent)
                    .padding(10)
                    .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption)
                TextField("Referer (tuỳ chọn)", text: $directReferer)
                    .padding(10)
                    .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption)
            }

            Button {
                saveDirectMediaLinksSource()
            } label: {
                Label("Tạo nguồn phát ngay", systemImage: "play.circle.fill")
            }
            .buttonStyle(MeineButtonStyle(.primary, compact: true))
            .disabled(directLinksText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    // MARK: - Tab 4: Cloud Drives / NAS & Local Folder / ZIP / Managed Folders

    private var filesAndCloudBody: some View {
        let detected = liveDetectedCloud
        let unsupportedReason = CloudDriveDetector.unsupportedHostReason(for: cloudURL)

        return VStack(spacing: 0) {
            Picker("Lưu trữ", selection: $filesSubMode) {
                Text("Cloud & NAS").tag(0)
                Text("Thư mục máy / ZIP").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            if filesSubMode == 1 {
                localTemplateCreatorBody
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: detected?.kind.symbol ?? "externaldrive.badge.icloud")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(app.theme.filledAccentColor)
                                Text("Cloud & NAS")
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Menu {
                                    Button {
                                        cloudProviderOverride = nil
                                        cloudTestSummary = nil
                                        cloudPreviewItems = []
                                    } label: {
                                        Label("Tự nhận diện", systemImage: cloudProviderOverride == nil ? "checkmark" : "wand.and.stars")
                                    }
                                    Divider()
                                    ForEach(UpstreamKind.cloudStorageKinds, id: \.self) { kind in
                                        Button {
                                            cloudProviderOverride = kind
                                            cloudTestSummary = nil
                                            cloudPreviewItems = []
                                        } label: {
                                            Label(kind.displayName, systemImage: cloudProviderOverride == kind ? "checkmark" : kind.symbol)
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(cloudProviderOverride?.displayName ?? "Tự nhận")
                                            .font(.caption.weight(.bold))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.caption2)
                                    }
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(app.theme.filledAccentColor.opacity(0.14), in: app.theme.pillShape())
                                    .contentShape(Rectangle())
                                }
                            }

                            Text("Hỗ trợ 13 dịch vụ: Google Drive, OneDrive, Dropbox, WebDAV/NAS, Nextcloud, Alist, S3/R2, HTTP Index, pCloud, Pixeldrain, Gofile, Yandex Disk, MediaFire.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            TextField("Dán liên kết Cloud / WebDAV / NAS…", text: $cloudURL)
                                .padding(11)
                                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .onChange(of: cloudURL) { _, _ in
                                    cloudTestSummary = nil
                                    cloudPreviewItems = []
                                }

                            if let unsupportedReason {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.caption)
                                        .foregroundStyle(app.theme.warningColor)
                                    Text(unsupportedReason)
                                        .font(.caption2)
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(app.theme.warningColor.opacity(0.12), in: app.theme.controlShape())
                            } else if let detected {
                                HStack(spacing: 6) {
                                    Image(systemName: detected.kind.symbol)
                                        .font(.caption2.weight(.bold))
                                    Text("Đã nhận diện: \(detected.kind.displayName)")
                                        .font(.caption2.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .foregroundStyle(app.theme.filledAccentColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(app.theme.filledAccentColor.opacity(0.12), in: app.theme.pillShape())
                            }

                            TextField("Tên nguồn riêng (tuỳ chọn)", text: $cloudSourceName)
                                .padding(11)
                                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))

                            DisclosureGroup(isExpanded: $showCloudAdvanced) {
                                VStack(spacing: 8) {
                                    TextField("Tên đăng nhập", text: $cloudUsername)
                                        .padding(11)
                                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                                        .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                    SecureField("Mật khẩu", text: $cloudPassword)
                                        .padding(11)
                                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                                        .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                                    SecureField("Mã truy cập (Token)", text: $cloudToken)
                                        .padding(11)
                                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                                        .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                                    TextField("Thư mục con (VD: /Music)", text: $cloudSubpath)
                                        .padding(11)
                                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                                        .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .onChange(of: cloudSubpath) { _, _ in
                                            cloudPreviewItems = []
                                        }
                                }
                                .padding(.top, 6)
                            } label: {
                                Label("Xác thực & Thư mục con", systemImage: "key.horizontal")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }

                            if let summary = cloudTestSummary {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: cloudTestSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                        .foregroundStyle(cloudTestSucceeded ? app.theme.successColor : app.theme.warningColor)
                                    Text(summary)
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                }
                                .padding(10)
                                .background(
                                    (cloudTestSucceeded ? app.theme.successColor : app.theme.warningColor).opacity(0.12),
                                    in: app.theme.controlShape()
                                )
                            }

                            HStack(spacing: 10) {
                                Button {
                                    Task { await testCloudDrive() }
                                } label: {
                                    if cloudTesting {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Label("Kiểm tra", systemImage: "antenna.radiowaves.left.and.right")
                                    }
                                }
                                .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                                .disabled(busy || cloudTesting || cloudURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                                Button {
                                    Task { await importCloudDrive() }
                                } label: {
                                    Label(busy ? "Đang kết nối…" : "Tạo nguồn", systemImage: "cloud.fill")
                                }
                                .buttonStyle(MeineButtonStyle(.primary, compact: true))
                                .disabled(busy || cloudTesting || cloudURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                        .padding(14)
                        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    // MARK: - Web Scraper, vBook, IPTV, Xtream & Direct Link Action Handlers

    private func parseHeadersLines(_ raw: String) -> [String: String] {
        var out: [String: String] = [:]
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let colon = trimmed.firstIndex(of: ":") else { continue }
            let k = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
            let v = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if !k.isEmpty && !v.isEmpty { out[k] = v }
        }
        return out
    }

    @discardableResult
    private func runHeadlessBatchImport(
        candidates: [MultiSourceTextExtractor.ExtractedSourceCandidate],
        resolverOrigin: BatchImportOrigin = .manualPaste
    ) async -> Bool {
        app.activeBackgroundStatus = candidates.count == 1
            ? "Đang phân tích & nạp nguồn…"
            : "Đang nạp \(candidates.count) nguồn…"
        let outcomes = await BatchSourceAutoImporter.resolveAll(
            candidates,
            origin: resolverOrigin
        ) { completed, total in
            guard total > 1 else { return }
            Task { @MainActor in
                app.activeBackgroundStatus = "Đang nạp nguồn (\(completed)/\(total))…"
            }
        }
        let summary = app.commitBatchImport(outcomes, origin: .manualPaste)
        if summary.hasAnyRecognizedSource {
            dismiss()
            return true
        }
        inlineError = summary.firstFailureReason ?? "Không tìm thấy nguồn hợp lệ từ nội dung đã nhập."
        return false
    }

    private func openVBookRepo() async {
        inlineError = nil
        let rawInput = vbookRepoURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawInput.isEmpty else { return }

        let extracted = MultiSourceTextExtractor.extract(from: rawInput)
        if extracted.count > 1
            || (extracted.count == 1 && {
                if case .remoteURL = extracted[0] { return false }
                return true
            }()) {
            vbookLoading = true
            defer { vbookLoading = false }
            _ = await runHeadlessBatchImport(candidates: extracted)
            return
        }

        let raw: String = {
            if extracted.count == 1, case .remoteURL(let cleanURL, _, _) = extracted[0] {
                return cleanURL
            }
            return rawInput
        }()

        if HentaiParkRepoParser.isHentaiParkRepoURL(raw) {
            vbookLoading = true
            defer { vbookLoading = false }
            let repo = await HentaiParkRepoParser.fetchIndex(from: raw)
            activePicker = .hentaiParkBrowser(repo)
            return
        }
        if MeineMusicRepoParser.isMusicRepoURL(raw) {
            vbookLoading = true
            defer { vbookLoading = false }
            do {
                let repo = try await MeineMusicRepoParser.fetchRepoIndex(from: raw)
                activePicker = .meineMusicBrowser(repo)
            } catch {
                inlineError = "Không tải được kho Nhạc Meine: \(error.localizedDescription)"
            }
            return
        }
        if VaxRepoParser.isVaxRepoURL(raw) {
            vbookLoading = true
            defer { vbookLoading = false }
            do {
                let repo = try await VaxRepoParser.fetchRepoIndex(from: raw)
                activePicker = .vaxBrowser(repo)
            } catch {
                inlineError = "Không tải được kho Meine: \(error.localizedDescription)"
            }
            return
        }
        if MihonRepoParser.isMihonRepoURL(raw) {
            await openMihonRepo(overrideURL: raw)
            return
        }
        let normalizedGitHub = MultiSourceTextExtractor.normalizeGitHubRawURLIfApplicable(raw)
        guard let url = CloudDriveDetector.normalizedHTTPURL(from: normalizedGitHub) else {
            inlineError = "URL kho tiện ích không hợp lệ."
            return
        }
        vbookLoading = true
        defer { vbookLoading = false }

        if url.pathExtension.lowercased() == "zip" {
            let candidates: [MultiSourceTextExtractor.ExtractedSourceCandidate] = extracted.isEmpty
                ? [.remoteURL(url: url.absoluteString, canonicalKey: MultiSourceTextExtractor.canonicalSourceURLKey(url.absoluteString), labelHint: nil)]
                : extracted
            _ = await runHeadlessBatchImport(candidates: candidates)
            return
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        MeineFastCDN.applyFastTransport(to: &req)
        do {
            let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
            guard (200..<300).contains(code) else {
                inlineError = "Không tải được kho tiện ích (HTTP \(code))."
                return
            }
            // Check MeineMusicRepoParser, VaxRepoParser & VBookRepoParser FIRST before legacy Mihon arrays
            if let musicRepo = MeineMusicRepoParser.parseRepoIndex(data: data, repoURL: url.absoluteString) {
                activePicker = .meineMusicBrowser(musicRepo)
            } else if let vaxRepo = VaxRepoParser.parseRepoIndex(data: data, repoURL: url.absoluteString) {
                activePicker = .vaxBrowser(vaxRepo)
            } else if let repo = VBookRepoParser.parseRepoIndex(data: data, repoURL: url.absoluteString) {
                activePicker = .vbookBrowser(repo)
            } else if let mihonRepo = MihonRepoParser.parse(data: data, repoURL: url.absoluteString), !mihonRepo.extensions.isEmpty {
                app.saveMihonRepo(name: mihonRepo.name, repoURL: url.absoluteString, shortName: mihonRepo.shortName)
                activePicker = .keiyoushiBrowser(mihonRepo)
            } else if !extracted.isEmpty {
                _ = await runHeadlessBatchImport(candidates: extracted)
            } else {
                inlineError = "Tệp JSON không phải định dạng kho plugin Meine / MusicFree / vBook hoặc Mihon/Keiyoushi."
            }
        } catch {
            inlineError = "Lỗi tải kho plugin: \(error.localizedDescription)"
        }
    }

    private func importLocalVBookPluginZip(_ url: URL) {
        inlineError = nil
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let caches = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let destDir = caches.appendingPathComponent("Meine/VBookLocalPlugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        let destURL = destDir.appendingPathComponent("\(UUID().uuidString.prefix(8))-\(url.lastPathComponent)")
        do {
            try FileManager.default.copyItem(at: url, to: destURL)
            if let entries = try? ZIPStreamArchive.indexEntries(at: destURL) {
                let manifests = entries.filter { !$0.isDirectory && !$0.isSystemJunk && ($0.name as NSString).lastPathComponent == "plugin.json" }
                if manifests.count >= 2 {
                    busy = true
                    let zipFileName = url.lastPathComponent
                    Task {
                        defer { busy = false }
                        let outcome: (entries: [VBookRepoEntry], error: String?) = await Task.detached(priority: .userInitiated) {
                            let packRoot = destDir.appendingPathComponent("pack-\(UUID().uuidString.prefix(8))", isDirectory: true)
                            try? FileManager.default.createDirectory(at: packRoot, withIntermediateDirectories: true)
                            var prefixes: [(prefix: String, manifestEntry: ZIPEntry, slug: String)] = []
                            for (idx, mEntry) in manifests.enumerated() {
                                let norm = mEntry.name.replacingOccurrences(of: "\\", with: "/")
                                let prefix: String
                                if let slash = norm.lastIndex(of: "/") {
                                    prefix = String(norm[...slash])
                                } else {
                                    prefix = ""
                                }
                                prefixes.append((prefix, mEntry, "p\(idx)"))
                            }
                            var repoEntries: [VBookRepoEntry] = []
                            for p in prefixes {
                                let pluginDir = packRoot.appendingPathComponent(p.slug, isDirectory: true)
                                try? FileManager.default.createDirectory(at: pluginDir, withIntermediateDirectories: true)
                                let mData = try? ZIPStreamArchive.readEntry(p.manifestEntry, from: destURL)
                                if let mData {
                                    try? mData.write(to: pluginDir.appendingPathComponent("plugin.json"), options: .atomic)
                                }
                                let decoded = mData.flatMap { try? JSONDecoder().decode(VBookPluginManifest.self, from: $0) }
                                let srcURL = decoded?.metadata.source ?? ""
                                let author = decoded?.metadata.author ?? "vBook"
                                let srcDir = pluginDir.appendingPathComponent("src", isDirectory: true)
                                try? FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
                                for e in entries where !e.isDirectory && !e.isSystemJunk && (p.prefix.isEmpty || e.name.replacingOccurrences(of: "\\", with: "/").hasPrefix(p.prefix)) {
                                    let fileName = (e.name.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent
                                    guard fileName.lowercased().hasSuffix(".js"),
                                          let fd = try? ZIPStreamArchive.readEntry(e, from: destURL) else { continue }
                                    let rawStr = String(data: fd, encoding: .utf8) ?? String(data: fd, encoding: .isoLatin1) ?? ""
                                    let plainStr = VBookPackageStore.decryptEncryptedVBookScriptIfNeeded(rawStr, source: srcURL, author: author)
                                    if let outD = plainStr.data(using: .utf8) {
                                        try? outD.write(to: srcDir.appendingPathComponent(fileName), options: .atomic)
                                    }
                                }
                                if let meta = decoded?.metadata {
                                    repoEntries.append(VBookRepoEntry(
                                        name: meta.name,
                                        author: meta.author ?? "vBook",
                                        path: pluginDir.absoluteString,
                                        version: meta.version ?? 1,
                                        source: meta.source ?? "",
                                        icon: nil,
                                        description: meta.description ?? "",
                                        type: meta.type ?? "novel",
                                        locale: meta.locale ?? "vi_VN",
                                        tag: meta.tag
                                    ))
                                }
                            }
                            return (repoEntries, repoEntries.isEmpty ? "Không tìm thấy plugin hợp lệ trong tệp ZIP này." : nil)
                        }.value
                        if !outcome.entries.isEmpty {
                            let repo = VBookRepoIndex(
                                repoURL: zipFileName,
                                author: "vBook Bundle",
                                description: "\(outcome.entries.count) tiện ích mở rộng từ \(zipFileName)",
                                entries: outcome.entries
                            )
                            activePicker = .vbookBrowser(repo)
                        } else if let err = outcome.error {
                            inlineError = err
                        }
                    }
                    return
                }
            }
            let manifest = VBookRepoParser.makeManifestFromPluginZipURL(destURL, customName: url.deletingPathExtension().lastPathComponent)
            app.importManifest(manifest)
            dismiss()
        } catch {
            inlineError = "Không sao chép được tệp plugin.zip: \(error.localizedDescription)"
        }
    }

    private func openMihonRepo(overrideURL: String? = nil) async {
        inlineError = nil
        let rawInput = (overrideURL ?? mihonRepoURL).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawInput.isEmpty else { return }

        let extracted = overrideURL == nil ? MultiSourceTextExtractor.extract(from: rawInput) : []
        if extracted.count > 1
            || (extracted.count == 1 && {
                if case .remoteURL = extracted[0] { return false }
                return true
            }()) {
            busy = true
            defer { busy = false }
            _ = await runHeadlessBatchImport(candidates: extracted)
            return
        }

        let raw: String = {
            if extracted.count == 1, case .remoteURL(let cleanURL, _, _) = extracted[0] {
                return cleanURL
            }
            return rawInput
        }()

        busy = true
        defer { busy = false }
        do {
            let repo = try await MihonRepoParser.fetchAndParse(from: raw)
            app.saveMihonRepo(name: repo.name, repoURL: raw, shortName: repo.shortName)
            activePicker = .keiyoushiBrowser(repo)
        } catch {
            if !extracted.isEmpty {
                _ = await runHeadlessBatchImport(candidates: extracted)
                return
            }
            inlineError = "Không đọc được kho tiện ích: \(error.localizedDescription)"
        }
    }

    private func iptvCustomHeaders() -> [String: String] {
        var h: [String: String] = [:]
        let ua = iptvUserAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        let ref = iptvReferer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ua.isEmpty { h["User-Agent"] = ua }
        if !ref.isEmpty { h["Referer"] = ref }
        return h
    }

    private func testIPTVPlaylist() async {
        inlineError = nil
        iptvTestSummary = nil
        iptvPreviewItems = []
        iptvTesting = true
        defer { iptvTesting = false }

        let headers = iptvCustomHeaders()
        let rawPaste = iptvRawM3U.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawPaste.isEmpty {
            let parsed = IPTVExtendedParser.parseExtendedM3U(rawPaste, upstreamID: "iptv-m3u", defaultHeaders: headers)
            iptvPreviewItems = parsed.items
            if iptvEPGURL.isEmpty, let epg = parsed.epgURL { iptvEPGURL = epg }
            iptvTestSummary = parsed.items.isEmpty
                ? "Nội dung M3U không chứa kênh phát hợp lệ."
                : "Tìm thấy \(parsed.items.count) kênh thuộc \(parsed.groups.count) nhóm."
            return
        }

        let rawURLInput = iptvURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURLStr: String = {
            let ext = MultiSourceTextExtractor.extract(from: rawURLInput)
            if ext.count == 1, case .remoteURL(let u, _, _) = ext[0] { return u }
            return rawURLInput
        }()
        guard let url = CloudDriveDetector.normalizedHTTPURL(from: cleanURLStr) else {
            iptvTestSummary = "URL danh sách IPTV không hợp lệ."
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 18
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        do {
            let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
            guard (200..<300).contains(code) else {
                iptvTestSummary = "Máy chủ IPTV phản hồi mã HTTP \(code)."
                return
            }
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            let previewUpID = "iptv-m3u-\(String(StableHash.sha256Hex(of: url.absoluteString).prefix(10)))"
            let parsed = IPTVExtendedParser.parseExtendedM3U(text, upstreamID: previewUpID, origin: url, defaultHeaders: headers)
            iptvPreviewItems = parsed.items
            if iptvEPGURL.isEmpty, let epg = parsed.epgURL { iptvEPGURL = epg }
            iptvTestSummary = parsed.items.isEmpty
                ? "Không phân tích được kênh nào từ liên kết M3U này."
                : "Sẵn sàng: \(parsed.items.count) kênh · \(parsed.groups.count) nhóm\(parsed.epgURL != nil ? " · Có EPG" : "")."
        } catch {
            iptvTestSummary = "Lỗi tải danh sách IPTV: \(error.localizedDescription)"
        }
    }

    private func saveIPTVSource() async {
        inlineError = nil
        busy = true
        defer { busy = false }
        let headers = iptvCustomHeaders()
        let rawPaste = iptvRawM3U.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawURLInput = iptvURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = iptvName.trimmingCharacters(in: .whitespacesAndNewlines)
        let epg = iptvEPGURL.trimmingCharacters(in: .whitespacesAndNewlines)

        if !rawPaste.isEmpty {
            let pasteCandidates = MultiSourceTextExtractor.extract(from: rawPaste)
            if pasteCandidates.count > 1 || (!rawPaste.contains("#EXTINF") && !pasteCandidates.isEmpty) {
                _ = await runHeadlessBatchImport(candidates: pasteCandidates)
                return
            }
            let slug = String(StableHash.sha256Hex(of: rawPaste).prefix(10))
            let pasteUpID = "iptv-m3u-\(slug)"
            let parsed = IPTVExtendedParser.parseExtendedM3U(rawPaste, upstreamID: pasteUpID, defaultHeaders: headers)
            guard !parsed.items.isEmpty else {
                inlineError = "Không tìm thấy kênh hợp lệ trong nội dung M3U."
                return
            }
            var cfg: [String: JSONValue] = ["m3uText": .string(rawPaste)]
            if !epg.isEmpty { cfg["epgURL"] = .string(epg) }
            else if let autoEPG = parsed.epgURL { cfg["epgURL"] = .string(autoEPG) }
            if !headers.isEmpty { cfg["headers"] = .object(headers.mapValues { .string($0) }) }

            let manifest = SourceManifest(
                id: SourceID(rawValue: "iptv.paste.\(slug)"),
                name: cleanName.isEmpty ? "IPTV Trực tuyến" : cleanName,
                version: "1.0",
                design: SourceDesignTheme(
                    eyebrow: nil,
                    tagline: "\(parsed.items.count) kênh IPTV · \(parsed.groups.count) nhóm",
                    iconSymbol: "tv.and.mediabox",
                    accentHex: "#EF4444",
                    fontStyle: "cleanSans",
                    cardStyle: "glass",
                    defaultLayout: "auto",
                    cornerRadius: 18
                ),
                upstreams: [UpstreamDescriptor(id: pasteUpID, kind: .iptvM3U, config: .object(cfg))],
                catalog: parsed.items
            )
            app.importManifest(manifest)
            dismiss()
            return
        }

        let urlCandidates = MultiSourceTextExtractor.extract(from: rawURLInput)
        if urlCandidates.count > 1
            || (urlCandidates.count == 1 && {
                if case .remoteURL(let singleURL, _, _) = urlCandidates[0] {
                    let low = singleURL.lowercased()
                    return (low.contains("/player_api.php") || low.contains("/get.php"))
                        && low.contains("username=") && low.contains("password=")
                }
                return true
            }()) {
            _ = await runHeadlessBatchImport(candidates: urlCandidates)
            return
        }

        let rawURL: String = {
            if urlCandidates.count == 1, case .remoteURL(let u, _, _) = urlCandidates[0] {
                return u
            }
            return rawURLInput
        }()

        guard let url = CloudDriveDetector.normalizedHTTPURL(from: rawURL) else {
            inlineError = "URL danh sách IPTV không hợp lệ."
            return
        }
        let slug = String(StableHash.sha256Hex(of: url.absoluteString).prefix(10))
        let urlUpID = "iptv-m3u-\(slug)"
        var preloaded = iptvPreviewItems
        var resolvedEPG = epg
        if preloaded.isEmpty {
            var req = URLRequest(url: url)
            req.timeoutInterval = 18
            for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
            if let (data, _) = try? await MeineNetwork.apiSession.data(for: req) {
                let unzipped = IPTVExtendedParser.gunzipIfNeeded(data)
                let text = String(data: unzipped, encoding: .utf8) ?? String(data: unzipped, encoding: .isoLatin1) ?? ""
                let parsed = IPTVExtendedParser.parseExtendedM3U(text, upstreamID: urlUpID, origin: url, defaultHeaders: headers)
                preloaded = parsed.items
                if resolvedEPG.isEmpty, let autoEPG = parsed.epgURL { resolvedEPG = autoEPG }
                if preloaded.isEmpty && headers.isEmpty && cleanName.isEmpty && epg.isEmpty && !urlCandidates.isEmpty {
                    _ = await runHeadlessBatchImport(candidates: urlCandidates)
                    return
                }
            }
        }
        var cfg: [String: JSONValue] = ["url": .string(url.absoluteString)]
        if !resolvedEPG.isEmpty { cfg["epgURL"] = .string(resolvedEPG) }
        if !headers.isEmpty { cfg["headers"] = .object(headers.mapValues { .string($0) }) }

        let manifest = SourceManifest(
            id: SourceID(rawValue: "iptv.\(slug)"),
            name: cleanName.isEmpty ? (url.host ?? "IPTV Playlist") : cleanName,
            version: "1.0",
            updateURL: url,
            design: SourceDesignTheme(
                eyebrow: nil,
                tagline: preloaded.isEmpty ? "Danh sách kênh IPTV trực tiếp" : "\(preloaded.count) kênh IPTV trực tiếp",
                iconSymbol: "tv.and.mediabox",
                accentHex: "#EF4444",
                fontStyle: "cleanSans",
                cardStyle: "glass",
                defaultLayout: "auto",
                cornerRadius: 18
            ),
            upstreams: [UpstreamDescriptor(id: urlUpID, kind: .iptvM3U, config: .object(cfg))],
            catalog: preloaded
        )
        app.importManifest(manifest)
        dismiss()
    }

    private func testXtreamAccount() async {
        inlineError = nil
        xtreamTestSummary = nil
        xtreamPreviewItems = []
        xtreamTesting = true
        defer { xtreamTesting = false }

        let cfg: JSONValue = .object([
            "serverURL": .string(xtreamServerURL.trimmingCharacters(in: .whitespacesAndNewlines)),
            "username": .string(xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines)),
            "password": .string(xtreamPassword),
            "includeVOD": .bool(xtreamIncludeVOD),
            "includeSeries": .bool(xtreamIncludeSeries)
        ])
        let upID = XtreamCodesEngine.upstreamID(forServerURL: xtreamServerURL, username: xtreamUsername)
        let res = await XtreamCodesEngine.fetchCatalog(upstreamID: upID, config: cfg)
        if let err = res.error, res.items.isEmpty {
            xtreamTestSummary = err
        } else {
            xtreamPreviewItems = res.items
            xtreamTestSummary = "Kết nối Xtream thành công: \(res.items.count) kênh & phim!"
        }
    }

    private func saveXtreamSource() {
        inlineError = nil
        let manifest = XtreamCodesEngine.makeManifest(
            name: xtreamName,
            serverURL: xtreamServerURL,
            username: xtreamUsername,
            password: xtreamPassword,
            includeVOD: xtreamIncludeVOD,
            includeSeries: xtreamIncludeSeries,
            preloadedCatalog: xtreamPreviewItems
        )
        app.importManifest(manifest)
        dismiss()
    }

    private func saveDirectMediaLinksSource() {
        inlineError = nil
        var headers: [String: String] = [:]
        let ua = directUserAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        let ref = directReferer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ua.isEmpty { headers["User-Agent"] = ua }
        if !ref.isEmpty { headers["Referer"] = ref }
        guard let manifest = IPTVExtendedParser.makeDirectMediaManifest(
            name: directName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Link phát trực tiếp" : directName,
            rawLinksText: directLinksText,
            defaultKind: directKind,
            headers: headers
        ) else {
            inlineError = "Chưa tìm thấy liên kết phát hợp lệ (http/https/rtmp/rtsp)."
            return
        }
        app.importManifest(manifest)
        dismiss()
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
        guard !busy else { return }
        inlineError = nil
        let raw = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }

        var candidates = MultiSourceTextExtractor.extract(from: raw)
        if candidates.isEmpty {
            if !raw.contains(where: \.isWhitespace), let fallbackURL = CloudDriveDetector.normalizedHTTPURL(from: raw) {
                let s = fallbackURL.absoluteString
                candidates = [.remoteURL(url: s, canonicalKey: MultiSourceTextExtractor.canonicalSourceURLKey(s), labelHint: nil)]
            } else if let yamlManifest = try? SourceImporter.decode(raw),
                      (!yamlManifest.upstreams.isEmpty || !yamlManifest.catalog.isEmpty || yamlManifest.home != nil) {
                _ = app.commitBatchImport([.resolved(BatchResolvedManifestEntry(manifest: yamlManifest))], origin: .manualPaste)
                dismiss()
                return
            } else {
                inlineError = "Không tìm thấy liên kết hoặc cấu hình nguồn hợp lệ."
                return
            }
        }

        let resolverOrigin: BatchImportOrigin = {
            if candidates.count == 1, case .remoteURL = candidates[0] {
                return .manualSingleURL
            }
            return .manualPaste
        }()

        busy = true
        defer { busy = false }
        _ = await runHeadlessBatchImport(candidates: candidates, resolverOrigin: resolverOrigin)
    }

    private func browseSingleRepoURLInteractively(_ rawInput: String) async {
        inlineError = nil
        let raw = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        if let unsupported = CloudDriveDetector.unsupportedHostReason(for: raw) {
            inlineError = unsupported
            return
        }
        let lowerRaw = raw.lowercased()
        let isNativeCatalogURL = lowerRaw.contains("/sources/catalog/") || lowerRaw.contains("keiyoushi-meine.json")
        if !isNativeCatalogURL && HentaiParkRepoParser.isHentaiParkRepoURL(raw) {
            busy = true
            let repo = await HentaiParkRepoParser.fetchIndex(from: raw)
            busy = false
            if !repo.sources.isEmpty {
                activePicker = .hentaiParkBrowser(repo)
                return
            }
        }
        if !isNativeCatalogURL && MeineMusicRepoParser.isMusicRepoURL(raw) {
            busy = true
            do {
                let repo = try await MeineMusicRepoParser.fetchRepoIndex(from: raw)
                busy = false
                activePicker = .meineMusicBrowser(repo)
                return
            } catch {
                busy = false
                if !lowerRaw.hasPrefix("http") {
                    inlineError = "Không đọc được kho Nhạc Meine: \(error.localizedDescription)"
                    return
                }
            }
        }
        if !isNativeCatalogURL && VaxRepoParser.isVaxRepoURL(raw) {
            busy = true
            do {
                let repo = try await VaxRepoParser.fetchRepoIndex(from: raw)
                busy = false
                activePicker = .vaxBrowser(repo)
                return
            } catch {
                busy = false
                if !lowerRaw.hasPrefix("http") {
                    inlineError = "Không đọc được kho Meine: \(error.localizedDescription)"
                    return
                }
            }
        }
        if !isNativeCatalogURL && MihonRepoParser.isMihonRepoURL(raw) {
            busy = true
            do {
                let repo = try await MihonRepoParser.fetchAndParse(from: raw)
                busy = false
                app.saveMihonRepo(name: repo.name, repoURL: raw, shortName: repo.shortName)
                activePicker = .keiyoushiBrowser(repo)
                return
            } catch {
                busy = false
                if !lowerRaw.hasPrefix("http") {
                    inlineError = "Không đọc được kho tiện ích: \(error.localizedDescription)"
                    return
                }
            }
        }
        if !isNativeCatalogURL && VBookRepoParser.isLikelyVBookRepoURL(raw) {
            busy = true
            do {
                let repo = try await VBookRepoParser.fetchRepoIndex(from: raw)
                busy = false
                activePicker = .vbookBrowser(repo)
                return
            } catch {
                busy = false
                if !lowerRaw.hasPrefix("http") {
                    inlineError = "Không đọc được kho tiện ích vBook: \(error.localizedDescription)"
                    return
                }
            }
        }

        let normalizedRaw = MultiSourceTextExtractor.normalizeGitHubRawURLIfApplicable(raw)
        guard let url = CloudDriveDetector.normalizedHTTPURL(from: normalizedRaw) else {
            inlineError = "URL không hợp lệ."
            return
        }

        busy = true
        defer { busy = false }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 15
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            MeineFastCDN.applyFastTransport(to: &req)
            let (data, response) = try await MeineNetwork.apiSession.data(for: req)
            let http = response as? HTTPURLResponse
            let code = http?.statusCode ?? 200
            guard (200..<300).contains(code) else {
                inlineError = "Không tải được nguồn (HTTP \(code))."
                return
            }
            let etag = http?.value(forHTTPHeaderField: "ETag")

            enum InteractiveSniffedPayload: Sendable {
                case hentaiParkRepo(HentaiParkRepoIndex)
                case meineMusicRepo(MeineMusicRepoIndex)
                case vaxRepo(VaxRepoIndex)
                case vbookRepo(VBookRepoIndex)
                case mihonRepo(MihonRepoIndex)
                case manifest(SourceManifest)
                case fallbackHeadless
            }

            let sniffed: InteractiveSniffedPayload = await Task.detached(priority: .userInitiated) {
                if let rootObj = JSONValue.decodeFast(from: data)?.object,
                   rootObj["apiVersion"]?.int != nil,
                   let rawSources = rootObj["sources"]?.array,
                   rawSources.contains(where: { ($0["file"]?.string ?? "").lowercased().hasSuffix(".js") }),
                   let hpRepo = HentaiParkRepoParser.parse(data: data, repoURL: url.absoluteString) {
                    return .hentaiParkRepo(hpRepo)
                }
                if let musicRepo = MeineMusicRepoParser.parseRepoIndex(data: data, repoURL: url.absoluteString) {
                    return .meineMusicRepo(musicRepo)
                }
                if let vaxRepo = VaxRepoParser.parseRepoIndex(data: data, repoURL: url.absoluteString) {
                    return .vaxRepo(vaxRepo)
                }
                if let vRepo = VBookRepoParser.parseRepoIndex(data: data, repoURL: url.absoluteString) {
                    return .vbookRepo(vRepo)
                }
                if let repo = MihonRepoParser.parse(data: data, repoURL: url.absoluteString), !repo.extensions.isEmpty {
                    return .mihonRepo(repo)
                }
                if let nuvioManifest = NuvioPluginRepoParser.parseManifestIfNuvioRepo(data: data, manifestURL: url) {
                    return .manifest(nuvioManifest)
                }
                if let stremioManifest = StremioAddonEngine.parseManifestIfStremio(data: data, manifestURL: url) {
                    return .manifest(stremioManifest)
                }
                if var manifest = try? SourceImporter.decode(data: data),
                   (!manifest.upstreams.isEmpty || !manifest.catalog.isEmpty || manifest.home != nil) {
                    if manifest.updateURL == nil { manifest.updateURL = url }
                    manifest.etag = etag
                    return .manifest(manifest)
                }
                return .fallbackHeadless
            }.value

            switch sniffed {
            case .hentaiParkRepo(let hpRepo):
                activePicker = .hentaiParkBrowser(hpRepo)
            case .meineMusicRepo(let musicRepo):
                activePicker = .meineMusicBrowser(musicRepo)
            case .vaxRepo(let vaxRepo):
                activePicker = .vaxBrowser(vaxRepo)
            case .vbookRepo(let vRepo):
                activePicker = .vbookBrowser(vRepo)
            case .mihonRepo(let repo):
                app.saveMihonRepo(name: repo.name, repoURL: url.absoluteString, shortName: repo.shortName)
                activePicker = .keiyoushiBrowser(repo)
            case .manifest(let manifest):
                presentOrImport(manifest)
            case .fallbackHeadless:
                let cand = MultiSourceTextExtractor.ExtractedSourceCandidate.remoteURL(
                    url: raw,
                    canonicalKey: MultiSourceTextExtractor.canonicalSourceURLKey(raw),
                    labelHint: nil
                )
                _ = await runHeadlessBatchImport(candidates: [cand], resolverOrigin: .manualSingleURL)
            }
        } catch {
            inlineError = "Không tải được nguồn từ URL: \(error.localizedDescription)"
        }
    }

    private func resolveCloudDetection(raw: String, creds: CloudAuthCredentials) async -> CloudDriveDetection? {
        if let override = cloudProviderOverride {
            guard let url = CloudDriveDetector.normalizedHTTPURL(from: raw) else {
                if override == .googleDrivePublic, raw.count > 10 {
                    return CloudDriveDetection(kind: .googleDrivePublic, canonicalURL: raw, suggestedName: "Google Drive \(raw.prefix(6))")
                }
                return nil
            }
            let name = url.lastPathComponent.isEmpty || url.lastPathComponent == "/" ? (url.host ?? override.displayName) : url.lastPathComponent
            return CloudDriveDetection(kind: override, canonicalURL: url.absoluteString, suggestedName: name)
        }
        if let direct = CloudDriveDetector.detect(raw) {
            return direct
        }
        return await CloudDriveDetector.probeUnknownURL(raw, credentials: creds)
    }

    private func testCloudDrive() async {
        inlineError = nil
        cloudTestSummary = nil
        cloudPreviewItems = []
        let rawInput = cloudURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawInput.isEmpty else { return }
        let raw: String = {
            let ext = MultiSourceTextExtractor.extract(from: rawInput)
            if ext.count == 1, case .remoteURL(let u, _, _) = ext[0] { return u }
            return rawInput
        }()
        if let unsupported = CloudDriveDetector.unsupportedHostReason(for: raw) {
            cloudTestSucceeded = false
            cloudTestSummary = unsupported
            return
        }
        cloudTesting = true
        defer { cloudTesting = false }

        let creds = currentCloudCredentials()
        guard let detection = await resolveCloudDetection(raw: raw, creds: creds) else {
            cloudTestSucceeded = false
            cloudTestSummary = "Không tự nhận diện được máy chủ. Hãy chọn thủ công dịch vụ (WebDAV / Alist / S3 / HTTP Index…) ở góc trên và nhập thông tin xác thực nếu cần."
            return
        }

        var cfgObj: [String: JSONValue] = [
            "url": .string(detection.canonicalURL),
            "maxDepth": .number(2)
        ]
        if detection.kind == .googleDrivePublic, let fid = DrivePublicResolver.folderID(from: detection.canonicalURL) {
            cfgObj["folderID"] = .string(fid)
        }
        if let u = creds.username { cfgObj["username"] = .string(u) }
        if let p = creds.password { cfgObj["password"] = .string(p) }
        if let t = creds.token { cfgObj["token"] = .string(t) }
        let sub = cloudSubpath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sub.isEmpty {
            cfgObj["path"] = .string(sub)
            if detection.kind == .s3Public { cfgObj["prefix"] = .string(sub) }
        }

        let fetched = await CloudDriveResolver.fetchItemsWithDiagnostics(kind: detection.kind, config: .object(cfgObj))
        if fetched.items.isEmpty {
            cloudTestSucceeded = false
            cloudPreviewItems = []
            cloudTestSummary = fetched.errorMessage ?? "Kết nối được \(detection.kind.displayName) nhưng chưa thấy tệp media (phim, nhạc, truyện, sách). Kiểm tra quyền chia sẻ Công khai hoặc tài khoản/mật khẩu."
        } else {
            cloudTestSucceeded = true
            cloudPreviewItems = fetched.items
            let sample = fetched.items.prefix(3).map(\.title).joined(separator: ", ")
            cloudTestSummary = "\(detection.kind.displayName): Tìm thấy \(fetched.items.count) mục (\(sample)). Bấm Tạo nguồn để hiển thị ngay lập tức!"
        }
    }

    private func importCloudDrive() async {
        inlineError = nil
        let rawInput = cloudURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawInput.isEmpty else { return }

        let creds = currentCloudCredentials()
        let hasCustomCloudSettings = cloudProviderOverride != nil
            || !creds.isEmpty
            || !cloudSubpath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        let candidates = MultiSourceTextExtractor.extract(from: rawInput)
        if candidates.count > 1
            || (candidates.count == 1 && {
                if case .remoteURL = candidates[0] { return false }
                return true
            }()) {
            busy = true
            defer { busy = false }
            _ = await runHeadlessBatchImport(candidates: candidates)
            return
        }

        let raw: String = {
            if candidates.count == 1, case .remoteURL(let u, _, _) = candidates[0] {
                return u
            }
            return rawInput
        }()

        if !hasCustomCloudSettings && CloudDriveDetector.detect(raw) == nil {
            if MihonRepoParser.isMihonRepoURL(raw)
                || VaxRepoParser.isVaxRepoURL(raw)
                || MeineMusicRepoParser.isMusicRepoURL(raw)
                || VBookRepoParser.isLikelyVBookRepoURL(raw)
                || HentaiParkRepoParser.isHentaiParkRepoURL(raw) {
                busy = true
                defer { busy = false }
                let fallbackCands = candidates.isEmpty
                    ? [.remoteURL(url: raw, canonicalKey: MultiSourceTextExtractor.canonicalSourceURLKey(raw), labelHint: nil)]
                    : candidates
                _ = await runHeadlessBatchImport(candidates: fallbackCands)
                return
            }
        }
        if let unsupported = CloudDriveDetector.unsupportedHostReason(for: raw) {
            inlineError = unsupported
            return
        }
        busy = true
        defer { busy = false }

        guard let detection = await resolveCloudDetection(raw: raw, creds: creds) else {
            if !hasCustomCloudSettings && !candidates.isEmpty {
                _ = await runHeadlessBatchImport(candidates: candidates)
                return
            }
            inlineError = "Không nhận diện được liên kết Cloud/NAS. Hãy chọn đúng dịch vụ ở góc trên hoặc kiểm tra lại URL."
            return
        }
        let manifest = CloudDriveDetector.makeManifest(
            detection: detection,
            customName: cloudSourceName,
            credentials: creds,
            subpath: cloudSubpath,
            preloadedCatalog: cloudPreviewItems
        )
        app.importManifest(manifest)
        dismiss()
    }

    private func presentOrImport(_ manifest: SourceManifest) {
        if manifest.upstreams.count > 1 {
            if activePicker != nil {
                pendingInstallManifest = manifest
                activePicker = nil
            } else {
                activePicker = .installPicker(manifest)
            }
        } else {
            app.importManifest(manifest)
            dismiss()
        }
    }

    private func testTorrServerConnection() async {
        torrTesting = true
        torrStatusMessage = nil
        defer { torrTesting = false }
        let cfg = TorrServerConfig(baseURL: torrServerURL, username: torrUsername, autoPreload: true)
        do {
            let ver = try await TorrServerEngine.ping(config: cfg, password: torrPassword)
            torrTestOK = true
            torrStatusMessage = "Kết nối thành công: \(ver)"
        } catch {
            torrTestOK = false
            torrStatusMessage = error.localizedDescription
        }
    }

    private func saveTorrServerGlobalAndSource() {
        let cfg = TorrServerConfig(baseURL: torrServerURL, username: torrUsername, autoPreload: true)
        guard cfg.isConfigured else {
            inlineError = "Địa chỉ TorrServer chưa hợp lệ (ví dụ http://192.168.1.10:8090)."
            return
        }
        app.torrServerConfig = cfg
        app.saveTorrServerPassword(torrPassword)
        let manifest = TorrServerEngine.makeManifest(name: torrName, baseURL: cfg.normalizedBaseURL, username: cfg.username)
        app.importManifest(manifest)
        dismiss()
    }

    private func pushMagnetToTorrServer() async {
        let link = torrMagnetInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty else { return }
        torrTesting = true
        torrStatusMessage = nil
        defer { torrTesting = false }
        let cfg = TorrServerConfig(baseURL: torrServerURL, username: torrUsername, autoPreload: true)
        do {
            let added = try await TorrServerEngine.addTorrent(link: link, saveToDB: true, config: cfg, password: torrPassword)
            app.torrServerConfig = cfg
            app.saveTorrServerPassword(torrPassword)
            torrTestOK = true
            torrMagnetInput = ""
            torrStatusMessage = "Đã thêm torrent «\(added.title)» (\(added.fileStats.count) tệp)."
        } catch {
            torrTestOK = false
            torrStatusMessage = error.localizedDescription
        }
    }

    private func importJSON() {
        guard !busy else { return }
        inlineError = nil
        let payload = rawLargeJSONPayload ?? jsonText
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            inlineError = "Chưa có nội dung JSON / YAML để nạp."
            return
        }
        busy = true
        Task {
            defer { busy = false }
            let candidates = await Task.detached(priority: .userInitiated) {
                MultiSourceTextExtractor.extract(from: payload)
            }.value

            if !candidates.isEmpty {
                _ = await runHeadlessBatchImport(candidates: candidates)
                return
            }

            do {
                let manifest = try SourceImporter.decode(payload)
                guard !manifest.upstreams.isEmpty || !manifest.catalog.isEmpty || manifest.home != nil else {
                    inlineError = "Nội dung JSON / YAML chưa có nguồn (upstreams) hoặc danh mục (catalog)."
                    return
                }
                _ = app.commitBatchImport([.resolved(BatchResolvedManifestEntry(manifest: manifest))], origin: .manualPaste)
                dismiss()
            } catch {
                inlineError = error.localizedDescription
            }
        }
    }

    private func importSourceFile(_ url: URL) {
        guard !busy else { return }
        if url.pathExtension.lowercased() == "zip" {
            importLocalVBookPluginZip(url)
            return
        }
        inlineError = nil
        busy = true
        Task {
            defer { busy = false }
            enum FileImportOutcome: Sendable {
                case manifest(SourceManifest)
                case repo(MihonRepoIndex)
                case vbookRepo(VBookRepoIndex)
                case error(String)
            }
            let outcome: FileImportOutcome = await Task.detached(priority: .userInitiated) {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else {
                    return .error("Không thể đọc tệp nguồn đã chọn.")
                }
                if let vRepo = VBookRepoParser.parseRepoIndex(data: data, repoURL: url.lastPathComponent) {
                    return .vbookRepo(vRepo)
                }
                if let repo = MihonRepoParser.parse(data: data, repoURL: url.lastPathComponent), !repo.extensions.isEmpty {
                    return .repo(repo)
                }
                if let nuvio = NuvioPluginRepoParser.parseManifestIfNuvioRepo(data: data) {
                    return .manifest(nuvio)
                }
                if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                   text.contains("#EXTM3U") && text.contains("#EXTINF") {
                    let fileSlug = String(StableHash.sha256Hex(of: data).prefix(10))
                    let fileUpID = "m3u-file-\(fileSlug)"
                    let parsed = IPTVExtendedParser.parseExtendedM3U(text, upstreamID: fileUpID, origin: nil)
                    if !parsed.items.isEmpty {
                        let name = url.deletingPathExtension().lastPathComponent
                        var cfg: [String: JSONValue] = [:]
                        if let epg = parsed.epgURL { cfg["epgURL"] = .string(epg) }
                        return .manifest(SourceManifest(
                            id: SourceID(rawValue: "iptv.file.\(fileSlug)"),
                            name: name.isEmpty ? "IPTV Playlist" : name,
                            version: "1.0",
                            design: SourceDesignTheme(
                                eyebrow: nil,
                                tagline: "\(parsed.items.count) kênh IPTV từ tệp M3U",
                                iconSymbol: "tv.and.mediabox",
                                accentHex: "#EF4444",
                                fontStyle: "cleanSans",
                                cardStyle: "glass",
                                defaultLayout: "auto"
                            ),
                            upstreams: cfg.isEmpty ? [] : [UpstreamDescriptor(id: fileUpID, kind: .iptvM3U, config: .object(cfg))],
                            catalog: parsed.items
                        ))
                    }
                }
                do {
                    let manifest = try SourceImporter.decode(data: data)
                    return .manifest(manifest)
                } catch {
                    return .error(error.localizedDescription)
                }
            }.value

            switch outcome {
            case .manifest(let manifest):
                presentOrImport(manifest)
            case .repo(let repo):
                if activePicker != nil {
                    pendingKeiyoushiRepo = repo
                } else {
                    activePicker = .keiyoushiBrowser(repo)
                }
            case .vbookRepo(let vRepo):
                if activePicker != nil {
                    pendingVBookRepo = vRepo
                } else {
                    activePicker = .vbookBrowser(vRepo)
                }
            case .error(let msg):
                inlineError = msg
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
        guard !busy else { return }
        inlineError = nil
        guard let text = UIPasteboard.general.string,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            inlineError = "Bộ nhớ tạm đang trống."
            return
        }
        ClipboardAutoImportCoordinator.markClipboardConsumed(text)

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.utf8.count > 65_536 {
            applyLargePastedPayload(text)
        } else if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") || trimmed.hasPrefix("```") || trimmed.hasPrefix("#EXTM3U") {
            rawLargeJSONPayload = nil
            jsonText = text
        } else {
            urlText = trimmed
        }

        busy = true
        Task {
            defer { busy = false }
            let candidates = await Task.detached(priority: .userInitiated) {
                MultiSourceTextExtractor.extract(from: text)
            }.value

            if !candidates.isEmpty {
                _ = await runHeadlessBatchImport(candidates: candidates, resolverOrigin: .manualPaste)
                return
            }

            if let yamlManifest = try? SourceImporter.decode(trimmed),
               (!yamlManifest.upstreams.isEmpty || !yamlManifest.catalog.isEmpty || yamlManifest.home != nil) {
                _ = app.commitBatchImport([.resolved(BatchResolvedManifestEntry(manifest: yamlManifest))], origin: .manualPaste)
                dismiss()
                return
            }

            inlineError = "Không tìm thấy liên kết hay dữ liệu nguồn hợp lệ trong bộ nhớ tạm."
        }
    }
}

// MARK: - Multi-App Manga Repo Browser (Mihon / Tachimanga `index.pb` + Aidoku `index.min.json` — Honest iOS Compatibility Filter)

struct KeiyoushiRepoBrowserSheet: View {
    let repo: MihonRepoIndex
    var targetMergeSourceID: SourceID? = nil
    var onFinished: (Bool) -> Void = { _ in }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private static let showNSFWDefaultsKey = "meine.keiyoushiBrowser.showNSFW"
    private static let multiLangSentinel = "__multi__"

    @State private var searchText = ""
    @State private var selectedLang = "all"
    @State private var includeNSFW = false
    @State private var compatibleOnly = false
    @State private var importedKeys: Set<String> = []
    @State private var selectedKeys: Set<String> = []
    @State private var mergeIntoActiveManga = true
    @State private var combineIntoSingleSource = true

    private struct FlattenedEntry: Identifiable {
        let id: String
        let ext: MihonExtensionEntry
        let src: MihonSourceEntry
        let engine: UpstreamKind
        let tier: MihonRepoParser.CompatibilityTier
    }

    private var resolvedMergeTarget: SourceManifest? {
        guard let tid = targetMergeSourceID ?? app.defaultKeiyoushiMergeTargetID() else { return nil }
        return app.source(byID: tid)
    }

    private var availableLanguages: [String] {
        var hasMulti = false
        var seen: Set<String> = ["all", Self.multiLangSentinel]
        var others: [String] = []
        for ext in repo.extensions {
            for src in ext.sources {
                let norm = src.lang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if norm.isEmpty || norm == "all" || norm == "multi" {
                    hasMulti = true
                    continue
                }
                if seen.insert(norm).inserted {
                    others.append(norm)
                }
            }
        }
        var out: [String] = ["all"]
        if others.contains("vi") { out.append("vi") }
        if others.contains("en") { out.append("en") }
        if hasMulti { out.append(Self.multiLangSentinel) }
        for lang in others where lang != "vi" && lang != "en" {
            out.append(lang)
            if out.count >= 24 { break }
        }
        return out
    }

    private func languageDisplayLabel(_ code: String) -> String {
        switch code {
        case "all": return "Tất cả"
        case Self.multiLangSentinel: return "Đa ngôn ngữ"
        case "vi": return "VI · Tiếng Việt"
        case "en": return "EN · English"
        default: return code.uppercased()
        }
    }

    private func languageMatches(_ srcLang: String, selected: String) -> Bool {
        if selected == "all" { return true }
        let s = srcLang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if selected == Self.multiLangSentinel {
            return s.isEmpty || s == "all" || s == "multi"
        }
        let sel = selected.lowercased()
        if s == sel { return true }
        return s.hasPrefix(sel + "-") || s.hasPrefix(sel + "_")
    }

    private var hiddenMatchingNSFWEntries: [FlattenedEntry] {
        guard !includeNSFW else { return [] }
        let foldedQuery = GenreSlugHelper.fold(searchText.trimmingCharacters(in: .whitespacesAndNewlines))
        var out: [FlattenedEntry] = []
        for ext in repo.extensions where ext.isNSFW {
            for (srcIdx, src) in ext.sources.enumerated() {
                if !languageMatches(src.lang, selected: selectedLang) { continue }
                let tier = MihonRepoParser.compatibilityTier(for: src)
                if compatibleOnly && !tier.isRecommendedOnIOS { continue }
                if !foldedQuery.isEmpty {
                    let hay = GenreSlugHelper.fold("\(src.name) \(ext.name) \(src.baseURL) \(src.lang)")
                    if !hay.contains(foldedQuery) { continue }
                }
                let engine = MihonRepoParser.resolvedEngineKind(for: src)
                let slug = String(StableHash.sha256Hex(of: "\(ext.pkg)|\(src.id)|\(src.lang)|\(src.baseURL)|\(srcIdx)").prefix(10))
                out.append(FlattenedEntry(
                    id: "\(ext.pkg)::\(src.id)::\(src.lang)::\(slug)",
                    ext: ext,
                    src: src,
                    engine: engine,
                    tier: tier
                ))
            }
        }
        return out
    }

    private var hiddenNSFWCountInSelectedLang: Int {
        guard !includeNSFW else { return 0 }
        var total = 0
        for ext in repo.extensions where ext.isNSFW {
            for src in ext.sources where languageMatches(src.lang, selected: selectedLang) {
                total += 1
            }
        }
        return total
    }

    private var filteredEntries: [FlattenedEntry] {
        let foldedQuery = GenreSlugHelper.fold(searchText.trimmingCharacters(in: .whitespacesAndNewlines))
        var out: [FlattenedEntry] = []
        out.reserveCapacity(max(64, repo.extensions.count))
        for ext in repo.extensions {
            if !includeNSFW && ext.isNSFW { continue }
            for (srcIdx, src) in ext.sources.enumerated() {
                if !languageMatches(src.lang, selected: selectedLang) {
                    continue
                }
                let tier = MihonRepoParser.compatibilityTier(for: src)
                if compatibleOnly && !tier.isRecommendedOnIOS {
                    continue
                }
                if !foldedQuery.isEmpty {
                    let hay = GenreSlugHelper.fold("\(src.name) \(ext.name) \(src.baseURL) \(src.lang)")
                    if !hay.contains(foldedQuery) { continue }
                }
                let engine = MihonRepoParser.resolvedEngineKind(for: src)
                let slug = String(StableHash.sha256Hex(of: "\(ext.pkg)|\(src.id)|\(src.lang)|\(src.baseURL)|\(srcIdx)").prefix(10))
                out.append(FlattenedEntry(
                    id: "\(ext.pkg)::\(src.id)::\(src.lang)::\(slug)",
                    ext: ext,
                    src: src,
                    engine: engine,
                    tier: tier
                ))
            }
        }
        let isVI = (selectedLang == "vi")
        return out.sorted { lhs, rhs in
            // For Vietnamese, float live verified Web CMS sites above ISP-blocked APIs (MangaDex, Cứu Truyện, OTruyen)
            let lRank: Int = isVI
                ? (lhs.tier == .templateCMS ? 0 : (lhs.tier == .webViewOnly ? 1 : 2))
                : (lhs.tier == .nativeAPI ? 0 : (lhs.tier == .templateCMS ? 1 : 2))
            let rRank: Int = isVI
                ? (rhs.tier == .templateCMS ? 0 : (rhs.tier == .webViewOnly ? 1 : 2))
                : (rhs.tier == .nativeAPI ? 0 : (rhs.tier == .templateCMS ? 1 : 2))
            if lRank != rRank { return lRank < rRank }
            return lhs.src.name.localizedCaseInsensitiveCompare(rhs.src.name) == .orderedAscending
        }
    }

    private func tierColor(_ tier: MihonRepoParser.CompatibilityTier) -> Color {
        switch tier {
        case .nativeAPI: return .green
        case .templateCMS: return .blue
        case .webViewOnly: return .teal
        }
    }

    private func makeUpstreamDescriptor(for row: FlattenedEntry) -> UpstreamDescriptor? {
        let single = MihonRepoParser.buildMeineManifest(for: row.src, ext: row.ext)
        guard var up = single.upstreams.first else { return nil }
        let uniq = String(StableHash.sha256Hex(of: "\(row.id)|\(row.src.baseURL)").prefix(10))
        up.id = "mihon-\(uniq)"
        up.name = row.src.name
        up.category = row.ext.isNSFW ? "18+ (NSFW)" : (row.src.isAnime ? "Anime" : row.tier.badgeLabel)
        up.isNSFW = row.ext.isNSFW
        up.enabled = true
        return up
    }

    private func installSingleRow(_ row: FlattenedEntry) {
        HapticTap.medium()
        importedKeys.insert(row.id)
        if mergeIntoActiveManga, !row.src.isAnime, let target = resolvedMergeTarget,
           let up = makeUpstreamDescriptor(for: row) {
            app.appendUpstreams([up], to: target.id, selectAdded: true, showNSFWOverride: row.ext.isNSFW ? true : nil)
        } else {
            let manifest = MihonRepoParser.buildMeineManifest(for: row.src, ext: row.ext)
            app.importManifest(manifest, showNSFWOverride: row.ext.isNSFW ? true : nil)
        }
    }

    private func batchInstallSelected(from visibleRows: [FlattenedEntry]) {
        let picked = visibleRows.filter { selectedKeys.contains($0.id) }
        guard !picked.isEmpty else { return }
        HapticTap.success()
        for row in picked { importedKeys.insert(row.id) }
        let includesExplicitNSFW = picked.contains { $0.ext.isNSFW }
        let allManga = picked.allSatisfy { !$0.src.isAnime }

        if mergeIntoActiveManga, allManga, let target = resolvedMergeTarget {
            let upstreams = picked.compactMap { makeUpstreamDescriptor(for: $0) }
            if !upstreams.isEmpty {
                app.appendUpstreams(upstreams, to: target.id, selectAdded: true, showNSFWOverride: includesExplicitNSFW ? true : nil)
                onFinished(true)
                dismiss()
                return
            }
        }

        if combineIntoSingleSource && picked.count > 1 {
            let upstreams = picked.compactMap { makeUpstreamDescriptor(for: $0) }
            let slug = String(StableHash.sha256Hex(of: "\(repo.repoURL)-\(picked.map(\.id).joined())").prefix(10))
            let combined = SourceManifest(
                id: SourceID(rawValue: "mihon.bundle.\(slug)"),
                name: "\(repo.name) (\(picked.count) trang)",
                version: "1.0",
                design: SourceDesignTheme(
                    eyebrow: "ĐA TRANG",
                    tagline: "\(picked.count) trang đã chọn",
                    iconSymbol: "books.vertical.fill",
                    accentHex: "#E11D48",
                    fontStyle: "cleanSans",
                    cardStyle: "glass",
                    defaultLayout: "auto"
                ),
                upstreams: upstreams
            )
            app.importManifest(combined, showNSFWOverride: includesExplicitNSFW ? true : nil)
        } else {
            for row in picked {
                let m = MihonRepoParser.buildMeineManifest(for: row.src, ext: row.ext)
                app.importManifest(m, showNSFWOverride: row.ext.isNSFW ? true : nil)
            }
        }
        onFinished(true)
        dismiss()
    }

    var body: some View {
        let rows = filteredEntries
        let hiddenNSFWMatches = hiddenMatchingNSFWEntries
        let hiddenLangNSFW = hiddenNSFWCountInSelectedLang
        let allVisibleSelected = !rows.isEmpty && rows.allSatisfy { selectedKeys.contains($0.id) }
        let mergeTarget = resolvedMergeTarget
        NavigationStack {
            List {
                // Filter bar
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(availableLanguages, id: \.self) { lang in
                                let picked = selectedLang == lang
                                Button {
                                    HapticTap.selection()
                                    selectedLang = lang
                                } label: {
                                    Text(languageDisplayLabel(lang))
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(picked ? app.theme.filledAccentInkColor : .primary)
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 34)
                                        .background(
                                            picked ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                                            in: app.theme.pillShape()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    // Prominent top-of-list banner when 18+ sites (e.g. Dưa Leo Truyện, SayHentai, LXManga) are hidden in current language
                    if !includeNSFW && !hiddenNSFWMatches.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "eye.slash.fill")
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Đang ẩn \(hiddenNSFWMatches.count) trang gắn nhãn 18+")
                                    .font(.subheadline.weight(.semibold))
                                let examples = hiddenNSFWMatches.prefix(3).map(\.src.name).joined(separator: ", ")
                                Text("Gồm: \(examples)…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button("Hiện tất cả") {
                                HapticTap.selection()
                                withAnimation(.spring(duration: 0.25)) {
                                    includeNSFW = true
                                }
                                UserDefaults.standard.set(true, forKey: Self.showNSFWDefaultsKey)
                            }
                            .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                        }
                        .padding(.vertical, 4)
                    }

                    Toggle(
                        hiddenLangNSFW > 0 ? "Hiện nguồn 18+ (đang ẩn +\(hiddenLangNSFW))" : "Hiện nguồn 18+ (NSFW)",
                        isOn: Binding(
                            get: { includeNSFW },
                            set: { next in
                                includeNSFW = next
                                UserDefaults.standard.set(next, forKey: Self.showNSFWDefaultsKey)
                            }
                        )
                    )
                    .font(.subheadline)
                    .tint(app.theme.filledAccentColor)

                    Toggle("Chỉ nguồn đã xác minh CMS / API", isOn: $compatibleOnly)
                        .font(.subheadline)
                        .tint(app.theme.filledAccentColor)

                    if let mergeTarget {
                        Toggle("Thêm thẳng vào «\(mergeTarget.name)»", isOn: $mergeIntoActiveManga)
                            .font(.subheadline)
                            .tint(app.theme.filledAccentColor)
                    }

                    if !rows.isEmpty && !(mergeIntoActiveManga && mergeTarget != nil) {
                        Toggle("Gộp các trang đã chọn vào 1 nguồn", isOn: $combineIntoSingleSource)
                            .font(.subheadline)
                            .tint(app.theme.filledAccentColor)
                    }

                    if !rows.isEmpty {
                        HStack(spacing: 10) {
                            Button {
                                HapticTap.selection()
                                if allVisibleSelected {
                                    for r in rows { selectedKeys.remove(r.id) }
                                } else {
                                    for r in rows { selectedKeys.insert(r.id) }
                                }
                            } label: {
                                Label(allVisibleSelected ? "Bỏ chọn" : "Chọn tất cả (\(rows.count))", systemImage: allVisibleSelected ? "checklist.unchecked" : "checklist.checked")
                            }
                            .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))

                            Spacer()

                            let visibleSelectedCount = rows.filter { selectedKeys.contains($0.id) }.count
                            if visibleSelectedCount > 0 {
                                Button {
                                    batchInstallSelected(from: rows)
                                } label: {
                                    Text(mergeIntoActiveManga && mergeTarget != nil ? "Thêm (\(visibleSelectedCount))" : "Cài đã chọn (\(visibleSelectedCount))")
                                }
                                .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                            }
                        }
                    }
                } header: {
                    Text("\(repo.extensions.count) tiện ích · \(rows.count) trang hiển thị")
                }

                // Extension list
                Section("Danh sách trang web (\(rows.count))") {
                    if rows.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Không có nguồn phù hợp bộ lọc hiện tại.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if !searchText.isEmpty && selectedLang != "all" {
                                Button {
                                    HapticTap.selection()
                                    selectedLang = "all"
                                } label: {
                                    Label("Tìm «\(searchText)» trên tất cả ngôn ngữ", systemImage: "globe")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    } else {
                        ForEach(rows) { row in
                            let alreadyAdded = importedKeys.contains(row.id)
                            let isSelected = selectedKeys.contains(row.id)
                            let badgeTint = tierColor(row.tier)
                            HStack(spacing: 10) {
                                Button {
                                    HapticTap.selection()
                                    if isSelected {
                                        selectedKeys.remove(row.id)
                                    } else {
                                        selectedKeys.insert(row.id)
                                    }
                                } label: {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(isSelected ? app.theme.filledAccentColor : .secondary)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(row.src.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(row.src.lang.uppercased())
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(app.theme.chipUnselectedFill, in: Capsule())
                                        if row.src.isAnime {
                                            Text("ANIME")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.blue)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.blue.opacity(0.14), in: Capsule())
                                        }
                                        if row.ext.isNSFW {
                                            Text("18+")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.red)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.red.opacity(0.14), in: Capsule())
                                        }
                                    }
                                    HStack(spacing: 6) {
                                        Text(row.tier.badgeLabel)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(badgeTint)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(badgeTint.opacity(0.14), in: Capsule())
                                        Text(URL(string: row.src.baseURL)?.host ?? row.src.baseURL)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 6)
                                Button {
                                    installSingleRow(row)
                                } label: {
                                    Label(alreadyAdded ? "Đã thêm" : "Thêm", systemImage: alreadyAdded ? "checkmark" : "plus")
                                }
                                .buttonStyle(MeineButtonStyle(alreadyAdded ? .subtle : .secondary, fullWidth: false, compact: true))
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .contentMargins(.bottom, 36, for: .scrollContent)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Tìm theo tên (VD: Dưa Leo, NetTruyen, ViHentai) hoặc tên miền…"
            )
            .navigationTitle(repo.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") {
                        onFinished(false)
                        dismiss()
                    }
                }
            }
            .onAppear {
                includeNSFW = app.showNSFWContent || UserDefaults.standard.bool(forKey: Self.showNSFWDefaultsKey)
                mergeIntoActiveManga = (resolvedMergeTarget != nil)
                if selectedLang == "all", availableLanguages.contains("vi") {
                    selectedLang = "vi"
                }
            }
        }
    }
}

// MARK: - Native iOS vBook Extension Repo Browser (`plugin.json` / `video_plugin.json` / `audio.json`)

struct VBookRepoBrowserSheet: View {
    let repo: VBookRepoIndex
    var onImportManifest: (SourceManifest, Bool) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    enum CategoryFilter: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case novel = "Truyện chữ"
        case comic = "Truyện tranh"
        case shorts = "Phim ngắn"
        case video = "Video"
        case audio = "Âm thanh"

        var id: String { rawValue }

        func matches(_ entry: VBookRepoEntry) -> Bool {
            switch self {
            case .all: return true
            case .novel: return entry.mediaKind == .novel
            case .comic: return entry.mediaKind == .manga
            case .shorts: return entry.mediaKind == .shorts
            case .video: return entry.mediaKind == .cinema
            case .audio: return entry.mediaKind == .music
            }
        }
    }

    @State private var searchText = ""
    @State private var selectedCategory: CategoryFilter = .all
    @State private var includeNSFW = false
    @State private var importedIDs: Set<String> = []
    @State private var selectedIDs: Set<String> = []
    @State private var combineIntoSingleSource = true

    private var filteredEntries: [VBookRepoEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var out: [VBookRepoEntry] = []
        out.reserveCapacity(repo.entries.count)
        for entry in repo.entries {
            if !includeNSFW && entry.isNSFW { continue }
            if !selectedCategory.matches(entry) { continue }
            if !q.isEmpty {
                let hay = "\(entry.name) \(entry.source) \(entry.description) \(entry.author) \(entry.type)".lowercased()
                if !hay.contains(q) { continue }
            }
            out.append(entry)
        }
        let sfw = out.filter { !$0.isNSFW }
        let nsfw = out.filter { $0.isNSFW }
        return sfw + nsfw
    }

    private func badgeColor(for kind: MediaKind) -> Color {
        switch kind {
        case .manga: return Color(hex: "#E11D48")
        case .shorts: return Color(hex: "#F43F5E")
        case .cinema: return Color(hex: "#2563EB")
        case .music: return Color(hex: "#0D9488")
        default: return Color(hex: "#D97706")
        }
    }

    private func kindLabel(_ kind: MediaKind) -> String {
        switch kind {
        case .manga: return "Truyện tranh"
        case .shorts: return "Phim ngắn"
        case .cinema: return "Video"
        case .music: return "Âm thanh"
        default: return "Truyện chữ"
        }
    }

    private var hiddenNSFWCount: Int {
        guard !includeNSFW else { return 0 }
        return repo.entries.reduce(0) { $0 + ($1.isNSFW ? 1 : 0) }
    }

    private func batchInstallSelected(from visibleRows: [VBookRepoEntry]) {
        let picked = visibleRows.filter { selectedIDs.contains($0.id) }
        guard !picked.isEmpty else { return }
        HapticTap.success()
        for entry in picked { importedIDs.insert(entry.id) }

        if combineIntoSingleSource && picked.count > 1 {
            var upstreams: [UpstreamDescriptor] = []
            for entry in picked {
                let single = VBookRepoParser.makeManifest(
                    from: entry,
                    repoURL: repo.repoURL,
                    repoDefaultAudioMode: repo.defaultAudioMode
                )
                if var up = single.upstreams.first {
                    let uniq = String(StableHash.sha256Hex(of: "\(entry.id)|\(entry.name)|\(entry.path)|\(entry.source)").prefix(10))
                    up.id = "vbook-\(uniq)"
                    up.name = entry.name
                    up.category = entry.isNSFW ? "18+ (NSFW)" : kindLabel(entry.mediaKind)
                    up.isNSFW = entry.isNSFW
                    up.enabled = true
                    upstreams.append(up)
                }
            }
            let allAudio = picked.allSatisfy { $0.mediaKind == .music }
            let lowerRepo = repo.repoURL.lowercased()
            let isSpokenWord = (repo.defaultAudioMode?.lowercased() == "spokenword")
                || lowerRepo.hasSuffix("/audio.json")
                || lowerRepo.contains("vbook_audio.json")
                || allAudio
            let bundleAudioMode: String? = isSpokenWord ? "spokenWord" : repo.defaultAudioMode
            let canonicalURL = MultiSourceTextExtractor.canonicalSourceURLKey(repo.repoURL)
            let hashBasis = canonicalURL.isEmpty ? repo.repoURL : canonicalURL
            let slug = String(StableHash.sha256Hex(of: hashBasis).prefix(10))
            let targetBundleID: SourceID = isSpokenWord
                ? AppModel.defaultMeineAudioBundleID
                : SourceID(rawValue: "vbook.bundle.\(slug)")
            let targetName: String = isSpokenWord
                ? "Meine Truyện Audio & ASMR"
                : ((repo.author.isEmpty ? "Kho vBook" : repo.author) + " (\(picked.count) trang)")
            let combined = SourceManifest(
                id: targetBundleID,
                name: targetName,
                version: "1.0",
                updateURL: repo.repoURL.hasPrefix("http") ? URL(string: repo.repoURL) : nil,
                design: SourceDesignTheme(
                    eyebrow: isSpokenWord ? "MEINE · TRUYỆN AUDIO" : "VBOOK ĐA NGUỒN",
                    tagline: "\(picked.count) tiện ích đã chọn",
                    iconSymbol: isSpokenWord ? "headphones" : "puzzlepiece.extension.fill",
                    accentHex: isSpokenWord ? "#0D9488" : "#D97706",
                    fontStyle: isSpokenWord || allAudio ? "cleanSans" : "editorialSerif",
                    cardStyle: "glass",
                    defaultLayout: "auto"
                ),
                upstreams: upstreams,
                defaultAudioMode: bundleAudioMode
            )
            onImportManifest(combined, true)
        } else {
            for (idx, entry) in picked.enumerated() {
                let m = VBookRepoParser.makeManifest(
                    from: entry,
                    repoURL: repo.repoURL,
                    repoDefaultAudioMode: repo.defaultAudioMode
                )
                onImportManifest(m, idx == picked.count - 1)
            }
        }
        dismiss()
    }

    var body: some View {
        let rows = filteredEntries
        let allVisibleSelected = !rows.isEmpty && rows.allSatisfy { selectedIDs.contains($0.id) }
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(CategoryFilter.allCases) { cat in
                                let picked = selectedCategory == cat
                                Button {
                                    HapticTap.selection()
                                    selectedCategory = cat
                                } label: {
                                    Text(cat.rawValue)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(picked ? app.theme.filledAccentInkColor : .primary)
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 34)
                                        .background(
                                            picked ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                                            in: app.theme.pillShape()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    Toggle(hiddenNSFWCount > 0 ? "Hiện 18+ (đang ẩn +\(hiddenNSFWCount))" : "Hiện 18+ (NSFW)", isOn: $includeNSFW)
                        .font(.subheadline)
                        .tint(app.theme.filledAccentColor)

                    if !rows.isEmpty {
                        Toggle("Gộp các trang đã chọn vào 1 nguồn", isOn: $combineIntoSingleSource)
                            .font(.subheadline)
                            .tint(app.theme.filledAccentColor)

                        HStack(spacing: 10) {
                            Button {
                                HapticTap.selection()
                                if allVisibleSelected {
                                    for e in rows { selectedIDs.remove(e.id) }
                                } else {
                                    for e in rows { selectedIDs.insert(e.id) }
                                }
                            } label: {
                                Label(allVisibleSelected ? "Bỏ chọn" : "Chọn tất cả (\(rows.count))", systemImage: allVisibleSelected ? "checklist.unchecked" : "checklist.checked")
                            }
                            .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))

                            Spacer()

                            let visibleSelectedCount = rows.filter { selectedIDs.contains($0.id) }.count
                            if visibleSelectedCount > 0 {
                                Button {
                                    batchInstallSelected(from: rows)
                                } label: {
                                    Text("Cài đã chọn (\(visibleSelectedCount))")
                                }
                                .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                            }
                        }
                    }
                } header: {
                    Text("\(repo.entries.count) tiện ích · \(rows.count) hiển thị")
                }

                Section("Danh sách tiện ích (\(rows.count))") {
                    if rows.isEmpty {
                        Text("Không có tiện ích phù hợp bộ lọc hiện tại.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(rows) { entry in
                            let alreadyAdded = importedIDs.contains(entry.id)
                            let isSelected = selectedIDs.contains(entry.id)
                            let tint = badgeColor(for: entry.mediaKind)
                            HStack(spacing: 10) {
                                Button {
                                    HapticTap.selection()
                                    if isSelected {
                                        selectedIDs.remove(entry.id)
                                    } else {
                                        selectedIDs.insert(entry.id)
                                    }
                                } label: {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(isSelected ? app.theme.filledAccentColor : .secondary)
                                }
                                .buttonStyle(.plain)

                                Image(systemName: entry.mediaKind.symbol)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(tint, in: app.theme.controlShape())

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(entry.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text("v\(entry.version)")
                                            .font(.caption2.monospacedDigit().weight(.semibold))
                                            .foregroundStyle(.secondary)
                                        if entry.isNSFW {
                                            Text("18+")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.red)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.red.opacity(0.14), in: Capsule())
                                        }
                                    }
                                    HStack(spacing: 6) {
                                        Text(kindLabel(entry.mediaKind))
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(tint)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(tint.opacity(0.14), in: Capsule())
                                        if let host = URL(string: entry.source)?.host, !host.isEmpty {
                                            Text(host)
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    if !entry.description.isEmpty {
                                        Text(entry.description)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer(minLength: 6)
                                Button {
                                    HapticTap.medium()
                                    importedIDs.insert(entry.id)
                                    let manifest = VBookRepoParser.makeManifest(from: entry, repoURL: repo.repoURL)
                                    onImportManifest(manifest, false)
                                } label: {
                                    Label(alreadyAdded ? "Đã thêm" : "Thêm", systemImage: alreadyAdded ? "checkmark" : "plus")
                                }
                                .buttonStyle(MeineButtonStyle(alreadyAdded ? .subtle : .secondary, fullWidth: false, compact: true))
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .contentMargins(.bottom, 36, for: .scrollContent)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Tìm TruyenFull, NetTruyen, TangThuVien…"
            )
            .navigationTitle(repo.author.isEmpty ? "Kho vBook" : repo.author)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { dismiss() }
                }
            }
            .onAppear {
                includeNSFW = app.showNSFWContent
            }
        }
    }
}

// MARK: - Pre-Install Multi-Upstream Picker (`SourceInstallPickerSheet`)

struct SourceInstallPickerSheet: View {
    let manifest: SourceManifest
    var onConfirm: (SourceManifest) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var selectedUpstreamIDs: Set<String> = []
    @State private var showNSFW = false
    @State private var initialized = false

    private var visibleUpstreams: [UpstreamDescriptor] {
        manifest.upstreams.filter { showNSFW || !$0.isNSFW }
    }

    private var groupedCategories: [(category: String, items: [UpstreamDescriptor])] {
        var order: [String] = []
        var buckets: [String: [UpstreamDescriptor]] = [:]
        for up in visibleUpstreams {
            let cat = up.resolvedCategory
            if buckets[cat] == nil { order.append(cat) }
            buckets[cat, default: []].append(up)
        }
        return order.map { ($0, buckets[$0] ?? []) }
    }

    var body: some View {
        let visible = visibleUpstreams
        let selectedVisibleCount = visible.filter { selectedUpstreamIDs.contains($0.id) }.count
        let allSelected = !visible.isEmpty && selectedVisibleCount == visible.count

        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: manifest.design?.iconSymbol ?? "square.stack.3d.up.fill")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(Color(hex: manifest.design?.accentHex ?? "#177A94"), in: app.theme.controlShape())

                        VStack(alignment: .leading, spacing: 2) {
                            Text(manifest.name)
                                .font(.headline)
                            Text("Chọn các trang web / API muốn cài (\(visible.count) khả dụng)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)

                    if manifest.hasNSFWUpstreams {
                        Toggle("Hiện mục 18+ (NSFW)", isOn: $showNSFW)
                            .tint(app.theme.filledAccentColor)
                            .onChange(of: showNSFW) { _, nowShowing in
                                if !nowShowing {
                                    let nsfwIDs = Set(manifest.upstreams.filter(\.isNSFW).map(\.id))
                                    selectedUpstreamIDs.subtract(nsfwIDs)
                                }
                            }
                    }

                    HStack(spacing: 10) {
                        Button {
                            HapticTap.selection()
                            if allSelected {
                                selectedUpstreamIDs.subtract(visible.map(\.id))
                            } else {
                                selectedUpstreamIDs.formUnion(visible.map(\.id))
                            }
                        } label: {
                            Label(allSelected ? "Bỏ chọn tất cả" : "Chọn tất cả (\(visible.count))", systemImage: allSelected ? "checklist.unchecked" : "checklist.checked")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))

                        Spacer()

                        Text("\(selectedVisibleCount) đã chọn")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }

                ForEach(groupedCategories, id: \.category) { group in
                    Section(group.category) {
                        ForEach(group.items, id: \.id) { up in
                            let isOn = selectedUpstreamIDs.contains(up.id)
                            Button {
                                HapticTap.selection()
                                if isOn {
                                    selectedUpstreamIDs.remove(up.id)
                                } else {
                                    selectedUpstreamIDs.insert(up.id)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(isOn ? app.theme.filledAccentColor : .secondary)

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(up.displayTitle)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Text(up.kind.methodGroup.shortTitle)
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(app.theme.filledAccentColor)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(app.theme.filledAccentColor.opacity(0.12), in: Capsule())
                                            if up.isNSFW {
                                                Text("18+")
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(.red)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 2)
                                                    .background(Color.red.opacity(0.14), in: Capsule())
                                            }
                                        }
                                        if let urlStr = up.primaryEndpointURL {
                                            Text(URL(string: urlStr.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: ""))?.host ?? urlStr)
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .bottom) {
                Button {
                    HapticTap.success()
                    var filtered = manifest
                    filtered.upstreams = visible.compactMap { up -> UpstreamDescriptor? in
                        guard selectedUpstreamIDs.contains(up.id) else { return nil }
                        var copy = up
                        copy.enabled = true
                        return copy
                    }
                    onConfirm(filtered)
                    dismiss()
                } label: {
                    Label("Cài đặt (\(selectedVisibleCount) mục)", systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(MeineButtonStyle(.primary))
                .disabled(selectedVisibleCount == 0)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)
            }
            .navigationTitle("Chọn nội dung cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Huỷ") { dismiss() }
                }
            }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                showNSFW = app.showNSFWContent
                let initial = manifest.upstreams.filter { $0.enabled && (showNSFW || !$0.isNSFW) }.map(\.id)
                selectedUpstreamIDs = Set(initial)
            }
        }
    }
}

/// TextKit 1 fixed-height scrollable code editor immune to SwiftUI Form/TextEditor AND direct context-menu multi-KB paste freezes.
final class LargePasteGuardedTextView: UITextView {
    var onLargePaste: ((String) -> Void)?

    override func paste(_ sender: Any?) {
        if let pasted = UIPasteboard.general.string, !pasted.isEmpty {
            ClipboardAutoImportCoordinator.markClipboardConsumed(pasted)
            if pasted.utf8.count > 65_536 {
                onLargePaste?(pasted)
                return
            }
        }
        super.paste(sender)
    }
}

struct FastCodeTextView: UIViewRepresentable {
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

// MARK: - Hentai-Park Official Sources Browser (85+ Media Plugins · Isolated 18+ Bundle)

struct HentaiParkRepoBrowserSheet: View {
    let repo: HentaiParkRepoIndex
    var targetMergeSourceID: SourceID? = nil
    var onFinished: (Bool) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    enum CategoryFilter: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case comic = "Truyện tranh"
        case video = "Video"
        case voice = "ASMR / Voice"
        case novel = "Tiểu thuyết"

        var id: String { rawValue }

        func matches(_ entry: HentaiParkSourceEntry) -> Bool {
            switch self {
            case .all: return true
            case .comic: return entry.mediaKind == .manga
            case .video: return entry.mediaKind == .cinema
            case .voice: return entry.mediaKind == .music
            case .novel: return entry.mediaKind == .novel
            }
        }
    }

    @State private var searchText = ""
    @State private var selectedCategory: CategoryFilter = .all
    @State private var showNSFW = false
    @State private var lockWithVaultPassword = false
    @State private var selectedKeys: Set<String> = []
    @State private var installedKeys: Set<String> = []

    private var filteredEntries: [HentaiParkSourceEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return repo.sources.filter { entry in
            if !showNSFW && entry.isNSFW { return false }
            if !selectedCategory.matches(entry) { return false }
            if !q.isEmpty {
                let hay = "\(entry.name) \(entry.key) \(entry.category) \(entry.categoryLabel) \(entry.description)".lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }
        .sorted { lhs, rhs in
            if lhs.isNSFW != rhs.isNSFW { return !lhs.isNSFW }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func badgeColor(for kind: MediaKind) -> Color {
        switch kind {
        case .manga: return Color(hex: "#E11D48")
        case .cinema: return Color(hex: "#2563EB")
        case .music: return Color(hex: "#7C3AED")
        default: return Color(hex: "#D97706")
        }
    }

    private func install(entries: [HentaiParkSourceEntry], closeAfter: Bool) {
        guard !entries.isEmpty else { return }
        let upstreams = entries.map { $0.makeUpstreamDescriptor(rawBase: repo.rawBaseURL) }
        let includesNSFW = entries.contains(where: \.isNSFW)
        let bundleID = targetMergeSourceID
            ?? app.defaultHentaiParkMergeTargetID()
            ?? SourceID(rawValue: "hentaipark.meine.bundle")

        if app.source(byID: bundleID) != nil {
            app.appendUpstreams(
                upstreams,
                to: bundleID,
                selectAdded: true,
                showNSFWOverride: includesNSFW ? true : nil
            )
            if lockWithVaultPassword, let idx = app.sources.firstIndex(where: { $0.id == bundleID }) {
                app.sources[idx].passwordProtected = true
                app.persistSoon()
            }
        } else {
            let manifest = SourceManifest(
                id: bundleID,
                name: "Hentai-Park",
                version: "1.0",
                passwordProtected: lockWithVaultPassword,
                design: SourceDesignTheme(
                    eyebrow: "HENTAI-PARK",
                    tagline: "\(entries.count) nguồn giải trí từ kho Hentai-Park",
                    iconSymbol: "sparkles.rectangle.stack.fill",
                    accentHex: "#EC4899",
                    fontStyle: "cleanSans",
                    cardStyle: "glass",
                    defaultLayout: "grid2"
                ),
                upstreams: upstreams,
                catalog: []
            )
            app.importManifest(manifest, showNSFWOverride: includesNSFW ? true : nil)
        }

        for e in entries {
            installedKeys.insert(e.key)
            selectedKeys.remove(e.key)
        }
        HapticTap.medium()
        app.showHUD("Đã thêm \(entries.count) nguồn Hentai-Park")
        if closeAfter {
            dismiss()
            onFinished(true)
        }
    }

    var body: some View {
        let rows = filteredEntries
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Tìm nguồn (VD: nHentai, Danbooru, Hanime1, JASMR…)", text: $searchText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(CategoryFilter.allCases) { cat in
                                let active = selectedCategory == cat
                                Button {
                                    HapticTap.selection()
                                    selectedCategory = cat
                                } label: {
                                    Text(cat.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(active ? app.theme.filledAccentInkColor : .primary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule().fill(active ? app.theme.filledAccentColor : app.theme.chipUnselectedFill)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Toggle(isOn: $showNSFW) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Hiển thị nguồn 18+ (NSFW)")
                                .font(.subheadline.weight(.semibold))
                            Text("Các nguồn 18+ luôn được tách riêng vào gói Hentai-Park, không gộp chung nguồn an toàn.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Color(hex: "#EC4899"))

                    Toggle(isOn: $lockWithVaultPassword) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Khóa gói nguồn bằng FaceID / Mật khẩu")
                                .font(.subheadline.weight(.medium))
                            Text("Ẩn khỏi trang chủ cho đến khi bạn mở khóa trong Kho riêng tư.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(app.theme.filledAccentColor)

                    if !rows.isEmpty {
                        HStack(spacing: 10) {
                            Button {
                                HapticTap.selection()
                                let visibleKeys = Set(rows.map(\.key))
                                if selectedKeys.isSuperset(of: visibleKeys) {
                                    selectedKeys.subtract(visibleKeys)
                                } else {
                                    selectedKeys.formUnion(visibleKeys)
                                }
                            } label: {
                                Text(selectedKeys.isSuperset(of: Set(rows.map(\.key))) ? "Bỏ chọn" : "Chọn tất cả (\(rows.count))")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)

                            Spacer()

                            let picked = rows.filter { selectedKeys.contains($0.key) }
                            if !picked.isEmpty {
                                Button {
                                    install(entries: picked, closeAfter: true)
                                } label: {
                                    Text("Cài đã chọn (\(picked.count))")
                                }
                                .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                            }
                        }
                    }
                } header: {
                    Text("\(repo.name) · API v\(repo.apiVersion) · \(repo.sources.count) nguồn media")
                }

                Section("Danh sách nguồn (\(rows.count))") {
                    if rows.isEmpty {
                        Text(showNSFW
                             ? "Không có nguồn khớp bộ lọc."
                             : "Bật «Hiển thị nguồn 18+ (NSFW)» ở trên để xem trọn bộ \(repo.sources.count) nguồn từ Hentai-Park.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(rows) { entry in
                            let selected = selectedKeys.contains(entry.key)
                            let added = installedKeys.contains(entry.key)
                            let tint = badgeColor(for: entry.mediaKind)
                            HStack(spacing: 10) {
                                Button {
                                    HapticTap.selection()
                                    if selected { selectedKeys.remove(entry.key) } else { selectedKeys.insert(entry.key) }
                                } label: {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(selected ? app.theme.filledAccentColor : .secondary)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(entry.name)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        Text(entry.badgeText)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(tint)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(tint.opacity(0.14), in: Capsule())
                                        if entry.isNSFW {
                                            Text("18+")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.red)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.red.opacity(0.14), in: Capsule())
                                        }
                                    }
                                    if !entry.description.isEmpty {
                                        Text(entry.description)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }

                                Spacer(minLength: 6)

                                Button {
                                    install(entries: [entry], closeAfter: false)
                                } label: {
                                    Text(added ? "Đã thêm" : "Thêm")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(added ? .secondary : app.theme.filledAccentInkColor)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule().fill(added ? app.theme.chipUnselectedFill : app.theme.filledAccentColor)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("Kho nguồn Hentai-Park")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") {
                        dismiss()
                        onFinished(false)
                    }
                }
            }
        }
        .meineSheetPresentation()
    }
}

struct VaxRepoBrowserSheet: View {
    let repo: VaxRepoIndex
    var targetMergeSourceID: SourceID? = nil
    var onFinished: (Bool) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    enum SubFilter: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case novel = "Tiểu thuyết"
        case movie = "Phim"
        case anime = "Anime"
        case shortFilm = "Phim ngắn"
        case videoTV = "Video / TV"

        var id: String { rawValue }

        func matches(_ entry: VaxPluginEntry, category: VaxRepoCategory) -> Bool {
            let t = entry.type.uppercased()
            switch self {
            case .all: return true
            case .novel: return category == .novel || t == "NOVEL"
            case .movie: return t == "MOVIE" || (category == .movie && t != "ANIME" && t != "SHORTFILM" && t != "SHORT" && t != "IPTV" && t != "VIDEO")
            case .anime: return category == .anime || t == "ANIME"
            case .shortFilm: return category == .short || t == "SHORTFILM" || t == "SHORT"
            case .videoTV: return category == .videoClips || t == "IPTV" || t == "VIDEO" || t == "CLIP" || t == "LIVESTREAM"
            }
        }
    }

    @State private var searchText = ""
    @State private var selectedFilter: SubFilter = .all
    @State private var showNSFW = false
    @State private var selectedKeys: Set<String> = []
    @State private var installedKeys: Set<String> = []
    @State private var chosenTargetSourceID: SourceID? = nil

    private var hasAnyNSFW: Bool {
        repo.plugins.contains(where: \.effectiveNSFW)
    }

    private var availableFilters: [SubFilter] {
        switch repo.category {
        case .novel: return [.all, .novel]
        case .anime: return [.all, .anime]
        case .short: return [.all, .shortFilm]
        case .movie: return [.all, .movie, .anime, .shortFilm, .videoTV]
        case .tv: return [.all, .videoTV]
        case .videoClips: return [.all, .videoTV]
        }
    }

    private var searchPlaceholder: String {
        switch repo.category {
        case .novel: return "Tìm nguồn truyện chữ (VD: TruyệnFull, MêTruyệnChữ…)"
        case .movie: return "Tìm nguồn phim (VD: KKPhim, Rổ Phim, PhimMoi…)"
        case .anime: return "Tìm nguồn Anime (VD: AnimeVietsub, AnimeHay, Anime47…)"
        case .short: return "Tìm nguồn Phim ngắn (VD: ShortMax, DramaBox, 2048AI, TikTok…)"
        case .tv: return "Tìm kênh Truyền hình / IPTV (VD: VTV, TV360, Live…)"
        case .videoClips: return "Tìm nguồn Video Clip & Livestream (VD: YouTube, Dailymotion…)"
        }
    }

    private var categoryNoun: String {
        switch repo.category {
        case .novel: return "tiểu thuyết"
        case .movie: return "phim"
        case .anime: return "anime"
        case .short: return "phim ngắn"
        case .tv: return "truyền hình / IPTV"
        case .videoClips: return "video clip & livestream"
        }
    }

    private var filteredEntries: [VaxPluginEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return repo.plugins.filter { entry in
            if !showNSFW && entry.effectiveNSFW { return false }
            if !selectedFilter.matches(entry, category: repo.category) { return false }
            if !q.isEmpty {
                let hay = "\(entry.name) \(entry.key) \(entry.categoryLabel) \(entry.description ?? "")".lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }
        .sorted { lhs, rhs in
            if lhs.effectiveNSFW != rhs.effectiveNSFW { return !lhs.effectiveNSFW }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func badgeColor(for entry: VaxPluginEntry) -> Color {
        switch entry.resolvedMediaKind(category: repo.category) {
        case .novel: return Color(hex: "#D97706")
        case .shorts, .shortFilm: return Color(hex: "#EC4899")
        default:
            return repo.category == .anime || entry.type.uppercased() == "ANIME"
                ? Color(hex: "#8B5CF6")
                : Color(hex: "#2563EB")
        }
    }

    private func install(entries: [VaxPluginEntry], closeAfter: Bool) {
        guard !entries.isEmpty else { return }
        let upstreams = entries.map { $0.makeUpstreamDescriptor(rawBase: repo.rawBaseURL, category: repo.category) }
        let includesNSFW = entries.contains(where: \.effectiveNSFW)
        let bundleID = chosenTargetSourceID
            ?? targetMergeSourceID
            ?? app.defaultVaxMergeTargetID(for: repo.category)
            ?? AppModel.defaultVaxBundleID(for: repo.category)

        let destinationName: String
        if let existing = app.source(byID: bundleID) {
            destinationName = existing.name
            app.appendUpstreams(
                upstreams,
                to: bundleID,
                selectAdded: true,
                showNSFWOverride: includesNSFW ? true : nil
            )
        } else {
            destinationName = repo.category.displayTitle
            let manifest = SourceManifest(
                id: bundleID,
                name: repo.category.displayTitle,
                version: "1.0",
                updateURL: URL(string: repo.repoURL),
                design: SourceDesignTheme(
                    eyebrow: repo.category.eyebrow,
                    tagline: "\(entries.count) plugin từ \(repo.category.displayTitle)",
                    iconSymbol: repo.category.symbol,
                    accentHex: repo.category.accentHex,
                    fontStyle: "cleanSans",
                    cardStyle: "glass",
                    defaultLayout: "auto"
                ),
                upstreams: upstreams,
                catalog: []
            )
            app.importManifest(manifest, showNSFWOverride: includesNSFW ? true : nil)
        }

        for e in entries {
            installedKeys.insert(e.key)
            selectedKeys.remove(e.key)
        }
        HapticTap.medium()
        app.showHUD("Đã thêm \(entries.count) nguồn vào \(destinationName)")
        if closeAfter {
            dismiss()
            onFinished(true)
        }
    }

    var body: some View {
        let rows = filteredEntries
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField(searchPlaceholder, text: $searchText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !app.sources.isEmpty {
                        Picker("Thêm vào nguồn", selection: $chosenTargetSourceID) {
                            Text("Mặc định (\(repo.category.displayTitle))").tag(Optional<SourceID>.none)
                            ForEach(app.sources) { src in
                                Text(src.name).tag(Optional(src.id))
                            }
                        }
                        .font(.subheadline)
                    }

                    if availableFilters.count > 2 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(availableFilters) { cat in
                                    let active = selectedFilter == cat
                                    Button {
                                        HapticTap.selection()
                                        selectedFilter = cat
                                    } label: {
                                        Text(cat.rawValue)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(active ? app.theme.filledAccentInkColor : .primary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(
                                                Capsule().fill(active ? app.theme.filledAccentColor : app.theme.chipUnselectedFill)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if hasAnyNSFW {
                        Toggle(isOn: $showNSFW) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Hiển thị nguồn 18+ (NSFW)")
                                    .font(.subheadline.weight(.semibold))
                                Text("Mặc định ẩn nguồn 18+; chỉ hiện khi bạn chủ động bật.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(Color(hex: repo.category.accentHex))
                    }

                    if !rows.isEmpty {
                        HStack(spacing: 10) {
                            Button {
                                HapticTap.selection()
                                let visibleKeys = Set(rows.map(\.key))
                                if selectedKeys.isSuperset(of: visibleKeys) {
                                    selectedKeys.subtract(visibleKeys)
                                } else {
                                    selectedKeys.formUnion(visibleKeys)
                                }
                            } label: {
                                Text(selectedKeys.isSuperset(of: Set(rows.map(\.key))) ? "Bỏ chọn" : "Chọn tất cả (\(rows.count))")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)

                            Spacer()

                            let picked = rows.filter { selectedKeys.contains($0.key) }
                            if !picked.isEmpty {
                                Button {
                                    install(entries: picked, closeAfter: true)
                                } label: {
                                    Text("Cài đã chọn (\(picked.count))")
                                }
                                .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                            }
                        }
                    }
                } header: {
                    Text("\(repo.name) · \(repo.plugins.count) plugin \(categoryNoun)")
                }

                Section("Danh sách plugin (\(rows.count))") {
                    if rows.isEmpty {
                        Text("Không có plugin khớp bộ lọc.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(rows) { entry in
                            let selected = selectedKeys.contains(entry.key)
                            let added = installedKeys.contains(entry.key)
                            let tint = badgeColor(for: entry)
                            HStack(spacing: 10) {
                                Button {
                                    HapticTap.selection()
                                    if selected { selectedKeys.remove(entry.key) } else { selectedKeys.insert(entry.key) }
                                } label: {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(selected ? app.theme.filledAccentColor : .secondary)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(entry.name)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        Text(entry.badgeText)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(tint)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(tint.opacity(0.14), in: Capsule())
                                        if entry.effectiveNSFW {
                                            Text("18+")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.red)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.red.opacity(0.14), in: Capsule())
                                        }
                                    }
                                    if let desc = entry.description, !desc.isEmpty {
                                        Text(desc)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }

                                Spacer(minLength: 6)

                                Button {
                                    install(entries: [entry], closeAfter: false)
                                } label: {
                                    Text(added ? "Đã thêm" : "Thêm")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(added ? .secondary : app.theme.filledAccentInkColor)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule().fill(added ? app.theme.chipUnselectedFill : app.theme.filledAccentColor)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle(repo.category.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if chosenTargetSourceID == nil, let preset = targetMergeSourceID {
                    chosenTargetSourceID = preset
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") {
                        dismiss()
                        onFinished(false)
                    }
                }
            }
        }
        .meineSheetPresentation()
    }
}

struct MeineMusicRepoBrowserSheet: View {
    let repo: MeineMusicRepoIndex
    var targetMergeSourceID: SourceID? = nil
    var onFinished: (Bool) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: MeineMusicTab = .recommended
    @State private var searchText = ""
    @State private var selectedKeys: Set<String> = []
    @State private var installedKeys: Set<String> = []
    @State private var chosenTargetSourceID: SourceID? = nil

    private var filteredEntries: [MeineMusicPluginEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let baseList: [MeineMusicPluginEntry] = {
            if !q.isEmpty {
                return repo.plugins
            }
            let tabbed = repo.plugins(for: selectedTab)
            return tabbed.isEmpty ? repo.plugins : tabbed
        }()
        if q.isEmpty { return baseList }
        return baseList.filter { entry in
            let hay = "\(entry.name) \(entry.key) \(entry.origin) \(entry.role.displayLabel) \(entry.badges.joined(separator: " ")) \(entry.description)".lowercased()
            return hay.contains(q)
        }
    }

    private func roleColor(for role: MeineMusicRole) -> Color {
        switch role {
        case .audio: return Color(hex: "#0A84FF")
        case .hybrid: return Color(hex: "#AF52DE")
        case .resolver: return Color(hex: "#FF9F0A")
        case .lyrics: return Color(hex: "#30D158")
        }
    }

    private func install(entries: [MeineMusicPluginEntry], closeAfter: Bool) {
        guard !entries.isEmpty else { return }
        let upstreams = entries.map { $0.makeUpstream(repoRawBase: repo.rawBaseURL) }
        let bundleID = chosenTargetSourceID
            ?? targetMergeSourceID
            ?? app.defaultMeineMusicMergeTargetID()
            ?? AppModel.defaultMeineMusicBundleID

        let destinationName: String
        if let existing = app.source(byID: bundleID) {
            destinationName = existing.name
            app.appendUpstreams(
                upstreams,
                to: bundleID,
                selectAdded: true,
                showNSFWOverride: nil
            )
        } else {
            destinationName = repo.name.isEmpty ? "Meine Nhạc" : repo.name
            let manifest = SourceManifest(
                id: bundleID,
                name: destinationName,
                version: "1.0",
                updateURL: repo.repoURL.hasPrefix("http") ? URL(string: repo.repoURL) : nil,
                design: SourceDesignTheme(
                    eyebrow: "MEINE · NHẠC & LỜI",
                    tagline: "\(entries.count) plugin Nhạc · Lossless · Lời từng chữ",
                    iconSymbol: "music.note.list",
                    accentHex: "#FF375F",
                    fontStyle: "cleanSans",
                    cardStyle: "glass",
                    defaultLayout: "auto"
                ),
                upstreams: upstreams,
                catalog: []
            )
            app.importManifest(manifest)
        }

        for e in entries {
            installedKeys.insert(e.key)
            selectedKeys.remove(e.key)
        }
        HapticTap.medium()
        app.showHUD("Đã thêm \(entries.count) plugin nhạc vào \(destinationName)")
        if closeAfter {
            dismiss()
            onFinished(true)
        }
    }

    var body: some View {
        let rows = filteredEntries
        let recommendedList = repo.recommendedPlugins
        NavigationStack {
            List {
                if !recommendedList.isEmpty && searchText.isEmpty && selectedTab == .recommended {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles")
                                    .font(.headline)
                                    .foregroundStyle(Color(hex: "#FF375F"))
                                Text("Gói Nhạc Chuẩn (\(recommendedList.count) nguồn)")
                                    .font(.subheadline.weight(.bold))
                            }
                            Text("Tự động cài đặt SoundCloud, Audius 320k, Deezer, NetEase & các nguồn nhạc đã kiểm thử. API lời bài hát (Apple TTML, Paxsenix, LRCLIB, KuGou…) được tự động tích hợp sẵn trong trình phát nhạc.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button {
                                install(entries: recommendedList, closeAfter: true)
                            } label: {
                                Label("Cài gói Nhạc Chuẩn (1 chạm)", systemImage: "arrow.down.circle.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(MeineButtonStyle(.primary, fullWidth: true, compact: true))
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Tìm nguồn nhạc (SoundCloud, Audius, Deezer…)", text: $searchText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !app.sources.isEmpty {
                        Picker("Thêm vào nguồn", selection: $chosenTargetSourceID) {
                            Text("Mặc định (Meine Nhạc)").tag(Optional<SourceID>.none)
                            ForEach(app.sources) { src in
                                Text(src.name).tag(Optional(src.id))
                            }
                        }
                        .font(.subheadline)
                    }

                    let availableTabs = MeineMusicTab.allCases.filter { tab in
                        !repo.plugins(for: tab).isEmpty
                    }
                    if repo.plugins.count > 1 && availableTabs.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(availableTabs) { tab in
                                    let active = selectedTab == tab
                                    Button {
                                        HapticTap.selection()
                                        selectedTab = tab
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: tab.symbol)
                                                .font(.caption2)
                                            Text(tab.title)
                                                .font(.caption.weight(.semibold))
                                        }
                                        .foregroundStyle(active ? app.theme.filledAccentInkColor : .primary)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule().fill(active ? app.theme.filledAccentColor : app.theme.chipUnselectedFill)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if !rows.isEmpty {
                        HStack(spacing: 10) {
                            Button {
                                HapticTap.selection()
                                let visibleKeys = Set(rows.map(\.key))
                                if selectedKeys.isSuperset(of: visibleKeys) {
                                    selectedKeys.subtract(visibleKeys)
                                } else {
                                    selectedKeys.formUnion(visibleKeys)
                                }
                            } label: {
                                Text(selectedKeys.isSuperset(of: Set(rows.map(\.key))) ? "Bỏ chọn" : "Chọn tất cả (\(rows.count))")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)

                            Spacer()

                            let picked = rows.filter { selectedKeys.contains($0.key) }
                            if !picked.isEmpty {
                                Button {
                                    install(entries: picked, closeAfter: true)
                                } label: {
                                    Text("Cài đã chọn (\(picked.count))")
                                }
                                .buttonStyle(MeineButtonStyle(.primary, fullWidth: false, compact: true))
                            } else if rows.count > 1 {
                                Button {
                                    install(entries: rows, closeAfter: true)
                                } label: {
                                    Text("Cài tab này (\(rows.count))")
                                }
                                .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
                            }
                        }
                    }
                } header: {
                    Text("\(repo.name) · \(repo.plugins.count) plugin đã kiểm thử")
                }

                Section("Danh sách plugin (\(rows.count))") {
                    if rows.isEmpty {
                        Text("Không có plugin khớp bộ lọc.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(rows) { entry in
                            let selected = selectedKeys.contains(entry.key)
                            let added = installedKeys.contains(entry.key)
                            let tint = roleColor(for: entry.role)
                            HStack(spacing: 10) {
                                Button {
                                    HapticTap.selection()
                                    if selected { selectedKeys.remove(entry.key) } else { selectedKeys.insert(entry.key) }
                                } label: {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(selected ? app.theme.filledAccentColor : .secondary)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(entry.name)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        Text(entry.role.displayLabel)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(tint)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(tint.opacity(0.14), in: Capsule())
                                    }
                                    HStack(spacing: 6) {
                                        Text(entry.origin)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(.secondary)
                                        ForEach(entry.badges.prefix(2), id: \.self) { b in
                                            Text(b)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.secondary.opacity(0.12), in: Capsule())
                                        }
                                    }
                                    if !entry.description.isEmpty {
                                        Text(entry.description)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }

                                Spacer(minLength: 6)

                                Button {
                                    install(entries: [entry], closeAfter: false)
                                } label: {
                                    Text(added ? "Đã thêm" : "Thêm")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(added ? .secondary : app.theme.filledAccentInkColor)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule().fill(added ? app.theme.chipUnselectedFill : app.theme.filledAccentColor)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle(repo.name)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if chosenTargetSourceID == nil, let preset = targetMergeSourceID {
                    chosenTargetSourceID = preset
                }
                if repo.recommendedPlugins.isEmpty {
                    selectedTab = .international
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") {
                        dismiss()
                        onFinished(false)
                    }
                }
            }
        }
        .meineSheetPresentation()
    }
}


