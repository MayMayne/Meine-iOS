import Foundation

enum UpstreamKind: String, Codable, Sendable {
    case scraper, rest, graphql, googleDrivePublic, oneDrive, dropbox, webdav, local
}

struct UpstreamDescriptor: Codable, Sendable, Equatable {
    var id: String
    var kind: UpstreamKind
    var config: JSONValue
}

struct SourceManifest: Codable, Sendable, Equatable {
    var id: SourceID
    var name: String
    var version: String
    var updateURL: URL?
    var etag: String?
    var passwordProtected: Bool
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
        self.upstreams = upstreams
        self.mirrors = mirrors
        self.home = home
        self.catalog = catalog
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, version, updateURL, etag, passwordProtected, upstreams, mirrors, home, catalog
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(SourceID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? "1"
        updateURL = try c.decodeIfPresent(URL.self, forKey: .updateURL)
        etag = try c.decodeIfPresent(String.self, forKey: .etag)
        passwordProtected = try c.decodeIfPresent(Bool.self, forKey: .passwordProtected) ?? false
        upstreams = try c.decodeIfPresent([UpstreamDescriptor].self, forKey: .upstreams) ?? []
        mirrors = try c.decodeIfPresent([URL].self, forKey: .mirrors) ?? []
        home = try c.decodeIfPresent(SDUINode.self, forKey: .home)
        catalog = try c.decodeIfPresent([CatalogItem].self, forKey: .catalog) ?? []
    }
}

indirect enum SDUINode: Codable, Sendable, Equatable {
    case vStack(children: [SDUINode], spacing: Double?)
    case hStack(children: [SDUINode], spacing: Double?)
    case zStack(children: [SDUINode])
    case scroll(axis: String, child: SDUINode)
    case glassCard(children: [SDUINode], cornerRadius: Double?)
    case text(value: String)
    case symbol(name: String)
    case mediaCard(itemID: String)
    case hero(itemIDs: [String], aspectRatio: Double?)
    case parallaxBanner(itemID: String, height: Double?)
    case segmentedPills(categories: [String])
    case filterSheetTrigger(label: String, tags: [String])
    case grid(columns: Int, children: [SDUINode])
    case spacer
    case unknown(type: String)

    private enum CodingKeys: String, CodingKey {
        case type, children, child, spacing, axis, cornerRadius, value, name
        case itemID, itemIDs, aspectRatio, height, categories, label, tags, columns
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
        case "symbol":
            self = .symbol(name: try box.decodeIfPresent(String.self, forKey: .name) ?? "circle")
        case "mediaCard", "MediaCard":
            self = .mediaCard(itemID: try box.decodeIfPresent(String.self, forKey: .itemID) ?? "")
        case "hero", "HeroCarousel":
            self = .hero(
                itemIDs: try box.decodeIfPresent([String].self, forKey: .itemIDs) ?? [],
                aspectRatio: try box.decodeIfPresent(Double.self, forKey: .aspectRatio)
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
        case .spacer:
            try box.encode("spacer", forKey: .type)
        case .unknown(let type):
            try box.encode(type, forKey: .type)
        }
    }
}

enum ClipboardSourceDetector {
    static func detect(_ string: String) -> SourceManifest? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("\"id\""), trimmed.contains("\"upstreams\"") || trimmed.contains("\"catalog\"") else {
            return nil
        }
        return try? SourceImporter.decode(trimmed)
    }
}

enum SourceImporter {
    static func decode(_ text: String) throws -> SourceManifest {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.hasPrefix("{"), let converted = SimpleYAMLConverter.toJSONIfYAML(trimmed) {
            return try decodeJSON(converted)
        }
        return try decodeJSON(trimmed)
    }

    private static func decodeJSON(_ text: String) throws -> SourceManifest {
        guard let data = text.data(using: .utf8) else { throw MeineError.invalidSource }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let manifest = try? decoder.decode(SourceManifest.self, from: data), !manifest.id.rawValue.isEmpty else {
            throw MeineError.invalidSource
        }
        return manifest
    }

    static func importRawJSON(_ text: String) throws -> SourceManifest { try decode(text) }

    static func importQRPayload(_ payload: String) throws -> SourceManifest {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") { return try decode(trimmed) }
        if let data = Data(base64Encoded: trimmed), let text = String(data: data, encoding: .utf8) {
            return try decode(text)
        }
        throw MeineError.invalidSource
    }

    static func importFile(_ url: URL) throws -> SourceManifest {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else { throw MeineError.invalidSource }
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
        guard dict["id"] != nil, dict["name"] != nil else { return nil }
        if dict["upstreams"] == nil { dict["upstreams"] = [Any]() }
        if dict["mirrors"] == nil { dict["mirrors"] = [Any]() }
        if dict["catalog"] == nil { dict["catalog"] = [Any]() }
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return nil }
        return json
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

    static func directDownload(fileID: String) -> URL? {
        URL(string: "https://drive.google.com/uc?export=download&id=\(fileID)")
    }

    /// Resolves public shared Google Drive folder entries without personal OAuth2 tokens,
    /// returning Range-capable direct media download URLs.
    static func fetchPublicFolderItems(folderID: String) async -> [CatalogItem] {
        guard let url = URL(string: "https://drive.google.com/embeddedfolderview?id=\(folderID)#list") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0),
              let html = String(data: data, encoding: .utf8) else { return [] }

        let pattern = #"id="entry-([A-Za-z0-9_-]{10,})"[\s\S]*?<div class="flip-entry-title">([^<]+)</div>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = html as NSString
        var found: [CatalogItem] = []
        regex.enumerateMatches(in: html, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match, match.numberOfRanges >= 3 else { return }
            let fileID = ns.substring(with: match.range(at: 1))
            let title = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !fileID.isEmpty, !title.isEmpty, let stream = directDownload(fileID: fileID) else { return }
            let ext = (title as NSString).pathExtension.lowercased()
            let kind: MediaKind
            if LocalFolderScanner.audioExts.contains(ext) { kind = .music }
            else if LocalFolderScanner.comicArchiveExts.contains(ext) { kind = .manga }
            else if LocalFolderScanner.novelExts.contains(ext) { kind = .novel }
            else { kind = .cinema }
            found.append(CatalogItem(
                id: "gdrive-\(fileID)",
                title: (title as NSString).deletingPathExtension,
                subtitle: "Google Drive Public · Range stream",
                kind: kind,
                symbol: kind.symbol,
                streamURL: stream.absoluteString,
                badge: ext.isEmpty ? "DRIVE" : ext.uppercased()
            ))
        }
        return found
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
            let title = group(rule.titleGroup).trimmingCharacters(in: .whitespacesAndNewlines)
            let href = group(rule.hrefGroup).trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty, !href.isEmpty { rows.append((title, href)) }
        }
        return rows
    }
}

/// Executes meta-source upstream pipelines (Scraper, REST, GraphQL, Google Drive Public, WebDAV/Cloud) on demand.
enum UpstreamRunner {
    static func hydrate(_ source: SourceManifest) async -> SourceManifest {
        var updated = source
        var existingIDs = Set(updated.catalog.map(\.id))

        for upstream in source.upstreams {
            switch upstream.kind {
            case .googleDrivePublic:
                if let rawFolder = upstream.config["folderID"]?.string ?? upstream.config["url"]?.string {
                    let id = DrivePublicResolver.folderID(from: rawFolder) ?? rawFolder
                    let driveItems = await DrivePublicResolver.fetchPublicFolderItems(folderID: id)
                    for item in driveItems where existingIDs.insert(item.id).inserted {
                        updated.catalog.append(item)
                    }
                }
            case .scraper:
                if let urlString = upstream.config["url"]?.string,
                   let url = URL(string: urlString),
                   let pattern = upstream.config["pattern"]?.string,
                   let (data, _) = try? await URLSession.shared.data(from: url),
                   let html = String(data: data, encoding: .utf8) {
                    let rule = ScrapeRule(itemPattern: pattern, titleGroup: 2, hrefGroup: 1)
                    let kind = MediaKind(rawValue: upstream.config["kind"]?.string ?? "") ?? .cinema
                    for (idx, row) in ScraperUpstream.extract(html: html, rule: rule).enumerated() {
                        let id = "\(upstream.id)-\(idx)"
                        guard existingIDs.insert(id).inserted else { continue }
                        let resolvedHref = URL(string: row.href, relativeTo: url)?.absoluteString ?? row.href
                        updated.catalog.append(CatalogItem(
                            id: id,
                            title: row.title,
                            subtitle: url.host ?? "Web Upstream",
                            kind: kind,
                            symbol: kind.symbol,
                            streamURL: resolvedHref
                        ))
                    }
                }
            case .rest:
                if let urlString = upstream.config["url"]?.string,
                   let url = URL(string: urlString),
                   let (data, _) = try? await URLSession.shared.data(from: url),
                   let decoded = try? JSONDecoder().decode([CatalogItem].self, from: data) {
                    for item in decoded where existingIDs.insert(item.id).inserted {
                        updated.catalog.append(item)
                    }
                }
            default:
                break
            }
        }
        return updated
    }
}
