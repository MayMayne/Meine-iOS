import Foundation

enum MediaKind: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case novel, manga, music, cinema, shortFilm, shorts
    var id: String { rawValue }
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

struct SourceDesignTheme: Codable, Hashable, Sendable {
    var eyebrow: String?
    var tagline: String?
    var iconSymbol: String?
    var accentHex: String?
    var backgroundHex: String?
    var surfaceHex: String?
    var inkHex: String?
    var fontStyle: String?       // "editorialSerif", "cleanSans", "rounded", "monoTech"
    var cardStyle: String?       // "editorial", "glass", "compactList", "minimal"
    var defaultLayout: String?   // "auto", "sdui", "editorial", "trackList", "grid2", "grid3"
    var heroBannerURL: String?
    var cornerRadius: Double?

    init(
        eyebrow: String? = nil,
        tagline: String? = nil,
        iconSymbol: String? = nil,
        accentHex: String? = nil,
        backgroundHex: String? = nil,
        surfaceHex: String? = nil,
        inkHex: String? = nil,
        fontStyle: String? = nil,
        cardStyle: String? = nil,
        defaultLayout: String? = nil,
        heroBannerURL: String? = nil,
        cornerRadius: Double? = nil
    ) {
        self.eyebrow = eyebrow
        self.tagline = tagline
        self.iconSymbol = iconSymbol
        self.accentHex = accentHex
        self.backgroundHex = backgroundHex
        self.surfaceHex = surfaceHex
        self.inkHex = inkHex
        self.fontStyle = fontStyle
        self.cardStyle = cardStyle
        self.defaultLayout = defaultLayout
        self.heroBannerURL = heroBannerURL
        self.cornerRadius = cornerRadius
    }
}

enum MergedHomeTemplate: String, Codable, CaseIterable, Identifiable, Sendable {
    case shelf
    case catalog
    case gallery
    case editorial

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shelf: return "Kệ theo nguồn"
        case .catalog: return "Danh mục nhanh"
        case .gallery: return "Lưới triển lãm"
        case .editorial: return "Tạp chí Xyris"
        }
    }

    var subtitle: String {
        switch self {
        case .shelf: return "Giữ từng hàng riêng cho mỗi nguồn kèm tìm kiếm chung"
        case .catalog: return "Danh sách mảnh tốc độ cao, gắn nhãn nguồn rõ ràng"
        case .gallery: return "Lưới bìa trực quan lọc nhanh theo loại media & nguồn"
        case .editorial: return "Trình bày thẻ nổi 3D và tiêu đề Serif nổi bật"
        }
    }

    var symbol: String {
        switch self {
        case .shelf: return "rectangle.stack"
        case .catalog: return "list.bullet.rectangle"
        case .gallery: return "square.grid.2x2"
        case .editorial: return "sparkles.rectangle.stack"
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

    init(
        id: String,
        label: String,
        formatRaw: String,
        url: String? = nil,
        inlineText: String? = nil,
        isEmbedded: Bool = false
    ) {
        self.id = id
        self.label = label
        self.formatRaw = formatRaw
        self.url = url
        self.inlineText = inlineText
        self.isEmbedded = isEmbedded
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, formatRaw, url, inlineText, isEmbedded
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.label = try c.decode(String.self, forKey: .label)
        self.formatRaw = try c.decode(String.self, forKey: .formatRaw)
        self.url = try c.decodeIfPresent(String.self, forKey: .url)
        self.inlineText = try c.decodeIfPresent(String.self, forKey: .inlineText)
        self.isEmbedded = try c.decodeIfPresent(Bool.self, forKey: .isEmbedded) ?? false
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
    var episode: Int?
    var episodeTotal: Int?

    init(
        id: String,
        title: String,
        subtitle: String,
        kind: MediaKind,
        symbol: String,
        streamURL: String? = nil,
        coverURL: String? = nil,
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
        episode: Int? = nil,
        episodeTotal: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.symbol = symbol
        self.streamURL = streamURL
        self.coverURL = coverURL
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
        self.episode = episode
        self.episodeTotal = episodeTotal
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, subtitle, kind, symbol, streamURL, coverURL, rating, badge, tags, mirrors
        case localArchivePath, chapters, pageURLs, lyrics, lyricsURL, lyricOptions, subtitles, subtitleURL
        case duration, artist, album, seriesID, episode, episodeTotal
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        kind = try c.decode(MediaKind.self, forKey: .kind)
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? kind.symbol
        streamURL = try c.decodeIfPresent(String.self, forKey: .streamURL)
        coverURL = try c.decodeIfPresent(String.self, forKey: .coverURL)
        rating = try c.decodeIfPresent(Double.self, forKey: .rating)
        badge = try c.decodeIfPresent(String.self, forKey: .badge)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        mirrors = try c.decodeIfPresent([String].self, forKey: .mirrors) ?? []
        localArchivePath = try c.decodeIfPresent(String.self, forKey: .localArchivePath)
        chapters = try c.decodeIfPresent([TextChapter].self, forKey: .chapters) ?? []
        pageURLs = try c.decodeIfPresent([String].self, forKey: .pageURLs) ?? []
        lyrics = try c.decodeIfPresent(String.self, forKey: .lyrics)
        lyricsURL = try c.decodeIfPresent(String.self, forKey: .lyricsURL)
        lyricOptions = try c.decodeIfPresent([LyricTrackOption].self, forKey: .lyricOptions) ?? []
        subtitles = try c.decodeIfPresent(String.self, forKey: .subtitles)
        subtitleURL = try c.decodeIfPresent(String.self, forKey: .subtitleURL)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        artist = try c.decodeIfPresent(String.self, forKey: .artist)
        album = try c.decodeIfPresent(String.self, forKey: .album)
        seriesID = try c.decodeIfPresent(String.self, forKey: .seriesID)
        episode = try c.decodeIfPresent(Int.self, forKey: .episode)
        episodeTotal = try c.decodeIfPresent(Int.self, forKey: .episodeTotal)
    }
}

enum RepeatMode: String, Codable, Sendable, Hashable, CaseIterable {
    case off, one, all
}

enum ProgressPayload: Equatable, Codable, Sendable {
    case cinema(current: Duration, duration: Duration, completed: Bool)
    case music(seconds: Double, trackID: String, repeatMode: RepeatMode, shuffle: Bool)
    case mangaPaged(page: Int, total: Int)
    case mangaWebtoon(yOffset: Double)
    case novel(chapterID: String, paragraphIndex: Int, workPercent: Double)
}

struct ProgressSnapshot: Equatable, Codable, Sendable {
    var ref: MediaRef
    var updatedAt: Date
    var payload: ProgressPayload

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
        case .music, .mangaWebtoon:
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
    var autoSkipIntro: Bool
    var autoNextOnOutro: Bool

    init(
        seriesKey: String,
        introStart: Double? = nil,
        introEnd: Double? = nil,
        outroOffsetFromEnd: Double? = nil,
        autoSkipIntro: Bool = true,
        autoNextOnOutro: Bool = true
    ) {
        self.seriesKey = seriesKey
        self.introStart = introStart
        self.introEnd = introEnd
        self.outroOffsetFromEnd = outroOffsetFromEnd
        self.autoSkipIntro = autoSkipIntro
        self.autoNextOnOutro = autoNextOnOutro
    }

    var hasIntroRange: Bool {
        guard let end = introEnd, end > 1 else { return false }
        let start = max(0, introStart ?? 0)
        return end > start + 1
    }

    var hasOutroMarker: Bool {
        guard let offset = outroOffsetFromEnd else { return false }
        return offset >= 5
    }
}

/// Real-time cinema audio soundstage presets applied cleanly to video playback.
enum CinemaAudioMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case dialogueBoost
    case cinemaSurround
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
        case .dialogueBoost: return "Rõ thoại"
        case .cinemaSurround: return "Rạp phim"
        case .actionBass: return "Hành động"
        case .nightMode: return "Ban đêm"
        }
    }

    var symbol: String {
        switch self {
        case .standard: return "speaker.wave.2"
        case .dialogueBoost: return "waveform.badge.mic"
        case .cinemaSurround: return "theatermasks.fill"
        case .actionBass: return "flame.fill"
        case .nightMode: return "moon.stars.fill"
        }
    }

    var detail: String {
        switch self {
        case .standard: return "Âm thanh nguyên bản cân bằng theo bản phối gốc của phim."
        case .dialogueBoost: return "Đẩy rõ dải giọng nói 1–4 kHz, giảm ù nền để nghe rõ lời nhân vật."
        case .cinemaSurround: return "Âm trường rạp ấm sâu: tăng trầm 90 Hz và độ thoáng dải cao."
        case .actionBass: return "Tăng lực dải siêu trầm cho cảnh hành động, cháy nổ giàu uy lực."
        case .nightMode: return "Nén đỉnh tiếng nổ lớn và nâng thoại nhỏ để xem ban đêm êm tai."
        }
    }
}

struct PhoneticRule: Codable, Hashable, Sendable, Identifiable {
    var id: String { "\(source)->\(replacement)" }
    var source: String
    var replacement: String
}

struct CustomFontRecord: Codable, Hashable, Sendable, Identifiable {
    var id: String { postScriptName }
    var displayName: String
    var postScriptName: String
    var fileName: String
    var vietnameseCoverage: Double
    var supportsVietnamese: Bool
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
}

enum MeineError: Error, Equatable {
    case invalidSource
    case locked
    case notFound
    case transport(String)
}
