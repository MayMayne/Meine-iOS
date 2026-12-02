import Foundation

enum UpstreamKind: String, Codable, Sendable {
    case scraper, rest, graphql, googleDrivePublic, oneDrive, dropbox, webdav, local

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = (try? c.decode(String.self))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let exact = UpstreamKind(rawValue: raw) {
            self = exact
            return
        }
        switch raw.lowercased() {
        case "rest", "api", "http", "https", "json", "dynamic", "dynamicapi", "dynamic_api", "dynamic-api":
            self = .rest
        case "scraper", "html", "web", "scrape", "regex":
            self = .scraper
        case "graphql", "gql":
            self = .graphql
        case "googledrivepublic", "googledrive", "google_drive", "google-drive", "gdrive", "drive":
            self = .googleDrivePublic
        case "onedrive", "one_drive":
            self = .oneDrive
        case "dropbox":
            self = .dropbox
        case "webdav", "dav", "nas":
            self = .webdav
        case "local", "folder", "files":
            self = .local
        default:
            self = .rest
        }
    }
}

struct UpstreamDescriptor: Codable, Sendable, Equatable {
    var id: String
    var kind: UpstreamKind
    var config: JSONValue

    init(id: String, kind: UpstreamKind, config: JSONValue) {
        self.id = id
        self.kind = kind
        self.config = config
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, type, config
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedKind: UpstreamKind
        if let k = try? c.decodeIfPresent(UpstreamKind.self, forKey: .kind) {
            decodedKind = k
        } else if let t = try? c.decodeIfPresent(UpstreamKind.self, forKey: .type) {
            decodedKind = t
        } else {
            decodedKind = .rest
        }
        kind = decodedKind
        let decodedID = (try? c.decodeIfPresent(String.self, forKey: .id))?.trimmingCharacters(in: .whitespacesAndNewlines)
        id = (decodedID?.isEmpty == false) ? decodedID! : "upstream-\(decodedKind.rawValue)"

        if let explicitConfig = try? c.decodeIfPresent(JSONValue.self, forKey: .config), explicitConfig != .null {
            config = explicitConfig
        } else if let whole = try? JSONValue(from: decoder), case .object(var dict) = whole {
            // Allow flat upstream objects (e.g. { "kind": "rest", "url": "...", "searchURL": "...", "mapping": {...} })
            dict.removeValue(forKey: "id")
            dict.removeValue(forKey: "kind")
            dict.removeValue(forKey: "type")
            config = .object(dict)
        } else {
            config = .object([:])
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(config, forKey: .config)
    }
}

struct SDUIStatItem: Codable, Hashable, Sendable {
    var label: String
    var value: String
}

struct SourceManifest: Codable, Sendable, Equatable, Identifiable {
    var id: SourceID
    var name: String
    var version: String
    var updateURL: URL?
    var etag: String?
    var passwordProtected: Bool
    var design: SourceDesignTheme?
    var upstreams: [UpstreamDescriptor]
    var mirrors: [URL]
    var home: SDUINode?
    var catalog: [CatalogItem]

    init(
        id: SourceID,
        name: String,
        version: String = "1",
        updateURL: URL? = nil,
        etag: String? = nil,
        passwordProtected: Bool = false,
        design: SourceDesignTheme? = nil,
        upstreams: [UpstreamDescriptor] = [],
        mirrors: [URL] = [],
        home: SDUINode? = nil,
        catalog: [CatalogItem] = []
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.updateURL = updateURL
        self.etag = etag
        self.passwordProtected = passwordProtected
        self.design = design
        self.upstreams = upstreams
        self.mirrors = mirrors
        self.home = home
        self.catalog = catalog
    }

    /// True if at least one upstream defines a live remote `searchURL` (REST dynamic API or web scraper search).
    var hasLiveAPISearch: Bool {
        upstreams.contains { up in
            let s = up.config["searchURL"]?.string
                ?? up.config["searchUrl"]?.string
                ?? up.config["search_url"]?.string
            return (s?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        }
    }

    /// True if this manifest fetches its catalog dynamically from a REST/Scraper/Drive upstream.
    var hasDynamicUpstream: Bool {
        upstreams.contains { up in
            switch up.kind {
            case .rest, .scraper, .googleDrivePublic, .graphql:
                return true
            default:
                return false
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, title, version, updateURL, etag, passwordProtected, design, upstreams, api, mirrors, home, catalog, items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        let rawName = (try? c.decodeIfPresent(String.self, forKey: .name))
            ?? (try? c.decodeIfPresent(String.self, forKey: .title))
            ?? ""
        let rawID: String = {
            if let sid = try? c.decodeIfPresent(SourceID.self, forKey: .id), !sid.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return sid.rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let intID = try? c.decodeIfPresent(Int.self, forKey: .id) {
                return "source.\(intID)"
            }
            let slug = rawName
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
                .lowercased()
                .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            return slug.isEmpty ? "" : "custom.\(slug)"
        }()

        let cleanName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawID.isEmpty || !cleanName.isEmpty else {
            throw DecodingError.keyNotFound(
                CodingKeys.id,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Nguồn JSON cần có ít nhất trường 'id' hoặc 'name'.")
            )
        }
        id = SourceID(rawValue: rawID.isEmpty ? "custom.\(UUID().uuidString.prefix(8))" : rawID)
        name = cleanName.isEmpty ? id.rawValue : cleanName

        if let vStr = try? c.decodeIfPresent(String.self, forKey: .version), !vStr.isEmpty {
            version = vStr
        } else if let vInt = try? c.decodeIfPresent(Int.self, forKey: .version) {
            version = String(vInt)
        } else if let vDbl = try? c.decodeIfPresent(Double.self, forKey: .version) {
            version = String(vDbl)
        } else {
            version = "1"
        }

        if let rawUpdate = try? c.decodeIfPresent(String.self, forKey: .updateURL) {
            let trimmed = rawUpdate.trimmingCharacters(in: .whitespacesAndNewlines)
            updateURL = trimmed.isEmpty ? nil : URL(string: trimmed)
        } else {
            updateURL = try? c.decodeIfPresent(URL.self, forKey: .updateURL)
        }

        etag = try? c.decodeIfPresent(String.self, forKey: .etag)
        passwordProtected = (try? c.decodeIfPresent(Bool.self, forKey: .passwordProtected)) ?? false
        design = try? c.decodeIfPresent(SourceDesignTheme.self, forKey: .design)

        var parsedUpstreams = (try? c.decodeIfPresent([UpstreamDescriptor].self, forKey: .upstreams)) ?? []
        // Convenience top-level `"api": { "listURL": "...", "searchURL": "...", "mapping": {...} }`
        if let apiConfig = try? c.decodeIfPresent(JSONValue.self, forKey: .api), case .object(let dict) = apiConfig, !dict.isEmpty {
            parsedUpstreams.append(UpstreamDescriptor(id: "dynamic-api", kind: .rest, config: apiConfig))
        }
        upstreams = parsedUpstreams

        if let rawMirrors = try? c.decodeIfPresent([String].self, forKey: .mirrors) {
            mirrors = rawMirrors.compactMap { str in
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : URL(string: trimmed)
            }
        } else {
            mirrors = (try? c.decodeIfPresent([URL].self, forKey: .mirrors)) ?? []
        }

        home = try? c.decodeIfPresent(SDUINode.self, forKey: .home)

        if c.contains(.catalog) {
            catalog = (try c.decodeIfPresent([CatalogItem].self, forKey: .catalog)) ?? []
        } else if c.contains(.items) {
            catalog = (try c.decodeIfPresent([CatalogItem].self, forKey: .items)) ?? []
        } else {
            catalog = []
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(version, forKey: .version)
        try c.encodeIfPresent(updateURL, forKey: .updateURL)
        try c.encodeIfPresent(etag, forKey: .etag)
        try c.encode(passwordProtected, forKey: .passwordProtected)
        try c.encodeIfPresent(design, forKey: .design)
        try c.encode(upstreams, forKey: .upstreams)
        try c.encode(mirrors, forKey: .mirrors)
        try c.encodeIfPresent(home, forKey: .home)
        try c.encode(catalog, forKey: .catalog)
    }
}

struct SDUITabPage: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var title: String
    var symbol: String?
    var children: [SDUINode]

    private enum CodingKeys: String, CodingKey {
        case id, title, symbol, children
    }

    init(id: String? = nil, title: String, symbol: String? = nil, children: [SDUINode]) {
        self.id = id ?? title.lowercased().replacingOccurrences(of: " ", with: "-")
        self.title = title
        self.symbol = symbol
        self.children = children
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedTitle = try c.decodeIfPresent(String.self, forKey: .title) ?? "Tab"
        self.title = decodedTitle
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? decodedTitle
        self.symbol = try c.decodeIfPresent(String.self, forKey: .symbol)
        self.children = try c.decodeIfPresent([SDUINode].self, forKey: .children) ?? []
    }
}

indirect enum SDUINode: Codable, Sendable, Equatable {
    case vStack(children: [SDUINode], spacing: Double?)
    case hStack(children: [SDUINode], spacing: Double?)
    case zStack(children: [SDUINode])
    case scroll(axis: String, child: SDUINode)
    case glassCard(children: [SDUINode], cornerRadius: Double?)
    case text(value: String)
    case styledText(value: String, style: String?, colorHex: String?)
    case symbol(name: String)
    case mediaCard(itemID: String)
    case hero(itemIDs: [String], aspectRatio: Double?)
    case deckCarousel(itemIDs: [String])
    case editorialHeader(eyebrow: String?, title: String, subtitle: String?, align: String?)
    case sectionHeader(indexLabel: String?, title: String, subtitle: String?)
    case trackList(itemIDs: [String], showArtwork: Bool?)
    case statBar(items: [SDUIStatItem])
    case bannerCard(title: String, subtitle: String?, imageURL: String?, badge: String?, itemID: String?)
    case parallaxBanner(itemID: String, height: Double?)
    case segmentedPills(categories: [String])
    case filterSheetTrigger(label: String, tags: [String])
    case grid(columns: Int, children: [SDUINode])
    // SDUI v2 creative source-owner blocks
    case workShelf(title: String?, kind: String?, tag: String?, limit: Int?)
    case workGrid(columns: Int, kind: String?, tag: String?, limit: Int?)
    case bentoShowcase(itemIDs: [String])
    case spotlightHero(itemID: String?, height: Double?)
    case sourceTabs(tabs: [SDUITabPage])
    case continueRail(title: String?)
    case customBanner(title: String, subtitle: String?, imageURL: String?, accentHex: String?, actionItemID: String?)
    case genreStrip(genres: [String])
    case divider
    case spacer
    case unknown(type: String)

    private enum CodingKeys: String, CodingKey {
        case type, children, child, spacing, axis, cornerRadius, value, name
        case itemID, itemIDs, aspectRatio, height, categories, label, tags, columns
        case eyebrow, title, subtitle, align, indexLabel, showArtwork, items, style, colorHex, imageURL, badge
        case kind, tag, limit, tabs, accentHex, actionItemID, genres
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        let type = try box.decode(String.self, forKey: .type)
        switch type {
        case "vStack", "VStack":
            self = .vStack(
                children: try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? [],
                spacing: try box.decodeIfPresent(Double.self, forKey: .spacing)
            )
        case "hStack", "HStack":
            self = .hStack(
                children: try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? [],
                spacing: try box.decodeIfPresent(Double.self, forKey: .spacing)
            )
        case "zStack", "ZStack":
            self = .zStack(children: try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? [])
        case "scroll", "ScrollContainer":
            let axis = try box.decodeIfPresent(String.self, forKey: .axis) ?? "horizontal"
            if let child = try box.decodeIfPresent(SDUINode.self, forKey: .child) {
                self = .scroll(axis: axis, child: child)
            } else {
                let children = try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? []
                self = .scroll(axis: axis, child: axis == "vertical" ? .vStack(children: children, spacing: 12) : .hStack(children: children, spacing: 12))
            }
        case "glassCard", "GlassCard":
            self = .glassCard(
                children: try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? [],
                cornerRadius: try box.decodeIfPresent(Double.self, forKey: .cornerRadius)
            )
        case "text":
            self = .text(value: try box.decodeIfPresent(String.self, forKey: .value) ?? "")
        case "styledText", "StyledText":
            self = .styledText(
                value: try box.decodeIfPresent(String.self, forKey: .value) ?? "",
                style: try box.decodeIfPresent(String.self, forKey: .style),
                colorHex: try box.decodeIfPresent(String.self, forKey: .colorHex)
            )
        case "symbol":
            self = .symbol(name: try box.decodeIfPresent(String.self, forKey: .name) ?? "circle")
        case "mediaCard", "MediaCard":
            self = .mediaCard(itemID: try box.decodeIfPresent(String.self, forKey: .itemID) ?? "")
        case "hero", "heroCarousel", "HeroCarousel":
            self = .hero(
                itemIDs: try box.decodeIfPresent([String].self, forKey: .itemIDs) ?? [],
                aspectRatio: try box.decodeIfPresent(Double.self, forKey: .aspectRatio)
            )
        case "deckCarousel", "DeckCarousel", "CardDeck":
            self = .deckCarousel(itemIDs: try box.decodeIfPresent([String].self, forKey: .itemIDs) ?? [])
        case "editorialHeader", "EditorialHeader":
            self = .editorialHeader(
                eyebrow: try box.decodeIfPresent(String.self, forKey: .eyebrow),
                title: try box.decodeIfPresent(String.self, forKey: .title) ?? "",
                subtitle: try box.decodeIfPresent(String.self, forKey: .subtitle),
                align: try box.decodeIfPresent(String.self, forKey: .align)
            )
        case "sectionHeader", "SectionHeader":
            self = .sectionHeader(
                indexLabel: try box.decodeIfPresent(String.self, forKey: .indexLabel),
                title: try box.decodeIfPresent(String.self, forKey: .title) ?? "",
                subtitle: try box.decodeIfPresent(String.self, forKey: .subtitle)
            )
        case "trackList", "TrackList":
            self = .trackList(
                itemIDs: try box.decodeIfPresent([String].self, forKey: .itemIDs) ?? [],
                showArtwork: try box.decodeIfPresent(Bool.self, forKey: .showArtwork)
            )
        case "statBar", "StatBar":
            self = .statBar(items: try box.decodeIfPresent([SDUIStatItem].self, forKey: .items) ?? [])
        case "bannerCard", "BannerCard":
            self = .bannerCard(
                title: try box.decodeIfPresent(String.self, forKey: .title) ?? "",
                subtitle: try box.decodeIfPresent(String.self, forKey: .subtitle),
                imageURL: try box.decodeIfPresent(String.self, forKey: .imageURL),
                badge: try box.decodeIfPresent(String.self, forKey: .badge),
                itemID: try box.decodeIfPresent(String.self, forKey: .itemID)
            )
        case "parallaxBanner", "ParallaxBanner":
            self = .parallaxBanner(
                itemID: try box.decodeIfPresent(String.self, forKey: .itemID) ?? "",
                height: try box.decodeIfPresent(Double.self, forKey: .height)
            )
        case "segmentedPills", "SegmentedPills":
            self = .segmentedPills(categories: try box.decodeIfPresent([String].self, forKey: .categories) ?? [])
        case "filterSheetTrigger", "FilterSheetTrigger":
            self = .filterSheetTrigger(
                label: try box.decodeIfPresent(String.self, forKey: .label) ?? "Lọc",
                tags: try box.decodeIfPresent([String].self, forKey: .tags) ?? []
            )
        case "grid", "DynamicGrid":
            let cols = try box.decodeIfPresent(Int.self, forKey: .columns) ?? 2
            self = .grid(
                columns: min(6, max(1, cols)),
                children: try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? []
            )
        case "workShelf", "WorkShelf":
            self = .workShelf(
                title: try box.decodeIfPresent(String.self, forKey: .title),
                kind: try box.decodeIfPresent(String.self, forKey: .kind),
                tag: try box.decodeIfPresent(String.self, forKey: .tag),
                limit: try box.decodeIfPresent(Int.self, forKey: .limit)
            )
        case "workGrid", "WorkGrid":
            let cols = try box.decodeIfPresent(Int.self, forKey: .columns) ?? 2
            self = .workGrid(
                columns: min(4, max(1, cols)),
                kind: try box.decodeIfPresent(String.self, forKey: .kind),
                tag: try box.decodeIfPresent(String.self, forKey: .tag),
                limit: try box.decodeIfPresent(Int.self, forKey: .limit)
            )
        case "bentoShowcase", "BentoShowcase":
            self = .bentoShowcase(itemIDs: try box.decodeIfPresent([String].self, forKey: .itemIDs) ?? [])
        case "spotlightHero", "SpotlightHero":
            self = .spotlightHero(
                itemID: try box.decodeIfPresent(String.self, forKey: .itemID),
                height: try box.decodeIfPresent(Double.self, forKey: .height)
            )
        case "sourceTabs", "SourceTabs":
            self = .sourceTabs(tabs: try box.decodeIfPresent([SDUITabPage].self, forKey: .tabs) ?? [])
        case "continueRail", "ContinueRail":
            self = .continueRail(title: try box.decodeIfPresent(String.self, forKey: .title))
        case "customBanner", "CustomBanner":
            self = .customBanner(
                title: try box.decodeIfPresent(String.self, forKey: .title) ?? "",
                subtitle: try box.decodeIfPresent(String.self, forKey: .subtitle),
                imageURL: try box.decodeIfPresent(String.self, forKey: .imageURL),
                accentHex: try box.decodeIfPresent(String.self, forKey: .accentHex),
                actionItemID: try box.decodeIfPresent(String.self, forKey: .actionItemID) ?? box.decodeIfPresent(String.self, forKey: .itemID)
            )
        case "genreStrip", "GenreStrip":
            self = .genreStrip(genres: try box.decodeIfPresent([String].self, forKey: .genres) ?? box.decodeIfPresent([String].self, forKey: .categories) ?? [])
        case "divider", "Divider":
            self = .divider
        case "spacer":
            self = .spacer
        default:
            self = .unknown(type: type)
        }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .vStack(let children, let spacing):
            try box.encode("vStack", forKey: .type)
            try box.encode(children, forKey: .children)
            try box.encodeIfPresent(spacing, forKey: .spacing)
        case .hStack(let children, let spacing):
            try box.encode("hStack", forKey: .type)
            try box.encode(children, forKey: .children)
            try box.encodeIfPresent(spacing, forKey: .spacing)
        case .zStack(let children):
            try box.encode("zStack", forKey: .type)
            try box.encode(children, forKey: .children)
        case .scroll(let axis, let child):
            try box.encode("scroll", forKey: .type)
            try box.encode(axis, forKey: .axis)
            try box.encode(child, forKey: .child)
        case .glassCard(let children, let cornerRadius):
            try box.encode("glassCard", forKey: .type)
            try box.encode(children, forKey: .children)
            try box.encodeIfPresent(cornerRadius, forKey: .cornerRadius)
        case .text(let value):
            try box.encode("text", forKey: .type)
            try box.encode(value, forKey: .value)
        case .styledText(let value, let style, let colorHex):
            try box.encode("styledText", forKey: .type)
            try box.encode(value, forKey: .value)
            try box.encodeIfPresent(style, forKey: .style)
            try box.encodeIfPresent(colorHex, forKey: .colorHex)
        case .symbol(let name):
            try box.encode("symbol", forKey: .type)
            try box.encode(name, forKey: .name)
        case .mediaCard(let itemID):
            try box.encode("mediaCard", forKey: .type)
            try box.encode(itemID, forKey: .itemID)
        case .hero(let itemIDs, let aspectRatio):
            try box.encode("hero", forKey: .type)
            try box.encode(itemIDs, forKey: .itemIDs)
            try box.encodeIfPresent(aspectRatio, forKey: .aspectRatio)
        case .deckCarousel(let itemIDs):
            try box.encode("deckCarousel", forKey: .type)
            try box.encode(itemIDs, forKey: .itemIDs)
        case .editorialHeader(let eyebrow, let title, let subtitle, let align):
            try box.encode("editorialHeader", forKey: .type)
            try box.encodeIfPresent(eyebrow, forKey: .eyebrow)
            try box.encode(title, forKey: .title)
            try box.encodeIfPresent(subtitle, forKey: .subtitle)
            try box.encodeIfPresent(align, forKey: .align)
        case .sectionHeader(let indexLabel, let title, let subtitle):
            try box.encode("sectionHeader", forKey: .type)
            try box.encodeIfPresent(indexLabel, forKey: .indexLabel)
            try box.encode(title, forKey: .title)
            try box.encodeIfPresent(subtitle, forKey: .subtitle)
        case .trackList(let itemIDs, let showArtwork):
            try box.encode("trackList", forKey: .type)
            try box.encode(itemIDs, forKey: .itemIDs)
            try box.encodeIfPresent(showArtwork, forKey: .showArtwork)
        case .statBar(let items):
            try box.encode("statBar", forKey: .type)
            try box.encode(items, forKey: .items)
        case .bannerCard(let title, let subtitle, let imageURL, let badge, let itemID):
            try box.encode("bannerCard", forKey: .type)
            try box.encode(title, forKey: .title)
            try box.encodeIfPresent(subtitle, forKey: .subtitle)
            try box.encodeIfPresent(imageURL, forKey: .imageURL)
            try box.encodeIfPresent(badge, forKey: .badge)
            try box.encodeIfPresent(itemID, forKey: .itemID)
        case .parallaxBanner(let itemID, let height):
            try box.encode("parallaxBanner", forKey: .type)
            try box.encode(itemID, forKey: .itemID)
            try box.encodeIfPresent(height, forKey: .height)
        case .segmentedPills(let categories):
            try box.encode("segmentedPills", forKey: .type)
            try box.encode(categories, forKey: .categories)
        case .filterSheetTrigger(let label, let tags):
            try box.encode("filterSheetTrigger", forKey: .type)
            try box.encode(label, forKey: .label)
            try box.encode(tags, forKey: .tags)
        case .grid(let columns, let children):
            try box.encode("grid", forKey: .type)
            try box.encode(columns, forKey: .columns)
            try box.encode(children, forKey: .children)
        case .workShelf(let title, let kind, let tag, let limit):
            try box.encode("workShelf", forKey: .type)
            try box.encodeIfPresent(title, forKey: .title)
            try box.encodeIfPresent(kind, forKey: .kind)
            try box.encodeIfPresent(tag, forKey: .tag)
            try box.encodeIfPresent(limit, forKey: .limit)
        case .workGrid(let columns, let kind, let tag, let limit):
            try box.encode("workGrid", forKey: .type)
            try box.encode(columns, forKey: .columns)
            try box.encodeIfPresent(kind, forKey: .kind)
            try box.encodeIfPresent(tag, forKey: .tag)
            try box.encodeIfPresent(limit, forKey: .limit)
        case .bentoShowcase(let itemIDs):
            try box.encode("bentoShowcase", forKey: .type)
            try box.encode(itemIDs, forKey: .itemIDs)
        case .spotlightHero(let itemID, let height):
            try box.encode("spotlightHero", forKey: .type)
            try box.encodeIfPresent(itemID, forKey: .itemID)
            try box.encodeIfPresent(height, forKey: .height)
        case .sourceTabs(let tabs):
            try box.encode("sourceTabs", forKey: .type)
            try box.encode(tabs, forKey: .tabs)
        case .continueRail(let title):
            try box.encode("continueRail", forKey: .type)
            try box.encodeIfPresent(title, forKey: .title)
        case .customBanner(let title, let subtitle, let imageURL, let accentHex, let actionItemID):
            try box.encode("customBanner", forKey: .type)
            try box.encode(title, forKey: .title)
            try box.encodeIfPresent(subtitle, forKey: .subtitle)
            try box.encodeIfPresent(imageURL, forKey: .imageURL)
            try box.encodeIfPresent(accentHex, forKey: .accentHex)
            try box.encodeIfPresent(actionItemID, forKey: .actionItemID)
        case .genreStrip(let genres):
            try box.encode("genreStrip", forKey: .type)
            try box.encode(genres, forKey: .genres)
        case .divider:
            try box.encode("divider", forKey: .type)
        case .spacer:
            try box.encode("spacer", forKey: .type)
        case .unknown(let type):
            try box.encode(type, forKey: .type)
        }
    }
}

// MARK: - Work-First Grouping (Collapse Multi-Episode Series / Manga / Novels into 1 Clean Work Card)

struct CatalogWork: Identifiable, Hashable, Sendable {
    var id: String
    var sourceID: SourceID
    var title: String
    var subtitle: String
    var kind: MediaKind
    var coverURL: String?
    var backdropURL: String?
    var synopsis: String?
    var year: String?
    var status: String?
    var rating: Double?
    var director: String?
    var author: String?
    var cast: [String]
    var genres: [String]
    var tags: [String]
    var episodes: [CatalogItem]
    var detailURL: String?

    var primaryItem: CatalogItem { episodes[0] }
    var isEpisodicSeries: Bool { episodes.count > 1 }

    var chapterCount: Int {
        if kind == .novel {
            return max(episodes.first?.chapters.count ?? 0, episodes.count)
        }
        return episodes.count
    }

    var countBadge: String? {
        switch kind {
        case .cinema, .shortFilm:
            return episodes.count > 1 ? "\(episodes.count) tập" : primaryItem.badge
        case .manga:
            return episodes.count > 1 ? "\(episodes.count) chương" : primaryItem.badge
        case .novel:
            let ch = chapterCount
            return ch > 1 ? "\(ch) chương" : primaryItem.badge
        case .music, .shorts:
            return primaryItem.badge
        }
    }

    /// Cinema, short films, manga, and novels open the rich `WorkDetailView` first; music & vertical shorts play immediately.
    var shouldOpenDetailView: Bool {
        switch kind {
        case .cinema, .shortFilm, .manga, .novel:
            return true
        case .music, .shorts:
            return false
        }
    }
}

enum CatalogWorkGrouper {
    private static let seriesSuffixRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)\s*(?:[·•\-–—|:]\s*)?(?:tập|tap|chương|chuong|hồi|hoi|episode|ep\.?|chapter|ch\.?|part|phần|phan)\s*\d+.*$|\s+S\d{1,2}E\d{1,3}.*$"#
    )

    /// Strips episode / chapter suffixes (`· Tập 1`, `- Tập 02`, `Episode 1`, `Chương 3`, `S01E02`) to reveal the clean work title.
    static func normalizeSeriesTitle(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return raw }
        if let regex = seriesSuffixRegex {
            let ns = trimmed as NSString
            if let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
               match.range.location > 0 {
                let prefix = ns.substring(to: match.range.location)
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "·•-–—|:")))
                if !prefix.isEmpty {
                    return prefix
                }
            }
        }
        return trimmed
    }

    static func group(items: [CatalogItem], sourceID: SourceID) -> [CatalogWork] {
        guard !items.isEmpty else { return [] }
        var order: [String] = []
        var buckets: [String: [CatalogItem]] = [:]

        for item in items {
            let key: String
            switch item.kind {
            case .cinema, .shortFilm, .manga, .novel:
                if let sid = item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
                    key = "series::\(item.kind.rawValue)::\(sid)"
                } else {
                    key = "item::\(item.id)"
                }
            case .music, .shorts:
                key = "item::\(item.id)"
            }
            if buckets[key] == nil {
                order.append(key)
                buckets[key] = [item]
            } else {
                buckets[key]?.append(item)
            }
        }

        return order.compactMap { key -> CatalogWork? in
            guard let rawGroup = buckets[key], !rawGroup.isEmpty else { return nil }
            return buildWork(from: rawGroup, sourceID: sourceID)
        }
    }

    static func work(forWorkID workID: String, in items: [CatalogItem], sourceID: SourceID) -> CatalogWork? {
        let grouped = group(items: items, sourceID: sourceID)
        if let exact = grouped.first(where: { $0.id == workID }) {
            return exact
        }
        if let containing = grouped.first(where: { $0.episodes.contains(where: { $0.id == workID }) }) {
            return containing
        }
        if let bySeries = grouped.first(where: { $0.primaryItem.seriesID == workID }) {
            return bySeries
        }
        return nil
    }

    static func buildWork(from rawGroup: [CatalogItem], sourceID: SourceID) -> CatalogWork {
        let sorted = rawGroup.sorted { lhs, rhs in
            let ls = lhs.season ?? 1
            let rs = rhs.season ?? 1
            if ls != rs { return ls < rs }
            let le = lhs.episode ?? Int.max
            let re = rhs.episode ?? Int.max
            if le != re { return le < re }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        let first = sorted[0]
        let isSeries = sorted.count > 1 || (first.seriesID?.isEmpty == false && first.kind != .music && first.kind != .shorts)
        let workID: String = {
            if isSeries, let sid = first.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
                return sid
            }
            return first.id
        }()

        let explicitSeriesTitle = sorted.compactMap { $0.seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines) }.first(where: { !$0.isEmpty })
        let title = explicitSeriesTitle ?? (sorted.count > 1 ? normalizeSeriesTitle(first.title) : first.title)

        let coverURL = sorted.compactMap(\.coverURL).first(where: { !$0.isEmpty })
        let backdropURL = sorted.compactMap(\.backdropURL).first(where: { !$0.isEmpty }) ?? coverURL
        let synopsis = sorted.compactMap(\.synopsis).first(where: { !$0.isEmpty })
        let year = sorted.compactMap(\.year).first(where: { !$0.isEmpty })
        let status = sorted.compactMap(\.status).first(where: { !$0.isEmpty })
        let director = sorted.compactMap(\.director).first(where: { !$0.isEmpty })
        let author = sorted.compactMap(\.author).first(where: { !$0.isEmpty })
        let detailURL = sorted.compactMap(\.detailURL).first(where: { !$0.isEmpty })

        let ratings = sorted.compactMap(\.rating)
        let avgRating = ratings.isEmpty ? nil : (ratings.reduce(0, +) / Double(ratings.count))

        var castSet = Set<String>()
        var cast: [String] = []
        var genreSet = Set<String>()
        var genres: [String] = []
        var tagSet = Set<String>()
        var tags: [String] = []
        for ep in sorted {
            for person in ep.cast where castSet.insert(person).inserted { cast.append(person) }
            for g in ep.genres where genreSet.insert(g).inserted { genres.append(g) }
            for t in ep.tags where tagSet.insert(t).inserted { tags.append(t) }
        }
        if genres.isEmpty {
            genres = tags.filter { $0 != first.kind.accessibilityName }
        }

        let subtitle: String = {
            if let author, !author.isEmpty { return author }
            if let director, !director.isEmpty { return director }
            if !genres.isEmpty { return genres.prefix(2).joined(separator: " · ") }
            return first.subtitle
        }()

        return CatalogWork(
            id: workID,
            sourceID: sourceID,
            title: title,
            subtitle: subtitle,
            kind: first.kind,
            coverURL: coverURL,
            backdropURL: backdropURL,
            synopsis: synopsis,
            year: year,
            status: status,
            rating: avgRating,
            director: director,
            author: author,
            cast: cast,
            genres: genres,
            tags: tags,
            episodes: sorted,
            detailURL: detailURL
        )
    }
}

enum ClipboardSourceDetector {
    static func detect(_ string: String) -> SourceManifest? {
        let cleaned = SourceImporter.sanitizeJSONInput(string)
        guard cleaned.contains("\"id\"") || cleaned.contains("\"name\""),
              cleaned.contains("\"upstreams\"") || cleaned.contains("\"catalog\"") || cleaned.contains("\"api\"") else {
            return nil
        }
        return try? SourceImporter.decode(cleaned)
    }
}

struct SourceImportDiagnosticError: LocalizedError, Equatable, Sendable {
    let reason: String
    var errorDescription: String? { reason }
}

enum SourceImporter {
    private static let fenceRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?m)^[ \t]*```(?:json|jsonc|yaml|yml)?[ \t]*\r?\n([\s\S]*?)^[ \t]*```[ \t]*$"#,
        options: [.caseInsensitive]
    )

    /// Sanitizes real-world pasted JSON from Markdown guides, iOS Notes, Safari, or TextEditor:
    /// strips UTF-8 BOM, extracts ```json fenced blocks, fixes iOS smart quotes (“ ”),
    /// removes JS-style comments without harming URLs (`https://...`), and trims trailing commas.
    static func sanitizeJSONInput(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{200C}", with: "")
            .replacingOccurrences(of: "\u{200D}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Extract fenced markdown block only when backticks are present (avoids multiline regex over huge raw JSON)
        if text.contains("```"),
           let fenceRegex,
           let match = fenceRegex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
           match.numberOfRanges >= 2 {
            let inner = (text as NSString).substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty {
                text = inner
            }
        }

        // Normalize iOS smart quotes (which SwiftUI TextEditor & Notes insert automatically)
        if text.contains("\u{201C}") || text.contains("\u{201D}") || text.contains("\u{201E}") || text.contains("\u{201F}")
            || text.contains("\u{00AB}") || text.contains("\u{00BB}") || text.contains("\u{2018}") || text.contains("\u{2019}") {
            text = text
                .replacingOccurrences(of: "\u{201C}", with: "\"")
                .replacingOccurrences(of: "\u{201D}", with: "\"")
                .replacingOccurrences(of: "\u{201E}", with: "\"")
                .replacingOccurrences(of: "\u{201F}", with: "\"")
                .replacingOccurrences(of: "\u{00AB}", with: "\"")
                .replacingOccurrences(of: "\u{00BB}", with: "\"")
                .replacingOccurrences(of: "\u{2018}", with: "'")
                .replacingOccurrences(of: "\u{2019}", with: "'")
        }

        // If user pasted prose + JSON object from a guide, slice from first `{` to last `}` when outer text isn't JSON/YAML
        if !text.hasPrefix("{") && !text.hasPrefix("["),
           let openIdx = text.firstIndex(of: "{"),
           let closeIdx = text.lastIndex(of: "}"),
           openIdx < closeIdx {
            let candidate = String(text[openIdx...closeIdx])
            if candidate.contains("\"") && candidate.contains(":") {
                text = candidate
            }
        }

        guard text.hasPrefix("{") || text.hasPrefix("[") else { return text }

        // Pass 1: UTF-8 byte-level string-aware `//` and `/* */` comment stripping (preserves `https://` & multibyte UTF-8)
        let bytes = Array(text.utf8)
        let bQuote: UInt8 = 0x22       // "
        let bBackslash: UInt8 = 0x5C   // \
        let bSlash: UInt8 = 0x2F       // /
        let bStar: UInt8 = 0x2A        // *
        let bComma: UInt8 = 0x2C       // ,
        let bCloseBrace: UInt8 = 0x7D  // }
        let bCloseBrack: UInt8 = 0x5D  // ]
        let bSpace: UInt8 = 0x20
        let bTab: UInt8 = 0x09
        let bLF: UInt8 = 0x0A
        let bCR: UInt8 = 0x0D

        var noComments: [UInt8] = []
        noComments.reserveCapacity(bytes.count)
        var inString = false
        var escaped = false
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if inString {
                noComments.append(b)
                if escaped {
                    escaped = false
                } else if b == bBackslash {
                    escaped = true
                } else if b == bQuote {
                    inString = false
                }
                i += 1
                continue
            }
            if b == bQuote {
                inString = true
                noComments.append(b)
                i += 1
                continue
            }
            if b == bSlash, i + 1 < bytes.count, bytes[i + 1] == bSlash {
                i += 2
                while i < bytes.count && bytes[i] != bLF && bytes[i] != bCR {
                    i += 1
                }
                continue
            }
            if b == bSlash, i + 1 < bytes.count, bytes[i + 1] == bStar {
                i += 2
                while i + 1 < bytes.count && !(bytes[i] == bStar && bytes[i + 1] == bSlash) {
                    i += 1
                }
                i = min(bytes.count, i + 2)
                continue
            }
            if b == 0xC2, i + 1 < bytes.count, bytes[i + 1] == 0xA0 {
                noComments.append(bSpace)
                i += 2
                continue
            }
            if b == 0xE2, i + 2 < bytes.count, bytes[i + 1] == 0x80, bytes[i + 2] == 0xAF {
                noComments.append(bSpace)
                i += 3
                continue
            }
            noComments.append(b)
            i += 1
        }

        // Pass 2: UTF-8 byte-level string-aware trailing-comma removal
        var out: [UInt8] = []
        out.reserveCapacity(noComments.count)
        inString = false
        escaped = false
        i = 0
        while i < noComments.count {
            let b = noComments[i]
            if inString {
                out.append(b)
                if escaped {
                    escaped = false
                } else if b == bBackslash {
                    escaped = true
                } else if b == bQuote {
                    inString = false
                }
                i += 1
                continue
            }
            if b == bQuote {
                inString = true
                out.append(b)
                i += 1
                continue
            }
            if b == bComma {
                var look = i + 1
                while look < noComments.count && (noComments[look] == bSpace || noComments[look] == bTab || noComments[look] == bLF || noComments[look] == bCR) {
                    look += 1
                }
                if look < noComments.count && (noComments[look] == bCloseBrace || noComments[look] == bCloseBrack) {
                    i += 1
                    continue
                }
            }
            out.append(b)
            i += 1
        }
        return (String(bytes: out, encoding: .utf8) ?? text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Fast-path decoder directly from raw UTF-8 `Data` (skips String allocation & multi-pass sanitizer on valid JSON).
    static func decode(data: Data) throws -> SourceManifest {
        guard !data.isEmpty else {
            throw SourceImportDiagnosticError(reason: "Nội dung nguồn đang trống.")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        // Slice off UTF-8 BOM (EF BB BF) so BOM-prefixed JSON files still hit the zero-copy fast path
        let jsonData: Data
        if data.count >= 3, data[data.startIndex] == 0xEF, data[data.startIndex + 1] == 0xBB, data[data.startIndex + 2] == 0xBF {
            jsonData = data.dropFirst(3)
        } else {
            jsonData = data
        }

        // Inspect first non-whitespace byte for direct zero-copy JSON decoding
        let firstByte = jsonData.first(where: { $0 != 0x20 && $0 != 0x09 && $0 != 0x0A && $0 != 0x0D })
        if firstByte == 0x7B { // '{'
            if let manifest = try? decoder.decode(SourceManifest.self, from: jsonData),
               !manifest.id.rawValue.isEmpty {
                return manifest
            }
        } else if firstByte == 0x5B { // '['
            if let items = try? decoder.decode([CatalogItem].self, from: jsonData), !items.isEmpty {
                return SourceManifest(
                    id: SourceID(rawValue: "custom.list.\(StableHash.sha256Hex(of: jsonData).prefix(12))"),
                    name: "Nguồn JSON (\(items.count) mục)",
                    version: "1.0",
                    catalog: items
                )
            }
        }

        // Fall back to sanitized text / JSONC / YAML decoding with full Vietnamese error diagnostics
        guard let text = TextEncodingDecoder.decode(data) ?? String(data: data, encoding: .utf8) else {
            throw SourceImportDiagnosticError(reason: "Nội dung nguồn không phải văn bản UTF-8 hợp lệ.")
        }
        return try decode(text)
    }

    static func decode(_ text: String) throws -> SourceManifest {
        // Zero-sanitize fast path when raw text is already clean JSON
        if let rawData = text.data(using: .utf8), !rawData.isEmpty {
            let firstByte = rawData.first(where: { $0 != 0x20 && $0 != 0x09 && $0 != 0x0A && $0 != 0x0D })
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if firstByte == 0x7B,
               let manifest = try? decoder.decode(SourceManifest.self, from: rawData),
               !manifest.id.rawValue.isEmpty {
                return manifest
            }
            if firstByte == 0x5B,
               let items = try? decoder.decode([CatalogItem].self, from: rawData),
               !items.isEmpty {
                return SourceManifest(
                    id: SourceID(rawValue: "custom.list.\(StableHash.sha256Hex(of: rawData).prefix(12))"),
                    name: "Nguồn JSON (\(items.count) mục)",
                    version: "1.0",
                    catalog: items
                )
            }
        }

        let sanitized = sanitizeJSONInput(text)
        if !sanitized.hasPrefix("{") && !sanitized.hasPrefix("["),
           let converted = SimpleYAMLConverter.toJSONIfYAML(sanitized) {
            return try decodeJSON(converted)
        }
        return try decodeJSON(sanitized)
    }

    private static func decodeJSON(_ text: String) throws -> SourceManifest {
        guard let data = text.data(using: .utf8), !data.isEmpty else {
            throw SourceImportDiagnosticError(reason: "Nội dung nguồn đang trống hoặc không phải UTF-8 hợp lệ.")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        // Support pasting a bare `[CatalogItem]` JSON array directly
        if text.hasPrefix("[") {
            do {
                let items = try decoder.decode([CatalogItem].self, from: data)
                guard !items.isEmpty else {
                    throw SourceImportDiagnosticError(reason: "Danh sách mục JSON đang trống.")
                }
                return SourceManifest(
                    id: SourceID(rawValue: "custom.list.\(StableHash.sha256Hex(of: text).prefix(12))"),
                    name: "Nguồn JSON (\(items.count) mục)",
                    version: "1.0",
                    catalog: items
                )
            } catch let err as SourceImportDiagnosticError {
                throw err
            } catch {
                throw SourceImportDiagnosticError(reason: describeDecodingError(error))
            }
        }

        do {
            let manifest = try decoder.decode(SourceManifest.self, from: data)
            guard !manifest.id.rawValue.isEmpty else {
                throw SourceImportDiagnosticError(reason: "Thiếu trường 'id' hoặc 'name' trong manifest nguồn.")
            }
            return manifest
        } catch let err as SourceImportDiagnosticError {
            throw err
        } catch {
            throw SourceImportDiagnosticError(reason: describeDecodingError(error))
        }
    }

    private static func describeDecodingError(_ error: Error) -> String {
        if let dec = error as? DecodingError {
            switch dec {
            case .keyNotFound(let key, let ctx):
                let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
                let loc = path.isEmpty ? "gốc JSON" : path
                return "Thiếu trường bắt buộc '\(key.stringValue)' tại \(loc)."
            case .typeMismatch(let expected, let ctx):
                let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
                return "Sai kiểu dữ liệu tại '\(path.isEmpty ? "gốc" : path)' (cần kiểu \(expected))."
            case .valueNotFound(_, let ctx):
                let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
                return "Giá trị bị null không hợp lệ tại '\(path)'."
            case .dataCorrupted(let ctx):
                if let underlying = ctx.underlyingError as NSError? {
                    let msg = underlying.userInfo["NSDebugDescription"] as? String ?? underlying.localizedDescription
                    return "Lỗi cú pháp JSON: \(msg)"
                }
                return "Lỗi cú pháp JSON: \(ctx.debugDescription)"
            @unknown default:
                return "Không thể phân tích JSON nguồn: \(dec.localizedDescription)"
            }
        }
        return "Không thể phân tích nguồn: \(error.localizedDescription)"
    }

    static func importRawJSON(_ text: String) throws -> SourceManifest { try decode(text) }

    static func importQRPayload(_ payload: String) throws -> SourceManifest {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") || trimmed.contains("```") {
            return try decode(trimmed)
        }
        if let data = Data(base64Encoded: trimmed), let text = String(data: data, encoding: .utf8) {
            return try decode(text)
        }
        throw SourceImportDiagnosticError(reason: "Mã QR không chứa dữ liệu nguồn Meine hợp lệ.")
    }

    static func importFile(_ url: URL) throws -> SourceManifest {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw SourceImportDiagnosticError(reason: "Không đọc được tệp dưới dạng văn bản UTF-8.")
        }
        return try decode(text)
    }
}

/// Lightweight YAML front-loader for flat key-value Meine manifests.
enum SimpleYAMLConverter {
    static func toJSONIfYAML(_ text: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        var dict: [String: Any] = [:]
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            var value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            if value == "true" {
                dict[key] = true
            } else if value == "false" {
                dict[key] = false
            } else if value == "[]" {
                dict[key] = [Any]()
            } else if !value.isEmpty {
                dict[key] = value
            }
        }
        guard dict["id"] != nil || dict["name"] != nil else { return nil }
        if dict["id"] == nil, let n = dict["name"] as? String {
            dict["id"] = "yaml.\(StableHash.sha256Hex(of: n).prefix(12))"
        }
        if dict["name"] == nil, let i = dict["id"] as? String {
            dict["name"] = i
        }
        if dict["upstreams"] == nil { dict["upstreams"] = [Any]() }
        if dict["mirrors"] == nil { dict["mirrors"] = [Any]() }
        if dict["catalog"] == nil { dict["catalog"] = [Any]() }
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return nil }
        return json
    }
}

/// Pairs media entries with sidecar lyrics (`.lrc`, `.elrc`, `.lrcx`, `.yrc`, `.krc`, `.qrc`, `.ttml`, `.xml`),
/// subtitles (`.srt`, `.ass`, `.ssa`, `.vtt`, `.sbv`, `.smi`, `.sami`, `.sub`, `.dfxp`), and cover artwork
/// so sidecar files never appear as standalone cards.
enum MediaFolderGrouper {
    static let lyricSidecarExts: Set<String> = ["lrc", "elrc", "lrcx", "ttml", "xml", "yrc", "krc", "qrc"]
    static let subtitleSidecarExts: Set<String> = ["srt", "ass", "ssa", "vtt", "sbv", "smi", "sami", "sub", "dfxp"]
    static let coverSidecarExts: Set<String> = ["jpg", "jpeg", "png", "webp", "heic", "heif", "avif", "gif", "bmp", "tiff", "tif"]
    private static let doubleAudioExts: [String] = [".m4a", ".mp3", ".flac", ".wav", ".aac", ".alac", ".ogg", ".oga", ".opus", ".aiff", ".aif", ".wma", ".ape", ".wv", ".mka", ".caf"]

    /// Priority rank when multiple lyric files exist for the same track (word-synced formats outrank plain LRC).
    static func lyricFormatPriority(_ ext: String) -> Int {
        switch ext.lowercased() {
        case "ttml", "xml": return 6
        case "yrc": return 5
        case "qrc": return 5
        case "krc": return 5
        case "elrc", "lrcx": return 4
        case "lrc": return 3
        case "ass", "ssa": return 2
        case "srt", "vtt": return 1
        default: return 0
        }
    }

    struct RemoteFileEntry: Sendable, Hashable {
        var id: String
        var filename: String
        var url: String
        var mirrorURL: String?
    }

    static func normalizedStem(_ filename: String) -> String {
        var base = (filename as NSString).deletingPathExtension
            .precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip double audio extensions on sidecars (e.g. "Song.m4a.lrc" -> "Song")
        let lowerAfterExt = base.lowercased()
        for aExt in doubleAudioExts {
            if lowerAfterExt.hasSuffix(aExt), base.count > aExt.count {
                base = String(base.dropLast(aExt.count))
                break
            }
        }
        // Strip common sidecar language/mode suffixes like ".vi", ".en", ".synced", ".karaoke"
        let lower = base.lowercased()
        for suffix in [".vi", ".vie", ".vn", ".en", ".eng", ".synced", ".sync", ".lyrics", ".lyric", ".karaoke", " (synced)", " [lrc]"] {
            if lower.hasSuffix(suffix), base.count > suffix.count {
                base = String(base.dropLast(suffix.count))
                break
            }
        }
        return normalizedStemSuffixPass(base)
    }

    private static let whitespaceRegex = try? NSRegularExpression(pattern: #"\s+"#)
    private static let discPrefixRegex = try? NSRegularExpression(pattern: #"^\d{1,2}[-.]\d{1,3}(?:[\s]*[._–—-]+[\s]*|\s+)"#)
    private static let bracketPrefixRegex = try? NSRegularExpression(pattern: #"^[\[\(]\d{1,3}[\]\)]\s*"#)
    private static let sepPrefixRegex = try? NSRegularExpression(pattern: #"^\d{1,3}[\s]*[._–—-]+[\s]*"#)
    private static let twoDigitSpaceRegex = try? NSRegularExpression(pattern: #"^\d{2,3}\s+"#)
    private static let twoDigitSepRegex = try? NSRegularExpression(pattern: #"^\d{2,3}(?:[\s]*[._–—-]+[\s]*|\s+)"#)
    private static let bracketNoiseRegex = try? NSRegularExpression(pattern: #"\s*[\(\[\{][^\)\]\}]*[\)\]\}]"#)
    private static let nonAlnumRegex = try? NSRegularExpression(pattern: #"[^\p{L}\p{N}]+"#)
    private static let htmlEntityRegex = try? NSRegularExpression(pattern: #"&#(x?[0-9A-Fa-f]+);"#)

    private static func regexReplace(_ text: String, regex: NSRegularExpression?, with template: String) -> String {
        guard let regex else { return text }
        let ns = text as NSString
        return regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }

    private static func normalizedStemSuffixPass(_ base: String) -> String {
        let step = base
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "_", with: " ")
        return regexReplace(step, regex: whitespaceRegex, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    /// Secondary stem with leading disc/track numbers stripped ("1-01 Song" / "01 - Song" / "01 Nxde" -> "song" / "nxde")
    /// while preserving single-digit song titles like "0 ai nghĩ".
    static func strippedTrackPrefixStem(_ stem: String) -> String {
        // Disc-track prefixes like "1-01 ", "01-02 - ", "1.01 "
        let noDisc = regexReplace(stem, regex: discPrefixRegex, with: "")
        if noDisc != stem, !noDisc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return noDisc.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Bracketed track prefixes like "[01] Song", "(01) Song"
        let noBracket = regexReplace(stem, regex: bracketPrefixRegex, with: "")
        if noBracket != stem, !noBracket.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return noBracket.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Standard "01 - Title" / "1. Title"
        let withSep = regexReplace(stem, regex: sepPrefixRegex, with: "")
        if withSep != stem, !withSep.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return withSep.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Two-digit space prefix "01 Nxde" -> "nxde" (never strips single-digit "0 ai nghĩ")
        let twoDigit = regexReplace(stem, regex: twoDigitSpaceRegex, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return twoDigit.isEmpty ? stem : twoDigit
    }

    /// Strips parenthetical/bracketed quality or version tags like "(Official Audio)", "[FLAC]", "(feat. ...)" for fuzzy matching.
    static func strippedBracketNoise(_ text: String) -> String {
        let withoutBrackets = regexReplace(text, regex: bracketNoiseRegex, with: "")
        let cleaned = regexReplace(withoutBrackets, regex: whitespaceRegex, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? text : cleaned
    }

    /// Punctuation-insensitive, diacritic-folded key for resilient cross-platform filename pairing (macOS NFD vs Drive NFC).
    static func foldedAlphanumericKey(_ text: String) -> String {
        let base = text
            .precomposedStringWithCanonicalMapping
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "vi"))
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
        return regexReplace(base, regex: nonAlnumRegex, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Generates all prioritized canonical matching keys for a filename (exact -> prefix-stripped -> title-only -> bracket-stripped -> folded).
    static func matchKeys(for filename: String) -> (strict: [String], fuzzy: [String]) {
        let stem = normalizedStem(filename)
        let stripped = strippedTrackPrefixStem(stem)
        let noBrackets = strippedBracketNoise(stripped)

        var strict: [String] = []
        func addStrict(_ k: String) {
            let clean = k.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty, !strict.contains(clean) { strict.append(clean) }
        }
        addStrict(stem)
        addStrict(stripped)
        addStrict(noBrackets)

        // If "Artist - Title" or "Title - Artist", also index the split components when unambiguous (>= 3 chars)
        let split = splitArtistAndTitle(stripped)
        if split.artist != nil {
            let tClean = strippedBracketNoise(split.title.lowercased())
            if tClean.count >= 3 { addStrict(tClean) }
            if let artClean = split.artist?.lowercased(), artClean.count >= 3 {
                // Also support reversed naming ("Title - Artist.lrc" vs "Artist - Title.m4a")
                addStrict("\(tClean) - \(artClean)")
            }
        }

        var fuzzy: [String] = []
        for s in strict {
            let f = foldedAlphanumericKey(s)
            if f.count >= 2, !fuzzy.contains(f) {
                fuzzy.append(f)
            }
        }
        return (strict, fuzzy)
    }

    private static func stripTwoDigitTrackPrefix(_ text: String) -> String {
        let noDisc = regexReplace(text, regex: discPrefixRegex, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = noDisc.isEmpty ? text : noDisc
        let stripped = regexReplace(candidate, regex: twoDigitSepRegex, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? candidate : stripped
    }

    static func splitArtistAndTitle(_ rawBase: String) -> (artist: String?, title: String) {
        let decoded = decodeHTMLEntities(rawBase).trimmingCharacters(in: .whitespacesAndNewlines)
        for sep in [" – ", " — ", " - "] {
            if let range = decoded.range(of: sep) {
                let left = String(decoded[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = stripTwoDigitTrackPrefix(String(decoded[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines))
                if !left.isEmpty, !right.isEmpty, left.count <= 60 {
                    // Avoid mistaking numeric disc/track prefix ("01 - Song" / "1-01 - Song") for artist
                    if left.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" }) {
                        return (nil, right)
                    }
                    return (left, right)
                }
            }
        }
        // Strip leading two-digit album track number ("01 Nxde" -> "Nxde") without touching single-digit titles like "0 AI NGHĨ"
        return (nil, stripTwoDigitTrackPrefix(decoded))
    }

    static func decodeHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = text
        for _ in 0..<3 {
            let before = out
            out = out
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&apos;", with: "'")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&nbsp;", with: " ")
            if out.contains("&#"), let regex = htmlEntityRegex {
                let matches = regex.matches(in: out, range: NSRange(location: 0, length: (out as NSString).length)).reversed()
                for match in matches where match.numberOfRanges >= 2 {
                    let ns = out as NSString
                    let codeStr = ns.substring(with: match.range(at: 1))
                    let scalarVal: UInt32? = codeStr.lowercased().hasPrefix("x")
                        ? UInt32(codeStr.dropFirst(), radix: 16)
                        : UInt32(codeStr, radix: 10)
                    if let val = scalarVal, let scalar = UnicodeScalar(val) {
                        out = ns.replacingCharacters(in: match.range, with: String(Character(scalar)))
                    }
                }
            }
            if out == before { break }
        }
        return out
    }

    static func group(
        entries: [RemoteFileEntry],
        seriesID: String,
        sourceLabel: String
    ) -> [CatalogItem] {
        var lyricsByStrict: [String: [(entry: RemoteFileEntry, ext: String)]] = [:]
        var lyricsByFuzzy: [String: [(entry: RemoteFileEntry, ext: String)]] = [:]
        var subsByStrict: [String: [(entry: RemoteFileEntry, ext: String)]] = [:]
        var subsByFuzzy: [String: [(entry: RemoteFileEntry, ext: String)]] = [:]
        var coverByStrict: [String: RemoteFileEntry] = [:]
        var folderCover: RemoteFileEntry?
        var txtCandidates: [RemoteFileEntry] = []
        var primaries: [(entry: RemoteFileEntry, ext: String, kind: MediaKind)] = []

        func appendSidecar(
            _ map: inout [String: [(entry: RemoteFileEntry, ext: String)]],
            key: String,
            entry: RemoteFileEntry,
            ext: String
        ) {
            guard !key.isEmpty else { return }
            var bucket = map[key] ?? []
            if !bucket.contains(where: { $0.entry.url == entry.url }) {
                bucket.append((entry, ext))
                bucket.sort {
                    let p0 = lyricFormatPriority($0.ext)
                    let p1 = lyricFormatPriority($1.ext)
                    if p0 != p1 { return p0 > p1 }
                    return $0.entry.filename < $1.entry.filename
                }
                map[key] = bucket
            }
        }

        for rawEntry in entries {
            var entry = rawEntry
            entry.filename = decodeHTMLEntities(rawEntry.filename)
            let ext = (entry.filename as NSString).pathExtension.lowercased()
            let keys = matchKeys(for: entry.filename)
            let stem = normalizedStem(entry.filename)

            if lyricSidecarExts.contains(ext) {
                for k in keys.strict { appendSidecar(&lyricsByStrict, key: k, entry: entry, ext: ext) }
                for k in keys.fuzzy { appendSidecar(&lyricsByFuzzy, key: k, entry: entry, ext: ext) }
                continue
            }
            if subtitleSidecarExts.contains(ext) {
                for k in keys.strict { appendSidecar(&subsByStrict, key: k, entry: entry, ext: ext) }
                for k in keys.fuzzy { appendSidecar(&subsByFuzzy, key: k, entry: entry, ext: ext) }
                continue
            }
            if coverSidecarExts.contains(ext) {
                if stem == "cover" || stem == "folder" || stem == "poster" || stem == "artwork" || stem == "front" {
                    folderCover = entry
                } else {
                    for k in keys.strict {
                        if coverByStrict[k] == nil { coverByStrict[k] = entry }
                    }
                }
                continue
            }
            if ext == "txt" {
                txtCandidates.append(entry)
                continue
            }

            let kind: MediaKind
            if LocalFolderScanner.audioExts.contains(ext) {
                kind = .music
            } else if LocalFolderScanner.comicArchiveExts.contains(ext) {
                kind = .manga
            } else if LocalFolderScanner.novelExts.contains(ext) {
                kind = .novel
            } else if LocalFolderScanner.videoExts.contains(ext) {
                kind = .cinema
            } else {
                continue
            }
            primaries.append((entry, ext, kind))
        }

        // Pair `.txt` files that match a music track as lyric sidecars; expose unmatched `.txt` files as novels.
        let musicStrictKeys: Set<String> = Set(
            primaries.filter { $0.kind == .music }.flatMap { matchKeys(for: $0.entry.filename).strict }
        )
        let musicFuzzyKeys: Set<String> = Set(
            primaries.filter { $0.kind == .music }.flatMap { matchKeys(for: $0.entry.filename).fuzzy }
        )
        for txt in txtCandidates {
            let keys = matchKeys(for: txt.filename)
            let matchesMusic = keys.strict.contains(where: { musicStrictKeys.contains($0) })
                || keys.fuzzy.contains(where: { musicFuzzyKeys.contains($0) })
            if matchesMusic {
                for k in keys.strict { appendSidecar(&lyricsByStrict, key: k, entry: txt, ext: "lrc") }
                for k in keys.fuzzy { appendSidecar(&lyricsByFuzzy, key: k, entry: txt, ext: "lrc") }
            } else {
                primaries.append((txt, "txt", .novel))
            }
        }

        // If folder only had images (e.g. a manga chapter folder on Google Drive), expose as single manga item
        if primaries.isEmpty && !coverByStrict.isEmpty {
            var uniqueByID: [String: RemoteFileEntry] = [:]
            for v in coverByStrict.values { uniqueByID[v.id] = v }
            let pages = uniqueByID.values.sorted {
                $0.filename.localizedStandardCompare($1.filename) == .orderedAscending
            }
            if pages.count >= 2 {
                return [CatalogItem(
                    id: "\(seriesID)-manga",
                    title: sourceLabel,
                    subtitle: "\(pages.count) trang",
                    kind: .manga,
                    symbol: MediaKind.manga.symbol,
                    coverURL: pages.first?.url,
                    badge: "\(pages.count)p",
                    pageURLs: pages.map(\.url),
                    seriesID: seriesID
                )]
            }
        }

        primaries.sort { $0.entry.filename.localizedStandardCompare($1.entry.filename) == .orderedAscending }
        let musicTotal = primaries.filter { $0.kind == .music }.count
        var musicIndex = 0

        return primaries.map { row in
            let base = (row.entry.filename as NSString).deletingPathExtension
            let keys = matchKeys(for: row.entry.filename)

            // Collect ALL matching lyric/subtitle files for music tracks (strict keys first, then fuzzy NFC/NFD fallback!)
            var allMusicSidecars: [(entry: RemoteFileEntry, ext: String)] = []
            if row.kind == .music {
                var seenURLs = Set<String>()
                var orderedBuckets: [[(entry: RemoteFileEntry, ext: String)]] = []
                for k in keys.strict {
                    if let hit = lyricsByStrict[k] { orderedBuckets.append(hit) }
                }
                for k in keys.strict {
                    if let hit = subsByStrict[k] { orderedBuckets.append(hit) }
                }
                if orderedBuckets.isEmpty {
                    for k in keys.fuzzy {
                        if let hit = lyricsByFuzzy[k] { orderedBuckets.append(hit) }
                    }
                    for k in keys.fuzzy {
                        if let hit = subsByFuzzy[k] { orderedBuckets.append(hit) }
                    }
                }
                for bucket in orderedBuckets {
                    for item in bucket where seenURLs.insert(item.entry.url).inserted {
                        allMusicSidecars.append(item)
                    }
                }
                allMusicSidecars.sort {
                    let p0 = lyricFormatPriority($0.ext)
                    let p1 = lyricFormatPriority($1.ext)
                    if p0 != p1 { return p0 > p1 }
                    return $0.entry.filename < $1.entry.filename
                }
            }

            let matchedLyric = allMusicSidecars.first
            let lyricOptions: [LyricTrackOption] = allMusicSidecars.map { pair in
                let fmt = LyricParser.formatFromFilename(pair.entry.filename) ?? .lrc
                let nameNoExt = (pair.entry.filename as NSString).deletingPathExtension.lowercased()
                let suffixTag: String
                if nameNoExt.hasSuffix(".vi") || nameNoExt.hasSuffix(".vie") {
                    suffixTag = " (VI)"
                } else if nameNoExt.hasSuffix(".en") || nameNoExt.hasSuffix(".eng") {
                    suffixTag = " (EN)"
                } else {
                    suffixTag = ""
                }
                return LyricTrackOption(
                    id: "remote:\(pair.entry.id)",
                    label: "\(fmt.badge)\(suffixTag) · \(sourceLabel)",
                    formatRaw: fmt.rawValue,
                    url: pair.entry.url,
                    inlineText: nil,
                    isEmbedded: false
                )
            }

            let matchedSub: (entry: RemoteFileEntry, ext: String)? = {
                guard row.kind == .cinema else { return nil }
                for k in keys.strict {
                    if let hit = subsByStrict[k]?.first { return hit }
                }
                for k in keys.fuzzy {
                    if let hit = subsByFuzzy[k]?.first { return hit }
                }
                return nil
            }()

            let matchedCover: RemoteFileEntry? = {
                for k in keys.strict {
                    if let hit = coverByStrict[k] { return hit }
                }
                return folderCover
            }()

            var tags: [String] = [row.kind.accessibilityName]
            for sc in allMusicSidecars {
                let fmt = LyricParser.formatFromFilename(sc.entry.filename)
                let tag = fmt?.badge ?? sc.ext.uppercased()
                if !tag.isEmpty && !tags.contains(tag) {
                    tags.append(tag)
                }
            }
            if matchedSub != nil { tags.append("SUB") }

            var artist: String? = nil
            var cleanTitle = base
            var subtitle = sourceLabel
            var ep: Int? = nil
            var epTotal: Int? = nil

            if row.kind == .music {
                musicIndex += 1
                ep = musicIndex
                epTotal = musicTotal
                let split = splitArtistAndTitle(base)
                artist = split.artist
                cleanTitle = split.title
                subtitle = split.artist ?? row.ext.uppercased()
            } else if row.kind == .cinema {
                let parsed = LocalFolderScanner.parseFilename(row.entry.filename)
                cleanTitle = parsed.title
                ep = parsed.episode
                subtitle = matchedSub != nil ? "Phụ đề · \(row.ext.uppercased())" : sourceLabel
            }

            return CatalogItem(
                id: row.entry.id,
                title: cleanTitle,
                subtitle: subtitle,
                kind: row.kind,
                symbol: row.kind.symbol,
                streamURL: row.entry.url,
                coverURL: matchedCover?.url,
                badge: row.ext.isEmpty ? "DRIVE" : row.ext.uppercased(),
                tags: tags,
                mirrors: row.entry.mirrorURL.map { [$0] } ?? [],
                lyricsURL: matchedLyric?.entry.url,
                lyricOptions: lyricOptions,
                subtitleURL: matchedSub?.entry.url,
                artist: artist,
                seriesID: row.kind == .music ? "\(seriesID)-music" : seriesID,
                episode: ep,
                episodeTotal: epTotal
            )
        }
    }

    /// Repairs previously persisted Google Drive catalogs where `.lrc`/`.yrc`/`.krc`/`.qrc`/`.srt` files were erroneously stored as separate items,
    /// cleans HTML entities (`&amp;` -> `&`) and disc/track prefixes, and upgrades legacy `drive.google.com/uc` URLs.
    static func repairLegacyCatalog(_ catalog: [CatalogItem], sourceID: String) -> [CatalogItem] {
        guard !catalog.isEmpty else { return catalog }

        // O(N) fast-path check: skip heavy regex + ICU folding passes completely for clean modern catalogs!
        let needsRepair = catalog.contains { item in
            let badgeLower = (item.badge ?? "").lowercased()
            if lyricSidecarExts.contains(badgeLower) || subtitleSidecarExts.contains(badgeLower) {
                return true
            }
            if item.title.contains("&") || item.subtitle.contains("&") {
                return true
            }
            if item.streamURL?.contains("drive.google.com/uc") == true
                || item.lyricsURL?.contains("drive.google.com/uc") == true
                || item.subtitleURL?.contains("drive.google.com/uc") == true
                || item.coverURL?.contains("drive.google.com/uc") == true
                || item.lyricOptions.contains(where: { $0.url?.contains("drive.google.com/uc") == true }) {
                return true
            }
            if item.kind == .music {
                if item.seriesID == nil
                    || item.subtitle.contains("Google Drive Public")
                    || (item.artist == nil && (item.title.contains(" - ") || item.title.contains(" – ") || item.title.contains(" — "))) {
                    return true
                }
            }
            return false
        }
        guard needsRepair else { return catalog }

        var lyricByKey: [String: (url: String, ext: String)] = [:]
        var subByKey: [String: (url: String, ext: String)] = [:]
        var primaries: [CatalogItem] = []
        primaries.reserveCapacity(catalog.count)

        for item in catalog {
            let badgeLower = (item.badge ?? "").lowercased()
            if lyricSidecarExts.contains(badgeLower), let url = item.streamURL {
                let decodedTitle = decodeHTMLEntities(item.title)
                let fakeFilename = decodedTitle + "." + (badgeLower.isEmpty ? "bin" : badgeLower)
                let keys = matchKeys(for: fakeFilename)
                let upgraded = upgradeDriveURL(url)
                for k in keys.strict + keys.fuzzy {
                    if let prev = lyricByKey[k], lyricFormatPriority(prev.ext) > lyricFormatPriority(badgeLower) { continue }
                    lyricByKey[k] = (upgraded, badgeLower)
                }
                continue
            }
            if subtitleSidecarExts.contains(badgeLower), let url = item.streamURL {
                let decodedTitle = decodeHTMLEntities(item.title)
                let fakeFilename = decodedTitle + "." + (badgeLower.isEmpty ? "bin" : badgeLower)
                let keys = matchKeys(for: fakeFilename)
                let upgraded = upgradeDriveURL(url)
                for k in keys.strict + keys.fuzzy {
                    subByKey[k] = (upgraded, badgeLower)
                }
                continue
            }
            primaries.append(item)
        }

        let musicCount = primaries.filter { $0.kind == .music }.count
        var mIdx = 0

        return primaries.map { raw in
            var item = raw
            item.title = decodeHTMLEntities(item.title)
            item.subtitle = decodeHTMLEntities(item.subtitle)
            if let art = item.artist { item.artist = decodeHTMLEntities(art) }
            if let alb = item.album { item.album = decodeHTMLEntities(alb) }

            if let u = item.streamURL {
                let upgraded = upgradeDriveURL(u)
                if upgraded != u {
                    item.streamURL = upgraded
                    if !item.mirrors.contains(u) { item.mirrors.append(u) }
                }
            }
            if let lu = item.lyricsURL {
                item.lyricsURL = upgradeDriveURL(lu)
            }
            item.lyricOptions = item.lyricOptions.map { opt in
                var copy = opt
                if let u = copy.url { copy.url = upgradeDriveURL(u) }
                return copy
            }
            if let su = item.subtitleURL {
                item.subtitleURL = upgradeDriveURL(su)
            }
            if let cu = item.coverURL {
                item.coverURL = upgradeDriveURL(cu)
            }
            let keys = matchKeys(for: item.title + ".m4a")
            if item.kind == .music {
                mIdx += 1
                if item.lyricsURL == nil {
                    let matched = (keys.strict + keys.fuzzy).compactMap { lyricByKey[$0] ?? subByKey[$0] }.first
                    if let matched {
                        item.lyricsURL = matched.url
                        let tag = (LyricParser.formatFromFilename("x.\(matched.ext)")?.badge ?? matched.ext.uppercased())
                        if !item.tags.contains(tag) { item.tags.append(tag) }
                        if !item.lyricOptions.contains(where: { $0.url == matched.url }) {
                            item.lyricOptions.insert(
                                LyricTrackOption(
                                    id: "repaired:\(StableHash.sha256Hex(of: matched.url).prefix(12))",
                                    label: "\(tag) · Google Drive",
                                    formatRaw: LyricParser.formatFromFilename("x.\(matched.ext)")?.rawValue ?? "lrc",
                                    url: matched.url,
                                    inlineText: nil,
                                    isEmbedded: false
                                ),
                                at: 0
                            )
                        }
                    }
                }
                if item.seriesID == nil {
                    item.seriesID = "\(sourceID)-music"
                    item.episode = mIdx
                    item.episodeTotal = musicCount
                }
                let split = splitArtistAndTitle(item.title)
                if item.artist == nil, let art = split.artist {
                    item.artist = art
                    item.title = split.title
                    item.subtitle = art
                } else if split.title != item.title && split.artist == nil {
                    item.title = split.title
                }
                if item.subtitle.contains("Google Drive Public") {
                    item.subtitle = item.artist ?? (item.badge ?? "AUDIO")
                }
            } else if item.kind == .cinema, item.subtitleURL == nil,
                      let matched = (keys.strict + keys.fuzzy).compactMap({ subByKey[$0] }).first {
                item.subtitleURL = matched.url
            }
            return item
        }
    }

    static func upgradeDriveURL(_ raw: String) -> String {
        guard raw.contains("drive.google.com/uc"),
              let comps = URLComponents(string: raw),
              let id = comps.queryItems?.first(where: { $0.name == "id" })?.value,
              !id.isEmpty,
              let fast = DrivePublicResolver.directDownload(fileID: id) else {
            return raw
        }
        return fast.absoluteString
    }
}

enum DrivePublicResolver {
    static func folderID(from link: String) -> String? {
        guard let url = URL(string: link) else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        if let index = parts.firstIndex(of: "folders"), parts.count > index + 1 {
            let id = parts[index + 1]
            return id.split(separator: "?").first.map(String.init)
        }
        if let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
           let id = items.first(where: { $0.name == "id" })?.value, !id.isEmpty {
            return id
        }
        return nil
    }

    /// Uses `drive.usercontent.google.com` with `confirm=t` to skip redirect hops and large-file HTML confirm pages.
    static func directDownload(fileID: String) -> URL? {
        URL(string: "https://drive.usercontent.google.com/download?id=\(fileID)&export=download&confirm=t")
    }

    static func legacyFallbackDownload(fileID: String) -> URL? {
        URL(string: "https://drive.google.com/uc?export=download&id=\(fileID)&confirm=t")
    }

    /// Extracts file ID from either `drive.usercontent.google.com/download?id=...` or `drive.google.com/uc?id=...`.
    static func extractFileID(from url: URL) -> String? {
        let host = (url.host ?? "").lowercased()
        guard host.contains("google.com") || host.contains("googleusercontent.com") else { return nil }
        if let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
           !id.isEmpty {
            return id
        }
        let parts = url.path.split(separator: "/").map(String.init)
        if let dIdx = parts.firstIndex(of: "d"), parts.count > dIdx + 1 {
            return parts[dIdx + 1]
        }
        return nil
    }

    /// Parses Google Drive `embeddedfolderview` HTML into BOTH files and nested subfolder IDs.
    static func parseEmbeddedFolderHTML(_ html: String) -> (files: [MediaFolderGrouper.RemoteFileEntry], subfolderIDs: [String]) {
        // Split by each `id="entry-..."` block so every match stays strictly within its own entry element!
        let blockPattern = #"id="entry-([A-Za-z0-9_-]{10,})"([\s\S]*?)(?=id="entry-[A-Za-z0-9_-]{10,}"|$)"#
        guard let blockRegex = try? NSRegularExpression(pattern: blockPattern, options: [.caseInsensitive]),
              let titleRegex = try? NSRegularExpression(pattern: #"<div class="flip-entry-title"[^>]*>([^<]+)</div>"#, options: [.caseInsensitive]) else {
            return ([], [])
        }
        let ns = html as NSString
        var files: [MediaFolderGrouper.RemoteFileEntry] = []
        var subfolders: [String] = []
        var seenFiles = Set<String>()
        var seenFolders = Set<String>()

        blockRegex.enumerateMatches(in: html, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match, match.numberOfRanges >= 3 else { return }
            let entryID = ns.substring(with: match.range(at: 1))
            let chunk = ns.substring(with: match.range(at: 2))
            guard !entryID.isEmpty else { return }

            let isSubfolder = chunk.contains("/drive/folders/\(entryID)")
                || chunk.contains("folderview?id=\(entryID)")
                || chunk.contains("drive.google.com/drive/folders/")
            if isSubfolder {
                if seenFolders.insert(entryID).inserted {
                    subfolders.append(entryID)
                }
                return
            }

            let cNS = chunk as NSString
            guard let tMatch = titleRegex.firstMatch(in: chunk, range: NSRange(location: 0, length: cNS.length)),
                  tMatch.numberOfRanges >= 2 else { return }
            let rawTitle = cNS.substring(with: tMatch.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            let filename = MediaFolderGrouper.decodeHTMLEntities(rawTitle)
            guard !filename.isEmpty, seenFiles.insert(entryID).inserted, let stream = directDownload(fileID: entryID) else { return }
            files.append(MediaFolderGrouper.RemoteFileEntry(
                id: "gdrive-\(entryID)",
                filename: filename,
                url: stream.absoluteString,
                mirrorURL: legacyFallbackDownload(fileID: entryID)?.absoluteString
            ))
        }
        return (files, subfolders)
    }

    /// Supplemental extractor for Drive's standard folder page `_DRIVE_ivd` payload (recovers full filenames & >50-item folders).
    static func parseDriveFolderPageHTML(_ html: String) -> (files: [MediaFolderGrouper.RemoteFileEntry], subfolderIDs: [String]) {
        // Slice strictly around the `_DRIVE_ivd` script payload when present to avoid decoding megabytes of unrelated Drive JS.
        let workingSlice: String = {
            if let markerRange = html.range(of: "_DRIVE_ivd") {
                let tail = html[markerRange.lowerBound...]
                if let scriptEnd = tail.range(of: "</script>", options: .caseInsensitive) {
                    return String(tail[..<scriptEnd.lowerBound])
                }
                return String(tail.prefix(650_000))
            }
            return String(html.prefix(650_000))
        }()

        // Unescape Drive's JS hex/unicode string encoding (`\x22` -> `"`, `\x5b` -> `[`, `\x5d` -> `]`, `\u0026` -> `&`)
        let rawDecoded = workingSlice
            .replacingOccurrences(of: #"\\x22"#, with: "\"")
            .replacingOccurrences(of: #"\x22"#, with: "\"")
            .replacingOccurrences(of: #"\x5b"#, with: "[")
            .replacingOccurrences(of: #"\x5d"#, with: "]")
            .replacingOccurrences(of: #"\x27"#, with: "'")
            .replacingOccurrences(of: #"\u0026"#, with: "&")
            .replacingOccurrences(of: #"\u003d"#, with: "=")
            .replacingOccurrences(of: #"\/"#, with: "/")

        // Decode any `\uXXXX` sequences in-place on NSMutableString (O(N) memory, zero quadratic churn on huge folders!)
        let mutable = NSMutableString(string: rawDecoded)
        if let uRegex = try? NSRegularExpression(pattern: #"\\u([0-9A-Fa-f]{4})"#) {
            let matches = uRegex.matches(in: rawDecoded, range: NSRange(location: 0, length: mutable.length)).reversed()
            for m in matches where m.numberOfRanges >= 2 {
                if let val = UInt32(mutable.substring(with: m.range(at: 1)), radix: 16),
                   let scalar = UnicodeScalar(val) {
                    mutable.replaceCharacters(in: m.range, with: String(Character(scalar)))
                }
            }
        }
        let decoded = mutable as String

        // Drive `_DRIVE_ivd` rows look like: `["<fileID>",["<parentID>"],"<filename>","<mimeType>",...`
        let rowPattern = #"\["([A-Za-z0-9_-]{18,})",\s*\["[A-Za-z0-9_-]{10,}"\],\s*"([^"\\]{1,260})",\s*"([^"\\]{3,120})""#
        guard let regex = try? NSRegularExpression(pattern: rowPattern) else { return ([], []) }
        let ns = decoded as NSString
        var files: [MediaFolderGrouper.RemoteFileEntry] = []
        var subfolders: [String] = []
        var seenFiles = Set<String>()
        var seenFolders = Set<String>()

        regex.enumerateMatches(in: decoded, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match, match.numberOfRanges >= 4 else { return }
            let id = ns.substring(with: match.range(at: 1))
            let name = MediaFolderGrouper.decodeHTMLEntities(ns.substring(with: match.range(at: 2))).trimmingCharacters(in: .whitespacesAndNewlines)
            let mime = ns.substring(with: match.range(at: 3)).lowercased()
            guard !id.isEmpty, !name.isEmpty else { return }
            if mime == "application/vnd.google-apps.folder" {
                if seenFolders.insert(id).inserted { subfolders.append(id) }
                return
            }
            if seenFiles.insert(id).inserted, let stream = directDownload(fileID: id) {
                files.append(MediaFolderGrouper.RemoteFileEntry(
                    id: "gdrive-\(id)",
                    filename: name,
                    url: stream.absoluteString,
                    mirrorURL: legacyFallbackDownload(fileID: id)?.absoluteString
                ))
            }
        }
        return (files, subfolders)
    }

    private static func fetchSingleFolderRaw(folderID: String) async -> (files: [MediaFolderGrouper.RemoteFileEntry], subfolderIDs: [String]) {
        var filesByID: [String: MediaFolderGrouper.RemoteFileEntry] = [:]
        var subfolders: [String] = []
        var seenFolders = Set<String>()

        func merge(_ parsed: (files: [MediaFolderGrouper.RemoteFileEntry], subfolderIDs: [String])) {
            for f in parsed.files {
                // Prefer longer/non-truncated filename if the same fileID appears in both views
                if let existing = filesByID[f.id] {
                    if f.filename.count > existing.filename.count {
                        filesByID[f.id] = f
                    }
                } else {
                    filesByID[f.id] = f
                }
            }
            for sub in parsed.subfolderIDs where sub != folderID && seenFolders.insert(sub).inserted {
                subfolders.append(sub)
            }
        }

        // Run Pass 1 (embeddedfolderview) and Pass 2 (standard folder page `_DRIVE_ivd`) concurrently
        async let pass1HTML: String? = {
            guard let embedURL = URL(string: "https://drive.google.com/embeddedfolderview?id=\(folderID)#list") else { return nil }
            var req = URLRequest(url: embedURL)
            req.timeoutInterval = 18
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: req),
                  (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else { return nil }
            return String(data: data, encoding: .utf8)
        }()

        async let pass2HTML: String? = {
            guard let pageURL = URL(string: "https://drive.google.com/drive/folders/\(folderID)") else { return nil }
            var req = URLRequest(url: pageURL)
            req.timeoutInterval = 18
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: req),
                  (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else { return nil }
            return String(data: data, encoding: .utf8)
        }()

        let (html1, html2) = await (pass1HTML, pass2HTML)
        if let html1 { merge(parseEmbeddedFolderHTML(html1)) }
        if let html2 { merge(parseDriveFolderPageHTML(html2)) }

        return (Array(filesByID.values), subfolders)
    }

    /// Resolves public shared Google Drive folder entries (including nested subfolders like `Lyrics/` up to depth 2!)
    /// without personal OAuth2 tokens, pairing `.lrc`/`.elrc`/`.yrc`/`.krc`/`.qrc`/`.ttml`/`.srt`/cover sidecars cleanly.
    static func fetchPublicFolderItems(folderID: String) async -> [CatalogItem] {
        var allFilesByID: [String: MediaFolderGrouper.RemoteFileEntry] = [:]
        var visitedFolders: Set<String> = [folderID]
        var queue: [(id: String, depth: Int)] = [(folderID, 0)]
        let maxDepth = 2
        let maxFoldersToScan = 14
        var scannedCount = 0

        while !queue.isEmpty && scannedCount < maxFoldersToScan {
            let current = queue.removeFirst()
            scannedCount += 1
            let res = await fetchSingleFolderRaw(folderID: current.id)
            for f in res.files {
                if let existing = allFilesByID[f.id] {
                    if f.filename.count > existing.filename.count {
                        allFilesByID[f.id] = f
                    }
                } else {
                    allFilesByID[f.id] = f
                }
            }
            if current.depth < maxDepth {
                for sub in res.subfolderIDs where visitedFolders.insert(sub).inserted {
                    queue.append((sub, current.depth + 1))
                }
            }
        }

        return MediaFolderGrouper.group(
            entries: Array(allFilesByID.values),
            seriesID: "gdrive-folder-\(folderID)",
            sourceLabel: "Google Drive"
        )
    }
}

enum StreamResolver {
    static func firstHealthy(preferred: URL, mirrors: [URL], status: (URL) -> Int) -> URL? {
        let chain = [preferred] + mirrors
        for url in chain {
            let code = status(url)
            if code == 200 || code == 206 { return url }
            if code == 403 || code == 404 || code == 0 { continue }
            if (200..<400).contains(code) { return url }
        }
        return nil
    }

    /// Async live failover probe: checks preferred URL first, seamlessly falling back to mirrors on HTTP 403/404/network error.
    static func resolvePlayable(preferred: URL, mirrors: [URL]) async -> URL {
        if preferred.isFileURL || mirrors.isEmpty { return preferred }
        let chain = [preferred] + mirrors
        for candidate in chain {
            if candidate.isFileURL { return candidate }
            var req = URLRequest(url: candidate)
            req.httpMethod = "HEAD"
            req.timeoutInterval = 6
            if let (_, response) = try? await URLSession.shared.data(for: req),
               let http = response as? HTTPURLResponse {
                if http.statusCode == 200 || http.statusCode == 206 || (200..<400).contains(http.statusCode) {
                    return candidate
                }
                if http.statusCode == 405 {
                    // Server rejects HEAD; confirm via tiny Range GET
                    var getReq = URLRequest(url: candidate)
                    getReq.setValue("bytes=0-1", forHTTPHeaderField: "Range")
                    getReq.timeoutInterval = 6
                    if let (_, getResp) = try? await URLSession.shared.data(for: getReq),
                       let getHTTP = getResp as? HTTPURLResponse,
                       (200..<400).contains(getHTTP.statusCode) {
                        return candidate
                    }
                }
            }
        }
        return preferred
    }
}

enum ETagDecision {
    static func shouldReplace(status: Int) -> Bool { status == 200 }
    static func isUnchanged(status: Int) -> Bool { status == 304 }
}

/// Lightweight background source updater using HTTP HEAD + If-None-Match (ETag).
enum SourceAutoUpdater {
    static func checkForUpdate(source: SourceManifest) async -> SourceManifest? {
        guard let updateURL = source.updateURL else { return nil }
        var head = URLRequest(url: updateURL)
        head.httpMethod = "HEAD"
        head.timeoutInterval = 12
        if let etag = source.etag, !etag.isEmpty {
            head.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        if let (_, resp) = try? await URLSession.shared.data(for: head),
           let http = resp as? HTTPURLResponse {
            if ETagDecision.isUnchanged(status: http.statusCode) { return nil }
            let serverETag = http.value(forHTTPHeaderField: "ETag")
            if let serverETag, serverETag == source.etag { return nil }
        }

        var getReq = URLRequest(url: updateURL)
        getReq.timeoutInterval = 20
        if let etag = source.etag, !etag.isEmpty {
            getReq.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        guard let (data, resp) = try? await URLSession.shared.data(for: getReq),
              let http = resp as? HTTPURLResponse,
              ETagDecision.shouldReplace(status: http.statusCode),
              let text = String(data: data, encoding: .utf8),
              var fresh = try? SourceImporter.decode(text) else {
            return nil
        }
        fresh.etag = http.value(forHTTPHeaderField: "ETag") ?? source.etag
        fresh.passwordProtected = source.passwordProtected
        return fresh
    }
}

// MARK: - Dynamic REST API Mapping & Live API Search Engine

/// Extracts nested values from arbitrary JSON responses using dot paths (`data.items`),
/// array indices (`episodes.0.link_m3u8`), and `|` fallback chains (`poster_url|thumb_url|cover`).
enum JSONPathResolver {
    static func extract(from root: JSONValue, path: String) -> JSONValue? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return root }

        // Support `|` fallback chains (e.g. "poster_url|thumb_url|image")
        let alternatives = trimmed.split(separator: "|").map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for alt in alternatives where !alt.isEmpty {
            if let hit = walk(root, segments: splitPath(alt)), hit != .null {
                if let str = hit.string, str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    continue
                }
                return hit
            }
        }
        return nil
    }

    static func extractString(from root: JSONValue, path: String) -> String? {
        extract(from: root, path: path)?.stringified
    }

    static func extractDouble(from root: JSONValue, path: String) -> Double? {
        extract(from: root, path: path)?.double
    }

    static func extractInt(from root: JSONValue, path: String) -> Int? {
        extract(from: root, path: path)?.int
    }

    static func extractStringArray(from root: JSONValue, path: String) -> [String] {
        guard let val = extract(from: root, path: path) else { return [] }
        if let arr = val.array {
            return arr.compactMap { elem -> String? in
                if let s = elem.stringified { return s }
                // Handle object arrays like `[{"name": "Action"}]`
                return elem["name"]?.stringified ?? elem["title"]?.stringified ?? elem["url"]?.stringified
            }
        }
        if let s = val.stringified {
            return s.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return []
    }

    private static func splitPath(_ path: String) -> [String] {
        // Normalize bracket array indexing `items[0].url` -> `items.0.url`
        let normalized = path
            .replacingOccurrences(of: "[", with: ".")
            .replacingOccurrences(of: "]", with: "")
        return normalized.split(separator: ".").map(String.init).filter { !$0.isEmpty && $0 != "$" }
    }

    private static func walk(_ current: JSONValue, segments: [String]) -> JSONValue? {
        var cursor = current
        for seg in segments {
            switch cursor {
            case .object(let dict):
                if let next = dict[seg] {
                    cursor = next
                } else {
                    return nil
                }
            case .array(let arr):
                guard let idx = Int(seg), arr.indices.contains(idx) else { return nil }
                cursor = arr[idx]
            default:
                return nil
            }
        }
        return cursor
    }
}

/// Declarative configuration for mapping ANY REST/JSON API (catalog listing + live search + detail resolver) into Meine CatalogItems.
struct DynamicAPIConfig: Sendable, Equatable {
    var listURL: String?
    var searchURL: String?
    var detailURL: String?
    var method: String
    var headers: [String: String]
    var bodyTemplate: String?
    var itemsPath: String
    var searchItemsPath: String?
    var defaultKind: MediaKind
    var coverBaseURL: String?
    var streamBaseURL: String?
    var mapping: [String: String]

    static func parse(from config: JSONValue) -> DynamicAPIConfig {
        let listURL = config["listURL"]?.string
            ?? config["listUrl"]?.string
            ?? config["list_url"]?.string
            ?? config["catalogURL"]?.string
            ?? config["url"]?.string
        let searchURL = config["searchURL"]?.string
            ?? config["searchUrl"]?.string
            ?? config["search_url"]?.string
        let detailURL = config["detailURL"]?.string
            ?? config["detailUrl"]?.string
            ?? config["detail_url"]?.string
        let method = (config["method"]?.string ?? "GET").uppercased()

        var headers: [String: String] = [:]
        if let hdrObj = config["headers"]?.object {
            for (k, v) in hdrObj {
                if let s = v.stringified { headers[k] = s }
            }
        }

        let bodyTemplate = config["bodyTemplate"]?.string ?? config["body"]?.string
        let itemsPath = config["itemsPath"]?.string
            ?? config["items_path"]?.string
            ?? config["dataPath"]?.string
            ?? config["listPath"]?.string
            ?? ""
        let searchItemsPath = config["searchItemsPath"]?.string
            ?? config["search_items_path"]?.string

        let kindRaw = config["defaultKind"]?.string
            ?? config["kind"]?.string
            ?? config["mediaKind"]?.string
            ?? ""
        let defaultKind = MediaKind.parseFlexible(kindRaw) ?? .cinema

        let coverBaseURL = config["coverBaseURL"]?.string
            ?? config["cover_base_url"]?.string
            ?? config["imageBaseURL"]?.string
            ?? config["cdnImage"]?.string
        let streamBaseURL = config["streamBaseURL"]?.string
            ?? config["stream_base_url"]?.string

        var mapping: [String: String] = [:]
        if let mapObj = (config["mapping"] ?? config["fieldMap"] ?? config["fields"])?.object {
            for (k, v) in mapObj {
                if let s = v.stringified { mapping[k] = s }
            }
        }

        return DynamicAPIConfig(
            listURL: listURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            searchURL: searchURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            detailURL: detailURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            method: method,
            headers: headers,
            bodyTemplate: bodyTemplate,
            itemsPath: itemsPath.trimmingCharacters(in: .whitespacesAndNewlines),
            searchItemsPath: searchItemsPath?.trimmingCharacters(in: .whitespacesAndNewlines),
            defaultKind: defaultKind,
            coverBaseURL: coverBaseURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            streamBaseURL: streamBaseURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            mapping: mapping
        )
    }

    func toJSONValue() -> JSONValue {
        var dict: [String: JSONValue] = [
            "method": .string(method),
            "defaultKind": .string(defaultKind.rawValue)
        ]
        if let listURL, !listURL.isEmpty { dict["listURL"] = .string(listURL) }
        if let searchURL, !searchURL.isEmpty { dict["searchURL"] = .string(searchURL) }
        if let detailURL, !detailURL.isEmpty { dict["detailURL"] = .string(detailURL) }
        if !itemsPath.isEmpty { dict["itemsPath"] = .string(itemsPath) }
        if let searchItemsPath, !searchItemsPath.isEmpty { dict["searchItemsPath"] = .string(searchItemsPath) }
        if let coverBaseURL, !coverBaseURL.isEmpty { dict["coverBaseURL"] = .string(coverBaseURL) }
        if let streamBaseURL, !streamBaseURL.isEmpty { dict["streamBaseURL"] = .string(streamBaseURL) }
        if let bodyTemplate, !bodyTemplate.isEmpty { dict["bodyTemplate"] = .string(bodyTemplate) }
        if !headers.isEmpty {
            dict["headers"] = .object(headers.mapValues { .string($0) })
        }
        if !mapping.isEmpty {
            dict["mapping"] = .object(mapping.mapValues { .string($0) })
        }
        return .object(dict)
    }
}

struct DynamicAPITestResult: Sendable {
    var statusCode: Int
    var items: [CatalogItem]
    var detectedTopKeys: [String]
    var detectedItemKeys: [String]
    var errorMessage: String?
}

enum DynamicAPIMapper {
    private static let queryValueAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&=?+#;")
        return set
    }()

    /// Expands `{query}`, `{q}`, `{keyword}`, `{page}`, `{id}`, `{slug}` cleanly into an HTTP URL.
    static func expandURLTemplate(_ template: String, query: String? = nil, page: Int = 1, id: String? = nil) -> URL? {
        var expanded = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expanded.isEmpty else { return nil }
        let encodedQuery = (query ?? "").addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? (query ?? "")
        let encodedID = (id ?? "").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? (id ?? "")

        expanded = expanded
            .replacingOccurrences(of: "{query}", with: encodedQuery)
            .replacingOccurrences(of: "{q}", with: encodedQuery)
            .replacingOccurrences(of: "{keyword}", with: encodedQuery)
            .replacingOccurrences(of: "{page}", with: String(max(1, page)))
            .replacingOccurrences(of: "{id}", with: encodedID)
            .replacingOccurrences(of: "{slug}", with: encodedID)

        if let url = URL(string: expanded) { return url }
        if let safe = expanded.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) {
            return URL(string: safe)
        }
        return nil
    }

    static func resolveAssetURL(_ raw: String?, baseURL: String?, fallbackOrigin: URL?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.hasPrefix("file://") {
            return trimmed
        }
        if trimmed.hasPrefix("//") {
            return "https:\(trimmed)"
        }
        if let baseURL, !baseURL.isEmpty {
            let cleanBase = baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"
            let cleanRel = trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed
            return cleanBase + cleanRel
        }
        if let fallbackOrigin, let resolved = URL(string: trimmed, relativeTo: fallbackOrigin)?.absoluteString {
            return resolved
        }
        return trimmed
    }

    /// Locates the array of raw JSON item objects using explicit `itemsPath` or intelligent auto-detection.
    static func extractItemArray(from root: JSONValue, itemsPath: String) -> [JSONValue] {
        if !itemsPath.isEmpty {
            if let arr = JSONPathResolver.extract(from: root, path: itemsPath)?.array {
                return arr
            }
            if let single = JSONPathResolver.extract(from: root, path: itemsPath), case .object = single {
                return [single]
            }
            return []
        }

        if let arr = root.array { return arr }
        // Auto-detect common REST response wrappers (KKPhim/OPhim/TMDB/iTunes/Jikan/Subsonic/generic)
        let candidatePaths = [
            "data.items", "items", "results", "data.list", "data.data", "data.results",
            "data", "list", "songs", "tracks", "movies", "films", "entries", "catalog", "episodes"
        ]
        for path in candidatePaths {
            if let arr = JSONPathResolver.extract(from: root, path: path)?.array, !arr.isEmpty {
                return arr
            }
        }
        return []
    }

    /// Maps a JSON API response payload into `[CatalogItem]` using `DynamicAPIConfig` dot-path field mapping.
    static func mapResponse(
        _ root: JSONValue,
        config: DynamicAPIConfig,
        isSearch: Bool = false,
        sourceIDPrefix: String = "api",
        originURL: URL? = nil
    ) -> [CatalogItem] {
        let activePath = (isSearch ? (config.searchItemsPath ?? config.itemsPath) : config.itemsPath)
        let rawItems = extractItemArray(from: root, itemsPath: activePath)
        guard !rawItems.isEmpty else { return [] }

        // Optional response-level image CDN base (e.g. OPhim/KKPhim `APP_DOMAIN_CDN_IMAGE` or `pathImage`)
        let dynamicCoverBase = config.coverBaseURL
            ?? JSONPathResolver.extractString(from: root, path: "data.APP_DOMAIN_CDN_IMAGE|APP_DOMAIN_CDN_IMAGE|pathImage")

        let m = config.mapping
        let idPath = m["id"] ?? "id|_id|slug|trackId|collectionId|mal_id"
        let titlePath = m["title"] ?? "title|name|trackName|origin_name"
        let subtitlePath = m["subtitle"] ?? "subtitle|origin_name|collectionName|artistName|description|year"
        let kindPath = m["kind"] ?? "kind|mediaKind|type"
        let streamPath = m["streamURL"] ?? "streamURL|stream_url|link_m3u8|m3u8|video_url|previewUrl|play_url|url"
        let coverPath = m["coverURL"] ?? "coverURL|cover_url|poster_url|thumb_url|artworkUrl100|poster|cover|thumb|image|images.jpg.image_url"
        let artistPath = m["artist"] ?? "artist|artistName|author"
        let albumPath = m["album"] ?? "album|collectionName"
        let badgePath = m["badge"] ?? "badge|quality|episode_current|lang|format"
        let ratingPath = m["rating"] ?? "rating|score|vote_average|tmdb.vote_average"
        let durationPath = m["duration"] ?? "duration|trackTimeMillis|runtime"
        let tagsPath = m["tags"] ?? "tags|category|genres"
        let lyricsPath = m["lyricsURL"] ?? "lyricsURL|lyrics_url|lrc"
        let subtitleURLPath = m["subtitleURL"] ?? "subtitleURL|subtitle_url|sub"
        let seriesPath = m["seriesID"] ?? "seriesID|series_id|collectionId|slug"
        let seriesTitlePath = m["seriesTitle"] ?? "seriesTitle|series_title|series_name"
        let seasonPath = m["season"] ?? "season|seasonNumber"
        let episodePath = m["episode"] ?? "episode|trackNumber"
        let episodeTotalPath = m["episodeTotal"] ?? "episodeTotal|episode_total|trackCount"
        let pageURLsPath = m["pageURLs"] ?? "pageURLs|pages|images"
        let backdropPath = m["backdropURL"] ?? "backdropURL|backdrop_url|backdrop|fanart|thumb_url"
        let synopsisPath = m["synopsis"] ?? "synopsis|content|overview|summary|description"
        let yearPath = m["year"] ?? "year|releaseYear|release_date"
        let statusPath = m["status"] ?? "status|episode_current"
        let directorPath = m["director"] ?? "director"
        let authorPath = m["author"] ?? "author|writer"
        let castPath = m["cast"] ?? "cast|actor|actors|stars"
        let genresPath = m["genres"] ?? "genres|category"
        let detailURLPath = m["detailURL"] ?? "detailURL|detail_url"

        var results: [CatalogItem] = []
        results.reserveCapacity(rawItems.count)
        var seen = Set<String>()

        for (idx, row) in rawItems.enumerated() {
            guard let rawTitle = JSONPathResolver.extractString(from: row, path: titlePath), !rawTitle.isEmpty else {
                continue
            }
            let rawID = JSONPathResolver.extractString(from: row, path: idPath) ?? "\(idx)"
            let itemID = "\(sourceIDPrefix)-\(rawID)"
            guard seen.insert(itemID).inserted else { continue }

            let kindStr = JSONPathResolver.extractString(from: row, path: kindPath)
            let kind = kindStr.flatMap(MediaKind.parseFlexible) ?? config.defaultKind

            let subtitle = JSONPathResolver.extractString(from: row, path: subtitlePath) ?? ""
            let rawStream = JSONPathResolver.extractString(from: row, path: streamPath)
            let streamURL = resolveAssetURL(rawStream, baseURL: config.streamBaseURL, fallbackOrigin: originURL)

            var rawCover = JSONPathResolver.extractString(from: row, path: coverPath)
            // Upgrade iTunes 100x100bb thumbnails automatically to crisp 600x600bb artwork
            if let c = rawCover, c.contains("100x100bb") {
                rawCover = c.replacingOccurrences(of: "100x100bb", with: "600x600bb")
            }
            let coverURL = resolveAssetURL(rawCover, baseURL: dynamicCoverBase, fallbackOrigin: originURL)
            let backdropURL = resolveAssetURL(JSONPathResolver.extractString(from: row, path: backdropPath), baseURL: dynamicCoverBase, fallbackOrigin: originURL)

            let artist = JSONPathResolver.extractString(from: row, path: artistPath)
            let album = JSONPathResolver.extractString(from: row, path: albumPath)
            let badge = JSONPathResolver.extractString(from: row, path: badgePath)
            let rating = JSONPathResolver.extractDouble(from: row, path: ratingPath)
            var duration = JSONPathResolver.extractDouble(from: row, path: durationPath)
            // Normalize millisecond durations (e.g. iTunes `trackTimeMillis`) to seconds cleanly
            if let d = duration, d > 36_000 {
                duration = d / 1000.0
            }
            let tags = JSONPathResolver.extractStringArray(from: row, path: tagsPath)
            let genres = JSONPathResolver.extractStringArray(from: row, path: genresPath)
            let cast = JSONPathResolver.extractStringArray(from: row, path: castPath)
            let synopsis = JSONPathResolver.extractString(from: row, path: synopsisPath)
            let year = JSONPathResolver.extractString(from: row, path: yearPath)
            let status = JSONPathResolver.extractString(from: row, path: statusPath)
            let director = JSONPathResolver.extractString(from: row, path: directorPath)
            let author = JSONPathResolver.extractString(from: row, path: authorPath)
            let lyricsURL = resolveAssetURL(JSONPathResolver.extractString(from: row, path: lyricsPath), baseURL: config.streamBaseURL, fallbackOrigin: originURL)
            let subtitleURL = resolveAssetURL(JSONPathResolver.extractString(from: row, path: subtitleURLPath), baseURL: config.streamBaseURL, fallbackOrigin: originURL)
            let seriesID = JSONPathResolver.extractString(from: row, path: seriesPath)
            let seriesTitle = JSONPathResolver.extractString(from: row, path: seriesTitlePath)
            let season = JSONPathResolver.extractInt(from: row, path: seasonPath)
            let episode = JSONPathResolver.extractInt(from: row, path: episodePath)
            let episodeTotal = JSONPathResolver.extractInt(from: row, path: episodeTotalPath)
            let explicitDetail = JSONPathResolver.extractString(from: row, path: detailURLPath)
            let resolvedDetail: String? = {
                if let explicitDetail, !explicitDetail.isEmpty {
                    return resolveAssetURL(explicitDetail, baseURL: nil, fallbackOrigin: originURL)
                }
                if let tpl = config.detailURL, !tpl.isEmpty,
                   let expanded = expandURLTemplate(tpl, id: rawID)?.absoluteString {
                    return expanded
                }
                return nil
            }()
            let pages = JSONPathResolver.extractStringArray(from: row, path: pageURLsPath)
                .compactMap { resolveAssetURL($0, baseURL: dynamicCoverBase, fallbackOrigin: originURL) }

            results.append(CatalogItem(
                id: itemID,
                title: rawTitle,
                subtitle: subtitle.isEmpty ? (artist ?? originURL?.host ?? "API Động") : subtitle,
                kind: kind,
                symbol: kind.symbol,
                streamURL: streamURL,
                coverURL: coverURL,
                backdropURL: backdropURL,
                synopsis: synopsis,
                year: year,
                status: status,
                director: director,
                author: author,
                cast: cast,
                genres: genres,
                rating: rating,
                badge: badge,
                tags: tags,
                pageURLs: pages,
                lyricsURL: lyricsURL,
                subtitleURL: subtitleURL,
                duration: duration,
                artist: artist,
                album: album,
                seriesID: seriesID,
                seriesTitle: seriesTitle,
                season: season,
                episode: episode,
                episodeTotal: episodeTotal,
                detailURL: resolvedDetail
            ))
        }
        return results
    }

    static func buildRequest(url: URL, config: DynamicAPIConfig, query: String? = nil, page: Int = 1) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = config.method
        req.timeoutInterval = 18
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue("MeineiOS/3.0", forHTTPHeaderField: "User-Agent")
        for (k, v) in config.headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if config.method == "POST", let tpl = config.bodyTemplate, !tpl.isEmpty {
            let escapedQ = (query ?? "")
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
            let body = tpl
                .replacingOccurrences(of: "{query}", with: escapedQ)
                .replacingOccurrences(of: "{q}", with: escapedQ)
                .replacingOccurrences(of: "{keyword}", with: escapedQ)
                .replacingOccurrences(of: "{page}", with: String(max(1, page)))
            req.httpBody = body.data(using: .utf8)
            if req.value(forHTTPHeaderField: "Content-Type") == nil {
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        }
        return req
    }
}

struct ScrapeRule: Equatable {
    var itemPattern: String
    var titleGroup: Int
    var hrefGroup: Int
}

enum ScraperUpstream {
    static func extract(html: String, rule: ScrapeRule) -> [(title: String, href: String)] {
        guard let regex = try? NSRegularExpression(pattern: rule.itemPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }
        let ns = html as NSString
        var rows: [(String, String)] = []
        regex.enumerateMatches(in: html, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match else { return }
            func group(_ index: Int) -> String {
                guard index < match.numberOfRanges, match.range(at: index).location != NSNotFound else { return "" }
                return ns.substring(with: match.range(at: index))
            }
            let title = MediaFolderGrouper.decodeHTMLEntities(group(rule.titleGroup)).trimmingCharacters(in: .whitespacesAndNewlines)
            let href = group(rule.hrefGroup).trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty, !href.isEmpty { rows.append((title, href)) }
        }
        return rows
    }
}

/// Executes meta-source upstream pipelines (Dynamic REST API, Live API Search, Web Scraper, Google Drive Public) on demand.
enum UpstreamRunner {
    static func hydrate(_ source: SourceManifest) async -> SourceManifest {
        struct UpstreamResult: Sendable {
            let index: Int
            let driveFolderID: String?
            let items: [CatalogItem]
        }

        let results: [UpstreamResult] = await withTaskGroup(of: UpstreamResult.self) { group in
            for (idx, upstream) in source.upstreams.enumerated() {
                group.addTask {
                    switch upstream.kind {
                    case .googleDrivePublic:
                        if let rawFolder = upstream.config["folderID"]?.string ?? upstream.config["url"]?.string {
                            let id = DrivePublicResolver.folderID(from: rawFolder) ?? rawFolder
                            let driveItems = await DrivePublicResolver.fetchPublicFolderItems(folderID: id)
                            return UpstreamResult(index: idx, driveFolderID: id, items: driveItems)
                        }
                        return UpstreamResult(index: idx, driveFolderID: nil, items: [])
                    case .scraper:
                        guard let urlString = upstream.config["url"]?.string ?? upstream.config["listURL"]?.string,
                              let url = DynamicAPIMapper.expandURLTemplate(urlString, page: 1),
                              let pattern = upstream.config["itemPattern"]?.string ?? upstream.config["pattern"]?.string else {
                            return UpstreamResult(index: idx, driveFolderID: nil, items: [])
                        }
                        var req = URLRequest(url: url)
                        req.timeoutInterval = 18
                        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                        guard let (data, _) = try? await URLSession.shared.data(for: req),
                              let html = String(data: data, encoding: .utf8) else {
                            return UpstreamResult(index: idx, driveFolderID: nil, items: [])
                        }
                        let hrefGroup = upstream.config["hrefGroup"]?.int ?? 1
                        let titleGroup = upstream.config["titleGroup"]?.int ?? 2
                        let rule = ScrapeRule(itemPattern: pattern, titleGroup: titleGroup, hrefGroup: hrefGroup)
                        let kind = (upstream.config["kind"]?.string ?? upstream.config["defaultKind"]?.string)
                            .flatMap(MediaKind.parseFlexible) ?? .cinema
                        let scraped = ScraperUpstream.extract(html: html, rule: rule).enumerated().map { rIdx, row in
                            let resolvedHref = URL(string: row.href, relativeTo: url)?.absoluteString ?? row.href
                            return CatalogItem(
                                id: "\(upstream.id)-\(rIdx)",
                                title: row.title,
                                subtitle: url.host ?? "Web Upstream",
                                kind: kind,
                                symbol: kind.symbol,
                                streamURL: resolvedHref
                            )
                        }
                        return UpstreamResult(index: idx, driveFolderID: nil, items: scraped)
                    case .rest, .graphql:
                        let cfg = DynamicAPIConfig.parse(from: upstream.config)
                        guard let listTpl = cfg.listURL, !listTpl.isEmpty,
                              let url = DynamicAPIMapper.expandURLTemplate(listTpl, page: 1) else {
                            return UpstreamResult(index: idx, driveFolderID: nil, items: [])
                        }
                        let req = DynamicAPIMapper.buildRequest(url: url, config: cfg, page: 1)
                        guard let (data, resp) = try? await URLSession.shared.data(for: req),
                              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 200) else {
                            return UpstreamResult(index: idx, driveFolderID: nil, items: [])
                        }
                        if cfg.mapping.isEmpty && cfg.itemsPath.isEmpty,
                           let direct = try? JSONDecoder().decode([CatalogItem].self, from: data),
                           !direct.isEmpty {
                            return UpstreamResult(index: idx, driveFolderID: nil, items: direct)
                        } else if let json = JSONValue.decodeFast(from: data) {
                            let mapped = DynamicAPIMapper.mapResponse(
                                json,
                                config: cfg,
                                isSearch: false,
                                sourceIDPrefix: upstream.id,
                                originURL: url
                            )
                            return UpstreamResult(index: idx, driveFolderID: nil, items: mapped)
                        }
                        return UpstreamResult(index: idx, driveFolderID: nil, items: [])
                    default:
                        return UpstreamResult(index: idx, driveFolderID: nil, items: [])
                    }
                }
            }
            var collected: [UpstreamResult] = []
            for await res in group { collected.append(res) }
            return collected.sorted { $0.index < $1.index }
        }

        var updated = source
        var existingIDs = Set(updated.catalog.map(\.id))
        for res in results where !res.items.isEmpty {
            if let folderID = res.driveFolderID {
                let folderPrefix = "gdrive-folder-\(folderID)"
                let musicSeries = "\(folderPrefix)-music"
                updated.catalog.removeAll { item in
                    item.seriesID == folderPrefix
                        || item.seriesID == musicSeries
                        || (item.seriesID == nil && item.id.hasPrefix("gdrive-"))
                }
                existingIDs = Set(updated.catalog.map(\.id))
            }
            for item in res.items where existingIDs.insert(item.id).inserted {
                updated.catalog.append(item)
            }
        }
        return updated
    }

    /// Executes live API / web search against a source's configured `searchURL` upstreams.
    static func search(source: SourceManifest, query: String, page: Int = 1) async -> (items: [CatalogItem], error: String?) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], nil) }

        var hits: [CatalogItem] = []
        var seen = Set<String>()
        var lastError: String?

        for upstream in source.upstreams {
            switch upstream.kind {
            case .rest, .graphql:
                let cfg = DynamicAPIConfig.parse(from: upstream.config)
                guard let searchTpl = cfg.searchURL, !searchTpl.isEmpty,
                      let url = DynamicAPIMapper.expandURLTemplate(searchTpl, query: trimmed, page: page) else {
                    continue
                }
                let req = DynamicAPIMapper.buildRequest(url: url, config: cfg, query: trimmed, page: page)
                do {
                    let (data, resp) = try await URLSession.shared.data(for: req)
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
                    guard (200..<300).contains(code) else {
                        lastError = "\(source.name): HTTP \(code)"
                        continue
                    }
                    if let json = JSONValue.decodeFast(from: data) {
                        let mapped = DynamicAPIMapper.mapResponse(
                            json,
                            config: cfg,
                            isSearch: true,
                            sourceIDPrefix: "\(upstream.id)-s",
                            originURL: url
                        )
                        for item in mapped where seen.insert(item.id).inserted {
                            hits.append(item)
                        }
                    } else if let direct = try? JSONDecoder().decode([CatalogItem].self, from: data) {
                        for item in direct where seen.insert(item.id).inserted {
                            hits.append(item)
                        }
                    } else {
                        lastError = "\(source.name): API tìm kiếm trả về không phải JSON hợp lệ."
                    }
                } catch is CancellationError {
                    return (hits, nil)
                } catch {
                    lastError = "\(source.name): \(error.localizedDescription)"
                }

            case .scraper:
                guard let searchTpl = upstream.config["searchURL"]?.string
                        ?? upstream.config["searchUrl"]?.string
                        ?? upstream.config["search_url"]?.string,
                      !searchTpl.isEmpty,
                      let url = DynamicAPIMapper.expandURLTemplate(searchTpl, query: trimmed, page: page),
                      let pattern = upstream.config["searchItemPattern"]?.string
                        ?? upstream.config["itemPattern"]?.string
                        ?? upstream.config["pattern"]?.string else {
                    continue
                }
                var req = URLRequest(url: url)
                req.timeoutInterval = 18
                req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 200),
                   let html = String(data: data, encoding: .utf8) {
                    let hrefGroup = upstream.config["hrefGroup"]?.int ?? 1
                    let titleGroup = upstream.config["titleGroup"]?.int ?? 2
                    let rule = ScrapeRule(itemPattern: pattern, titleGroup: titleGroup, hrefGroup: hrefGroup)
                    let kind = (upstream.config["kind"]?.string ?? upstream.config["defaultKind"]?.string)
                        .flatMap(MediaKind.parseFlexible) ?? .cinema
                    for (idx, row) in ScraperUpstream.extract(html: html, rule: rule).enumerated() {
                        let id = "\(upstream.id)-s-\(idx)"
                        guard seen.insert(id).inserted else { continue }
                        let resolvedHref = URL(string: row.href, relativeTo: url)?.absoluteString ?? row.href
                        hits.append(CatalogItem(
                            id: id,
                            title: row.title,
                            subtitle: url.host ?? source.name,
                            kind: kind,
                            symbol: kind.symbol,
                            streamURL: resolvedHref
                        ))
                    }
                }
            default:
                break
            }
        }
        return (hits, hits.isEmpty ? lastError : nil)
    }

    /// Runs a live diagnostic test of a `DynamicAPIConfig` for the interactive API Builder UI.
    static func testDynamicAPI(config: DynamicAPIConfig, testQuery: String? = nil) async -> DynamicAPITestResult {
        let isSearch = (testQuery?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            && (config.searchURL?.isEmpty == false)
        let template = isSearch ? (config.searchURL ?? "") : (config.listURL ?? config.searchURL ?? "")
        guard let url = DynamicAPIMapper.expandURLTemplate(template, query: testQuery ?? "music", page: 1) else {
            return DynamicAPITestResult(statusCode: 0, items: [], detectedTopKeys: [], detectedItemKeys: [], errorMessage: "URL endpoint không hợp lệ.")
        }

        let req = DynamicAPIMapper.buildRequest(url: url, config: config, query: testQuery ?? "music", page: 1)
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
            guard (200..<300).contains(code) else {
                return DynamicAPITestResult(statusCode: code, items: [], detectedTopKeys: [], detectedItemKeys: [], errorMessage: "Máy chủ phản hồi mã HTTP \(code).")
            }
            guard let json = JSONValue.decodeFast(from: data) else {
                return DynamicAPITestResult(statusCode: code, items: [], detectedTopKeys: [], detectedItemKeys: [], errorMessage: "Phản hồi không phải JSON hợp lệ.")
            }
            let topKeys = json.object.map { Array($0.keys).sorted() } ?? []
            let rawItems = DynamicAPIMapper.extractItemArray(from: json, itemsPath: isSearch ? (config.searchItemsPath ?? config.itemsPath) : config.itemsPath)
            let itemKeys = rawItems.first?.object.map { Array($0.keys).sorted() } ?? []
            let mapped = DynamicAPIMapper.mapResponse(json, config: config, isSearch: isSearch, sourceIDPrefix: "preview", originURL: url)
            let err: String? = mapped.isEmpty
                ? (rawItems.isEmpty
                    ? "Tìm thấy JSON nhưng không có mảng mục ở itemsPath='\(config.itemsPath.isEmpty ? "tự động" : config.itemsPath)'. Các khóa gốc: \(topKeys.prefix(8).joined(separator: ", "))"
                    : "Tìm thấy \(rawItems.count) mục nhưng không khớp trường 'title'. Các khóa của mục: \(itemKeys.prefix(10).joined(separator: ", "))")
                : nil
            return DynamicAPITestResult(
                statusCode: code,
                items: mapped,
                detectedTopKeys: topKeys,
                detectedItemKeys: itemKeys,
                errorMessage: err
            )
        } catch {
            return DynamicAPITestResult(statusCode: 0, items: [], detectedTopKeys: [], detectedItemKeys: [], errorMessage: "Lỗi kết nối API: \(error.localizedDescription)")
        }
    }

    /// Resolves rich work metadata (synopsis, cast, director, episodes/chapters) from a dynamic REST `detailURL`.
    static func fetchWorkDetail(source: SourceManifest, work: CatalogWork) async -> CatalogWork? {
        var targetURL: URL?
        var activeConfig: DynamicAPIConfig?

        if let direct = work.detailURL, let parsed = URL(string: direct) {
            targetURL = parsed
            activeConfig = source.upstreams
                .filter { $0.kind == .rest || $0.kind == .graphql }
                .map { DynamicAPIConfig.parse(from: $0.config) }
                .first
        } else {
            for up in source.upstreams where up.kind == .rest || up.kind == .graphql {
                let cfg = DynamicAPIConfig.parse(from: up.config)
                if let tpl = cfg.detailURL, !tpl.isEmpty {
                    let slug = work.primaryItem.seriesID ?? work.id
                    if let expanded = DynamicAPIMapper.expandURLTemplate(tpl, id: slug) {
                        targetURL = expanded
                        activeConfig = cfg
                        break
                    }
                }
            }
        }

        guard let url = targetURL else { return nil }
        let cfg = activeConfig ?? DynamicAPIConfig(
            listURL: nil, searchURL: nil, detailURL: url.absoluteString,
            method: "GET", headers: [:], bodyTemplate: nil,
            itemsPath: "", searchItemsPath: nil, defaultKind: work.kind,
            coverBaseURL: nil, streamBaseURL: nil, mapping: [:]
        )

        let req = DynamicAPIMapper.buildRequest(url: url, config: cfg, page: 1)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 200),
              let root = JSONValue.decodeFast(from: data) else {
            return nil
        }

        let metaNode = root["movie"] ?? root["data"]?["item"] ?? root["data"] ?? root
        let cdnBase = cfg.coverBaseURL
            ?? JSONPathResolver.extractString(from: root, path: "data.APP_DOMAIN_CDN_IMAGE|APP_DOMAIN_CDN_IMAGE|pathImage")

        var updated = work
        if let syn = JSONPathResolver.extractString(from: metaNode, path: "synopsis|content|overview|summary|description"), !syn.isEmpty {
            updated.synopsis = syn.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let yr = JSONPathResolver.extractString(from: metaNode, path: "year|releaseYear|release_date"), !yr.isEmpty {
            updated.year = yr
        }
        if let st = JSONPathResolver.extractString(from: metaNode, path: "status|episode_current"), !st.isEmpty {
            updated.status = st
        }
        if let dir = JSONPathResolver.extractString(from: metaNode, path: "director"), !dir.isEmpty {
            updated.director = dir
        }
        if let auth = JSONPathResolver.extractString(from: metaNode, path: "author|writer"), !auth.isEmpty {
            updated.author = auth
        }
        if let backdrop = DynamicAPIMapper.resolveAssetURL(
            JSONPathResolver.extractString(from: metaNode, path: "backdropURL|backdrop_url|thumb_url|poster_url"),
            baseURL: cdnBase,
            fallbackOrigin: url
        ) {
            updated.backdropURL = backdrop
        }
        let castList = JSONPathResolver.extractStringArray(from: metaNode, path: "cast|actor|actors|stars")
        if !castList.isEmpty { updated.cast = castList }
        let genreList = JSONPathResolver.extractStringArray(from: metaNode, path: "genres|category")
        if !genreList.isEmpty { updated.genres = genreList }

        // Resolve nested OPhim/KKPhim `episodes[0].server_data[]` or flat `episodes[]`/`chapters[]`
        var resolvedEpisodes: [CatalogItem] = []
        if let serverBlocks = (root["episodes"] ?? root["data"]?["item"]?["episodes"])?.array {
            for block in serverBlocks {
                let serverRows = block["server_data"]?.array ?? [block]
                for (idx, row) in serverRows.enumerated() {
                    let link = JSONPathResolver.extractString(from: row, path: "link_m3u8|streamURL|stream_url|m3u8|url|link_embed")
                    let epTitle = JSONPathResolver.extractString(from: row, path: "name|title|filename") ?? "Tập \(idx + 1)"
                    let pages = JSONPathResolver.extractStringArray(from: row, path: "pageURLs|pages|images")
                        .compactMap { DynamicAPIMapper.resolveAssetURL($0, baseURL: cdnBase, fallbackOrigin: url) }
                    guard (link?.isEmpty == false) || !pages.isEmpty else { continue }
                    let epNum = JSONPathResolver.extractInt(from: row, path: "episode") ?? (idx + 1)
                    resolvedEpisodes.append(CatalogItem(
                        id: "\(work.id)-ep-\(epNum)-\(idx)",
                        title: "\(updated.title) · \(epTitle)",
                        subtitle: epTitle,
                        kind: work.kind,
                        symbol: work.kind.symbol,
                        streamURL: DynamicAPIMapper.resolveAssetURL(link, baseURL: cfg.streamBaseURL, fallbackOrigin: url),
                        coverURL: updated.coverURL,
                        backdropURL: updated.backdropURL,
                        synopsis: updated.synopsis,
                        year: updated.year,
                        status: updated.status,
                        director: updated.director,
                        author: updated.author,
                        cast: updated.cast,
                        genres: updated.genres,
                        rating: updated.rating,
                        tags: updated.tags,
                        pageURLs: pages,
                        seriesID: work.id,
                        seriesTitle: updated.title,
                        episode: epNum,
                        episodeTotal: serverRows.count
                    ))
                }
                if !resolvedEpisodes.isEmpty { break }
            }
        }
        if !resolvedEpisodes.isEmpty {
            updated.episodes = resolvedEpisodes
        }
        return updated
    }
}
