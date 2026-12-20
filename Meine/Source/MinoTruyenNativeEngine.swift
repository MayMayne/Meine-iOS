import Foundation

// MARK: - Mino Truyện + Mino Truyện 18+ Native JSON API Engine
// Direct native client for `https://api.cloudkk-v2.xyz` backing `https://minotruyenv1.com` / `https://minotruyen.pages.dev`.
// Supports Comics (`category=comics`), Manga (`category=manga`), All (`comics` + `manga` or unrestricted with NSFW),
// and Hentai 18+ (`category=hentai`), plus live tag filtering (`includeTags`), full-chapter pagination,
// clean server selection (`drmData == nil`), and `#mino-v1|` -> `#v4|` DRM descrambling bridge.

actor MinoTruyenGenreCache {
    static let shared = MinoTruyenGenreCache()

    private struct CacheEntry {
        let genres: [SourceGenre]
        let fetchedAt: Date
    }

    private let ttlSeconds: TimeInterval = 1800
    private var entriesByCategory: [String: CacheEntry] = [:]
    private var observedTagsByCategory: [String: [Int: String]] = [:]

    private static let curatedSFWTags: [(id: Int, name: String)] = [
        (8, "Action"),
        (12, "Adventure"),
        (128, "Comedy"),
        (184, "Drama"),
        (204, "Fantasy"),
        (441, "Romance"),
        (482, "Slice of Life"),
        (454, "School Life"),
        (507, "Supernatural"),
        (367, "Mystery"),
        (432, "Psychological"),
        (190, "Ecchi"),
        (262, "Harem"),
        (471, "Shounen"),
        (469, "Shoujo"),
        (460, "Seinen"),
        (334, "Manhwa"),
        (333, "Manhua"),
        (332, "Manga"),
        (596, "Webtoon"),
        (555, "Truyện Màu"),
        (260, "Hành Động"),
        (419, "Phiêu Lưu"),
        (287, "Huyền Huyễn"),
        (604, "Xuyên Không"),
        (117, "Chuyển Sinh"),
        (549, "Trọng Sinh"),
        (591, "Võ Thuật"),
        (304, "Kinh Dị"),
        (339, "Mạt Thế"),
        (274, "Hiện Đại"),
        (279, "Học Đường"),
        (254, "Hài Hước"),
        (179, "Đời Thường"),
        (584, "Viễn Tưởng")
    ]

    private static let curatedHentaiTags: [(id: Int, name: String)] = [
        (334, "Manhwa"),
        (183, "Doujinshi"),
        (405, "Oneshot"),
        (223, "Full Color"),
        (441, "Romance"),
        (184, "Drama"),
        (340, "Mature"),
        (11, "Adult"),
        (190, "Ecchi"),
        (262, "Harem"),
        (62, "Big Boobs"),
        (61, "Big Ass"),
        (348, "MILF"),
        (456, "Schoolgirl"),
        (500, "Stockings"),
        (368, "Nakadashi"),
        (15, "Ahegao"),
        (393, "NTR"),
        (291, "Incest"),
        (8, "Action"),
        (128, "Comedy"),
        (204, "Fantasy")
    ]

    func recordTags(_ tags: [(id: Int, name: String)], category: String) {
        guard !tags.isEmpty else { return }
        let key = normalizedBucketKey(category)
        var bucket = observedTagsByCategory[key] ?? [:]
        for tag in tags where tag.id > 0 {
            let formatted = Self.formatDisplayName(tag.name)
            if !formatted.isEmpty {
                bucket[tag.id] = formatted
            }
        }
        observedTagsByCategory[key] = bucket
    }

    func genres(category: String, apiBase: String, webOrigin: String) async -> [SourceGenre] {
        let key = normalizedBucketKey(category)
        let now = Date()
        if let cached = entriesByCategory[key], now.timeIntervalSince(cached.fetchedAt) < ttlSeconds, !cached.genres.isEmpty {
            return cached.genres
        }

        var merged: [Int: (name: String, weight: Int)] = [:]
        let seedTags = (key == "hentai") ? Self.curatedHentaiTags : Self.curatedSFWTags
        for (idx, seed) in seedTags.enumerated() {
            merged[seed.id] = (seed.name, max(1, 50 - idx))
        }
        if let observed = observedTagsByCategory[key] {
            for (aid, name) in observed {
                let prevWeight = merged[aid]?.weight ?? 10
                merged[aid] = (name, prevWeight + 5)
            }
        }

        let probeCategories: [String] = (key == "all") ? ["comics", "manga"] : [key]
        for cat in probeCategories {
            let queryItems = [
                URLQueryItem(name: "category", value: cat),
                URLQueryItem(name: "format", value: "book"),
                URLQueryItem(name: "page", value: "1"),
                URLQueryItem(name: "take", value: "48"),
                URLQueryItem(name: "order", value: "desc")
            ]
            let resp = await MinoTruyenNativeEngine.fetchJSON(
                apiBase: apiBase,
                path: "/api/books",
                queryItems: queryItems,
                webOrigin: webOrigin
            )
            if let books = resp.json?["data"]?["books"]?.array {
                for book in books {
                    guard let rawTags = book["tags"]?.array else { continue }
                    for tag in rawTags {
                        guard let aid = tag["attributeId"]?.int, aid > 0,
                              let rawName = tag["name"]?.string else { continue }
                        let display = Self.formatDisplayName(rawName)
                        guard !display.isEmpty else { continue }
                        let current = merged[aid]
                        merged[aid] = (current?.name ?? display, (current?.weight ?? 0) + 2)
                    }
                }
            }
        }

        var updatedObserved = observedTagsByCategory[key] ?? [:]
        for (aid, entry) in merged {
            updatedObserved[aid] = entry.name
        }
        observedTagsByCategory[key] = updatedObserved

        let result: [SourceGenre] = merged
            .sorted { lhs, rhs in
                if lhs.value.weight != rhs.value.weight {
                    return lhs.value.weight > rhs.value.weight
                }
                return lhs.value.name.localizedCaseInsensitiveCompare(rhs.value.name) == .orderedAscending
            }
            .map { aid, entry in
                SourceGenre(
                    id: "\(MinoTruyenNativeEngine.genreIDPrefix)\(aid)",
                    name: entry.name,
                    slug: GenreSlugHelper.slugify(entry.name)
                )
            }

        if !result.isEmpty {
            entriesByCategory[key] = CacheEntry(genres: result, fetchedAt: now)
        }
        return result
    }

    func resolveAttributeIDs(
        for selectedGenres: [SourceGenre],
        category: String,
        apiBase: String,
        webOrigin: String
    ) async -> [Int] {
        guard !selectedGenres.isEmpty else { return [] }
        var resolved: [Int] = []
        var needsCatalogLookup: [SourceGenre] = []

        for g in selectedGenres {
            if g.id.hasPrefix(MinoTruyenNativeEngine.genreIDPrefix),
               let directID = Int(g.id.dropFirst(MinoTruyenNativeEngine.genreIDPrefix.count)),
               directID > 0 {
                if !resolved.contains(directID) { resolved.append(directID) }
            } else {
                needsCatalogLookup.append(g)
            }
        }

        if !needsCatalogLookup.isEmpty {
            let catalog = await genres(category: category, apiBase: apiBase, webOrigin: webOrigin)
            for target in needsCatalogLookup {
                if let match = catalog.first(where: { GenreSlugHelper.matches($0, selected: target) }),
                   match.id.hasPrefix(MinoTruyenNativeEngine.genreIDPrefix),
                   let aid = Int(match.id.dropFirst(MinoTruyenNativeEngine.genreIDPrefix.count)),
                   aid > 0,
                   !resolved.contains(aid) {
                    resolved.append(aid)
                }
            }
        }
        return resolved
    }

    private func normalizedBucketKey(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "manga": return "manga"
        case "hentai": return "hentai"
        case "all": return "all"
        default: return "comics"
        }
    }

    private static func formatDisplayName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let lower = trimmed.lowercased()
        switch lower {
        case "milf": return "MILF"
        case "ntr": return "NTR"
        case "bl": return "BL"
        case "gl": return "GL"
        case "cg": return "CG"
        case "3d": return "3D"
        case "sci-fi": return "Sci-Fi"
        case "slice of life": return "Slice of Life"
        default:
            return trimmed
                .split(separator: " ")
                .map { word -> String in
                    let w = String(word)
                    guard let first = w.first else { return w }
                    return String(first).uppercased() + w.dropFirst()
                }
                .joined(separator: " ")
        }
    }
}

enum MinoTruyenNativeEngine {
    static let defaultWebOrigin = "https://minotruyenv1.com"
    static let defaultAPIBase = "https://api.cloudkk-v2.xyz"
    static let knownMirrors: [String] = [
        "https://minotruyenv1.com",
        "https://minotruyen.pages.dev"
    ]
    static let defaultPageSize = 24
    static let genreIDPrefix = "mino-tag-"

    private static let minoDRMXorKeyBytes: [UInt8] = Array("3141592653589793".utf8)
    private static let htmlTagRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<[^>]+>"#)
    private static let trailingReadMoreRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?is)(?:\s+Xem\s+thêm)+\s*$"#
    )

    struct ParsedBookTarget: Sendable, Equatable {
        let bookID: String
        let category: String?
    }

    struct ParsedChapterTarget: Sendable, Equatable {
        let bookID: String
        let chapterID: String
        let category: String?
    }

    struct APIResponse: Sendable {
        let json: JSONValue?
        let statusCode: Int?
        let errorMessage: String?
    }

    // MARK: - Host & Config Recognition

    static func isMinoTruyenHost(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasPrefix("minotruyen://") { return true }
        let host: String = {
            if let u = URL(string: trimmed), let h = u.host, !h.isEmpty {
                return h
            }
            if !trimmed.contains("://"),
               let u = URL(string: "https://\(trimmed)"),
               let h = u.host, !h.isEmpty {
                return h
            }
            return trimmed
        }()
        return host.contains("minotruyen")
            || host == "api.cloudkk-v2.xyz"
            || host.hasSuffix(".cloudkk-v2.xyz")
    }

    static func isMinoTruyenPluginZipURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if isMinoTruyenHost(trimmed) { return true }
        let lower = trimmed.lowercased()
        return lower.contains("/minotruyen/") || lower.hasSuffix("/minotruyen.zip")
    }

    static func isMinoTruyenConfig(_ config: JSONValue) -> Bool {
        if let minoCat = config["minoCategory"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           !minoCat.isEmpty {
            return true
        }
        for key in ["baseURL", "sourceURL", "apiURL", "homepage"] {
            if let raw = config[key]?.string, isMinoTruyenHost(raw) {
                return true
            }
        }
        if let mirrors = config["mirrors"]?.array {
            for m in mirrors {
                if let raw = m.string, isMinoTruyenHost(raw) {
                    return true
                }
            }
        }
        for key in ["pluginZipURL", "url"] {
            if let raw = config[key]?.string, isMinoTruyenPluginZipURL(raw) {
                return true
            }
        }
        return false
    }

    static func preferredWebOrigin(config: JSONValue? = nil, fallbackURLString: String? = nil) -> String {
        var candidates: [String] = []
        if let fb = fallbackURLString, !fb.isEmpty {
            candidates.append(fb)
        }
        if let config {
            if let base = config["baseURL"]?.string { candidates.append(base) }
            if let src = config["sourceURL"]?.string { candidates.append(src) }
            if let mirrors = config["mirrors"]?.array {
                candidates.append(contentsOf: mirrors.compactMap(\.string))
            }
        }
        for raw in candidates {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let migrated = trimmed.replacingOccurrences(of: "minotruyenv7.xyz", with: "minotruyenv1.com", options: [.caseInsensitive])
            let rewritten = RuntimeDomainRedirectRegistry.shared.rewriteURLString(migrated)
            guard let url = URL(string: rewritten),
                  let scheme = url.scheme?.lowercased(),
                  (scheme == "https" || scheme == "http"),
                  let host = url.host?.lowercased(),
                  host.contains("minotruyen") else {
                continue
            }
            if let port = url.port {
                return "\(scheme)://\(host):\(port)"
            }
            return "\(scheme)://\(host)"
        }
        return defaultWebOrigin
    }

    static func preferredAPIBase(config: JSONValue? = nil, source: SourceManifest? = nil) -> String {
        if let raw = config?["apiURL"]?.string?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")),
           !raw.isEmpty,
           URL(string: raw)?.host != nil {
            return raw
        }
        if let source {
            for up in source.upstreams where isMinoTruyenConfig(up.config) {
                if let raw = up.config["apiURL"]?.string?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")),
                   !raw.isEmpty,
                   URL(string: raw)?.host != nil {
                    return raw
                }
            }
        }
        return defaultAPIBase
    }

    static func resolvedCategory(from config: JSONValue) -> String {
        let rawCandidates = [
            config["minoCategory"]?.string,
            config["category"]?.string
        ]
        for raw in rawCandidates {
            guard let val = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !val.isEmpty else {
                continue
            }
            switch val {
            case "comics", "comic":
                return "comics"
            case "manga":
                return "manga"
            case "hentai", "18+", "nsfw":
                return "hentai"
            case "all":
                return "all"
            default:
                continue
            }
        }
        if config["nsfw"]?.bool == true || config["isNSFW"]?.bool == true {
            return "hentai"
        }
        return "comics"
    }

    static func normalizedWebCategory(_ raw: String?) -> String {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "manga": return "manga"
        case "hentai": return "hentai"
        default: return "comics"
        }
    }

    static func webBookURL(bookID: String, category: String?, webOrigin: String = defaultWebOrigin) -> String {
        let cleanOrigin = webOrigin.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let effectiveOrigin = cleanOrigin.isEmpty ? defaultWebOrigin : cleanOrigin
        let cat = normalizedWebCategory(category)
        return "\(effectiveOrigin)/\(cat)/books/\(bookID)"
    }

    static func webChapterURL(bookID: String, chapterID: String, category: String?, webOrigin: String = defaultWebOrigin) -> String {
        let cleanOrigin = webOrigin.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let effectiveOrigin = cleanOrigin.isEmpty ? defaultWebOrigin : cleanOrigin
        let cat = normalizedWebCategory(category)
        return "\(effectiveOrigin)/\(cat)/books/\(bookID)/\(chapterID)"
    }

    // MARK: - URL & Custom Scheme Parsers

    private static func parseURLSafely(_ target: String) -> URL? {
        if let direct = URL(string: target) { return direct }
        if target.hasPrefix("/"), let rel = URL(string: "\(defaultWebOrigin)\(target)") { return rel }
        if let encoded = target.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) {
            if let direct = URL(string: encoded) { return direct }
            if encoded.hasPrefix("/") {
                return URL(string: "\(defaultWebOrigin)\(encoded)")
            }
            return URL(string: "\(defaultWebOrigin)/\(encoded)")
        }
        return nil
    }

    static func parseBookTarget(from raw: String) -> ParsedBookTarget? {
        var target = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return nil }

        if target.hasPrefix("wpmanga://manga|") {
            target = String(target.dropFirst("wpmanga://manga|".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if target.hasPrefix("wpmanga://chapter|") {
            target = String(target.dropFirst("wpmanga://chapter|".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Custom scheme: `minotruyen://book|{category}|{bookId}` or `minotruyen://book|{bookId}` or `minotruyen://book/{bookId}`
        if target.lowercased().hasPrefix("minotruyen://") {
            let rest = String(target.dropFirst("minotruyen://".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if rest.contains("|") {
                let parts = rest.split(separator: "|", omittingEmptySubsequences: false).map {
                    String($0).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if parts.count >= 3, parts[0].lowercased() == "book" || parts[0].lowercased() == "manga" {
                    let cat = parts[1].isEmpty ? nil : parts[1].lowercased()
                    if let bid = extractNumericID(from: parts[2]) {
                        return ParsedBookTarget(bookID: bid, category: cat)
                    }
                } else if parts.count == 2, parts[0].lowercased() == "book" || parts[0].lowercased() == "manga" {
                    if let bid = extractNumericID(from: parts[1]) {
                        return ParsedBookTarget(bookID: bid, category: nil)
                    }
                } else if parts.count >= 2, parts[0].lowercased() == "chapter" {
                    if let bid = extractNumericID(from: parts[1]) {
                        return ParsedBookTarget(bookID: bid, category: nil)
                    }
                }
            } else {
                let segs = rest.split(separator: "/").map(String.init)
                if segs.count >= 2, ["book", "books", "manga", "chapter"].contains(segs[0].lowercased()) {
                    if let bid = extractNumericID(from: segs[1]) {
                        return ParsedBookTarget(bookID: bid, category: nil)
                    }
                }
            }
        }

        if target.allSatisfy(\.isNumber) {
            return ParsedBookTarget(bookID: target, category: nil)
        }

        guard let url = parseURLSafely(target) else { return nil }
        let pathSegments = url.path
            .split(separator: "/")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var detectedCategory: String?
        for (idx, seg) in pathSegments.enumerated() {
            let low = seg.lowercased()
            if low == "comics" || low == "manga" || low == "hentai" {
                detectedCategory = low
            }
            if (low == "books" || low == "book") && idx + 1 < pathSegments.count {
                if let bid = extractNumericID(from: pathSegments[idx + 1]) {
                    return ParsedBookTarget(bookID: bid, category: detectedCategory)
                }
            }
        }

        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let qBookID = comps.queryItems?.first(where: {
               let k = $0.name.lowercased()
               return k == "bookid" || k == "book_id"
           })?.value,
           let bid = extractNumericID(from: qBookID) {
            return ParsedBookTarget(bookID: bid, category: detectedCategory)
        }

        return nil
    }

    static func parseChapterTarget(from raw: String) -> ParsedChapterTarget? {
        var target = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return nil }

        if target.hasPrefix("wpmanga://chapter|") {
            target = String(target.dropFirst("wpmanga://chapter|".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Custom scheme: `minotruyen://chapter|{bookId}|{chapterId}` or `minotruyen://chapter/{bookId}/{chapterId}`
        if target.lowercased().hasPrefix("minotruyen://") {
            let rest = String(target.dropFirst("minotruyen://".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if rest.contains("|") {
                let parts = rest.split(separator: "|", omittingEmptySubsequences: false).map {
                    String($0).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if parts.count >= 3, parts[0].lowercased() == "chapter",
                   let bid = extractNumericID(from: parts[1]),
                   let cid = extractNumericID(from: parts[2]) {
                    let cat = parts.count >= 4 && !parts[3].isEmpty ? parts[3].lowercased() : nil
                    return ParsedChapterTarget(bookID: bid, chapterID: cid, category: cat)
                }
            } else {
                let segs = rest.split(separator: "/").map(String.init)
                if segs.count >= 3, segs[0].lowercased() == "chapter",
                   let bid = extractNumericID(from: segs[1]),
                   let cid = extractNumericID(from: segs[2]) {
                    return ParsedChapterTarget(bookID: bid, chapterID: cid, category: nil)
                }
            }
        }

        guard let url = parseURLSafely(target) else { return nil }
        let pathSegments = url.path
            .split(separator: "/")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var detectedCategory: String?
        for (idx, seg) in pathSegments.enumerated() {
            let low = seg.lowercased()
            if low == "comics" || low == "manga" || low == "hentai" {
                detectedCategory = low
            }
            if (low == "books" || low == "book") && idx + 2 < pathSegments.count,
               let bid = extractNumericID(from: pathSegments[idx + 1]) {
                let nextSeg = pathSegments[idx + 2].lowercased()
                if (nextSeg == "chapters" || nextSeg == "chapter") && idx + 3 < pathSegments.count,
                   let cid = extractNumericID(from: pathSegments[idx + 3]) {
                    return ParsedChapterTarget(bookID: bid, chapterID: cid, category: detectedCategory)
                }
                if let cid = extractNumericID(from: pathSegments[idx + 2]) {
                    return ParsedChapterTarget(bookID: bid, chapterID: cid, category: detectedCategory)
                }
            }
        }

        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let qBookID = comps.queryItems?.first(where: {
               let k = $0.name.lowercased()
               return k == "bookid" || k == "book_id"
           })?.value,
           let qChapID = comps.queryItems?.first(where: {
               let k = $0.name.lowercased()
               return k == "chapterid" || k == "chapter_id"
           })?.value,
           let bid = extractNumericID(from: qBookID),
           let cid = extractNumericID(from: qChapID) {
            return ParsedChapterTarget(bookID: bid, chapterID: cid, category: detectedCategory)
        }

        return nil
    }

    private static func extractNumericID(from rawSegment: String) -> String? {
        let trimmed = rawSegment
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ".html", with: "", options: [.caseInsensitive])
        guard !trimmed.isEmpty else { return nil }
        if trimmed.allSatisfy(\.isNumber) {
            return trimmed
        }
        if let dash = trimmed.lastIndex(of: "-") {
            let tail = String(trimmed[trimmed.index(after: dash)...])
            if !tail.isEmpty && tail.allSatisfy(\.isNumber) {
                return tail
            }
        }
        return nil
    }

    // MARK: - HTTP JSON Transport

    static func fetchJSON(
        apiBase: String,
        path: String,
        queryItems: [URLQueryItem],
        webOrigin: String
    ) async -> APIResponse {
        let cleanBase = apiBase.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let candidates: [String] = cleanBase.isEmpty || cleanBase == defaultAPIBase
            ? [defaultAPIBase]
            : [cleanBase, defaultAPIBase]

        let originHeader = webOrigin.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let effectiveOrigin = originHeader.isEmpty ? defaultWebOrigin : originHeader
        let refererHeader = "\(effectiveOrigin)/"
        var lastStatus: Int?
        var lastError: String?

        for base in candidates {
            guard var comps = URLComponents(string: "\(base)\(path)") else {
                lastError = "URL API Mino Truyện không hợp lệ."
                continue
            }
            if !queryItems.isEmpty {
                comps.queryItems = queryItems
            }
            guard let url = comps.url else {
                lastError = "Không tạo được yêu cầu Mino Truyện API."
                continue
            }

            var req = URLRequest(url: url)
            req.timeoutInterval = 12.0
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(effectiveOrigin, forHTTPHeaderField: "Origin")
            req.setValue(refererHeader, forHTTPHeaderField: "Referer")

            do {
                let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
                lastStatus = status
                if (200..<300).contains(status),
                   let parsed = JSONValue.decodeFast(from: data) {
                    return APIResponse(json: parsed, statusCode: status, errorMessage: nil)
                }
                lastError = "Mino Truyện API lỗi HTTP \(status)"
            } catch {
                lastError = "Không thể kết nối Mino Truyện API."
            }
        }

        return APIResponse(json: nil, statusCode: lastStatus, errorMessage: lastError)
    }

    // MARK: - Public Engine Entry Points

    static func fetchGenres(config: JSONValue) async -> [SourceGenre] {
        let category = resolvedCategory(from: config)
        let apiBase = preferredAPIBase(config: config)
        let webOrigin = preferredWebOrigin(config: config)
        return await MinoTruyenGenreCache.shared.genres(
            category: category,
            apiBase: apiBase,
            webOrigin: webOrigin
        )
    }

    static func fetchCatalogPage(
        upstreamID: String,
        config: JSONValue,
        sort: SourceBrowseSort,
        page: Int,
        genre: SourceGenre? = nil,
        genres: [SourceGenre] = [],
        includeNSFW: Bool = false
    ) async -> CatalogPageResult {
        let safePage = max(1, page)
        let apiBase = preferredAPIBase(config: config)
        let webOrigin = preferredWebOrigin(config: config)
        let category = resolvedCategory(from: config)
        let sourceName = displaySourceName(config: config, category: category)
        let effectiveGenres = genres.isEmpty ? (genre.map { [$0] } ?? []) : genres

        var resolvedTagIDs: [Int] = []
        if !effectiveGenres.isEmpty {
            resolvedTagIDs = await MinoTruyenGenreCache.shared.resolveAttributeIDs(
                for: effectiveGenres,
                category: category,
                apiBase: apiBase,
                webOrigin: webOrigin
            )
            if resolvedTagIDs.isEmpty {
                return CatalogPageResult(items: [], hasNextPage: false, nextPage: safePage, error: nil)
            }
        }

        let allowNSFW = includeNSFW || (config["nsfw"]?.bool == true) || (config["isNSFW"]?.bool == true)

        if category == "all" && !allowNSFW {
            return await fetchMergedSFWBooksPage(
                upstreamID: upstreamID,
                sourceName: sourceName,
                apiBase: apiBase,
                webOrigin: webOrigin,
                sort: sort,
                page: safePage,
                tagIDs: resolvedTagIDs,
                query: nil
            )
        }

        let categoryParam: String? = (category == "all") ? nil : category
        let useFeatured = (sort == .popular && resolvedTagIDs.isEmpty)

        var res = await fetchBooksPageSingle(
            upstreamID: upstreamID,
            sourceName: sourceName,
            categoryParam: categoryParam,
            fallbackCategory: categoryParam ?? "comics",
            apiBase: apiBase,
            webOrigin: webOrigin,
            page: safePage,
            take: defaultPageSize,
            featuredOnly: useFeatured,
            tagIDs: resolvedTagIDs,
            query: nil
        )

        if useFeatured && safePage == 1 && res.items.isEmpty {
            res = await fetchBooksPageSingle(
                upstreamID: upstreamID,
                sourceName: sourceName,
                categoryParam: categoryParam,
                fallbackCategory: categoryParam ?? "comics",
                apiBase: apiBase,
                webOrigin: webOrigin,
                page: safePage,
                take: defaultPageSize,
                featuredOnly: false,
                tagIDs: resolvedTagIDs,
                query: nil
            )
        }
        return res
    }

    static func search(
        upstreamID: String,
        config: JSONValue,
        query: String,
        page: Int = 1,
        includeNSFW: Bool = false
    ) async -> (items: [CatalogItem], error: String?) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return ([], nil) }

        let safePage = max(1, page)
        let apiBase = preferredAPIBase(config: config)
        let webOrigin = preferredWebOrigin(config: config)
        let category = resolvedCategory(from: config)
        let sourceName = displaySourceName(config: config, category: category)
        let allowNSFW = includeNSFW || (config["nsfw"]?.bool == true) || (config["isNSFW"]?.bool == true)

        if category == "all" && !allowNSFW {
            let res = await fetchMergedSFWBooksPage(
                upstreamID: upstreamID,
                sourceName: sourceName,
                apiBase: apiBase,
                webOrigin: webOrigin,
                sort: .latest,
                page: safePage,
                tagIDs: [],
                query: trimmedQuery
            )
            return (res.items, res.error)
        }

        let categoryParam: String? = (category == "all") ? nil : category
        let res = await fetchBooksPageSingle(
            upstreamID: upstreamID,
            sourceName: sourceName,
            categoryParam: categoryParam,
            fallbackCategory: categoryParam ?? "comics",
            apiBase: apiBase,
            webOrigin: webOrigin,
            page: safePage,
            take: defaultPageSize,
            featuredOnly: false,
            tagIDs: [],
            query: trimmedQuery
        )
        return (res.items, res.error)
    }

    static func fetchWorkDetail(
        work: CatalogWork,
        rawTarget: String,
        source: SourceManifest? = nil
    ) async -> CatalogWork? {
        guard let parsed = parseBookTarget(from: rawTarget) else {
            return nil
        }

        let matchedConfig = source?.upstreams.first(where: { isMinoTruyenConfig($0.config) })?.config
        let apiBase = preferredAPIBase(config: matchedConfig, source: source)
        let webOrigin = preferredWebOrigin(config: matchedConfig, fallbackURLString: rawTarget)
        let bookID = parsed.bookID

        async let bookRespTask = fetchJSON(
            apiBase: apiBase,
            path: "/api/books/\(bookID)",
            queryItems: [],
            webOrigin: webOrigin
        )
        async let chaptersRespTask = fetchJSON(
            apiBase: apiBase,
            path: "/api/books/\(bookID)/chapters",
            queryItems: [
                URLQueryItem(name: "order", value: "desc"),
                URLQueryItem(name: "page", value: "1"),
                URLQueryItem(name: "take", value: "10000")
            ],
            webOrigin: webOrigin
        )

        let (bookResp, chaptersResp) = await (bookRespTask, chaptersRespTask)
        let bookNode = bookResp.json?["data"]?["book"]
        let chapterRows = chaptersResp.json?["data"]?["chapters"]?.array ?? []

        guard bookNode != nil || !chapterRows.isEmpty else {
            return nil
        }

        var updated = work
        let effectiveCategory = normalizedWebCategory(bookNode?["category"]?.string ?? parsed.category)
        let canonicalWebBookURL = webBookURL(bookID: bookID, category: effectiveCategory, webOrigin: webOrigin)
        let canonicalDetailScheme = "wpmanga://manga|\(canonicalWebBookURL)"
        updated.detailURL = canonicalDetailScheme

        let referer = "\(webOrigin)/"

        if let book = bookNode {
            if let rawTitle = book["info"]?["title"]?.string ?? book["title"]?.string,
               let cleanTitle = cleanBookTitle(rawTitle) {
                updated.title = cleanTitle
            }

            if let rawCover = book["cover"]?["imageUrl"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawCover.isEmpty,
               let resolvedCover = DynamicAPIMapper.resolveAssetURL(rawCover, baseURL: nil, fallbackOrigin: URL(string: webOrigin)) {
                updated.coverURL = resolvedCover
                CloudHTTPAuthRegistry.shared.registerSafeImageReferer(
                    imageURLs: [resolvedCover],
                    refererBase: referer,
                    userAgent: LiveMangaSourceEngine.browserUA
                )
            }

            if let rawDesc = book["description"]?.string,
               let cleanDesc = cleanSynopsis(rawDesc) {
                updated.synopsis = cleanDesc
            }

            if let authorsArr = book["authors"]?.array {
                let authorNames: [String] = authorsArr.compactMap { entry in
                    let rawName = entry["author"]?["name"]?.string
                        ?? entry["name"]?.string
                        ?? entry.string
                    guard let cleaned = EditorialMetadataSanitizer.cleanText(rawName), !cleaned.isEmpty else {
                        return nil
                    }
                    return cleaned
                }
                if !authorNames.isEmpty {
                    updated.author = Array(Set(authorNames)).sorted().joined(separator: ", ")
                }
            }

            if let tagsArr = book["tags"]?.array {
                var genreNames: [String] = []
                var seenGenres = Set<String>()
                var observedTags: [(id: Int, name: String)] = []
                for tag in tagsArr {
                    guard let rawName = tag["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !rawName.isEmpty else { continue }
                    if let aid = tag["attributeId"]?.int, aid > 0 {
                        observedTags.append((aid, rawName))
                    }
                    let formatted = formatTagLabel(rawName)
                    if seenGenres.insert(formatted.lowercased()).inserted {
                        genreNames.append(formatted)
                    }
                }
                if !genreNames.isEmpty {
                    updated.genres = genreNames
                }
                if !observedTags.isEmpty {
                    await MinoTruyenGenreCache.shared.recordTags(observedTags, category: effectiveCategory)
                }
            }

            if let rating = book["rating"]?.double, rating > 0, rating <= 10 {
                updated.rating = rating
            }

            if let createdAt = book["createdAt"]?.string, createdAt.count >= 4 {
                let yr = String(createdAt.prefix(4))
                if yr.allSatisfy(\.isNumber) {
                    updated.year = yr
                }
            }

            if let statusRaw = book["status"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                if statusRaw == "completed" || statusRaw == "full" || statusRaw == "done" {
                    updated.status = "Hoàn thành"
                } else if statusRaw == "ongoing" || statusRaw == "main" {
                    updated.status = "Đang tiến hành"
                }
            }
        }

        let subtitleName = (effectiveCategory == "hentai")
            ? "Mino Truyện 18+"
            : (effectiveCategory == "manga" ? "Mino Manga" : "Mino Truyện")

        var seenChapterIDs = Set<String>()
        var chapterEntries: [(order: Double, idx: Int, item: CatalogItem)] = []
        chapterEntries.reserveCapacity(chapterRows.count)

        let totalCount = chapterRows.count
        for (idx, row) in chapterRows.enumerated() {
            guard let cid = (row["chapterId"]?.stringified ?? row["id"]?.stringified)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !cid.isEmpty,
                  seenChapterIDs.insert(cid).inserted else {
                continue
            }

            let numStr = (row["chapterNumber"]?.stringified ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rawTitle = (row["title"]?.string ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanChTitle = EditorialMetadataSanitizer.cleanText(rawTitle) ?? ""

            let rawOrderCandidate: Double? = row["order"]?.double
                ?? Double(numStr)
                ?? LiveMangaSourceEngine.parseDecimalChapterNumber(from: cleanChTitle)
            let orderVal: Double = rawOrderCandidate.flatMap { $0.isFinite ? $0 : nil }
                ?? Double(max(1, totalCount - idx))

            let displayNum: String = {
                if !numStr.isEmpty { return numStr }
                if orderVal.isFinite,
                   abs(orderVal) < 1_000_000,
                   orderVal.truncatingRemainder(dividingBy: 1) == 0 {
                    return "\(Int(orderVal))"
                }
                return String(format: "%.1f", orderVal)
            }()

            let displayTitle: String = {
                if cleanChTitle.isEmpty {
                    return "Chapter \(displayNum)"
                }
                let low = cleanChTitle.lowercased()
                if low == displayNum.lowercased() {
                    return "Chapter \(displayNum)"
                }
                if low.contains("chap") || low.contains("chương") || low.contains("chuong") {
                    return cleanChTitle
                }
                return "Chapter \(displayNum) · \(cleanChTitle)"
            }()

            let chapWebURL = webChapterURL(
                bookID: bookID,
                chapterID: cid,
                category: effectiveCategory,
                webOrigin: webOrigin
            )

            let safeEpisodeInt: Int? = (orderVal.isFinite && orderVal >= 0 && orderVal < 1_000_000)
                ? Int(orderVal.rounded(.down))
                : nil

            let item = CatalogItem(
                id: "mino-\(bookID)-ch-\(cid)",
                title: displayTitle,
                subtitle: subtitleName,
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                coverURL: updated.coverURL,
                badge: "Ch.\(displayNum)",
                tags: effectiveCategory == "hentai" ? ["Manga", "Mino Truyện 18+", "18+"] : ["Manga", subtitleName],
                seriesID: updated.id,
                seriesTitle: updated.title,
                episode: safeEpisodeInt,
                episodeTotal: totalCount,
                detailURL: "wpmanga://chapter|\(chapWebURL)",
                workDetailURL: canonicalDetailScheme
            )
            chapterEntries.append((order: orderVal, idx: idx, item: item))
        }

        if !chapterEntries.isEmpty {
            chapterEntries.sort { lhs, rhs in
                if lhs.order != rhs.order {
                    return lhs.order < rhs.order
                }
                return lhs.idx > rhs.idx
            }
            updated.episodes = chapterEntries.map(\.item)
        }

        return updated
    }

    static func resolveChapterPages(rawTarget: String, apiBase: String? = nil) async -> [String] {
        guard let parsed = parseChapterTarget(from: rawTarget) else {
            MangaChapterPageResolver.recordDiagnostic("Liên kết chương Mino Truyện không hợp lệ.")
            return []
        }

        let trimmedAPI = apiBase?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) ?? ""
        let effectiveAPI = trimmedAPI.isEmpty ? defaultAPIBase : trimmedAPI
        let webOrigin = preferredWebOrigin(fallbackURLString: rawTarget)

        let resp = await fetchJSON(
            apiBase: effectiveAPI,
            path: "/api/books/\(parsed.bookID)/chapters/\(parsed.chapterID)",
            queryItems: [],
            webOrigin: webOrigin
        )

        guard let images = resp.json?["data"]?["chapter"]?["images"]?.array, !images.isEmpty else {
            MangaChapterPageResolver.recordDiagnostic(resp.errorMessage ?? "Mino Truyện API không trả về trang ảnh.")
            return []
        }

        let indexedImages = images.enumerated().map { (idx, node) -> (order: Double, idx: Int, node: JSONValue) in
            let ord = node["order"]?.double ?? Double(idx + 1)
            return (ord, idx, node)
        }.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.idx < rhs.idx
        }

        let originURL = URL(string: webOrigin)
        var pageURLs: [String] = []
        var cleanImageURLs: [String] = []
        pageURLs.reserveCapacity(indexedImages.count)
        cleanImageURLs.reserveCapacity(indexedImages.count)

        for entry in indexedImages {
            guard let picked = pickImageServerURL(from: entry.node, fallbackOrigin: originURL) else {
                continue
            }
            pageURLs.append(picked.finalURL)
            cleanImageURLs.append(picked.cleanURL)
        }

        if !cleanImageURLs.isEmpty {
            CloudHTTPAuthRegistry.shared.registerSafeImageReferer(
                imageURLs: cleanImageURLs,
                refererBase: "\(defaultWebOrigin)/",
                userAgent: LiveMangaSourceEngine.browserUA
            )
            if webOrigin != defaultWebOrigin {
                CloudHTTPAuthRegistry.shared.registerSafeImageReferer(
                    imageURLs: cleanImageURLs,
                    refererBase: "\(webOrigin)/",
                    userAgent: LiveMangaSourceEngine.browserUA
                )
            }
        } else {
            MangaChapterPageResolver.recordDiagnostic("Chương Mino Truyện trả về 0 trang ảnh hợp lệ.")
        }

        return pageURLs
    }

    // MARK: - Internal Listing & Mapping Helpers

    private static func fetchBooksPageSingle(
        upstreamID: String,
        sourceName: String,
        categoryParam: String?,
        fallbackCategory: String,
        apiBase: String,
        webOrigin: String,
        page: Int,
        take: Int,
        featuredOnly: Bool,
        tagIDs: [Int],
        query: String?
    ) async -> CatalogPageResult {
        var queryItems: [URLQueryItem] = []
        if let categoryParam, !categoryParam.isEmpty {
            queryItems.append(URLQueryItem(name: "category", value: categoryParam))
        }
        queryItems.append(URLQueryItem(name: "format", value: "book"))
        queryItems.append(URLQueryItem(name: "page", value: "\(page)"))
        queryItems.append(URLQueryItem(name: "take", value: "\(take)"))
        queryItems.append(URLQueryItem(name: "order", value: "desc"))
        if featuredOnly {
            queryItems.append(URLQueryItem(name: "isFeatured", value: "true"))
        }
        if !tagIDs.isEmpty {
            let joined = tagIDs.map(String.init).joined(separator: ",")
            queryItems.append(URLQueryItem(name: "includeTags", value: joined))
        }
        if let query, !query.isEmpty {
            queryItems.append(URLQueryItem(name: "q", value: query))
        }

        let resp = await fetchJSON(
            apiBase: apiBase,
            path: "/api/books",
            queryItems: queryItems,
            webOrigin: webOrigin
        )

        guard let json = resp.json else {
            return CatalogPageResult(
                items: [],
                hasNextPage: false,
                nextPage: page,
                error: resp.errorMessage ?? "Không thể kết nối Mino Truyện API."
            )
        }

        let rows = json["data"]?["books"]?.array ?? []
        let mapped = await mapBooks(
            rows,
            upstreamID: upstreamID,
            sourceName: sourceName,
            fallbackCategory: fallbackCategory,
            webOrigin: webOrigin
        )

        let metaPage = json["meta"]?["page"]?.int ?? page
        let metaPageCount = json["meta"]?["pageCount"]?.int ?? (mapped.count >= take ? page + 1 : page)
        let hasNext = (metaPage < metaPageCount) && !mapped.isEmpty

        return CatalogPageResult(
            items: mapped,
            hasNextPage: hasNext,
            nextPage: page + 1,
            error: mapped.isEmpty && query != nil ? "Không tìm thấy truyện phù hợp." : nil
        )
    }

    private static func fetchMergedSFWBooksPage(
        upstreamID: String,
        sourceName: String,
        apiBase: String,
        webOrigin: String,
        sort: SourceBrowseSort,
        page: Int,
        tagIDs: [Int],
        query: String?
    ) async -> CatalogPageResult {
        let halfTake = max(12, defaultPageSize / 2)
        let useFeatured = (sort == .popular && tagIDs.isEmpty && (query?.isEmpty ?? true))

        async let comicsTask = fetchBooksPageSingle(
            upstreamID: upstreamID,
            sourceName: sourceName,
            categoryParam: "comics",
            fallbackCategory: "comics",
            apiBase: apiBase,
            webOrigin: webOrigin,
            page: page,
            take: halfTake,
            featuredOnly: useFeatured,
            tagIDs: tagIDs,
            query: query
        )
        async let mangaTask = fetchBooksPageSingle(
            upstreamID: upstreamID,
            sourceName: sourceName,
            categoryParam: "manga",
            fallbackCategory: "manga",
            apiBase: apiBase,
            webOrigin: webOrigin,
            page: page,
            take: halfTake,
            featuredOnly: useFeatured,
            tagIDs: tagIDs,
            query: query
        )

        let (comicsRes, mangaRes) = await (comicsTask, mangaTask)

        var merged: [CatalogItem] = []
        var seenSeries = Set<String>()
        let maxCount = max(comicsRes.items.count, mangaRes.items.count)
        merged.reserveCapacity(comicsRes.items.count + mangaRes.items.count)

        for idx in 0..<maxCount {
            if idx < comicsRes.items.count {
                let it = comicsRes.items[idx]
                let key = it.seriesID ?? it.id
                if seenSeries.insert(key).inserted { merged.append(it) }
            }
            if idx < mangaRes.items.count {
                let it = mangaRes.items[idx]
                let key = it.seriesID ?? it.id
                if seenSeries.insert(key).inserted { merged.append(it) }
            }
        }

        let hasNext = (comicsRes.hasNextPage || mangaRes.hasNextPage) && !merged.isEmpty
        let err = merged.isEmpty ? (comicsRes.error ?? mangaRes.error) : nil
        return CatalogPageResult(items: merged, hasNextPage: hasNext, nextPage: page + 1, error: err)
    }

    private static func mapBooks(
        _ rows: [JSONValue],
        upstreamID: String,
        sourceName: String,
        fallbackCategory: String,
        webOrigin: String
    ) async -> [CatalogItem] {
        let originURL = URL(string: webOrigin)
        let referer = "\(defaultWebOrigin)/"
        var seenIDs = Set<String>()
        var coversToRegister: [String] = []
        var observedTagsByCat: [String: [(id: Int, name: String)]] = [:]
        var out: [CatalogItem] = []
        out.reserveCapacity(rows.count)

        for row in rows {
            guard let bookID = (row["bookId"]?.stringified ?? row["id"]?.stringified)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !bookID.isEmpty,
                  seenIDs.insert(bookID).inserted else {
                continue
            }

            let rawTitle = row["info"]?["title"]?.string
                ?? row["title"]?.string
                ?? row["name"]?.string
                ?? ""
            guard let title = cleanBookTitle(rawTitle) else {
                continue
            }

            let bookCategory = normalizedWebCategory(row["category"]?.string ?? fallbackCategory)
            let isAdult = (row["isAdult"]?.bool == true) || (bookCategory == "hentai")

            let rawCover = row["cover"]?["imageUrl"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedCover = DynamicAPIMapper.resolveAssetURL(rawCover, baseURL: nil, fallbackOrigin: originURL)
            if let resolvedCover {
                coversToRegister.append(resolvedCover)
            }

            let synopsis = cleanSynopsis(row["description"]?.string)

            var genres: [String] = []
            var seenGenres = Set<String>()
            if let tagsArr = row["tags"]?.array {
                for tag in tagsArr {
                    guard let rawName = tag["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !rawName.isEmpty else { continue }
                    if let aid = tag["attributeId"]?.int, aid > 0 {
                        observedTagsByCat[bookCategory, default: []].append((aid, rawName))
                    }
                    let formatted = formatTagLabel(rawName)
                    if seenGenres.insert(formatted.lowercased()).inserted {
                        genres.append(formatted)
                    }
                }
            }

            let latestChapterNum: String? = {
                guard let chapters = row["chapters"]?.array, !chapters.isEmpty else { return nil }
                let best = chapters.max { lhs, rhs in
                    let lOrd = lhs["order"]?.double ?? Double(lhs["chapterNumber"]?.stringified ?? "") ?? 0
                    let rOrd = rhs["order"]?.double ?? Double(rhs["chapterNumber"]?.stringified ?? "") ?? 0
                    return lOrd < rOrd
                }
                if let num = best?["chapterNumber"]?.stringified, !num.isEmpty {
                    return num
                }
                if let ord = best?["order"]?.int, ord > 0 {
                    return "\(ord)"
                }
                return nil
            }()

            let badge: String = {
                if let ch = latestChapterNum, !ch.isEmpty {
                    return "Ch.\(ch)"
                }
                return isAdult ? "18+" : "Mino"
            }()

            var tags = ["Manga", sourceName, "VI"]
            if isAdult {
                tags.append("18+")
            }

            let webURL = webBookURL(bookID: bookID, category: bookCategory, webOrigin: webOrigin)
            let detailScheme = "wpmanga://manga|\(webURL)"

            out.append(CatalogItem(
                id: "\(upstreamID)-mino-\(bookID)",
                title: title,
                subtitle: sourceName,
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                coverURL: resolvedCover,
                synopsis: synopsis,
                genres: genres,
                badge: badge,
                tags: tags,
                seriesID: "mino-\(bookID)",
                seriesTitle: title,
                detailURL: detailScheme,
                workDetailURL: detailScheme
            ))
        }

        if !coversToRegister.isEmpty {
            CloudHTTPAuthRegistry.shared.registerSafeImageReferer(
                imageURLs: coversToRegister,
                refererBase: referer,
                userAgent: LiveMangaSourceEngine.browserUA
            )
        }
        for (cat, tagList) in observedTagsByCat where !tagList.isEmpty {
            await MinoTruyenGenreCache.shared.recordTags(tagList, category: cat)
        }

        return out
    }

    // MARK: - Server Selection & DRM Bridge

    private static func pickImageServerURL(
        from imageNode: JSONValue,
        fallbackOrigin: URL?
    ) -> (finalURL: String, cleanURL: String)? {
        if let servers = imageNode["servers"]?.array, !servers.isEmpty {
            // 1) Prefer the first server with `drmData == nil` (or empty) and a valid non-empty `imageUrl`.
            for sv in servers {
                let rawDRM = sv["drmData"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                let hasDRM = (rawDRM?.isEmpty == false)
                guard !hasDRM,
                      let rawURL = sv["imageUrl"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawURL.isEmpty,
                      let resolved = DynamicAPIMapper.resolveAssetURL(rawURL, baseURL: nil, fallbackOrigin: fallbackOrigin) else {
                    continue
                }
                return (resolved, resolved)
            }

            // 2) Fallback: pick the first server with a non-empty `imageUrl`, bridging `#mino-v1|` DRM into `#v4|` if present.
            for sv in servers {
                guard let rawURL = sv["imageUrl"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawURL.isEmpty,
                      let resolved = DynamicAPIMapper.resolveAssetURL(rawURL, baseURL: nil, fallbackOrigin: fallbackOrigin) else {
                    continue
                }
                if let rawDRM = sv["drmData"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !rawDRM.isEmpty,
                   let bridgedDRM = normalizeMinoDRMDataForDescrambler(rawDRM) {
                    return (CuuTruyenDRMDescrambler.attachDRM(bridgedDRM, to: resolved), resolved)
                }
                return (resolved, resolved)
            }
        }

        if let directURL = imageNode["imageUrl"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           !directURL.isEmpty,
           let resolved = DynamicAPIMapper.resolveAssetURL(directURL, baseURL: nil, fallbackOrigin: fallbackOrigin) {
            return (resolved, resolved)
        }

        return nil
    }

    /// Translates MinoTruyen's `#mino-v1|<dy>-<h>|...` XOR-encoded DRM token (same `"3141592653589793"` key and
    /// horizontal strip geometry as Cứu Truyện `#v4|`) into a `#v4|` token understood by `CuuTruyenDRMDescrambler`.
    private static func normalizeMinoDRMDataForDescrambler(_ drmDataBase64: String) -> String? {
        let cleaned = drmDataBase64
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
        guard let raw = Data(base64Encoded: cleaned), !raw.isEmpty else { return nil }

        let keyCount = minoDRMXorKeyBytes.count
        guard keyCount > 0 else { return nil }

        var decrypted = [UInt8](repeating: 0, count: raw.count)
        for i in 0..<raw.count {
            decrypted[i] = raw[i] ^ minoDRMXorKeyBytes[i % keyCount]
        }
        guard let decodedText = String(bytes: decrypted, encoding: .utf8) else { return nil }

        if decodedText.hasPrefix("#v4|") {
            return cleaned
        }
        guard decodedText.hasPrefix("#mino-v1|") else {
            return nil
        }

        let rewritten = "#v4|" + String(decodedText.dropFirst("#mino-v1|".count))
        let plainBytes = Array(rewritten.utf8)
        var reencrypted = [UInt8](repeating: 0, count: plainBytes.count)
        for i in 0..<plainBytes.count {
            reencrypted[i] = plainBytes[i] ^ minoDRMXorKeyBytes[i % keyCount]
        }
        return Data(reencrypted).base64EncodedString()
    }

    // MARK: - Text Helpers

    private static func displaySourceName(config: JSONValue, category: String) -> String {
        for key in ["sourceName", "name", "pluginName"] {
            if let s = config[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                return s
            }
        }
        switch category {
        case "hentai": return "Mino Truyện 18+"
        case "manga": return "Mino Manga"
        default: return "Mino Truyện"
        }
    }

    private static func cleanBookTitle(_ raw: String) -> String? {
        let decoded = EditorialMetadataSanitizer.decodeHTMLEntities(raw)
        if let cleaned = EditorialMetadataSanitizer.cleanText(decoded), !cleaned.isEmpty {
            return cleaned
        }
        let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func cleanSynopsis(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var text = raw
        if text.contains("<"), let rx = htmlTagRegex {
            let range = NSRange(location: 0, length: (text as NSString).length)
            text = rx.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        }
        text = EditorialMetadataSanitizer.decodeHTMLEntities(text)
        if let rx = trailingReadMoreRegex {
            let range = NSRange(location: 0, length: (text as NSString).length)
            text = rx.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        }
        if let cleaned = EditorialMetadataSanitizer.cleanText(text, preserveNewlines: true), !cleaned.isEmpty {
            return cleaned
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func formatTagLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let lower = trimmed.lowercased()
        switch lower {
        case "milf": return "MILF"
        case "ntr": return "NTR"
        case "bl": return "BL"
        case "gl": return "GL"
        case "3d": return "3D"
        case "sci-fi": return "Sci-Fi"
        default:
            return trimmed
                .split(separator: " ")
                .map { word -> String in
                    let w = String(word)
                    guard let first = w.first else { return w }
                    return String(first).uppercased() + w.dropFirst()
                }
                .joined(separator: " ")
        }
    }
}
