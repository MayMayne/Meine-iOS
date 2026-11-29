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
    var subtitles: String?
    var duration: Double?
    var artist: String?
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
        subtitles: String? = nil,
        duration: Double? = nil,
        artist: String? = nil,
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
        self.subtitles = subtitles
        self.duration = duration
        self.artist = artist
        self.seriesID = seriesID
        self.episode = episode
        self.episodeTotal = episodeTotal
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, subtitle, kind, symbol, streamURL, coverURL, rating, badge, tags, mirrors
        case localArchivePath, chapters, pageURLs, lyrics, subtitles, duration, artist, seriesID, episode, episodeTotal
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
        subtitles = try c.decodeIfPresent(String.self, forKey: .subtitles)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        artist = try c.decodeIfPresent(String.self, forKey: .artist)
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
    var customPrompt: String
    var negative: [String]

    init(
        storyID: String,
        glossary: [String: String] = [:],
        glossaryEntries: [GlossaryEntry] = [],
        genrePrompt: String = "",
        customPrompt: String = "",
        negative: [String] = []
    ) {
        self.storyID = storyID
        self.glossary = glossary
        self.glossaryEntries = glossaryEntries
        self.genrePrompt = genrePrompt
        self.customPrompt = customPrompt
        self.negative = negative
    }

    private enum CodingKeys: String, CodingKey {
        case storyID, glossary, glossaryEntries, genrePrompt, customPrompt, negative
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        storyID = try c.decode(String.self, forKey: .storyID)
        glossary = try c.decodeIfPresent([String: String].self, forKey: .glossary) ?? [:]
        glossaryEntries = try c.decodeIfPresent([GlossaryEntry].self, forKey: .glossaryEntries) ?? []
        genrePrompt = try c.decodeIfPresent(String.self, forKey: .genrePrompt) ?? ""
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
        StoryAIContext(storyID: storyID, glossary: [:], glossaryEntries: [], genrePrompt: "", customPrompt: "", negative: [])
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
}

enum MeineError: Error, Equatable {
    case invalidSource
    case locked
    case notFound
    case transport(String)
}
