import Foundation

enum MediaKind: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case novel, manga, music, cinema, shortFilm, shorts
    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = (try? c.decode(String.self))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let exact = MediaKind(rawValue: raw) {
            self = exact
            return
        }
        self = MediaKind.parseFlexible(raw) ?? .cinema
    }

    static func parseFlexible(_ raw: String) -> MediaKind? {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "novel", "book", "ebook", "story", "text", "truyen", "truyện chữ", "tiểu thuyết", "lightnovel", "ln":
            return .novel
        case "manga", "comic", "comics", "manhwa", "manhua", "webtoon", "cbz", "truyện tranh":
            return .manga
        case "music", "audio", "song", "track", "album", "podcast", "nhạc", "âm nhạc", "lossless":
            return .music
        case "cinema", "movie", "movies", "film", "video", "anime", "tv", "series", "drama", "phim":
            return .cinema
        case "shortfilm", "short_film", "short-film", "phim ngắn":
            return .shortFilm
        case "shorts", "short", "reel", "reels", "tiktok", "douyin", "vertical":
            return .shorts
        default:
            return nil
        }
    }

    var symbol: String {
        switch self {
        case .novel: return "text.book.closed"
        case .manga: return "book.pages"
        case .music: return "music.note"
        case .cinema: return "film"
        case .shortFilm: return "film.stack"
        case .shorts: return "rectangle.portrait"
        }
    }
    var accessibilityName: String {
        switch self {
        case .novel: return "Truyện chữ"
        case .manga: return "Truyện tranh"
        case .music: return "Nhạc"
        case .cinema: return "Phim"
        case .shortFilm: return "Phim ngắn"
        case .shorts: return "Shorts"
        }
    }
}

struct SourceID: Hashable, Codable, Sendable, RawRepresentable {
    var rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
}

struct ItemID: Hashable, Codable, Sendable, RawRepresentable {
    var rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
}

struct MediaRef: Hashable, Codable, Sendable {
    var sourceID: SourceID
    var itemID: ItemID
    var kind: MediaKind
}

struct TextChapter: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var body: String
    var volumeTitle: String?
    var archiveEntryPath: String?

    init(
        id: String,
        title: String,
        body: String,
        volumeTitle: String? = nil,
        archiveEntryPath: String? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.volumeTitle = volumeTitle
        self.archiveEntryPath = archiveEntryPath
    }
}

struct NovelVolume: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var chapters: [TextChapter]
}

enum SourceDomainProfile: String, Codable, CaseIterable, Identifiable, Sendable {
    case cinema
    case anime
    case manga
    case novel
    case spokenAudio
    case music
    case videoClips
    case liveTV
    case shorts

    var id: String { rawValue }

    var badgeTitle: String {
        switch self {
        case .cinema: return "Điện ảnh & Phim bộ"
        case .anime: return "Anime & Donghua"
        case .manga: return "Truyện tranh & Webtoon"
        case .novel: return "Hiệu sách Tiểu thuyết"
        case .spokenAudio: return "Truyện Audio & Sách nói"
        case .music: return "Bảng xếp hạng Nhạc"
        case .videoClips: return "Video Clip & Stream 16:9"
        case .liveTV: return "Truyền hình Trực tiếp"
        case .shorts: return "Phim ngắn Lướt dọc"
        }
    }

    var symbol: String {
        switch self {
        case .cinema: return "film.stack.fill"
        case .anime: return "sparkles.tv.fill"
        case .manga: return "book.pages.fill"
        case .novel: return "book.closed.fill"
        case .spokenAudio: return "headphones"
        case .music: return "music.note.list"
        case .videoClips: return "play.rectangle.fill"
        case .liveTV: return "tv.fill"
        case .shorts: return "play.rectangle.on.rectangle.fill"
        }
    }
}

enum SourceEditorialPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case autoDomain
    case cinemaMagazine
    case bookshelf3Col
    case chartRanking
    case widescreen16x9
    case minimalPure

    var id: String { rawValue }

    var title: String {
        switch self {
        case .autoDomain: return "Tự động theo loại nguồn"
        case .cinemaMagazine: return "Tạp chí Điện ảnh"
        case .bookshelf3Col: return "Kệ sách 3 cột"
        case .chartRanking: return "Bảng xếp hạng"
        case .widescreen16x9: return "Khung ngang 16:9"
        case .minimalPure: return "Tối giản"
        }
    }

    var subtitle: String {
        switch self {
        case .autoDomain: return "Tự động theo loại nguồn"
        case .cinemaMagazine: return "Banner tiêu điểm · Top 10 số lớn · Kệ ngang · Lưới poster 2 cột"
        case .bookshelf3Col: return "Bento 1+2 tiêu điểm · Nhảy nhanh chương mới · Kệ bìa sách 3 cột"
        case .chartRanking: return "Tâm điểm BXH · Bảng xếp hạng 3 hàng vuốt ngang · Danh sách gọn"
        case .widescreen16x9: return "Thẻ ngang 16:9 chuẩn video clip & phát sóng · Lưới ngang 2 cột"
        case .minimalPure: return "Vào thẳng danh sách"
        }
    }

    var symbol: String {
        switch self {
        case .autoDomain: return "wand.and.stars"
        case .cinemaMagazine: return "film.stack"
        case .bookshelf3Col: return "books.vertical"
        case .chartRanking: return "chart.bar.xaxis"
        case .widescreen16x9: return "play.rectangle"
        case .minimalPure: return "square.grid.2x2"
        }
    }
}

enum SourceSectionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case continueRail
    case spotlightHero
    case topRanking
    case freshUpdates
    case mainCollection

    var id: String { rawValue }

    var defaultTitle: String {
        switch self {
        case .continueRail: return "Tiếp tục"
        case .spotlightHero: return "Tiêu điểm nổi bật"
        case .topRanking: return "Bảng xếp hạng thịnh hành"
        case .freshUpdates: return "Mới cập nhật"
        case .mainCollection: return "Kho nội dung chính"
        }
    }

    var symbol: String {
        switch self {
        case .continueRail: return "play.circle.fill"
        case .spotlightHero: return "sparkles.rectangle.stack.fill"
        case .topRanking: return "number.square.fill"
        case .freshUpdates: return "clock.badge.sparkles"
        case .mainCollection: return "square.grid.2x2.fill"
        }
    }
}

struct SourceSectionConfig: Codable, Hashable, Sendable, Identifiable {
    var kind: SourceSectionKind
    var isEnabled: Bool
    var customTitle: String?

    var id: String { kind.rawValue }

    init(kind: SourceSectionKind, isEnabled: Bool = true, customTitle: String? = nil) {
        self.kind = kind
        self.isEnabled = (kind == .mainCollection) ? true : isEnabled
        self.customTitle = customTitle
    }
}

struct SourceDesignTheme: Codable, Hashable, Sendable {
    var eyebrow: String?
    var tagline: String?
    var iconSymbol: String?
    var accentHex: String?
    var secondaryAccentHex: String?
    var backgroundHex: String?
    var surfaceHex: String?
    var inkHex: String?
    var fontStyle: String?       // "editorialSerif", "cleanSans", "rounded", "monoTech"
    var cardStyle: String?       // "editorial", "glass", "compactList", "minimal", "posterBleed", "outlined"
    var defaultLayout: String?   // "auto", "sdui", "editorial", "trackList", "grid2", "grid3"
    var headerStyle: String?     // "minimal", "heroBanner", "magazine", "floating", "compact"
    var colorScheme: String?     // "auto", "dark", "light"
    var gridColumns: Int?        // nil / 0 = auto, 2, 3, 4
    var posterAspect: String?    // "auto", "poster", "landscape", "square", "wide"
    var heroBannerURL: String?
    var cornerRadius: Double?
    var layoutPreset: SourceEditorialPreset?
    var sections: [SourceSectionConfig]?

    init(
        eyebrow: String? = nil,
        tagline: String? = nil,
        iconSymbol: String? = nil,
        accentHex: String? = nil,
        secondaryAccentHex: String? = nil,
        backgroundHex: String? = nil,
        surfaceHex: String? = nil,
        inkHex: String? = nil,
        fontStyle: String? = nil,
        cardStyle: String? = nil,
        defaultLayout: String? = nil,
        headerStyle: String? = nil,
        colorScheme: String? = nil,
        gridColumns: Int? = nil,
        posterAspect: String? = nil,
        heroBannerURL: String? = nil,
        cornerRadius: Double? = nil,
        layoutPreset: SourceEditorialPreset? = nil,
        sections: [SourceSectionConfig]? = nil
    ) {
        self.eyebrow = eyebrow
        self.tagline = tagline
        self.iconSymbol = iconSymbol
        self.accentHex = accentHex
        self.secondaryAccentHex = secondaryAccentHex
        self.backgroundHex = backgroundHex
        self.surfaceHex = surfaceHex
        self.inkHex = inkHex
        self.fontStyle = fontStyle
        self.cardStyle = cardStyle
        self.defaultLayout = defaultLayout
        self.headerStyle = headerStyle
        self.colorScheme = colorScheme
        self.gridColumns = gridColumns
        self.posterAspect = posterAspect
        self.heroBannerURL = heroBannerURL
        self.cornerRadius = cornerRadius
        self.layoutPreset = layoutPreset
        self.sections = sections
    }

    /// Trimmed accent hex rejecting empty values and legacy neutral placeholder `#1E1E1E`.
    var usableAccentHex: String? {
        guard let raw = accentHex?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              raw.caseInsensitiveCompare("#1E1E1E") != .orderedSame else {
            return nil
        }
        return raw
    }
}

enum MergedHomeTemplate: String, Codable, CaseIterable, Identifiable, Sendable {
    case shelf
    case catalog
    case gallery
    case editorial
    case bento

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shelf: return "Kệ theo nguồn"
        case .catalog: return "Danh mục nhanh"
        case .gallery: return "Lưới bìa"
        case .editorial: return "Tạp chí"
        case .bento: return "Bento"
        }
    }

    var subtitle: String {
        switch self {
        case .shelf: return "Từng hàng theo nguồn"
        case .catalog: return "Danh sách gọn nhẹ"
        case .gallery: return "Lưới ảnh trực quan"
        case .editorial: return "Thẻ nổi & chữ Serif"
        case .bento: return "Lưới thẻ bất đối xứng"
        }
    }

    var symbol: String {
        switch self {
        case .shelf: return "rectangle.stack"
        case .catalog: return "list.bullet.rectangle"
        case .gallery: return "square.grid.2x2"
        case .editorial: return "sparkles.rectangle.stack"
        case .bento: return "rectangle.3.group.fill"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = MergedHomeTemplate(rawValue: raw) ?? .shelf
    }
}

/// Tactile micro-surface texture families baked procedurally as seamless toroidal `@2x` premultiplied RGBA tiles
/// (composited via `.sourceOver` — zero `.blendMode` / zero offscreen blur stalls at 120Hz).
enum MaterialTextureKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case paperTooth
    case matteClay
    case microFrost
    case brushedMetal
    case risograph
    case linenFoil
    case crtPhosphor
    case matteCarbon

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Trơn mịn"
        case .paperTooth: return "Giấy Washi nhám"
        case .matteClay: return "Đất sét mịn"
        case .microFrost: return "Kính mờ vi tinh"
        case .brushedMetal: return "Kim loại phay"
        case .risograph: return "Giấy in Risograph"
        case .linenFoil: return "Vải lanh & nhũ"
        case .crtPhosphor: return "Phosphor CRT"
        case .matteCarbon: return "Carbon mờ"
        }
    }

    var subtitle: String {
        switch self {
        case .none: return "Không vân bề mặt"
        case .paperTooth: return "Thớ sợi bông & hạt giấy nhám"
        case .matteClay: return "Hạt gốm đất sét mềm ấm"
        case .microFrost: return "Hạt sương quang học mịn"
        case .brushedMetal: return "Xước nhôm ngang tinh tế"
        case .risograph: return "Hạt mực in zine thủ công"
        case .linenFoil: return "Dệt chéo vải lanh sang trọng"
        case .crtPhosphor: return "Lưới điểm ảnh màn ống cổ điển"
        case .matteCarbon: return "Hạt đen mờ chống chói OLED"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "circle.slash"
        case .paperTooth: return "doc.richtext"
        case .matteClay: return "oval.inset.filled"
        case .microFrost: return "sparkles"
        case .brushedMetal: return "line.3.horizontal"
        case .risograph: return "circle.dotted"
        case .linenFoil: return "square.grid.3x3"
        case .crtPhosphor: return "tv"
        case .matteCarbon: return "aqi.low"
        }
    }

    /// WCAG readability alpha cap so surface texture remains tactile without lowering text legibility.
    var maxPeakAlpha: Double {
        switch self {
        case .none: return 0.0
        case .paperTooth, .matteClay, .matteCarbon, .linenFoil: return 0.14
        case .brushedMetal: return 0.12
        case .microFrost, .risograph, .crtPhosphor: return 0.10
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = MaterialTextureKind(rawValue: raw) ?? .none
    }
}

enum HomeCardLayoutMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case grid
    case bento
    case compact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grid: return "Lưới"
        case .bento: return "Bento"
        case .compact: return "Gọn"
        }
    }

    var symbol: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .bento: return "rectangle.3.group"
        case .compact: return "list.bullet"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = HomeCardLayoutMode(rawValue: raw) ?? .grid
    }
}

enum FontDesignOverride: String, Codable, CaseIterable, Identifiable, Sendable {
    case templateDefault
    case sans
    case rounded
    case serif
    case mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .templateDefault: return "Theo mẫu"
        case .sans: return "Hiện đại"
        case .rounded: return "Bo tròn"
        case .serif: return "Cổ điển"
        case .mono: return "Kỹ thuật"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = FontDesignOverride(rawValue: raw) ?? .templateDefault
    }
}

enum UIStudioRecipe: String, CaseIterable, Identifiable, Sendable {
    case templateDefault
    case tactilePaper
    case sculpted3D
    case minimalFlat

    var id: String { rawValue }

    var title: String {
        switch self {
        case .templateDefault: return "Mặc định mẫu"
        case .tactilePaper: return "Giấy nhám rõ"
        case .sculpted3D: return "Nổi khối 3D"
        case .minimalFlat: return "Phẳng tối giản"
        }
    }

    var symbol: String {
        switch self {
        case .templateDefault: return "wand.and.stars"
        case .tactilePaper: return "doc.plaintext"
        case .sculpted3D: return "cube.transparent"
        case .minimalFlat: return "square"
        }
    }
}

/// Persistent Custom UI Studio configuration layered cleanly on top of any of the 13 `AppUIStyleTemplate` design worlds.
struct UIStudioConfig: Codable, Equatable, Sendable {
    /// `nil` inherits the active template's signature material texture; `.none` explicitly disables surface grain.
    var textureOverride: MaterialTextureKind?
    /// Multiplier for tactile grain strength (`0.0` off .. `1.6` pronounced; default `1.0`).
    var textureIntensity: Double
    /// Global geometry radius multiplier (`0.5` sharp .. `1.4` soft; default `1.0`).
    var cornerRadiusScale: Double
    /// Shadow & 3D depth multiplier (`0.0` flat .. `1.5` deep sculpted; default `1.0`).
    var elevationIntensity: Double
    /// Card & control stroke width multiplier (`0.5` hairline .. `1.5` crisp bold; default `1.0`).
    var borderStrength: Double
    /// Optional custom accent hex overriding template accent (automatically WCAG-contrast matched for ink).
    var customAccentHex: String?
    /// Optional typography family override (`.templateDefault` keeps the template's authentic font pairing).
    var fontDesignOverride: FontDesignOverride
    /// Home catalog feed presentation (`.grid`, `.bento`, or `.compact`).
    var homeCardLayout: HomeCardLayoutMode

    static let standard = UIStudioConfig()

    init(
        textureOverride: MaterialTextureKind? = nil,
        textureIntensity: Double = 1.0,
        cornerRadiusScale: Double = 1.0,
        elevationIntensity: Double = 1.0,
        borderStrength: Double = 1.0,
        customAccentHex: String? = nil,
        fontDesignOverride: FontDesignOverride = .templateDefault,
        homeCardLayout: HomeCardLayoutMode = .grid
    ) {
        self.textureOverride = textureOverride
        self.textureIntensity = min(max(textureIntensity, 0.0), 1.6)
        self.cornerRadiusScale = min(max(cornerRadiusScale, 0.5), 1.4)
        self.elevationIntensity = min(max(elevationIntensity, 0.0), 1.5)
        self.borderStrength = min(max(borderStrength, 0.5), 1.5)
        let cleanHex = customAccentHex?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customAccentHex = (cleanHex?.isEmpty == false) ? cleanHex : nil
        self.fontDesignOverride = fontDesignOverride
        self.homeCardLayout = homeCardLayout
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let texOverride = try c.decodeIfPresent(MaterialTextureKind.self, forKey: .textureOverride)
        let texIntensity = try c.decodeIfPresent(Double.self, forKey: .textureIntensity) ?? 1.0
        let radiusScale = try c.decodeIfPresent(Double.self, forKey: .cornerRadiusScale) ?? 1.0
        let elev = try c.decodeIfPresent(Double.self, forKey: .elevationIntensity) ?? 1.0
        let border = try c.decodeIfPresent(Double.self, forKey: .borderStrength) ?? 1.0
        let accent = try c.decodeIfPresent(String.self, forKey: .customAccentHex)
        let font = try c.decodeIfPresent(FontDesignOverride.self, forKey: .fontDesignOverride) ?? .templateDefault
        let layout = try c.decodeIfPresent(HomeCardLayoutMode.self, forKey: .homeCardLayout) ?? .grid
        self.init(
            textureOverride: texOverride,
            textureIntensity: texIntensity,
            cornerRadiusScale: radiusScale,
            elevationIntensity: elev,
            borderStrength: border,
            customAccentHex: accent,
            fontDesignOverride: font,
            homeCardLayout: layout
        )
    }

    var clampedTextureIntensity: Double { min(max(textureIntensity, 0.0), 1.6) }
    var clampedCornerRadiusScale: Double { min(max(cornerRadiusScale, 0.5), 1.4) }
    var clampedElevationIntensity: Double { min(max(elevationIntensity, 0.0), 1.5) }
    var clampedBorderStrength: Double { min(max(borderStrength, 0.5), 1.5) }

    var hasCustomStyling: Bool {
        textureOverride != nil
            || abs(clampedTextureIntensity - 1.0) > 0.02
            || abs(clampedCornerRadiusScale - 1.0) > 0.02
            || abs(clampedElevationIntensity - 1.0) > 0.02
            || abs(clampedBorderStrength - 1.0) > 0.02
            || (customAccentHex?.isEmpty == false)
            || fontDesignOverride != .templateDefault
    }

    mutating func resetVisualOverrides() {
        textureOverride = nil
        textureIntensity = 1.0
        cornerRadiusScale = 1.0
        elevationIntensity = 1.0
        borderStrength = 1.0
        customAccentHex = nil
        fontDesignOverride = .templateDefault
    }

    mutating func applyRecipe(_ recipe: UIStudioRecipe) {
        switch recipe {
        case .templateDefault:
            resetVisualOverrides()
        case .tactilePaper:
            textureOverride = .paperTooth
            textureIntensity = 1.35
            cornerRadiusScale = 0.85
            elevationIntensity = 0.65
            borderStrength = 1.15
        case .sculpted3D:
            textureOverride = .matteClay
            textureIntensity = 1.10
            cornerRadiusScale = 1.20
            elevationIntensity = 1.40
            borderStrength = 1.10
        case .minimalFlat:
            textureOverride = MaterialTextureKind.none
            textureIntensity = 0.0
            cornerRadiusScale = 0.90
            elevationIntensity = 0.0
            borderStrength = 0.75
        }
    }
}

/// Optional UI theme snapshot persisted inside encrypted `.meinebackup` files.
struct ThemeBackupSnapshot: Codable, Equatable, Sendable {
    var uiTemplateRaw: String
    var metallicFinishRaw: String
    var homeBackdropModeRaw: String
    var glassOpacity: Double
    var glassFrostRaw: String
    var glassTintHex: String?
    var uiStudio: UIStudioConfig
}

enum LyricTextAlignment: String, Codable, CaseIterable, Identifiable, Sendable {
    case leading
    case center
    case trailing

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .leading: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .trailing: return "text.alignright"
        }
    }

    var title: String {
        switch self {
        case .leading: return "Trái"
        case .center: return "Giữa"
        case .trailing: return "Phải"
        }
    }
}

struct LyricTrackOption: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var label: String
    var formatRaw: String
    var url: String?
    var inlineText: String?
    var isEmbedded: Bool
    var providerName: String?
    var isWordSynced: Bool
    var hasTranslation: Bool
    var previewLine: String?
    var matchScore: Double?
    var durationDiff: Double?

    init(
        id: String,
        label: String,
        formatRaw: String,
        url: String? = nil,
        inlineText: String? = nil,
        isEmbedded: Bool = false,
        providerName: String? = nil,
        isWordSynced: Bool = false,
        hasTranslation: Bool = false,
        previewLine: String? = nil,
        matchScore: Double? = nil,
        durationDiff: Double? = nil
    ) {
        self.id = id
        self.label = label
        self.formatRaw = formatRaw
        self.url = url
        self.inlineText = inlineText
        self.isEmbedded = isEmbedded
        self.providerName = providerName
        self.isWordSynced = isWordSynced
        self.hasTranslation = hasTranslation
        self.previewLine = previewLine
        self.matchScore = matchScore
        self.durationDiff = durationDiff
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, formatRaw, url, inlineText, isEmbedded
        case providerName, isWordSynced, hasTranslation, previewLine, matchScore, durationDiff
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.label = try c.decode(String.self, forKey: .label)
        self.formatRaw = try c.decode(String.self, forKey: .formatRaw)
        self.url = try c.decodeIfPresent(String.self, forKey: .url)
        self.inlineText = try c.decodeIfPresent(String.self, forKey: .inlineText)
        self.isEmbedded = try c.decodeIfPresent(Bool.self, forKey: .isEmbedded) ?? false
        self.providerName = try c.decodeIfPresent(String.self, forKey: .providerName)
        self.isWordSynced = try c.decodeIfPresent(Bool.self, forKey: .isWordSynced) ?? false
        self.hasTranslation = try c.decodeIfPresent(Bool.self, forKey: .hasTranslation) ?? false
        self.previewLine = try c.decodeIfPresent(String.self, forKey: .previewLine)
        self.matchScore = try c.decodeIfPresent(Double.self, forKey: .matchScore)
        self.durationDiff = try c.decodeIfPresent(Double.self, forKey: .durationDiff)
    }
}

/// Preserves exact per-track `SourceID` across multi-source playlists so Recents, Vault, and Add-to-Playlist never orphan tracks.
struct AudioQueueEntry: Identifiable, Equatable, Sendable {
    var sourceID: SourceID
    var item: CatalogItem

    var id: String { "\(sourceID.rawValue)::\(item.id)" }
}

struct CatalogItem: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var subtitle: String
    var kind: MediaKind
    var symbol: String
    var streamURL: String?
    var coverURL: String?
    var backdropURL: String?
    var synopsis: String?
    var year: String?
    var status: String?
    var director: String?
    var author: String?
    var cast: [String]
    var genres: [String]
    var rating: Double?
    var badge: String?
    var tags: [String]
    var mirrors: [String]
    var localArchivePath: String?
    var chapters: [TextChapter]
    var pageURLs: [String]
    var lyrics: String?
    var lyricsURL: String?
    var lyricOptions: [LyricTrackOption]
    var subtitles: String?
    var subtitleURL: String?
    var duration: Double?
    var artist: String?
    var album: String?
    var seriesID: String?
    var seriesTitle: String?
    var edition: String?
    var season: Int?
    var episode: Int?
    var episodeTotal: Int?
    var detailURL: String?
    var workDetailURL: String?
    var httpHeaders: [String: String]?
    var introStart: Double?
    var introEnd: Double?
    var outroStart: Double?
    var outroEnd: Double?

    init(
        id: String,
        title: String,
        subtitle: String,
        kind: MediaKind,
        symbol: String,
        streamURL: String? = nil,
        coverURL: String? = nil,
        backdropURL: String? = nil,
        synopsis: String? = nil,
        year: String? = nil,
        status: String? = nil,
        director: String? = nil,
        author: String? = nil,
        cast: [String] = [],
        genres: [String] = [],
        rating: Double? = nil,
        badge: String? = nil,
        tags: [String] = [],
        mirrors: [String] = [],
        localArchivePath: String? = nil,
        chapters: [TextChapter] = [],
        pageURLs: [String] = [],
        lyrics: String? = nil,
        lyricsURL: String? = nil,
        lyricOptions: [LyricTrackOption] = [],
        subtitles: String? = nil,
        subtitleURL: String? = nil,
        duration: Double? = nil,
        artist: String? = nil,
        album: String? = nil,
        seriesID: String? = nil,
        seriesTitle: String? = nil,
        edition: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        episodeTotal: Int? = nil,
        detailURL: String? = nil,
        workDetailURL: String? = nil,
        httpHeaders: [String: String]? = nil,
        introStart: Double? = nil,
        introEnd: Double? = nil,
        outroStart: Double? = nil,
        outroEnd: Double? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.symbol = symbol
        self.streamURL = streamURL
        self.coverURL = coverURL
        self.backdropURL = backdropURL
        self.synopsis = synopsis
        self.year = year
        self.status = status
        self.director = director
        self.author = author
        self.cast = cast
        self.genres = genres
        self.rating = rating
        self.badge = badge
        self.tags = tags
        self.mirrors = mirrors
        self.localArchivePath = localArchivePath
        self.chapters = chapters
        self.pageURLs = pageURLs
        self.lyrics = lyrics
        self.lyricsURL = lyricsURL
        self.lyricOptions = lyricOptions
        self.subtitles = subtitles
        self.subtitleURL = subtitleURL
        self.duration = duration
        self.artist = artist
        self.album = album
        self.seriesID = seriesID
        self.seriesTitle = seriesTitle
        self.edition = edition
        self.season = season
        self.episode = episode
        self.episodeTotal = episodeTotal
        self.detailURL = detailURL
        self.workDetailURL = workDetailURL
        self.httpHeaders = (httpHeaders?.isEmpty == false) ? httpHeaders : nil
        self.introStart = introStart
        self.introEnd = introEnd
        self.outroStart = outroStart
        self.outroEnd = outroEnd
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, name, subtitle, description, kind, type, symbol
        case streamURL, url, coverURL, poster, image, backdropURL, backdrop, fanart
        case synopsis, overview, summary, year, releaseYear, status, director, author
        case cast, actors, genres, rating, badge, tags, mirrors
        case localArchivePath, chapters, pageURLs, lyrics, lyricsURL, lyricOptions, subtitles, subtitleURL
        case duration, artist, album, seriesID, seriesTitle, edition, season, episode, episodeTotal, detailURL, workDetailURL
        case httpHeaders, introStart, introEnd, outroStart, outroEnd
    }

    private static let fallbackSlugRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"[^a-z0-9]+"#)

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        func decodeFlexibleString(_ keys: [CodingKeys]) -> String? {
            for k in keys {
                guard c.contains(k) else { continue }
                if let s = try? c.decodeIfPresent(String.self, forKey: k), !s.isEmpty { return s }
                if let i = try? c.decodeIfPresent(Int.self, forKey: k) { return String(i) }
                if let d = try? c.decodeIfPresent(Double.self, forKey: k) { return String(d) }
            }
            return nil
        }

        func decodeFlexibleDouble(_ key: CodingKeys) -> Double? {
            guard c.contains(key) else { return nil }
            if let d = try? c.decodeIfPresent(Double.self, forKey: key) { return d }
            if let i = try? c.decodeIfPresent(Int.self, forKey: key) { return Double(i) }
            if let s = try? c.decodeIfPresent(String.self, forKey: key) { return Double(s.trimmingCharacters(in: .whitespaces)) }
            return nil
        }

        func decodeFlexibleInt(_ key: CodingKeys) -> Int? {
            guard c.contains(key) else { return nil }
            if let i = try? c.decodeIfPresent(Int.self, forKey: key) { return i }
            if let d = try? c.decodeIfPresent(Double.self, forKey: key) { return Int(d) }
            if let s = try? c.decodeIfPresent(String.self, forKey: key) { return Int(s.trimmingCharacters(in: .whitespaces)) }
            return nil
        }

        func decodeStringList(_ keys: [CodingKeys]) -> [String] {
            for k in keys {
                guard c.contains(k) else { continue }
                if let arr = try? c.decodeIfPresent([String].self, forKey: k), !arr.isEmpty {
                    return arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                }
                if let csv = try? c.decodeIfPresent(String.self, forKey: k), !csv.isEmpty {
                    return csv.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                }
            }
            return []
        }

        let decodedTitle = decodeFlexibleString([.title, .name]) ?? ""
        guard !decodedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.keyNotFound(
                CodingKeys.title,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Thiếu trường 'title' (tên mục) trong danh mục.")
            )
        }
        title = decodedTitle
        let rawID = decodeFlexibleString([.id])
        subtitle = decodeFlexibleString([.subtitle, .description]) ?? ""
        streamURL = decodeFlexibleString([.streamURL, .url])
        coverURL = decodeFlexibleString([.coverURL, .poster, .image])
        backdropURL = decodeFlexibleString([.backdropURL, .backdrop, .fanart])
        synopsis = decodeFlexibleString([.synopsis, .overview, .summary])
        year = decodeFlexibleString([.year, .releaseYear])
        status = decodeFlexibleString([.status])
        director = decodeFlexibleString([.director])
        author = decodeFlexibleString([.author])
        cast = decodeStringList([.cast, .actors])
        genres = decodeStringList([.genres])
        rating = decodeFlexibleDouble(.rating)
        badge = decodeFlexibleString([.badge])
        tags = c.contains(.tags) ? ((try? c.decodeIfPresent([String].self, forKey: .tags)) ?? []) : []
        mirrors = c.contains(.mirrors) ? ((try? c.decodeIfPresent([String].self, forKey: .mirrors)) ?? []) : []
        localArchivePath = c.contains(.localArchivePath) ? (try? c.decodeIfPresent(String.self, forKey: .localArchivePath)) : nil
        chapters = c.contains(.chapters) ? ((try? c.decodeIfPresent([TextChapter].self, forKey: .chapters)) ?? []) : []
        pageURLs = c.contains(.pageURLs) ? ((try? c.decodeIfPresent([String].self, forKey: .pageURLs)) ?? []) : []
        lyrics = c.contains(.lyrics) ? (try? c.decodeIfPresent(String.self, forKey: .lyrics)) : nil
        lyricsURL = c.contains(.lyricsURL) ? (try? c.decodeIfPresent(String.self, forKey: .lyricsURL)) : nil
        lyricOptions = c.contains(.lyricOptions) ? ((try? c.decodeIfPresent([LyricTrackOption].self, forKey: .lyricOptions)) ?? []) : []
        subtitles = c.contains(.subtitles) ? (try? c.decodeIfPresent(String.self, forKey: .subtitles)) : nil
        subtitleURL = c.contains(.subtitleURL) ? (try? c.decodeIfPresent(String.self, forKey: .subtitleURL)) : nil
        duration = decodeFlexibleDouble(.duration)
        artist = c.contains(.artist) ? (try? c.decodeIfPresent(String.self, forKey: .artist)) : nil
        album = c.contains(.album) ? (try? c.decodeIfPresent(String.self, forKey: .album)) : nil
        seriesID = decodeFlexibleString([.seriesID])
        seriesTitle = decodeFlexibleString([.seriesTitle])
        edition = decodeFlexibleString([.edition])
        season = decodeFlexibleInt(.season)
        episode = decodeFlexibleInt(.episode)
        episodeTotal = decodeFlexibleInt(.episodeTotal)
        detailURL = decodeFlexibleString([.detailURL])
        workDetailURL = decodeFlexibleString([.workDetailURL])
        let decodedHeaders = c.contains(.httpHeaders) ? (try? c.decodeIfPresent([String: String].self, forKey: .httpHeaders)) : nil
        httpHeaders = (decodedHeaders?.isEmpty == false) ? decodedHeaders : nil
        introStart = decodeFlexibleDouble(.introStart)
        introEnd = decodeFlexibleDouble(.introEnd)
        outroStart = decodeFlexibleDouble(.outroStart)
        outroEnd = decodeFlexibleDouble(.outroEnd)

        if c.contains(.kind), let explicitKind = try? c.decodeIfPresent(MediaKind.self, forKey: .kind) {
            kind = explicitKind
        } else if let rawType = decodeFlexibleString([.type]), let parsed = MediaKind.parseFlexible(rawType) {
            kind = parsed
        } else if !chapters.isEmpty {
            kind = .novel
        } else if !pageURLs.isEmpty {
            kind = .manga
        } else if lyrics != nil || lyricsURL != nil || !lyricOptions.isEmpty || artist != nil {
            kind = .music
        } else {
            kind = .cinema
        }
        symbol = decodeFlexibleString([.symbol]) ?? kind.symbol
        if let rawID, !rawID.isEmpty {
            id = rawID
        } else {
            let lower = decodedTitle.lowercased()
            let slug: String
            if let rx = Self.fallbackSlugRegex {
                slug = rx.stringByReplacingMatches(in: lower, range: NSRange(location: 0, length: (lower as NSString).length), withTemplate: "-")
            } else {
                slug = lower
            }
            var h: UInt64 = 14695981039346656037
            for b in (decodedTitle + "|" + (streamURL ?? "")).utf8 {
                h ^= UInt64(b)
                h = h &* 1099511628211
            }
            id = "item-\(slug.prefix(24))-\(String(format: "%08llx", h & 0xFFFF_FFFF))"
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(subtitle, forKey: .subtitle)
        try c.encode(kind, forKey: .kind)
        try c.encode(symbol, forKey: .symbol)
        try c.encodeIfPresent(streamURL, forKey: .streamURL)
        try c.encodeIfPresent(coverURL, forKey: .coverURL)
        try c.encodeIfPresent(backdropURL, forKey: .backdropURL)
        try c.encodeIfPresent(synopsis, forKey: .synopsis)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encodeIfPresent(status, forKey: .status)
        try c.encodeIfPresent(director, forKey: .director)
        try c.encodeIfPresent(author, forKey: .author)
        if !cast.isEmpty { try c.encode(cast, forKey: .cast) }
        if !genres.isEmpty { try c.encode(genres, forKey: .genres) }
        try c.encodeIfPresent(rating, forKey: .rating)
        try c.encodeIfPresent(badge, forKey: .badge)
        try c.encode(tags, forKey: .tags)
        try c.encode(mirrors, forKey: .mirrors)
        try c.encodeIfPresent(localArchivePath, forKey: .localArchivePath)
        try c.encode(chapters, forKey: .chapters)
        try c.encode(pageURLs, forKey: .pageURLs)
        try c.encodeIfPresent(lyrics, forKey: .lyrics)
        try c.encodeIfPresent(lyricsURL, forKey: .lyricsURL)
        try c.encode(lyricOptions, forKey: .lyricOptions)
        try c.encodeIfPresent(subtitles, forKey: .subtitles)
        try c.encodeIfPresent(subtitleURL, forKey: .subtitleURL)
        try c.encodeIfPresent(duration, forKey: .duration)
        try c.encodeIfPresent(artist, forKey: .artist)
        try c.encodeIfPresent(album, forKey: .album)
        try c.encodeIfPresent(seriesID, forKey: .seriesID)
        try c.encodeIfPresent(seriesTitle, forKey: .seriesTitle)
        try c.encodeIfPresent(edition, forKey: .edition)
        try c.encodeIfPresent(season, forKey: .season)
        try c.encodeIfPresent(episode, forKey: .episode)
        try c.encodeIfPresent(episodeTotal, forKey: .episodeTotal)
        try c.encodeIfPresent(detailURL, forKey: .detailURL)
        try c.encodeIfPresent(workDetailURL, forKey: .workDetailURL)
        if let httpHeaders, !httpHeaders.isEmpty {
            try c.encode(httpHeaders, forKey: .httpHeaders)
        }
        try c.encodeIfPresent(introStart, forKey: .introStart)
        try c.encodeIfPresent(introEnd, forKey: .introEnd)
        try c.encodeIfPresent(outroStart, forKey: .outroStart)
        try c.encodeIfPresent(outroEnd, forKey: .outroEnd)
    }

    var isLiveChannel: Bool {
        let b = (badge ?? "").uppercased()
        if b == "LIVE" || b == "IPTV" || b == "TV" || b == "RADIO" { return true }
        if tags.contains(where: { ["live", "iptv", "radio", "livestream"].contains($0.lowercased()) }) { return true }
        let s = (streamURL ?? "").lowercased()
        return s.hasPrefix("rtmp://") || s.hasPrefix("rtsp://")
    }
}

enum RepeatMode: String, Codable, Sendable, Hashable, CaseIterable {
    case off, one, all
}

enum AudioExperienceKind: String, Codable, Sendable, Hashable, CaseIterable {
    case music
    case audiobook
    case podcast
    case liveRadio

    var isSpokenWordExperience: Bool { self != .music }
    var isSpokenWord: Bool { self != .music }

    var categoryPillTitle: String {
        switch self {
        case .music: return "ÂM NHẠC"
        case .audiobook: return "TRUYỆN AUDIO · SÁCH NÓI"
        case .podcast: return "PODCAST"
        case .liveRadio: return "RADIO TRỰC TIẾP"
        }
    }

    var badgeTitle: String { categoryPillTitle }
}

enum AudioExperienceOverride: String, Codable, Sendable, Hashable, CaseIterable {
    case auto
    case spokenWord
    case music

    var displayTitle: String {
        switch self {
        case .auto: return "Tự động nhận diện"
        case .spokenWord: return "Giao diện Audio / Sách nói"
        case .music: return "Giao diện Nhạc & Lyrics"
        }
    }
}

enum ProgressPayload: Equatable, Codable, Sendable {
    case cinema(current: CompatDuration, duration: CompatDuration, completed: Bool)
    case music(seconds: Double, trackID: String, repeatMode: RepeatMode, shuffle: Bool, duration: Double? = nil)
    case mangaPaged(page: Int, total: Int)
    case mangaWebtoon(yOffset: Double)
    case novel(chapterID: String, paragraphIndex: Int, workPercent: Double)
}

struct ProgressSnapshot: Equatable, Codable, Sendable {
    var ref: MediaRef
    var updatedAt: Date
    var payload: ProgressPayload
    var upstreamID: String? = nil

    var completionFraction: Double? {
        switch payload {
        case .cinema(let current, let duration, let completed):
            if completed { return 1.0 }
            let c = Double(current.components.seconds) + Double(current.components.attoseconds) / 1e18
            let d = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
            guard d > 0 else { return nil }
            return min(1, max(0, c / d))
        case .mangaPaged(let page, let total):
            guard total > 0 else { return nil }
            return min(1, max(0, Double(page + 1) / Double(total)))
        case .novel(_, _, let workPercent):
            return min(1, max(0, workPercent))
        case .music(let seconds, _, _, _, let dur):
            guard let d = dur, d > 0 else { return nil }
            return min(1, max(0, seconds / d))
        case .mangaWebtoon:
            return nil
        }
    }
}

struct GlossaryEntry: Codable, Hashable, Sendable, Identifiable {
    var id: String { "\(original)|\(translated)|\(pronoun)" }
    var original: String
    var translated: String
    var pronoun: String

    init(original: String, translated: String, pronoun: String = "") {
        self.original = original
        self.translated = translated
        self.pronoun = pronoun
    }
}

struct StoryAIContext: Codable, Hashable, Sendable {
    var storyID: String
    var glossary: [String: String]
    var glossaryEntries: [GlossaryEntry]
    var genrePrompt: String
    var pronounRules: String
    var storySynopsis: String
    var customPrompt: String
    var negative: [String]

    init(
        storyID: String,
        glossary: [String: String] = [:],
        glossaryEntries: [GlossaryEntry] = [],
        genrePrompt: String = "",
        pronounRules: String = "",
        storySynopsis: String = "",
        customPrompt: String = "",
        negative: [String] = []
    ) {
        self.storyID = storyID
        self.glossary = glossary
        self.glossaryEntries = glossaryEntries
        self.genrePrompt = genrePrompt
        self.pronounRules = pronounRules
        self.storySynopsis = storySynopsis
        self.customPrompt = customPrompt
        self.negative = negative
    }

    private enum CodingKeys: String, CodingKey {
        case storyID, glossary, glossaryEntries, genrePrompt, pronounRules, storySynopsis, customPrompt, negative
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        storyID = try c.decode(String.self, forKey: .storyID)
        glossary = try c.decodeIfPresent([String: String].self, forKey: .glossary) ?? [:]
        glossaryEntries = try c.decodeIfPresent([GlossaryEntry].self, forKey: .glossaryEntries) ?? []
        genrePrompt = try c.decodeIfPresent(String.self, forKey: .genrePrompt) ?? ""
        pronounRules = try c.decodeIfPresent(String.self, forKey: .pronounRules) ?? ""
        storySynopsis = try c.decodeIfPresent(String.self, forKey: .storySynopsis) ?? ""
        customPrompt = try c.decodeIfPresent(String.self, forKey: .customPrompt) ?? ""
        negative = try c.decodeIfPresent([String].self, forKey: .negative) ?? []
    }

    var allGlossaryEntries: [GlossaryEntry] {
        var result = glossaryEntries
        let existingKeys = Set(result.map(\.original))
        for (k, v) in glossary where !existingKeys.contains(k) {
            result.append(GlossaryEntry(original: k, translated: v, pronoun: ""))
        }
        return result.sorted { $0.original < $1.original }
    }

    static func empty(storyID: String) -> StoryAIContext {
        StoryAIContext(storyID: storyID)
    }
}

/// Per-series custom Intro/Outro cut markers that automatically apply to every episode of the same show.
struct SeriesSkipMarkers: Codable, Hashable, Sendable {
    var seriesKey: String
    var introStart: Double?
    var introEnd: Double?
    /// Seconds remaining before episode end when Outro begins (handles varying episode runtimes accurately!).
    var outroOffsetFromEnd: Double?
    /// Optional fixed absolute Outro timestamp used only when episode duration is unknown at entry time.
    var outroStart: Double?
    /// Optional Outro ending timestamp so episodes with post-credits scenes seek to `outroEnd` instead of jumping away.
    var outroEnd: Double?
    var autoSkipIntro: Bool
    var autoNextOnOutro: Bool

    init(
        seriesKey: String,
        introStart: Double? = nil,
        introEnd: Double? = nil,
        outroOffsetFromEnd: Double? = nil,
        outroStart: Double? = nil,
        outroEnd: Double? = nil,
        autoSkipIntro: Bool = true,
        autoNextOnOutro: Bool = true
    ) {
        self.seriesKey = seriesKey
        self.introStart = introStart
        self.introEnd = introEnd
        self.outroOffsetFromEnd = outroOffsetFromEnd
        self.outroStart = outroStart
        self.outroEnd = outroEnd
        self.autoSkipIntro = autoSkipIntro
        self.autoNextOnOutro = autoNextOnOutro
    }

    var hasIntroRange: Bool {
        guard let end = introEnd, end > 1 else { return false }
        let start = max(0, introStart ?? 0)
        return end > start + 1
    }

    var hasOutroMarker: Bool {
        if let offset = outroOffsetFromEnd, offset >= 5 { return true }
        if let fixed = outroStart, fixed > 0 { return true }
        return false
    }
}

/// Real-time cinema audio soundstage presets applied cleanly to video playback (AVPlayer 8ch Spatial DSP & VLCKit 10-band EQ).
enum CinemaAudioMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case dolbyAtmos
    case dolbyCinema
    case wideSpatial
    case cinemaSurround
    case dialogueBoost
    case actionBass
    case nightMode

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = (try? c.decode(String.self)) ?? ""
        self = CinemaAudioMode(rawValue: raw) ?? .standard
    }

    var title: String {
        switch self {
        case .standard: return "Tiêu chuẩn"
        case .dolbyAtmos: return "Dolby Atmos"
        case .dolbyCinema: return "Dolby Cinema"
        case .wideSpatial: return "Không gian rộng"
        case .cinemaSurround: return "Rạp phim"
        case .dialogueBoost: return "Rõ thoại"
        case .actionBass: return "Hành động"
        case .nightMode: return "Ban đêm"
        }
    }

    var badge: String? {
        switch self {
        case .dolbyAtmos: return "ATMOS 3D"
        case .dolbyCinema: return "DOLBY"
        case .wideSpatial: return "SPATIAL"
        default: return nil
        }
    }

    var symbol: String {
        switch self {
        case .standard: return "speaker.wave.2"
        case .dolbyAtmos: return "dot.radiowaves.left.and.right"
        case .dolbyCinema: return "hifispeaker.2.fill"
        case .wideSpatial: return "globe.asia.australia.fill"
        case .cinemaSurround: return "theatermasks.fill"
        case .dialogueBoost: return "waveform.badge.mic"
        case .actionBass: return "flame.fill"
        case .nightMode: return "moon.stars.fill"
        }
    }

    var detail: String {
        switch self {
        case .standard: return "Âm thanh nguyên bản cân bằng theo bản phối gốc của phim."
        case .dolbyAtmos: return "Mô phỏng không gian 3D Dolby Atmos: mở rộng âm trường M/S + tầng chiều cao thoáng rộng, giữ thoại rõ nét ở tâm."
        case .dolbyCinema: return "Đường cong chuẩn rạp Dolby Cinema: bass sâu ấm, thoại đầy đặn và dải cao mượt chuẩn phòng chiếu."
        case .wideSpatial: return "Không gian vòm cực rộng đa phản xạ sớm (Early Reflections) cho cảm giác sân khấu 3D bao quanh tai."
        case .cinemaSurround: return "Âm trường rạp ấm sâu: tăng trầm 90 Hz, mở rộng kênh vòm nhẹ và độ thoáng dải cao."
        case .dialogueBoost: return "Đẩy rõ dải giọng nói 1–4 kHz, giảm ù nền để nghe rõ từng lời nhân vật."
        case .actionBass: return "Tăng lực dải siêu trầm IMAX cho cảnh hành động, cháy nổ giàu uy lực."
        case .nightMode: return "Nén đỉnh tiếng nổ lớn (DRC) và nâng thoại nhỏ để xem ban đêm êm tai."
        }
    }

    var prefersMultichannelSpatial: Bool {
        switch self {
        case .dolbyAtmos, .dolbyCinema, .wideSpatial, .cinemaSurround:
            return true
        case .standard, .dialogueBoost, .actionBass, .nightMode:
            return false
        }
    }

    /// 10-band EQ curve (60, 170, 310, 600, 1k, 3k, 6k, 12k, 14k, 16k Hz) for VLCKit/FFmpeg fallback playback.
    var vlcTenBandEQ: [Float] {
        switch self {
        case .standard:       return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .dolbyAtmos:     return [4.2, 2.8, 0.8, -0.5, 1.2, 2.4, 2.6, 3.8, 4.0, 3.2]
        case .dolbyCinema:    return [3.8, 3.0, 1.5, 0.5, 1.4, 2.0, 1.8, 2.4, 2.0, 1.5]
        case .wideSpatial:    return [2.2, 1.2, 0.0, -0.6, 0.8, 1.8, 2.8, 3.6, 4.2, 3.5]
        case .cinemaSurround: return [3.5, 2.5, 1.0, 0.0, 0.8, 1.4, 1.8, 2.8, 2.5, 2.0]
        case .dialogueBoost:  return [-4.0, -2.5, -0.5, 1.5, 3.8, 5.2, 3.5, 1.5, 0.5, 0.0]
        case .actionBass:     return [6.0, 4.8, 2.2, 0.0, 0.5, 1.5, 1.8, 2.2, 1.5, 1.0]
        case .nightMode:      return [-5.0, -3.5, -1.0, 1.5, 3.2, 4.0, 2.2, -1.0, -2.0, -2.5]
        }
    }
}

/// Customizable color grading preset that can be created, saved, and attached globally or per-movie/series.
struct CinemaColorPreset: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String
    var symbol: String
    var isBuiltIn: Bool
    var brightness: Double     // -0.35 ... +0.35 (neutral: 0.0)
    var contrast: Double       //  0.55 ...  1.65 (neutral: 1.0)
    var saturation: Double     //  0.00 ...  2.00 (neutral: 1.0)
    var warmth: Double         // -1.00 ... +1.00 (cool blue ↔ golden warm, neutral: 0.0)
    var hueShift: Double       // -45.0 ... +45.0 degrees (neutral: 0.0)
    var vignette: Double       //  0.00 ...  0.65 (neutral: 0.0)
    var tintHex: String?       // optional artistic color cast hex (e.g. "#FF9E44")
    var tintStrength: Double   //  0.00 ...  0.35 (neutral: 0.0)
    var gamma: Double          //  0.40 ...  2.20 (neutral: 1.0)
    var exposure: Double       // -1.00 ... +1.00 (neutral: 0.0)
    var sharpen: Double        //  0.00 ...  1.00 (neutral: 0.0)

    init(
        id: String = "custom.\(UUID().uuidString)",
        name: String,
        symbol: String = "slider.horizontal.3",
        isBuiltIn: Bool = false,
        brightness: Double = 0.0,
        contrast: Double = 1.0,
        saturation: Double = 1.0,
        warmth: Double = 0.0,
        hueShift: Double = 0.0,
        vignette: Double = 0.0,
        tintHex: String? = nil,
        tintStrength: Double = 0.0,
        gamma: Double = 1.0,
        exposure: Double = 0.0,
        sharpen: Double = 0.0
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.isBuiltIn = isBuiltIn
        self.brightness = min(max(brightness, -0.35), 0.35)
        self.contrast = min(max(contrast, 0.55), 1.65)
        self.saturation = min(max(saturation, 0.0), 2.0)
        self.warmth = min(max(warmth, -1.0), 1.0)
        self.hueShift = min(max(hueShift, -45.0), 45.0)
        self.vignette = min(max(vignette, 0.0), 0.65)
        self.tintHex = tintHex
        self.tintStrength = min(max(tintStrength, 0.0), 0.35)
        self.gamma = min(max(gamma, 0.40), 2.20)
        self.exposure = min(max(exposure, -1.0), 1.0)
        self.sharpen = min(max(sharpen, 0.0), 1.0)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, symbol, isBuiltIn, brightness, contrast, saturation, warmth, hueShift, vignette, tintHex, tintStrength, gamma, exposure, sharpen
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? "slider.horizontal.3"
        isBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
        brightness = min(max(try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 0.0, -0.35), 0.35)
        contrast = min(max(try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 1.0, 0.55), 1.65)
        saturation = min(max(try c.decodeIfPresent(Double.self, forKey: .saturation) ?? 1.0, 0.0), 2.0)
        warmth = min(max(try c.decodeIfPresent(Double.self, forKey: .warmth) ?? 0.0, -1.0), 1.0)
        hueShift = min(max(try c.decodeIfPresent(Double.self, forKey: .hueShift) ?? 0.0, -45.0), 45.0)
        vignette = min(max(try c.decodeIfPresent(Double.self, forKey: .vignette) ?? 0.0, 0.0), 0.65)
        tintHex = try c.decodeIfPresent(String.self, forKey: .tintHex)
        tintStrength = min(max(try c.decodeIfPresent(Double.self, forKey: .tintStrength) ?? 0.0, 0.0), 0.35)
        gamma = min(max(try c.decodeIfPresent(Double.self, forKey: .gamma) ?? 1.0, 0.40), 2.20)
        exposure = min(max(try c.decodeIfPresent(Double.self, forKey: .exposure) ?? 0.0, -1.0), 1.0)
        sharpen = min(max(try c.decodeIfPresent(Double.self, forKey: .sharpen) ?? 0.0, 0.0), 1.0)
    }

    var isNeutral: Bool {
        abs(brightness) < 0.005
            && abs(contrast - 1.0) < 0.005
            && abs(saturation - 1.0) < 0.005
            && abs(warmth) < 0.01
            && abs(hueShift) < 0.2
            && vignette < 0.01
            && (tintHex == nil || tintStrength < 0.005)
            && abs(gamma - 1.0) < 0.01
            && abs(exposure) < 0.01
            && sharpen < 0.01
    }

    var previewHexes: [String] {
        if let hex = tintHex, tintStrength > 0.02 {
            return [hex, warmth >= 0 ? "#F59E0B" : "#38BDF8"]
        }
        if saturation < 0.15 { return ["#E2E8F0", "#334155"] }
        if warmth > 0.2 { return ["#F59E0B", "#EA580C"] }
        if warmth < -0.2 { return ["#38BDF8", "#1E3A8A"] }
        if saturation > 1.2 { return ["#EC4899", "#6366F1"] }
        return ["#94A3B8", "#475569"]
    }

    static let originalID = "builtin.original"

    static let builtInPresets: [CinemaColorPreset] = [
        CinemaColorPreset(
            id: originalID,
            name: "Gốc",
            symbol: "circle.lefthalf.filled",
            isBuiltIn: true
        ),
        CinemaColorPreset(
            id: "builtin.kodak",
            name: "Phim nhựa Kodak",
            symbol: "film.fill",
            isBuiltIn: true,
            brightness: 0.02,
            contrast: 1.14,
            saturation: 1.12,
            warmth: 0.36,
            hueShift: 2,
            vignette: 0.22,
            tintHex: "#F59E0B",
            tintStrength: 0.09
        ),
        CinemaColorPreset(
            id: "builtin.hdrVivid",
            name: "HDR Sống động",
            symbol: "sun.max.fill",
            isBuiltIn: true,
            brightness: 0.03,
            contrast: 1.22,
            saturation: 1.28,
            warmth: 0.06,
            vignette: 0.08
        ),
        CinemaColorPreset(
            id: "builtin.anime",
            name: "Anime Rực rỡ",
            symbol: "sparkles",
            isBuiltIn: true,
            brightness: 0.03,
            contrast: 1.12,
            saturation: 1.36,
            warmth: -0.06,
            tintHex: "#60A5FA",
            tintStrength: 0.05
        ),
        CinemaColorPreset(
            id: "builtin.cyberpunk",
            name: "Cyberpunk Neon",
            symbol: "bolt.fill",
            isBuiltIn: true,
            brightness: -0.02,
            contrast: 1.26,
            saturation: 1.34,
            warmth: -0.32,
            hueShift: -8,
            vignette: 0.28,
            tintHex: "#A855F7",
            tintStrength: 0.14
        ),
        CinemaColorPreset(
            id: "builtin.nordic",
            name: "Tuyết lạnh Nordic",
            symbol: "snowflake",
            isBuiltIn: true,
            brightness: 0.01,
            contrast: 1.12,
            saturation: 0.88,
            warmth: -0.48,
            vignette: 0.18,
            tintHex: "#38BDF8",
            tintStrength: 0.11
        ),
        CinemaColorPreset(
            id: "builtin.sunset",
            name: "Hoàng hôn Ánh kim",
            symbol: "sunset.fill",
            isBuiltIn: true,
            brightness: 0.02,
            contrast: 1.10,
            saturation: 1.18,
            warmth: 0.55,
            vignette: 0.16,
            tintHex: "#FB923C",
            tintStrength: 0.12
        ),
        CinemaColorPreset(
            id: "builtin.noir",
            name: "Cổ điển Noir",
            symbol: "camera.filters",
            isBuiltIn: true,
            brightness: -0.02,
            contrast: 1.34,
            saturation: 0.0,
            warmth: 0.0,
            vignette: 0.40
        )
    ]
}

struct PhoneticRule: Codable, Hashable, Sendable, Identifiable {
    var id: String { "\(source)->\(replacement)" }
    var source: String
    var replacement: String
}

enum MangaFontRole: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case dialogue
    case shout
    case thought
    case narration
    case horror
    case cute
    case system
    case sfx

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dialogue: return "Thoại thường"
        case .shout: return "Hét · Hành động"
        case .thought: return "Suy nghĩ · Thì thầm"
        case .narration: return "Dẫn chuyện · Khung vuông"
        case .horror: return "Kinh dị · Đe doạ"
        case .cute: return "Chibi · Dễ thương"
        case .system: return "Hệ thống · Game"
        case .sfx: return "Hiệu ứng (SFX)"
        }
    }

    var symbol: String {
        switch self {
        case .dialogue: return "bubble.left.fill"
        case .shout: return "burst.fill"
        case .thought: return "cloud.fill"
        case .narration: return "text.alignleft"
        case .horror: return "exclamationmark.triangle.fill"
        case .cute: return "heart.fill"
        case .system: return "cpu.fill"
        case .sfx: return "bolt.fill"
        }
    }

    var aiHint: String {
        switch self {
        case .dialogue: return "normal speech bubble"
        case .shout: return "shouting, anger, combat scream"
        case .thought: return "inner thought, whisper, shy/soft speech"
        case .narration: return "square narration box, caption, backstory"
        case .horror: return "creepy, menacing, horror, trembling voice"
        case .cute: return "cute, chibi, playful, sweet comedy"
        case .system: return "RPG status window, game UI, robot/machine"
        case .sfx: return "floating sound effect on artwork"
        }
    }
}

enum MangaBubbleShape: String, Codable, Hashable, Sendable {
    case oval
    case roundedRect
    case rectBox
    case spiky
    case cloud
    case floating
}

enum MangaTextEmphasis: String, Codable, Hashable, Sendable {
    case normal
    case bold
    case italic
    case uppercase
    case boldUppercase
}

enum MangaTextAlign: String, Codable, Hashable, Sendable {
    case center
    case leading
}

enum MangaOutlineStyle: String, Codable, Hashable, Sendable {
    case none
    case subtleHalo
    case comicStroke
    case horrorGlow
}

enum MangaSourceLanguage: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case auto
    case ja
    case ko
    case zh
    case en
    case ru

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Tự động (Nhật/Hàn/Trung/Anh/Nga)"
        case .ja: return "Tiếng Nhật (Manga)"
        case .ko: return "Tiếng Hàn (Manhwa)"
        case .zh: return "Tiếng Trung (Manhua)"
        case .en: return "Tiếng Anh (Comic)"
        case .ru: return "Tiếng Nga (Cyrillic)"
        }
    }

    var shortLabel: String {
        switch self {
        case .auto: return "Tự động"
        case .ja: return "Nhật"
        case .ko: return "Hàn"
        case .zh: return "Trung"
        case .en: return "Anh"
        case .ru: return "Nga"
        }
    }

    var visionLanguages: [String] {
        switch self {
        case .auto: return ["ja-JP", "ko-KR", "zh-Hans", "zh-Hant", "en-US", "ru-RU", "fr-FR", "es-ES", "de-DE", "pt-BR"]
        case .ja: return ["ja-JP", "en-US"]
        case .ko: return ["ko-KR", "en-US"]
        case .zh: return ["zh-Hans", "zh-Hant", "en-US"]
        case .en: return ["en-US", "fr-FR", "es-ES", "de-DE", "pt-BR", "it-IT"]
        case .ru: return ["ru-RU", "en-US"]
        }
    }

    var isCJK: Bool {
        self != .en
    }
}

enum MangaMaskStyle: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case tightTextFit
    case adaptive
    case cleanWhite
    case translucent

    var id: String { rawValue }

    /// Two clean pixel-space redraw modes (legacy cases kept for Codable backward compatibility).
    static let uiChoices: [MangaMaskStyle] = [.tightTextFit, .adaptive]

    var label: String {
        switch self {
        case .tightTextFit: return "Che sát chữ (+1–2px)"
        case .adaptive, .cleanWhite, .translucent: return "Lấp ô thoại"
        }
    }
}

struct MangaTranslationSettings: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var backendRaw: String = "aiGateway"
    var ocrSpeedRaw: String = "accurate"
    var sourceLanguage: MangaSourceLanguage = .auto
    var targetLanguageCode: String = "vi"
    var lookaheadEnabled: Bool = true
    var showSFX: Bool = false
    var maskStyle: MangaMaskStyle = .tightTextFit
    /// Pixel/point margin added around exact OCR text lines in Mode 1 (`.tightTextFit`, 1.0...4.0, default 1.5).
    var maskBorderPaddingPx: Double = 1.5
    var autoSelectRoleFonts: Bool = true
    /// Maps `MangaFontRole.rawValue` -> PostScript font name (bundled or user-imported).
    var roleFontMap: [String: String] = [:]
    /// Persistent memory: maps detected original font signature (`MangaSourceFontSignature.rawValue`) -> chosen Vietnamese PostScript font name.
    var sourceFontMap: [String: String] = [:]
    var singleOverrideFontPSName: String? = nil
    var fontSizeScale: Double = 1.0
    var colabOCRServerURL: String = ""
    var autoStoryContextMemory: Bool = true

    init(
        enabled: Bool = false,
        backendRaw: String = "aiGateway",
        ocrSpeedRaw: String = "accurate",
        sourceLanguage: MangaSourceLanguage = .auto,
        targetLanguageCode: String = "vi",
        lookaheadEnabled: Bool = true,
        showSFX: Bool = false,
        maskStyle: MangaMaskStyle = .tightTextFit,
        maskBorderPaddingPx: Double = 1.5,
        autoSelectRoleFonts: Bool = true,
        roleFontMap: [String: String] = [:],
        sourceFontMap: [String: String] = [:],
        singleOverrideFontPSName: String? = nil,
        fontSizeScale: Double = 1.0,
        colabOCRServerURL: String = "",
        autoStoryContextMemory: Bool = true
    ) {
        self.enabled = enabled
        self.backendRaw = backendRaw
        self.ocrSpeedRaw = ocrSpeedRaw
        self.sourceLanguage = sourceLanguage
        self.targetLanguageCode = targetLanguageCode
        self.lookaheadEnabled = lookaheadEnabled
        self.showSFX = showSFX
        self.maskStyle = maskStyle
        self.maskBorderPaddingPx = min(max(maskBorderPaddingPx, 1.0), 4.0)
        self.autoSelectRoleFonts = autoSelectRoleFonts
        self.roleFontMap = roleFontMap
        self.sourceFontMap = sourceFontMap
        self.singleOverrideFontPSName = singleOverrideFontPSName
        self.fontSizeScale = fontSizeScale
        self.colabOCRServerURL = colabOCRServerURL
        self.autoStoryContextMemory = autoStoryContextMemory
    }

    enum CodingKeys: String, CodingKey {
        case enabled, backendRaw, ocrSpeedRaw, sourceLanguage, targetLanguageCode
        case lookaheadEnabled, showSFX, maskStyle, maskBorderPaddingPx
        case autoSelectRoleFonts, roleFontMap, sourceFontMap, singleOverrideFontPSName, fontSizeScale, colabOCRServerURL
        case autoStoryContextMemory
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        backendRaw = try c.decodeIfPresent(String.self, forKey: .backendRaw) ?? "aiGateway"
        ocrSpeedRaw = try c.decodeIfPresent(String.self, forKey: .ocrSpeedRaw) ?? "accurate"
        sourceLanguage = try c.decodeIfPresent(MangaSourceLanguage.self, forKey: .sourceLanguage) ?? .auto
        targetLanguageCode = try c.decodeIfPresent(String.self, forKey: .targetLanguageCode) ?? "vi"
        lookaheadEnabled = try c.decodeIfPresent(Bool.self, forKey: .lookaheadEnabled) ?? true
        showSFX = try c.decodeIfPresent(Bool.self, forKey: .showSFX) ?? false
        maskStyle = try c.decodeIfPresent(MangaMaskStyle.self, forKey: .maskStyle) ?? .tightTextFit
        maskBorderPaddingPx = min(max(try c.decodeIfPresent(Double.self, forKey: .maskBorderPaddingPx) ?? 1.5, 1.0), 4.0)
        autoSelectRoleFonts = try c.decodeIfPresent(Bool.self, forKey: .autoSelectRoleFonts) ?? true
        roleFontMap = try c.decodeIfPresent([String: String].self, forKey: .roleFontMap) ?? [:]
        sourceFontMap = try c.decodeIfPresent([String: String].self, forKey: .sourceFontMap) ?? [:]
        singleOverrideFontPSName = try c.decodeIfPresent(String.self, forKey: .singleOverrideFontPSName)
        fontSizeScale = try c.decodeIfPresent(Double.self, forKey: .fontSizeScale) ?? 1.0
        colabOCRServerURL = try c.decodeIfPresent(String.self, forKey: .colabOCRServerURL) ?? ""
        autoStoryContextMemory = try c.decodeIfPresent(Bool.self, forKey: .autoStoryContextMemory) ?? true
    }

    func assignedFontPSName(for role: MangaFontRole) -> String? {
        roleFontMap[role.rawValue]
    }

    mutating func setAssignedFontPSName(_ psName: String?, for role: MangaFontRole) {
        if let psName, !psName.isEmpty {
            roleFontMap[role.rawValue] = psName
        } else {
            roleFontMap.removeValue(forKey: role.rawValue)
        }
    }

    func assignedFontPSName(forSourceSignature sig: String) -> String? {
        guard !sig.isEmpty else { return nil }
        return sourceFontMap[sig]
    }

    mutating func setAssignedFontPSName(_ psName: String?, forSourceSignature sig: String) {
        guard !sig.isEmpty else { return }
        if let psName, !psName.isEmpty {
            sourceFontMap[sig] = psName
        } else {
            sourceFontMap.removeValue(forKey: sig)
        }
    }
}

struct CustomFontRecord: Codable, Hashable, Sendable, Identifiable {
    var id: String { postScriptName }
    var displayName: String
    var postScriptName: String
    var fileName: String
    var vietnameseCoverage: Double
    var supportsVietnamese: Bool
    var isBundled: Bool
    var suggestedRole: MangaFontRole?
    var isAllCapsOnly: Bool
    var uppercaseCoverage: Double
    var packTag: String?

    init(
        displayName: String,
        postScriptName: String,
        fileName: String,
        vietnameseCoverage: Double,
        supportsVietnamese: Bool,
        isBundled: Bool = false,
        suggestedRole: MangaFontRole? = nil,
        isAllCapsOnly: Bool = false,
        uppercaseCoverage: Double = 1.0,
        packTag: String? = nil
    ) {
        self.displayName = displayName
        self.postScriptName = postScriptName
        self.fileName = fileName
        self.vietnameseCoverage = vietnameseCoverage
        self.supportsVietnamese = supportsVietnamese
        self.isBundled = isBundled
        self.suggestedRole = suggestedRole
        self.isAllCapsOnly = isAllCapsOnly
        self.uppercaseCoverage = uppercaseCoverage
        self.packTag = packTag
    }

    enum CodingKeys: String, CodingKey {
        case displayName, postScriptName, fileName, vietnameseCoverage, supportsVietnamese
        case isBundled, suggestedRole, isAllCapsOnly, uppercaseCoverage, packTag
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayName = try c.decode(String.self, forKey: .displayName)
        postScriptName = try c.decode(String.self, forKey: .postScriptName)
        fileName = try c.decode(String.self, forKey: .fileName)
        vietnameseCoverage = try c.decodeIfPresent(Double.self, forKey: .vietnameseCoverage) ?? 1.0
        supportsVietnamese = try c.decodeIfPresent(Bool.self, forKey: .supportsVietnamese) ?? true
        isBundled = try c.decodeIfPresent(Bool.self, forKey: .isBundled) ?? false
        suggestedRole = try c.decodeIfPresent(MangaFontRole.self, forKey: .suggestedRole)
        isAllCapsOnly = try c.decodeIfPresent(Bool.self, forKey: .isAllCapsOnly) ?? false
        uppercaseCoverage = try c.decodeIfPresent(Double.self, forKey: .uppercaseCoverage) ?? 1.0
        packTag = try c.decodeIfPresent(String.self, forKey: .packTag)
    }
}

// MARK: - Per-Source Lifecycle, Health & Individual Update Models

enum SourceAutoUpdateInterval: String, Codable, CaseIterable, Identifiable, Sendable {
    case manual
    case onLaunch
    case every6Hours
    case daily

    var id: String { rawValue }

    var label: String {
        switch self {
        case .manual: return "Thủ công"
        case .onLaunch: return "Khi mở app"
        case .every6Hours: return "Mỗi 6 giờ"
        case .daily: return "Hằng ngày"
        }
    }

    var seconds: TimeInterval? {
        switch self {
        case .manual: return nil
        case .onLaunch: return 900
        case .every6Hours: return 6 * 3600
        case .daily: return 24 * 3600
        }
    }
}

enum SourceHealthStatus: Codable, Equatable, Sendable {
    case unknown
    case healthy(latencyMs: Int, itemCount: Int)
    case degraded(message: String)
    case cloudflareBlocked
    case authRequired(httpCode: Int)
    case unreachable(httpCode: Int?, message: String)

    var label: String {
        switch self {
        case .unknown: return "Chưa kiểm tra"
        case .healthy(let ms, let count): return "Hoạt động · \(ms)ms · \(count) mục"
        case .degraded(let msg): return "Cảnh báo · \(msg)"
        case .cloudflareBlocked: return "Chặn Cloudflare · Cần mở WebView"
        case .authRequired(let code): return "Cần xác thực (HTTP \(code))"
        case .unreachable(let code, let msg):
            if let code { return "Lỗi HTTP \(code) · \(msg)" }
            return "Không kết nối được · \(msg)"
        }
    }

    var shortLabel: String {
        switch self {
        case .unknown: return "Chưa kiểm tra"
        case .healthy: return "Hoạt động"
        case .degraded: return "Cảnh báo"
        case .cloudflareBlocked: return "Chặn Cloudflare"
        case .authRequired(let code): return "Cần đăng nhập (\(code))"
        case .unreachable(let code, _):
            if let code { return "Lỗi HTTP \(code)" }
            return "Lỗi kết nối"
        }
    }

    var detailMessage: String? {
        switch self {
        case .unknown, .healthy: return nil
        case .degraded(let msg): return msg
        case .cloudflareBlocked: return "Trang đang yêu cầu xác minh Cloudflare. Hãy mở trong WebView để cấp quyền truy cập."
        case .authRequired(let code): return "Nguồn yêu cầu đăng nhập tài khoản (HTTP \(code))."
        case .unreachable(_, let msg): return msg.isEmpty ? nil : msg
        }
    }

    var isHealthy: Bool {
        if case .healthy = self { return true }
        return false
    }
}

struct SourceRuntimeRecord: Codable, Equatable, Sendable {
    var sourceID: String
    var updatePolicy: SourceAutoUpdateInterval = .onLaunch
    var isPaused: Bool = false
    var showNSFWOverride: Bool? = nil
    var preferredLanguage: String? = nil
    var userAgentOverride: String? = nil
    var repoURL: String? = nil
    var externalSourceID: String? = nil
    var health: SourceHealthStatus = .unknown
    var lastCheckedAt: Date? = nil
    var lastUpdatedAt: Date? = nil
    var lastHTTPStatus: Int? = nil
    var lastError: String? = nil
    var consecutiveFailures: Int = 0
    var excludeFromHistory: Bool = false
    var historyExcludedUpstreamIDs: Set<String> = []

    init(
        sourceID: String,
        updatePolicy: SourceAutoUpdateInterval = .onLaunch,
        isPaused: Bool = false,
        showNSFWOverride: Bool? = nil,
        preferredLanguage: String? = nil,
        userAgentOverride: String? = nil,
        repoURL: String? = nil,
        externalSourceID: String? = nil,
        health: SourceHealthStatus = .unknown,
        lastCheckedAt: Date? = nil,
        lastUpdatedAt: Date? = nil,
        lastHTTPStatus: Int? = nil,
        lastError: String? = nil,
        consecutiveFailures: Int = 0,
        excludeFromHistory: Bool = false,
        historyExcludedUpstreamIDs: Set<String> = []
    ) {
        self.sourceID = sourceID
        self.updatePolicy = updatePolicy
        self.isPaused = isPaused
        self.showNSFWOverride = showNSFWOverride
        self.preferredLanguage = preferredLanguage
        self.userAgentOverride = userAgentOverride
        self.repoURL = repoURL
        self.externalSourceID = externalSourceID
        self.health = health
        self.lastCheckedAt = lastCheckedAt
        self.lastUpdatedAt = lastUpdatedAt
        self.lastHTTPStatus = lastHTTPStatus
        self.lastError = lastError
        self.consecutiveFailures = consecutiveFailures
        self.excludeFromHistory = excludeFromHistory
        self.historyExcludedUpstreamIDs = historyExcludedUpstreamIDs
    }

    enum CodingKeys: String, CodingKey {
        case sourceID, updatePolicy, isPaused, showNSFWOverride, preferredLanguage, userAgentOverride
        case repoURL, externalSourceID, health, lastCheckedAt, lastUpdatedAt, lastHTTPStatus, lastError, consecutiveFailures
        case excludeFromHistory, historyExcludedUpstreamIDs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sourceID = try c.decode(String.self, forKey: .sourceID)
        updatePolicy = try c.decodeIfPresent(SourceAutoUpdateInterval.self, forKey: .updatePolicy) ?? .onLaunch
        isPaused = try c.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
        showNSFWOverride = try c.decodeIfPresent(Bool.self, forKey: .showNSFWOverride)
        preferredLanguage = try c.decodeIfPresent(String.self, forKey: .preferredLanguage)
        userAgentOverride = try c.decodeIfPresent(String.self, forKey: .userAgentOverride)
        repoURL = try c.decodeIfPresent(String.self, forKey: .repoURL)
        externalSourceID = try c.decodeIfPresent(String.self, forKey: .externalSourceID)
        health = try c.decodeIfPresent(SourceHealthStatus.self, forKey: .health) ?? .unknown
        lastCheckedAt = try c.decodeIfPresent(Date.self, forKey: .lastCheckedAt)
        lastUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .lastUpdatedAt)
        lastHTTPStatus = try c.decodeIfPresent(Int.self, forKey: .lastHTTPStatus)
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
        consecutiveFailures = try c.decodeIfPresent(Int.self, forKey: .consecutiveFailures) ?? 0
        excludeFromHistory = try c.decodeIfPresent(Bool.self, forKey: .excludeFromHistory) ?? false
        historyExcludedUpstreamIDs = try c.decodeIfPresent(Set<String>.self, forKey: .historyExcludedUpstreamIDs) ?? []
    }
}

enum SourceLanguage: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case vi
    case zh
    case en
    case ja
    case ko
    case multi

    var id: String { rawValue }

    var flag: String {
        switch self {
        case .vi: return "🇻🇳"
        case .zh: return "🇨🇳"
        case .en: return "🇬🇧"
        case .ja: return "🇯🇵"
        case .ko: return "🇰🇷"
        case .multi: return "🌐"
        }
    }

    var shortCode: String {
        switch self {
        case .vi: return "VI"
        case .zh: return "ZH"
        case .en: return "EN"
        case .ja: return "JA"
        case .ko: return "KO"
        case .multi: return "Đa ngữ"
        }
    }

    var title: String {
        switch self {
        case .vi: return "Tiếng Việt"
        case .zh: return "Tiếng Trung"
        case .en: return "Tiếng Anh"
        case .ja: return "Tiếng Nhật"
        case .ko: return "Tiếng Hàn"
        case .multi: return "Đa ngôn ngữ"
        }
    }

    var tintHex: String {
        switch self {
        case .vi: return "#EF4444"
        case .zh: return "#F59E0B"
        case .en: return "#3B82F6"
        case .ja: return "#EC4899"
        case .ko: return "#8B5CF6"
        case .multi: return "#10B981"
        }
    }

    static func fromCode(_ raw: String?) -> SourceLanguage? {
        guard let raw else { return nil }
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "_", with: "-")
        guard !normalized.isEmpty else { return nil }
        if normalized == "vi" || normalized.hasPrefix("vi-") || normalized.contains("viet") {
            return .vi
        }
        if normalized == "zh" || normalized == "cn" || normalized.hasPrefix("zh-") || normalized.contains("chin") || normalized.contains("han") {
            return .zh
        }
        if normalized == "en" || normalized.hasPrefix("en-") || normalized.contains("engl") {
            return .en
        }
        if normalized == "ja" || normalized == "jp" || normalized.hasPrefix("ja-") || normalized.contains("japan") {
            return .ja
        }
        if normalized == "ko" || normalized == "kr" || normalized.hasPrefix("ko-") || normalized.contains("korea") {
            return .ko
        }
        if normalized == "multi" || normalized == "all" || normalized == "auto" || normalized == "global" || normalized.contains("multi") {
            return .multi
        }
        return nil
    }

    /// Accurately infers the language of a single upstream website/API without cross-contaminating sibling sites in a catalog.
    static func infer(forUpstream up: UpstreamDescriptor) -> SourceLanguage {
        let configKeys = ["locale", "lang", "language", "translatedLanguage", "originalLanguage", "region"]
        for key in configKeys {
            if let val = up.config[key]?.string, let parsed = fromCode(val) {
                return parsed
            }
        }

        let name = up.displayTitle
        let urlKeys = ["baseURL", "url", "siteURL", "homepage", "sourceURL", "pluginURL", "source"]
        var urlParts: [String] = [up.id]
        for key in urlKeys {
            if let s = up.config[key]?.string, !s.isEmpty {
                urlParts.append(s)
            }
        }
        let urlBlob = urlParts.joined(separator: " ")
        let rawBlob = "\(name) \(urlBlob)"
        let lower = rawBlob.lowercased()

        let nameScalars = name.unicodeScalars
        let hasKana = nameScalars.contains { (0x3040...0x30FF).contains($0.value) }
        let hasHangul = nameScalars.contains { (0xAC00...0xD7AF).contains($0.value) }
        let hasHan = nameScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        let viDiacritics = CharacterSet(charactersIn: "ăâđêôơưĂÂĐÊÔƠƯàáảãạằắẳẵặầấẩẫậèéẻẽẹềếểễệìíỉĩịòóỏõọồốổỗộờớởỡợùúủũụừứửữựỳýỷỹỵ")
        let hasVietnameseName = name.rangeOfCharacter(from: viDiacritics) != nil

        if hasKana || lower.contains("syosetsu") || lower.contains("kakuyomu") || lower.contains("rawkuma") || lower.contains(".jp/") || lower.contains("nicovideo") || lower.contains("pixiv") || lower.contains("jable") || lower.contains("javdb") || lower.contains("javbus") || lower.contains("missav") || lower.contains("supjav") || lower.contains("123av") || lower.contains("iwara") || lower.contains("japaneseasmr") || lower.contains("jasmr") || lower.contains("myfans") || lower.contains("fanbox") {
            return .ja
        }
        if hasHangul || lower.contains("naver") || lower.contains("kakao") || lower.contains("newtoki") || lower.contains("manhwa18") || lower.contains(".kr/") {
            return .ko
        }
        let zhHints = ["biquge", "qidian", "youku", "iqiyi", "bilibili", "69shu", "uukanshu", "piaotia", "shuqi", "jjwxc", "fanqie", "manhuagui", "dongman", "v.qq.com", "y.qq.com", "tencent", "baozimh", "colamanga", "ac.qq", "kuaikan", "163.com", "netease", "kuwo.cn", "kugou.com", "migu.cn", "shubl", "sinodan", "po18", "book18", "cool18", "18comic", "manhuabika", "wnacg", "xiuren", "asmrgay", "91porn", "51cg", "155.fun", "rou.video", "rouvideo", "haitanglin"]
        if hasHan || zhHints.contains(where: { lower.contains($0) }) {
            return .zh
        }

        let multiHints = ["mangadex", "soundcloud", "youtube", "deezer", "tidal", "apple music", "music.apple.com", "spotify", "itunes", "vimeo", "stremio", "xvideos", "xnxx", "xhamster", "pornhub", "eporner", "spankbang", "audius", "hearthis", "jiosaavn", "lrclib", "musixmatch", "lyricsplus", "nhentai", "e-hentai", "yande.re"]
        if multiHints.contains(where: { lower.contains($0) }) {
            return .multi
        }

        let enHints = ["royalroad", "archiveofourown", "ao3", "scribblehub", "novelbin", "readcomiconline", "asuracomic", "mangakakalot", "manganelo", "lightnovelpub", "webnovel.com", "wtr-lab", "weebcentral", "omegascans", "roliascan", "manhwabuddy", "webtoonscan", "mangadistrict", "doujins", "everia", "literotica", "lushstories", "storiesonline", "danbooru", "gelbooru", "reddit.com", "pornpics"]
        if enHints.contains(where: { lower.contains($0) }) {
            return .en
        }

        let viHints = [".vn", "truyen", "phim", "cuutruyen", "otruyen", "nettruyen", "nhattruyen", "dualeo", "cotruyenday", "zingmp3", "zingaudio", "nhaccuatui", "vov.vn", "fpt", "hhpanda", "hh3d", "yanhh", "ophim", "kkphim", "nguonc", "rophim", "motchill", "metruyen", "tangthuvien", "truyenfull", "vietsub", "thuyet minh", "long tieng", "chill", "bilu", "viet", "mino", "hentaivn", "vinahentai", "sayhentai", "damconuong", "kenhtruyenma", "machuteam"]
        if hasVietnameseName || viHints.contains(where: { lower.contains($0) }) {
            return .vi
        }

        return .multi
    }

    static func infer(
        for source: SourceManifest,
        runtimeOverride: String? = nil,
        activeUpstreamIDs: Set<String> = []
    ) -> SourceLanguage {
        if let explicit = fromCode(runtimeOverride) {
            return explicit
        }

        let targetUpstreams: [UpstreamDescriptor] = {
            if !activeUpstreamIDs.isEmpty {
                let scoped = source.upstreams.filter { activeUpstreamIDs.contains($0.id) }
                if !scoped.isEmpty { return scoped }
            }
            return source.upstreams
        }()

        // 1. Per-upstream voting (never let 1 foreign site inside a 70-site Vietnamese catalog hijack the entire source!)
        if !targetUpstreams.isEmpty {
            var counts: [SourceLanguage: Int] = [:]
            for up in targetUpstreams {
                let lang = infer(forUpstream: up)
                counts[lang, default: 0] += 1
            }
            if counts.count == 1, let only = counts.keys.first {
                return only
            }
            let total = targetUpstreams.count
            // If a single specific language makes up >= 65% of active upstreams, treat it as the source's primary language.
            if let top = counts.filter({ $0.key != .multi }).max(by: { $0.value < $1.value }),
               Double(top.value) / Double(total) >= 0.65 {
                return top.key
            }
            return .multi
        }

        // 2. Fallback for local / static sources without upstreams
        let rawBlob = "\(source.id.rawValue) \(source.name)"
        let lower = rawBlob.lowercased()
        let scalars = rawBlob.unicodeScalars
        if scalars.contains(where: { (0x3040...0x30FF).contains($0.value) }) { return .ja }
        if scalars.contains(where: { (0xAC00...0xD7AF).contains($0.value) }) { return .ko }
        if scalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) { return .zh }
        let viDiacritics = CharacterSet(charactersIn: "ăâđêôơưĂÂĐÊÔƠƯàáảãạằắẳẵặầấẩẫậèéẻẽẹềếểễệìíỉĩịòóỏõọồốổỗộờớởỡợùúủũụừứửữựỳýỷỹỵ")
        if rawBlob.rangeOfCharacter(from: viDiacritics) != nil
            || lower.contains("phim") || lower.contains("truyen") || lower.contains("viet") || lower.contains("nhac") {
            return .vi
        }
        return .multi
    }
}

/// Cleanly separates true content Genres from Countries/Regions and Format/Status facets
/// so source browse filters never jumble countries, formats, and navigation noise into Genres.
enum SourceFacetBucket: Equatable, Hashable, Sendable {
    case country(flag: String, canonical: String)
    case format(symbol: String, tintHex: String)
    case genre
    case noise
}

enum SourceFacetClassifier {
    private static let countryTable: [(keys: [String], flag: String, canonical: String)] = [
        (["viet nam", "vietnam", "vn", "nhac viet", "v-pop", "vpop", "phim viet"], "🇻🇳", "Việt Nam"),
        (["han quoc", "south korea", "korea", "kr", "k-drama", "kdrama", "k-pop", "kpop", "phim han"], "🇰🇷", "Hàn Quốc"),
        (["trung quoc", "china", "cn", "hoa ngu", "c-drama", "cdrama", "c-pop", "cpop", "phim trung", "dai luc"], "🇨🇳", "Trung Quốc"),
        (["nhat ban", "japan", "jp", "j-drama", "j-pop", "jpop", "phim nhat"], "🇯🇵", "Nhật Bản"),
        (["au my", "us-uk", "us uk", "usa", "united states", "america", "my", "hollywood", "phuong tay"], "🇺🇸", "Âu Mỹ"),
        (["thai lan", "thailand", "th", "phim thai"], "🇹🇭", "Thái Lan"),
        (["dai loan", "taiwan", "tw", "phim dai loan"], "🇹🇼", "Đài Loan"),
        (["hong kong", "hongkong", "hk", "tvb", "hong kong tvb"], "🇭🇰", "Hồng Kông"),
        (["an do", "india", "bollywood"], "🇮🇳", "Ấn Độ"),
        (["anh", "uk", "united kingdom", "england", "britain", "anh quoc"], "🇬🇧", "Anh"),
        (["phap", "france", "french"], "🇫🇷", "Pháp"),
        (["duc", "germany", "german"], "🇩🇪", "Đức"),
        (["nga", "russia", "russian"], "🇷🇺", "Nga"),
        (["tay ban nha", "spain", "spanish"], "🇪🇸", "Tây Ban Nha"),
        (["y", "italy", "italian"], "🇮🇹", "Ý"),
        (["philippines", "philippin"], "🇵🇭", "Philippines"),
        (["indonesia", "indo"], "🇮🇩", "Indonesia"),
        (["canada"], "🇨🇦", "Canada"),
        (["uc", "australia"], "🇦🇺", "Úc"),
        (["malaysia"], "🇲🇾", "Malaysia"),
        (["singapore"], "🇸🇬", "Singapore"),
        (["thuy dien", "sweden"], "🇸🇪", "Thụy Điển"),
        (["dan mach", "denmark"], "🇩🇰", "Đan Mạch"),
        (["brazil"], "🇧🇷", "Brazil"),
        (["mexico"], "🇲🇽", "Mexico"),
        (["tho nhi ky", "turkey"], "🇹🇷", "Thổ Nhĩ Kỳ"),
        (["quoc gia khac", "chau a", "chau au", "quoc te", "global", "toan cau"], "🌍", "Quốc tế")
    ]

    private static let noiseExact: Set<String> = [
        "tat ca", "all", "trang chu", "home", "moi cap nhat", "cap nhat", "moi nhat", "latest",
        "de xuat", "goi y", "noi bat", "featured", "pho bien", "popular", "trending", "thinh hanh",
        "xem nhieu", "doc nhieu", "nghe nhieu", "top", "top 10", "top 50", "top 100", "bxh",
        "bang xep hang", "hot", "phim moi", "truyen moi", "sap chieu", "upcoming", "lich chieu",
        "tim kiem", "search", "danh muc", "the loai", "quoc gia", "khac", "other"
    ]

    static func fold(_ raw: String) -> String {
        raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func classify(_ raw: String) -> SourceFacetBucket {
        let key = fold(raw)
        guard !key.isEmpty, key.count >= 2 else { return .noise }
        if noiseExact.contains(key) { return .noise }
        if key.hasPrefix("top ") || key.hasPrefix("bxh ") || key.hasPrefix("nam 19") || key.hasPrefix("nam 20") {
            return .noise
        }
        if key.allSatisfy({ $0.isNumber || $0 == " " }) { return .noise }

        for entry in countryTable {
            if entry.keys.contains(key) {
                return .country(flag: entry.flag, canonical: entry.canonical)
            }
        }

        if key == "phim bo" || key == "series" || key == "tv series" || key == "tv show" || key == "tv shows" || key == "truyen hinh" {
            return .format(symbol: "tv.fill", tintHex: "#6366F1")
        }
        if key == "phim le" || key == "movie" || key == "chieu rap" || key == "phim chieu rap" || key == "theatrical" {
            return .format(symbol: "film.fill", tintHex: "#F43F5E")
        }
        if key == "phim ngan" || key == "short" || key == "shorts" || key == "reel" || key == "reels" {
            return .format(symbol: "play.rectangle.on.rectangle.fill", tintHex: "#F97316")
        }
        if key == "vietsub" || key == "thuyet minh" || key == "long tieng" || key == "phim thuyet minh" || key == "phim long tieng" || key == "raw" || key == "sub" || key == "dub" {
            return .format(symbol: "captions.bubble.fill", tintHex: "#0EA5E9")
        }
        if key == "hoan thanh" || key == "full" || key == "tron bo" || key == "completed" || key == "dang ra" || key == "dang tien hanh" || key == "ongoing" || key == "dang chieu" {
            return .format(symbol: "checkmark.seal.fill", tintHex: "#10B981")
        }
        return .genre
    }
}

struct GenreVisualStyle: Equatable, Sendable {
    let symbol: String
    let tintHex: String
    var emojiPrefix: String? = nil

    static func resolve(for rawGenreName: String) -> GenreVisualStyle {
        switch SourceFacetClassifier.classify(rawGenreName) {
        case .country(let flag, _):
            return GenreVisualStyle(symbol: "globe.asia.australia.fill", tintHex: "#0EA5E9", emojiPrefix: flag)
        case .format(let sym, let hex):
            return GenreVisualStyle(symbol: sym, tintHex: hex)
        case .genre, .noise:
            break
        }

        let key = SourceFacetClassifier.fold(rawGenreName)

        if key.contains("hanh dong") || key.contains("action") || key.contains("vo thuat") || key.contains("martial") || key.contains("shonen") || key.contains("shounen") {
            return GenreVisualStyle(symbol: "bolt.fill", tintHex: "#F97316")
        }
        if key.contains("tinh cam") || key.contains("lang man") || key.contains("romance") || key.contains("ngon tinh") || key.contains("dam my") || key.contains("bach hop") || key.contains("shoujo") || key.contains("love") {
            return GenreVisualStyle(symbol: "heart.fill", tintHex: "#EC4899")
        }
        if key.contains("hai") || key.contains("comedy") || key.contains("chibi") {
            return GenreVisualStyle(symbol: "face.smiling.fill", tintHex: "#F59E0B")
        }
        if key.contains("kinh di") || key.contains("horror") || key.contains("linh di") || key.contains("zombie") || key.contains("ma ") || key == "ma" || key.contains("quy") || key.contains("truyen ma") {
            return GenreVisualStyle(symbol: "eye.trianglebadge.exclamationmark", tintHex: "#EF4444")
        }
        if key.contains("hoat hinh") || key.contains("anime") || key.contains("animation") || key.contains("cartoon") || key.contains("donghua") {
            return GenreVisualStyle(symbol: "sparkles.tv.fill", tintHex: "#8B5CF6")
        }
        if key.contains("co trang") || key.contains("tien hiep") || key.contains("huyen huyen") || key.contains("kiem hiep") || key.contains("tu tien") || key.contains("xuyen khong") || key.contains("trong sinh") || key.contains("fantasy") || key.contains("isekai") || key.contains("phep thuat") || key.contains("magic") || key.contains("gia tuong") || key.contains("ky ao") {
            return GenreVisualStyle(symbol: "wand.and.stars", tintHex: "#A855F7")
        }
        if key.contains("vien tuong") || key.contains("sci fi") || key.contains("scifi") || key.contains("khoa hoc") || key.contains("mecha") || key.contains("cyber") {
            return GenreVisualStyle(symbol: "atom", tintHex: "#06B6D4")
        }
        if key.contains("hoc duong") || key.contains("school") || key.contains("thanh xuan") || key.contains("doi thuong") || key.contains("slice of life") {
            return GenreVisualStyle(symbol: "graduationcap.fill", tintHex: "#14B8A6")
        }
        if key.contains("phieu luu") || key.contains("adventure") || key.contains("tham hiem") {
            return GenreVisualStyle(symbol: "safari.fill", tintHex: "#10B981")
        }
        if key.contains("trinh tham") || key.contains("bi an") || key.contains("mystery") || key.contains("hinh su") || key.contains("toi pham") || key.contains("crime") || key.contains("thriller") || key.contains("giat gan") {
            return GenreVisualStyle(symbol: "magnifyingglass.circle.fill", tintHex: "#6366F1")
        }
        if key.contains("tam ly") || key.contains("chinh kich") || key.contains("drama") || key.contains("bi kich") {
            return GenreVisualStyle(symbol: "theatermasks.fill", tintHex: "#E11D48")
        }
        if key.contains("chien tranh") || key.contains("quan su") || key.contains("lich su") || key.contains("historical") || key.contains("war") {
            return GenreVisualStyle(symbol: "shield.lefthalf.filled", tintHex: "#D97706")
        }
        if key.contains("the thao") || key.contains("sport") || key.contains("bong da") {
            return GenreVisualStyle(symbol: "sportscourt.fill", tintHex: "#22C55E")
        }
        if key.contains("am nhac") || key.contains("music") || key.contains("pop") || key.contains("ballad") || key.contains("rap") || key.contains("rock") || key.contains("chill") || key.contains("lofi") || key.contains("edm") || key.contains("acoustic") || key.contains("bolero") {
            return GenreVisualStyle(symbol: "music.note", tintHex: "#EC4899")
        }
        if key.contains("asmr") || key.contains("sach noi") || key.contains("podcast") || key.contains("radio") || key.contains("audio") {
            return GenreVisualStyle(symbol: "headphones", tintHex: "#8B5CF6")
        }
        if key.contains("gia dinh") || key.contains("thieu nhi") || key.contains("kids") || key.contains("family") {
            return GenreVisualStyle(symbol: "house.fill", tintHex: "#3B82F6")
        }
        if key.contains("tai lieu") || key.contains("documentary") || key.contains("giao duc") {
            return GenreVisualStyle(symbol: "book.closed.fill", tintHex: "#0EA5E9")
        }
        if key.contains("18+") || key.contains("adult") || key.contains("ecchi") || key.contains("hentai") || key.contains("smut") || key.contains("nsfw") || key.contains("jav") {
            return GenreVisualStyle(symbol: "flame.fill", tintHex: "#DC2626")
        }
        if key.contains("do thi") || key.contains("he thong") || key.contains("mat the") || key.contains("game") || key.contains("dau tri") || key.contains("vong du") {
            return GenreVisualStyle(symbol: "gamecontroller.fill", tintHex: "#0EA5E9")
        }
        if key.contains("am thuc") || key.contains("cooking") || key.contains("food") {
            return GenreVisualStyle(symbol: "fork.knife", tintHex: "#F59E0B")
        }

        let fallbacks: [GenreVisualStyle] = [
            GenreVisualStyle(symbol: "tag.fill", tintHex: "#6366F1"),
            GenreVisualStyle(symbol: "bookmark.fill", tintHex: "#0EA5E9"),
            GenreVisualStyle(symbol: "sparkle", tintHex: "#A855F7"),
            GenreVisualStyle(symbol: "star.fill", tintHex: "#F59E0B"),
            GenreVisualStyle(symbol: "flame.fill", tintHex: "#F97316"),
            GenreVisualStyle(symbol: "square.grid.2x2.fill", tintHex: "#10B981")
        ]
        var hash: UInt64 = 5381
        for byte in key.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return fallbacks[Int(hash % UInt64(fallbacks.count))]
    }
}

enum CreatorRole: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case author
    case artist
    case director
    case cast
    case singer
    case studio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .author: return "Tác giả"
        case .artist: return "Họa sĩ"
        case .director: return "Đạo diễn"
        case .cast: return "Diễn viên"
        case .singer: return "Ca sĩ"
        case .studio: return "Studio"
        }
    }

    var symbol: String {
        switch self {
        case .author: return "pencil.line"
        case .artist: return "paintbrush.pointed.fill"
        case .director: return "megaphone.fill"
        case .cast: return "person.2.fill"
        case .singer: return "music.mic"
        case .studio: return "building.2.fill"
        }
    }
}

struct SourceSubPageTarget: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var sourceID: String
    var upstreamID: String?
    var categorySlug: String?
    var endpointURL: String?
    var label: String

    init(
        id: String = UUID().uuidString,
        sourceID: String,
        upstreamID: String? = nil,
        categorySlug: String? = nil,
        endpointURL: String? = nil,
        label: String
    ) {
        self.id = id
        self.sourceID = sourceID
        self.upstreamID = upstreamID
        self.categorySlug = categorySlug
        self.endpointURL = endpointURL
        self.label = label
    }
}

struct SourceSubPageMergePreset: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var sourceID: String
    var name: String
    var upstreamIDs: [String]
    var customEndpointURLs: [String]

    init(
        id: String = UUID().uuidString,
        sourceID: String,
        name: String,
        upstreamIDs: [String],
        customEndpointURLs: [String] = []
    ) {
        self.id = id
        self.sourceID = sourceID
        self.name = name
        self.upstreamIDs = upstreamIDs
        self.customEndpointURLs = customEndpointURLs
    }
}

struct CustomSourceMergeGroup: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
    var sourceIDs: [String]
    var upstreamIDsBySource: [String: [String]]?
    var subPageTargets: [SourceSubPageTarget]?

    init(
        id: String = UUID().uuidString,
        name: String,
        sourceIDs: [String],
        upstreamIDsBySource: [String: [String]]? = nil,
        subPageTargets: [SourceSubPageTarget]? = nil
    ) {
        self.id = id
        self.name = name
        self.sourceIDs = sourceIDs
        self.upstreamIDsBySource = upstreamIDsBySource
        self.subPageTargets = subPageTargets
    }

    var selectedSubPageCount: Int {
        let upCount = upstreamIDsBySource?.values.reduce(0) { $0 + $1.count } ?? 0
        let targetCount = subPageTargets?.count ?? 0
        return upCount + targetCount
    }

    var summaryLabel: String {
        let sub = selectedSubPageCount
        if sub > 0 {
            return "\(sourceIDs.count) nguồn · \(sub) trang/API"
        }
        return "\(sourceIDs.count) nguồn"
    }
}

struct SearchMatchAnnotation: Hashable, Sendable {
    var score: Int
    var matchedCreatorRole: CreatorRole?
    var matchedCreatorName: String?
}

enum SearchRelevanceScorer {
    static func fold(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
            .replacingOccurrences(of: "đ", with: "d")
    }

    static func splitCreatorNames(_ raw: String?) -> [String] {
        guard let raw, !raw.isEmpty else { return [] }
        return raw
            .components(separatedBy: CharacterSet(charactersIn: ",;•|/&\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
    }

    static func score(
        query: String,
        title: String,
        subtitle: String,
        creators: [(role: CreatorRole, name: String)],
        genres: [String],
        tags: [String],
        episodeTitles: [String]
    ) -> SearchMatchAnnotation? {
        let needle = fold(query)
        guard !needle.isEmpty else { return nil }
        let tokens = needle.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }

        let fTitle = fold(title)
        let fSub = fold(subtitle)

        var bestScore = 0
        var matchedRole: CreatorRole? = nil
        var matchedName: String? = nil

        // 1. Title relevance (highest authority)
        if !fTitle.isEmpty {
            if fTitle == needle {
                bestScore = max(bestScore, 1000)
            } else if fTitle.hasPrefix(needle) {
                bestScore = max(bestScore, 800 - min(40, fTitle.count - needle.count))
            } else if fTitle.contains(needle) {
                let lenPenalty = min(80, max(0, fTitle.count - needle.count))
                bestScore = max(bestScore, 700 - lenPenalty)
            } else if tokens.allSatisfy({ fTitle.contains($0) }) {
                let coverageBonus = min(60, (needle.count * 60) / max(1, fTitle.count))
                bestScore = max(bestScore, 560 + coverageBonus)
            }
        }

        // 2. Creator relevance (Author / Artist / Director / Cast / Singer / Studio)
        for creator in creators {
            let fCreator = fold(creator.name)
            guard !fCreator.isEmpty else { continue }
            var cScore = 0
            if fCreator == needle {
                cScore = 540
            } else if fCreator.hasPrefix(needle) {
                cScore = 440
            } else if fCreator.contains(needle) {
                cScore = 390
            } else if tokens.count >= 1 && tokens.allSatisfy({ fCreator.contains($0) }) {
                cScore = 350
            }
            if cScore > bestScore {
                bestScore = cScore
                matchedRole = creator.role
                matchedName = creator.name
            } else if cScore >= 350 && matchedName == nil {
                matchedRole = creator.role
                matchedName = creator.name
            }
        }

        // 3. Subtitle / album
        if bestScore < 260 && !fSub.isEmpty {
            if fSub == needle {
                bestScore = max(bestScore, 260)
            } else if fSub.contains(needle) {
                bestScore = max(bestScore, 230)
            } else if tokens.allSatisfy({ fSub.contains($0) }) {
                bestScore = max(bestScore, 200)
            }
        }

        // 4. Genres & tags
        if bestScore < 150 {
            for g in genres + tags {
                let fg = fold(g)
                if fg == needle {
                    bestScore = max(bestScore, 150)
                    break
                } else if fg.contains(needle) || (tokens.count > 1 && tokens.allSatisfy({ fg.contains($0) })) {
                    bestScore = max(bestScore, 120)
                }
            }
        }

        // 5. Episode / chapter titles
        if bestScore < 95 {
            for ep in episodeTitles {
                let fep = fold(ep)
                if fep.contains(needle) || tokens.allSatisfy({ fep.contains($0) }) {
                    bestScore = max(bestScore, 90)
                    break
                }
            }
        }

        // 6. Cross-field all-tokens match (e.g., "One Piece Oda")
        if bestScore == 0 && tokens.count > 1 {
            let combined = ([fTitle, fSub] + creators.map { fold($0.name) } + genres.map(fold)).joined(separator: " ")
            if tokens.allSatisfy({ combined.contains($0) }) {
                bestScore = 310
            }
        }

        guard bestScore > 0 else { return nil }
        return SearchMatchAnnotation(score: bestScore, matchedCreatorRole: matchedRole, matchedCreatorName: matchedName)
    }

    static func matchesGenres(
        workGenres: [String],
        workTags: [String],
        selectedGenres: Set<String>,
        matchAll: Bool
    ) -> Bool {
        guard !selectedGenres.isEmpty else { return true }
        let foldedWork = Set((workGenres + workTags).map(fold).filter { !$0.isEmpty })
        guard !foldedWork.isEmpty else { return false }
        let targets = selectedGenres.map(fold).filter { !$0.isEmpty }
        guard !targets.isEmpty else { return true }
        if matchAll {
            return targets.allSatisfy { target in
                foldedWork.contains(target) || foldedWork.contains(where: { $0.contains(target) || target.contains($0) })
            }
        } else {
            return targets.contains { target in
                foldedWork.contains(target) || foldedWork.contains(where: { $0.contains(target) || target.contains($0) })
            }
        }
    }

    static func matchesCreator(
        queryName: String,
        creators: [(role: CreatorRole, name: String)]
    ) -> Bool {
        let needle = fold(queryName)
        guard !needle.isEmpty else { return false }
        let tokens = needle.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return creators.contains { pair in
            let f = fold(pair.name)
            return f == needle || f.contains(needle) || needle.contains(f) || (tokens.count >= 2 && tokens.allSatisfy({ f.contains($0) }))
        }
    }
}

enum VaultCollectionKind: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case readingList
    case playlist
    case album

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .readingList: return "text.book.closed"
        case .playlist: return "music.note.list"
        case .album: return "rectangle.stack"
        }
    }

    var title: String {
        switch self {
        case .readingList: return "Danh sách đọc"
        case .playlist: return "Danh sách phát"
        case .album: return "Album phim ngắn"
        }
    }
}

struct VaultCollection: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var kind: MediaKind
    var collectionKind: VaultCollectionKind
    var items: [MediaRef]
    var childCollectionIDs: [String]
    var isPrivate: Bool
    var createdAt: Date

    init(
        id: String = UUID().uuidString,
        title: String,
        kind: MediaKind,
        collectionKind: VaultCollectionKind,
        items: [MediaRef] = [],
        childCollectionIDs: [String] = [],
        isPrivate: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.collectionKind = collectionKind
        self.items = items
        self.childCollectionIDs = childCollectionIDs
        self.isPrivate = isPrivate
        self.createdAt = createdAt
    }
}

struct MeinePlaylistDocument: Codable, Sendable, Equatable {
    var schema: String
    var title: String
    var kind: MediaKind
    var collectionKind: VaultCollectionKind?
    var items: [MediaRef]
    var nestedPlaylists: [MeinePlaylistDocument]?

    init(
        schema: String = MeinePlaylistDocument.currentSchema,
        title: String,
        kind: MediaKind,
        collectionKind: VaultCollectionKind? = nil,
        items: [MediaRef],
        nestedPlaylists: [MeinePlaylistDocument]? = nil
    ) {
        self.schema = schema
        self.title = title
        self.kind = kind
        self.collectionKind = collectionKind
        self.items = items
        self.nestedPlaylists = nestedPlaylists
    }

    static let currentSchema = "meine.playlist.v2"
}

struct LocalFolderBookmark: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String
    var bookmarkData: Data
    var addedAt: Date
    var filterKindRaw: String? = nil
    var sourceIDRaw: String? = nil
    /// When set, resolves directly inside `Documents/<relativeDocumentsSubpath>` so iOS app-update container UUID rotation never breaks access.
    var relativeDocumentsSubpath: String? = nil
    /// Links this local folder bookmark to a specific `UpstreamDescriptor.id` inside a multi-type Personal Source.
    var upstreamID: String? = nil

    init(
        id: String,
        name: String,
        bookmarkData: Data,
        addedAt: Date,
        filterKindRaw: String? = nil,
        sourceIDRaw: String? = nil,
        relativeDocumentsSubpath: String? = nil,
        upstreamID: String? = nil
    ) {
        self.id = id
        self.name = name
        self.bookmarkData = bookmarkData
        self.addedAt = addedAt
        self.filterKindRaw = filterKindRaw
        self.sourceIDRaw = sourceIDRaw
        self.relativeDocumentsSubpath = relativeDocumentsSubpath
        self.upstreamID = upstreamID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Thư mục cục bộ"
        bookmarkData = try c.decodeIfPresent(Data.self, forKey: .bookmarkData) ?? Data()
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        filterKindRaw = try c.decodeIfPresent(String.self, forKey: .filterKindRaw)
        sourceIDRaw = try c.decodeIfPresent(String.self, forKey: .sourceIDRaw)
        relativeDocumentsSubpath = try c.decodeIfPresent(String.self, forKey: .relativeDocumentsSubpath)
        upstreamID = try c.decodeIfPresent(String.self, forKey: .upstreamID)
    }
}

enum MeineError: Error, Equatable {
    case invalidSource
    case locked
    case notFound
    case transport(String)
}

// MARK: - Persisted Global Player & Reader Defaults (Settings -> Trình phát & Trình đọc)

struct CinemaPlayerDefaults: Codable, Equatable, Sendable {
    var engineMode: CinemaEngineMode = .auto
    var aspectMode: CinemaAspectMode = .fit
    var playbackRate: Float = 1.0
    var smartSkipEnabled: Bool = true
    var iptvAutoReconnect: Bool = true
    var iptvPreferVLCForLive: Bool = false
    var subtitleFontSize: Double = 18.0
    var subtitleBoxOpacity: Double = 0.56
    var subtitleVerticalOffsetPercent: Double = 8.0
    var subtitleTimeOffsetSeconds: Double = 0.0
    var subtitleDisplayModeRaw: String = "bilingual"
    var subtitleDubbingEnabled: Bool = false
    var subtitleDubbingUseAI: Bool = false
    var subtitleDubbingRate: Float = 1.05
    var subtitleDubbingDuckingVolume: Float = 0.25
    var subtitleDubbingVoiceID: String = ""
    var subtitleDubbingAIVoiceOverride: String = ""
    var liveSTTLanguageRaw: String = "auto"
    var liveSTTAutoTranslate: Bool = true
    var holdToSpeedRate: Float = 2.0
    var hdrSubtitleEnabled: Bool = false
    var microDVDFPSRaw: String = "auto"
    var rememberPerSeriesPlaybackSpeed: Bool = true
    var rememberSubtitleSelection: Bool = true
    var subtitleFontChoiceRaw: String = "system"
    var subtitleInkHex: String = "#FFFFFF"
    var subtitleInkOpacity: Double = 1.0
    var subtitleBoxHex: String = "#000000"

    init(
        engineMode: CinemaEngineMode = .auto,
        aspectMode: CinemaAspectMode = .fit,
        playbackRate: Float = 1.0,
        smartSkipEnabled: Bool = true,
        iptvAutoReconnect: Bool = true,
        iptvPreferVLCForLive: Bool = false,
        subtitleFontSize: Double = 18.0,
        subtitleBoxOpacity: Double = 0.56,
        subtitleVerticalOffsetPercent: Double = 8.0,
        subtitleTimeOffsetSeconds: Double = 0.0,
        subtitleDisplayModeRaw: String = "bilingual",
        subtitleDubbingEnabled: Bool = false,
        subtitleDubbingUseAI: Bool = false,
        subtitleDubbingRate: Float = 1.05,
        subtitleDubbingDuckingVolume: Float = 0.25,
        subtitleDubbingVoiceID: String = "",
        subtitleDubbingAIVoiceOverride: String = "",
        liveSTTLanguageRaw: String = "auto",
        liveSTTAutoTranslate: Bool = true,
        holdToSpeedRate: Float = 2.0,
        hdrSubtitleEnabled: Bool = false,
        microDVDFPSRaw: String = "auto",
        rememberPerSeriesPlaybackSpeed: Bool = true,
        rememberSubtitleSelection: Bool = true,
        subtitleFontChoiceRaw: String = "system",
        subtitleInkHex: String = "#FFFFFF",
        subtitleInkOpacity: Double = 1.0,
        subtitleBoxHex: String = "#000000"
    ) {
        self.engineMode = engineMode
        self.aspectMode = aspectMode
        self.playbackRate = min(max(playbackRate, 0.25), 4.0)
        self.smartSkipEnabled = smartSkipEnabled
        self.iptvAutoReconnect = iptvAutoReconnect
        self.iptvPreferVLCForLive = iptvPreferVLCForLive
        self.subtitleFontSize = min(max(subtitleFontSize, 12.0), 34.0)
        self.subtitleBoxOpacity = min(max(subtitleBoxOpacity, 0.0), 0.95)
        self.subtitleVerticalOffsetPercent = min(max(subtitleVerticalOffsetPercent, 2.0), 85.0)
        self.subtitleTimeOffsetSeconds = min(max(subtitleTimeOffsetSeconds, -30.0), 30.0)
        self.subtitleDisplayModeRaw = subtitleDisplayModeRaw
        self.subtitleDubbingEnabled = subtitleDubbingEnabled
        self.subtitleDubbingUseAI = subtitleDubbingUseAI
        self.subtitleDubbingRate = min(max(subtitleDubbingRate, 0.70), 1.80)
        self.subtitleDubbingDuckingVolume = min(max(subtitleDubbingDuckingVolume, 0.0), 1.0)
        self.subtitleDubbingVoiceID = subtitleDubbingVoiceID
        self.subtitleDubbingAIVoiceOverride = subtitleDubbingAIVoiceOverride
        self.liveSTTLanguageRaw = liveSTTLanguageRaw.isEmpty ? "auto" : liveSTTLanguageRaw
        self.liveSTTAutoTranslate = liveSTTAutoTranslate
        self.holdToSpeedRate = min(max(holdToSpeedRate, 1.25), 4.0)
        self.hdrSubtitleEnabled = hdrSubtitleEnabled
        self.microDVDFPSRaw = microDVDFPSRaw.isEmpty ? "auto" : microDVDFPSRaw
        self.rememberPerSeriesPlaybackSpeed = rememberPerSeriesPlaybackSpeed
        self.rememberSubtitleSelection = rememberSubtitleSelection
        self.subtitleFontChoiceRaw = subtitleFontChoiceRaw.isEmpty ? "system" : subtitleFontChoiceRaw
        self.subtitleInkHex = subtitleInkHex.isEmpty ? "#FFFFFF" : subtitleInkHex
        self.subtitleInkOpacity = min(max(subtitleInkOpacity, 0.35), 1.0)
        self.subtitleBoxHex = subtitleBoxHex.isEmpty ? "#000000" : subtitleBoxHex
    }

    enum CodingKeys: String, CodingKey {
        case engineMode, aspectMode, playbackRate, smartSkipEnabled
        case iptvAutoReconnect, iptvPreferVLCForLive
        case subtitleFontSize, subtitleBoxOpacity, subtitleVerticalOffsetPercent, subtitleTimeOffsetSeconds, subtitleDisplayModeRaw
        case subtitleDubbingEnabled, subtitleDubbingUseAI, subtitleDubbingRate
        case subtitleDubbingDuckingVolume, subtitleDubbingVoiceID, subtitleDubbingAIVoiceOverride
        case liveSTTLanguageRaw, liveSTTAutoTranslate
        case holdToSpeedRate, hdrSubtitleEnabled, microDVDFPSRaw
        case rememberPerSeriesPlaybackSpeed, rememberSubtitleSelection
        case subtitleFontChoiceRaw, subtitleInkHex, subtitleInkOpacity, subtitleBoxHex
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        engineMode = try c.decodeIfPresent(CinemaEngineMode.self, forKey: .engineMode) ?? .auto
        aspectMode = try c.decodeIfPresent(CinemaAspectMode.self, forKey: .aspectMode) ?? .fit
        playbackRate = min(max(try c.decodeIfPresent(Float.self, forKey: .playbackRate) ?? 1.0, 0.25), 4.0)
        smartSkipEnabled = try c.decodeIfPresent(Bool.self, forKey: .smartSkipEnabled) ?? true
        iptvAutoReconnect = try c.decodeIfPresent(Bool.self, forKey: .iptvAutoReconnect) ?? true
        iptvPreferVLCForLive = try c.decodeIfPresent(Bool.self, forKey: .iptvPreferVLCForLive) ?? false
        subtitleFontSize = min(max(try c.decodeIfPresent(Double.self, forKey: .subtitleFontSize) ?? 18.0, 12.0), 34.0)
        subtitleBoxOpacity = min(max(try c.decodeIfPresent(Double.self, forKey: .subtitleBoxOpacity) ?? 0.56, 0.0), 0.95)
        subtitleVerticalOffsetPercent = min(max(try c.decodeIfPresent(Double.self, forKey: .subtitleVerticalOffsetPercent) ?? 8.0, 2.0), 85.0)
        subtitleTimeOffsetSeconds = min(max(try c.decodeIfPresent(Double.self, forKey: .subtitleTimeOffsetSeconds) ?? 0.0, -30.0), 30.0)
        subtitleDisplayModeRaw = try c.decodeIfPresent(String.self, forKey: .subtitleDisplayModeRaw) ?? "bilingual"
        subtitleDubbingEnabled = try c.decodeIfPresent(Bool.self, forKey: .subtitleDubbingEnabled) ?? false
        subtitleDubbingUseAI = try c.decodeIfPresent(Bool.self, forKey: .subtitleDubbingUseAI) ?? false
        subtitleDubbingRate = min(max(try c.decodeIfPresent(Float.self, forKey: .subtitleDubbingRate) ?? 1.05, 0.70), 1.80)
        subtitleDubbingDuckingVolume = min(max(try c.decodeIfPresent(Float.self, forKey: .subtitleDubbingDuckingVolume) ?? 0.25, 0.0), 1.0)
        subtitleDubbingVoiceID = try c.decodeIfPresent(String.self, forKey: .subtitleDubbingVoiceID) ?? ""
        subtitleDubbingAIVoiceOverride = try c.decodeIfPresent(String.self, forKey: .subtitleDubbingAIVoiceOverride) ?? ""
        let decodedLang = try c.decodeIfPresent(String.self, forKey: .liveSTTLanguageRaw) ?? "auto"
        liveSTTLanguageRaw = decodedLang.isEmpty ? "auto" : decodedLang
        liveSTTAutoTranslate = try c.decodeIfPresent(Bool.self, forKey: .liveSTTAutoTranslate) ?? true
        holdToSpeedRate = min(max(try c.decodeIfPresent(Float.self, forKey: .holdToSpeedRate) ?? 2.0, 1.25), 4.0)
        hdrSubtitleEnabled = try c.decodeIfPresent(Bool.self, forKey: .hdrSubtitleEnabled) ?? false
        let fpsRaw = try c.decodeIfPresent(String.self, forKey: .microDVDFPSRaw) ?? "auto"
        microDVDFPSRaw = fpsRaw.isEmpty ? "auto" : fpsRaw
        rememberPerSeriesPlaybackSpeed = try c.decodeIfPresent(Bool.self, forKey: .rememberPerSeriesPlaybackSpeed) ?? true
        rememberSubtitleSelection = try c.decodeIfPresent(Bool.self, forKey: .rememberSubtitleSelection) ?? true
        subtitleFontChoiceRaw = try c.decodeIfPresent(String.self, forKey: .subtitleFontChoiceRaw) ?? "system"
        subtitleInkHex = try c.decodeIfPresent(String.self, forKey: .subtitleInkHex) ?? "#FFFFFF"
        subtitleInkOpacity = min(max(try c.decodeIfPresent(Double.self, forKey: .subtitleInkOpacity) ?? 1.0, 0.35), 1.0)
        subtitleBoxHex = try c.decodeIfPresent(String.self, forKey: .subtitleBoxHex) ?? "#000000"
    }
}

struct MangaReaderDefaults: Codable, Equatable, Sendable {
    var readingMode: ReadingMode = .webtoon
    var tapZonePreset: TapZonePreset = .leftRight
    var backgroundRaw: String = "black"
    var orientationLock: MangaOrientationLock = .portrait
    var webtoonGap: Double = 0.0
    var horizontalPadding: Double = 0.0
    var smartInvert: Bool = false
    var enhanceUnsharp: Bool = false
    var autoCrop: Bool = false
    var keepScreenAwake: Bool = true
    var autoScrollSpeed: Double = 55.0
    var pagedAutoFlipSeconds: Double = 7.0
    /// Komikku-inspired configurable preload window (2...16 pages ahead, default 4 for instant first-page open).
    var preloadPagesAhead: Int = 4

    init(
        readingMode: ReadingMode = .webtoon,
        tapZonePreset: TapZonePreset = .leftRight,
        backgroundRaw: String = "black",
        orientationLock: MangaOrientationLock = .portrait,
        webtoonGap: Double = 0.0,
        horizontalPadding: Double = 0.0,
        smartInvert: Bool = false,
        enhanceUnsharp: Bool = false,
        autoCrop: Bool = false,
        keepScreenAwake: Bool = true,
        autoScrollSpeed: Double = 55.0,
        pagedAutoFlipSeconds: Double = 7.0,
        preloadPagesAhead: Int = 4
    ) {
        self.readingMode = readingMode
        self.tapZonePreset = tapZonePreset
        self.backgroundRaw = backgroundRaw
        self.orientationLock = orientationLock
        self.webtoonGap = min(max(webtoonGap, 0.0), 24.0)
        self.horizontalPadding = min(max(horizontalPadding, 0.0), 48.0)
        self.smartInvert = smartInvert
        self.enhanceUnsharp = enhanceUnsharp
        self.autoCrop = autoCrop
        self.keepScreenAwake = keepScreenAwake
        self.autoScrollSpeed = min(max(autoScrollSpeed, 16.0), 200.0)
        self.pagedAutoFlipSeconds = min(max(pagedAutoFlipSeconds, 2.0), 25.0)
        self.preloadPagesAhead = min(max(preloadPagesAhead, 2), 16)
    }

    enum CodingKeys: String, CodingKey {
        case readingMode, tapZonePreset, backgroundRaw, orientationLock
        case webtoonGap, horizontalPadding, smartInvert, enhanceUnsharp
        case autoCrop, keepScreenAwake, autoScrollSpeed, pagedAutoFlipSeconds, preloadPagesAhead
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        readingMode = try c.decodeIfPresent(ReadingMode.self, forKey: .readingMode) ?? .webtoon
        tapZonePreset = try c.decodeIfPresent(TapZonePreset.self, forKey: .tapZonePreset) ?? .leftRight
        backgroundRaw = try c.decodeIfPresent(String.self, forKey: .backgroundRaw) ?? "black"
        orientationLock = try c.decodeIfPresent(MangaOrientationLock.self, forKey: .orientationLock) ?? .portrait
        webtoonGap = min(max(try c.decodeIfPresent(Double.self, forKey: .webtoonGap) ?? 0.0, 0.0), 24.0)
        horizontalPadding = min(max(try c.decodeIfPresent(Double.self, forKey: .horizontalPadding) ?? 0.0, 0.0), 48.0)
        smartInvert = try c.decodeIfPresent(Bool.self, forKey: .smartInvert) ?? false
        enhanceUnsharp = try c.decodeIfPresent(Bool.self, forKey: .enhanceUnsharp) ?? false
        autoCrop = try c.decodeIfPresent(Bool.self, forKey: .autoCrop) ?? false
        keepScreenAwake = try c.decodeIfPresent(Bool.self, forKey: .keepScreenAwake) ?? true
        autoScrollSpeed = min(max(try c.decodeIfPresent(Double.self, forKey: .autoScrollSpeed) ?? 55.0, 16.0), 200.0)
        pagedAutoFlipSeconds = min(max(try c.decodeIfPresent(Double.self, forKey: .pagedAutoFlipSeconds) ?? 7.0, 2.0), 25.0)
        preloadPagesAhead = min(max(try c.decodeIfPresent(Int.self, forKey: .preloadPagesAhead) ?? 4, 2), 16)
    }
}

struct NovelReaderDefaults: Codable, Equatable, Sendable {
    /// Reading font size in points (`14...30 pt`, default `19 pt`) matching `NovelReaderView`.
    var fontScale: Double = 19.0
    var lineSpacing: Double = 8.0
    var textOpacity: Double = 1.0
    var pageMode: Bool = false
    var autoScrollSpeed: Double = 42.0
    var horizontalMargin: Double = 24.0
    var verticalMargin: Double = 20.0
    var translateEngineRaw: String = "aiGateway"
    var qtModeRaw: String = "pure"
    var qtAIFreedomPercent: Int = 50
    var ttsSpeed: Double = 1.0
    var ttsPitch: Double = 1.0
    var ttsDialogueModulation: Bool = true
    var ttsMixMusic: Bool = false
    var ttsUseGateway: Bool = false
    var autoStoryContextMemory: Bool = true

    init(
        fontScale: Double = 19.0,
        lineSpacing: Double = 8.0,
        textOpacity: Double = 1.0,
        pageMode: Bool = false,
        autoScrollSpeed: Double = 42.0,
        horizontalMargin: Double = 24.0,
        verticalMargin: Double = 20.0,
        translateEngineRaw: String = "aiGateway",
        qtModeRaw: String = "pure",
        qtAIFreedomPercent: Int = 50,
        ttsSpeed: Double = 1.0,
        ttsPitch: Double = 1.0,
        ttsDialogueModulation: Bool = true,
        ttsMixMusic: Bool = false,
        ttsUseGateway: Bool = false,
        autoStoryContextMemory: Bool = true
    ) {
        let normalizedFont = fontScale <= 3.0 ? fontScale * 19.0 : fontScale
        self.fontScale = min(max(normalizedFont, 14.0), 30.0)
        self.lineSpacing = min(max(lineSpacing, 2.0), 22.0)
        self.textOpacity = min(max(textOpacity, 0.55), 1.0)
        self.pageMode = pageMode
        self.autoScrollSpeed = min(max(autoScrollSpeed, 12.0), 160.0)
        self.horizontalMargin = min(max(horizontalMargin, 8.0), 56.0)
        self.verticalMargin = min(max(verticalMargin, 8.0), 64.0)
        self.translateEngineRaw = translateEngineRaw
        self.qtModeRaw = qtModeRaw
        self.qtAIFreedomPercent = min(max(qtAIFreedomPercent, 0), 100)
        self.ttsSpeed = min(max(ttsSpeed, 0.5), 2.2)
        self.ttsPitch = min(max(ttsPitch, 0.6), 1.5)
        self.ttsDialogueModulation = ttsDialogueModulation
        self.ttsMixMusic = ttsMixMusic
        self.ttsUseGateway = ttsUseGateway
        self.autoStoryContextMemory = autoStoryContextMemory
    }

    enum CodingKeys: String, CodingKey {
        case fontScale, lineSpacing, textOpacity, pageMode, autoScrollSpeed
        case horizontalMargin, verticalMargin
        case translateEngineRaw, translateModeRaw, qtModeRaw, qtAIFreedomPercent
        case ttsSpeed, ttsPitch, ttsDialogueModulation, ttsMixMusic, ttsUseGateway
        case autoStoryContextMemory
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawFont = try c.decodeIfPresent(Double.self, forKey: .fontScale) ?? 19.0
        let normalizedFont = rawFont <= 3.0 ? rawFont * 19.0 : rawFont
        fontScale = min(max(normalizedFont, 14.0), 30.0)
        lineSpacing = min(max(try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? 8.0, 2.0), 22.0)
        textOpacity = min(max(try c.decodeIfPresent(Double.self, forKey: .textOpacity) ?? 1.0, 0.55), 1.0)
        pageMode = try c.decodeIfPresent(Bool.self, forKey: .pageMode) ?? false
        autoScrollSpeed = min(max(try c.decodeIfPresent(Double.self, forKey: .autoScrollSpeed) ?? 42.0, 12.0), 160.0)
        horizontalMargin = min(max(try c.decodeIfPresent(Double.self, forKey: .horizontalMargin) ?? 24.0, 8.0), 56.0)
        verticalMargin = min(max(try c.decodeIfPresent(Double.self, forKey: .verticalMargin) ?? 20.0, 8.0), 64.0)
        translateEngineRaw = try c.decodeIfPresent(String.self, forKey: .translateEngineRaw)
            ?? (try c.decodeIfPresent(String.self, forKey: .translateModeRaw))
            ?? "aiGateway"
        qtModeRaw = try c.decodeIfPresent(String.self, forKey: .qtModeRaw) ?? "pure"
        qtAIFreedomPercent = min(max(try c.decodeIfPresent(Int.self, forKey: .qtAIFreedomPercent) ?? 50, 0), 100)
        ttsSpeed = min(max(try c.decodeIfPresent(Double.self, forKey: .ttsSpeed) ?? 1.0, 0.5), 2.2)
        ttsPitch = min(max(try c.decodeIfPresent(Double.self, forKey: .ttsPitch) ?? 1.0, 0.6), 1.5)
        ttsDialogueModulation = try c.decodeIfPresent(Bool.self, forKey: .ttsDialogueModulation) ?? true
        ttsMixMusic = try c.decodeIfPresent(Bool.self, forKey: .ttsMixMusic) ?? false
        ttsUseGateway = try c.decodeIfPresent(Bool.self, forKey: .ttsUseGateway) ?? false
        autoStoryContextMemory = try c.decodeIfPresent(Bool.self, forKey: .autoStoryContextMemory) ?? true
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(fontScale, forKey: .fontScale)
        try c.encode(lineSpacing, forKey: .lineSpacing)
        try c.encode(textOpacity, forKey: .textOpacity)
        try c.encode(pageMode, forKey: .pageMode)
        try c.encode(autoScrollSpeed, forKey: .autoScrollSpeed)
        try c.encode(horizontalMargin, forKey: .horizontalMargin)
        try c.encode(verticalMargin, forKey: .verticalMargin)
        try c.encode(translateEngineRaw, forKey: .translateEngineRaw)
        try c.encode(qtModeRaw, forKey: .qtModeRaw)
        try c.encode(qtAIFreedomPercent, forKey: .qtAIFreedomPercent)
        try c.encode(ttsSpeed, forKey: .ttsSpeed)
        try c.encode(ttsPitch, forKey: .ttsPitch)
        try c.encode(ttsDialogueModulation, forKey: .ttsDialogueModulation)
        try c.encode(ttsMixMusic, forKey: .ttsMixMusic)
        try c.encode(ttsUseGateway, forKey: .ttsUseGateway)
        try c.encode(autoStoryContextMemory, forKey: .autoStoryContextMemory)
    }
}

// MARK: - Root Tab Menu Ordering & Alternate App Icons

enum MeineRootTab: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case home = "home"
    case vault = "vault"
    case recents = "recents"
    case tools = "tools"
    case settings = "settings"

    var id: String { rawValue }

    var legacyTag: Int {
        switch self {
        case .home: return 0
        case .vault: return 1
        case .recents: return 2
        case .settings: return 3
        case .tools: return 4
        }
    }

    static func fromLegacyTag(_ tag: Int) -> MeineRootTab {
        switch tag {
        case 0: return .home
        case 1: return .vault
        case 2: return .recents
        case 3: return .settings
        case 4: return .tools
        default: return .home
        }
    }

    var title: String {
        switch self {
        case .home: return "Nguồn"
        case .vault: return "Thư viện"
        case .recents: return "Tiến trình"
        case .tools: return "Ổ dịch thuật"
        case .settings: return "Cài đặt"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "square.grid.2x2"
        case .vault: return "books.vertical"
        case .recents: return "clock.arrow.circlepath"
        case .tools: return "character.bubble"
        case .settings: return "gearshape"
        }
    }

    var activeSymbol: String {
        switch self {
        case .home: return "square.grid.2x2.fill"
        case .vault: return "books.vertical.fill"
        case .recents: return "clock.arrow.circlepath"
        case .tools: return "character.bubble.fill"
        case .settings: return "gearshape.fill"
        }
    }

    var canBeHidden: Bool {
        self != .settings && self != .home
    }

    static let defaultOrder: [MeineRootTab] = [.home, .vault, .recents, .tools, .settings]
}

enum MeineAlternateAppIcon: String, CaseIterable, Identifiable, Codable, Sendable {
    case primary = "AppIcon"
    case tet = "AppIconTet"
    case christmas = "AppIconChristmas"
    case goat = "AppIconGoat"
    case midnight = "AppIconMidnight"
    case obsidianGold = "AppIconObsidianGold"
    case sakura = "AppIconSakura"
    case emerald = "AppIconEmerald"
    case sunset = "AppIconSunset"
    case liquidGlass = "AppIconLiquidGlass"
    case monochrome = "AppIconMonochrome"

    var id: String { rawValue }

    /// Pass directly to `UIApplication.shared.setAlternateIconName(_:)`.
    var alternateIconName: String? {
        self == .primary ? nil : rawValue
    }

    var displayName: String {
        switch self {
        case .primary: return "Mặc định"
        case .tet: return "Tết Nguyên Đán"
        case .christmas: return "Giáng Sinh"
        case .goat: return "Dê Cách Điệu"
        case .midnight: return "Đêm OLED"
        case .obsidianGold: return "Vàng Đen"
        case .sakura: return "Hồng Anh Đào"
        case .emerald: return "Ngọc Lục Bảo"
        case .sunset: return "Hoàng Hôn"
        case .liquidGlass: return "Kính Sương"
        case .monochrome: return "Tối Giản"
        }
    }

    var previewAssetName: String {
        self == .primary ? "AppIconDefaultPreview" : "\(rawValue)Preview"
    }
}

struct ShortsPlayerDefaults: Codable, Equatable, Sendable {
    var autoScrollNext: Bool = true
    var cleanMode: Bool = false

    init(autoScrollNext: Bool = true, cleanMode: Bool = false) {
        self.autoScrollNext = autoScrollNext
        self.cleanMode = cleanMode
    }

    enum CodingKeys: String, CodingKey {
        case autoScrollNext, cleanMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        autoScrollNext = try c.decodeIfPresent(Bool.self, forKey: .autoScrollNext) ?? true
        cleanMode = try c.decodeIfPresent(Bool.self, forKey: .cleanMode) ?? false
    }
}
