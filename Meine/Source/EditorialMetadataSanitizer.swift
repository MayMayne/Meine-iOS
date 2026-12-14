import Foundation

// MARK: - Editorial Metadata Sanitizer (Sendable, Zero-Regex Fast-Path)

struct ParsedMetadataBlock: Sendable, Equatable {
    var author: String?
    var director: String?
    var cast: [String] = []
    var genres: [String] = []
    var status: String?
    var year: String?
    var rating: Double?
    var originTitle: String?
}

enum EditorialMetadataSanitizer {
    private static let markdownLinkRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\[([^\[\]]+)\]\([^()\s]+\)"#
    )
    private static let htmlTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<[^>]+>"#
    )
    private static let multiSpaceRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"[ \t]{2,}"#
    )
    private static let yearRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\b(19[5-9]\d|20[0-3]\d)\b"#
    )
    private static let numericEntityDecRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"&#(\d{1,7});"#
    )
    private static let numericEntityHexRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"&#[xX]([0-9a-fA-F]{1,6});"#
    )

    private static let placeholderTokens: Set<String> = [
        "n/a", "na", "null", "undefined", "none", "unknown", "-", "--", "—", "?",
        "đang cập nhật", "đang cập nhật...", "dang cap nhat", "chưa rõ", "chua ro",
        "updating", "updating...", "tba", "tbd", "không rõ", "khong ro"
    ]

    private static let preservedAcronyms: [String: String] = [
        "tv": "TV",
        "tv shows": "TV Shows",
        "tv show": "TV Show",
        "bl": "BL",
        "gl": "GL",
        "ova": "OVA",
        "ona": "ONA",
        "ost": "OST",
        "2d": "2D",
        "3d": "3D",
        "4k": "4K",
        "hd": "HD",
        "fhd": "FHD",
        "lgbt": "LGBT",
        "lgbt+": "LGBT+",
        "sci-fi": "Sci-Fi",
        "scifi": "Sci-Fi",
        "k-drama": "K-Drama",
        "c-drama": "C-Drama",
        "j-drama": "J-Drama",
        "nsfw": "18+",
        "r18": "18+",
        "18+": "18+"
    ]

    private static let canonicalVietnameseGenres: [String: String] = [
        "hanh dong": "Hành động",
        "hành động": "Hành động",
        "action": "Hành động",
        "tinh cam": "Tình cảm",
        "tình cảm": "Tình cảm",
        "romance": "Lãng mạn",
        "lãng mạn": "Lãng mạn",
        "hai huoc": "Hài hước",
        "hài hước": "Hài hước",
        "phim hài": "Hài hước",
        "comedy": "Hài hước",
        "kinh di": "Kinh dị",
        "kinh dị": "Kinh dị",
        "horror": "Kinh dị",
        "vien tuong": "Viễn tưởng",
        "viễn tưởng": "Viễn tưởng",
        "khoa học viễn tưởng": "Khoa học viễn tưởng",
        "khoa hoc vien tuong": "Khoa học viễn tưởng",
        "phieu luu": "Phiêu lưu",
        "phiêu lưu": "Phiêu lưu",
        "adventure": "Phiêu lưu",
        "co trang": "Cổ trang",
        "cổ trang": "Cổ trang",
        "than thoai": "Thần thoại",
        "thần thoại": "Thần thoại",
        "fantasy": "Giả tưởng",
        "giả tưởng": "Giả tưởng",
        "tam ly": "Tâm lý",
        "tâm lý": "Tâm lý",
        "drama": "Chính kịch",
        "chính kịch": "Chính kịch",
        "hinh su": "Hình sự",
        "hình sự": "Hình sự",
        "crime": "Hình sự",
        "bi an": "Bí ẩn",
        "bí ẩn": "Bí ẩn",
        "mystery": "Bí ẩn",
        "chien tranh": "Chiến tranh",
        "chiến tranh": "Chiến tranh",
        "gia dinh": "Gia đình",
        "gia đình": "Gia đình",
        "hoc duong": "Học đường",
        "học đường": "Học đường",
        "school life": "Học đường",
        "vo thuat": "Võ thuật",
        "võ thuật": "Võ thuật",
        "martial arts": "Võ thuật",
        "hoat hinh": "Hoạt hình",
        "hoạt hình": "Hoạt hình",
        "animation": "Hoạt hình",
        "tai lieu": "Tài liệu",
        "tài liệu": "Tài liệu",
        "am nhac": "Âm nhạc",
        "âm nhạc": "Âm nhạc",
        "the thao": "Thể thao",
        "thể thao": "Thể thao",
        "tien hiep": "Tiên hiệp",
        "tiên hiệp": "Tiên hiệp",
        "huyen huyen": "Huyền huyễn",
        "huyền huyễn": "Huyền huyễn",
        "kiem hiep": "Kiếm hiệp",
        "kiếm hiệp": "Kiếm hiệp",
        "do thi": "Đô thị",
        "đô thị": "Đô thị",
        "ngon tinh": "Ngôn tình",
        "ngôn tình": "Ngôn tình",
        "xuyen khong": "Xuyên không",
        "xuyên không": "Xuyên không",
        "trong sinh": "Trọng sinh",
        "trọng sinh": "Trọng sinh",
        "dam my": "Đam mỹ",
        "đam mỹ": "Đam mỹ",
        "bach hop": "Bách hợp",
        "bách hợp": "Bách hợp",
        "di gioi": "Dị giới",
        "dị giới": "Dị giới",
        "isekai": "Isekai",
        "slice of life": "Đời thường",
        "đời thường": "Đời thường",
        "thriller": "Giật gân",
        "giật gân": "Giật gân"
    ]

    static func decodeHTMLEntities(_ input: String) -> String {
        guard input.contains("&") else { return input }
        var out = input
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&ndash;", with: "–")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&hellip;", with: "…")
            .replacingOccurrences(of: "&rsquo;", with: "’")
            .replacingOccurrences(of: "&lsquo;", with: "‘")
            .replacingOccurrences(of: "&rdquo;", with: "”")
            .replacingOccurrences(of: "&ldquo;", with: "“")

        if out.contains("&#") {
            if let decRx = numericEntityDecRegex {
                let ns = out as NSString
                let matches = decRx.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed()
                for m in matches where m.numberOfRanges >= 2 {
                    let digits = ns.substring(with: m.range(at: 1))
                    if let code = UInt32(digits), let scalar = UnicodeScalar(code) {
                        out = (out as NSString).replacingCharacters(in: m.range, with: String(scalar))
                    }
                }
            }
            if let hexRx = numericEntityHexRegex {
                let ns = out as NSString
                let matches = hexRx.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed()
                for m in matches where m.numberOfRanges >= 2 {
                    let hex = ns.substring(with: m.range(at: 1))
                    if let code = UInt32(hex, radix: 16), let scalar = UnicodeScalar(code) {
                        out = (out as NSString).replacingCharacters(in: m.range, with: String(scalar))
                    }
                }
            }
        }
        return out
    }

    static func cleanText(_ raw: String?, preserveNewlines: Bool = false) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        var s = raw
        if s.contains("<") {
            if preserveNewlines {
                s = s.replacingOccurrences(of: "<br>", with: "\n", options: .caseInsensitive)
                s = s.replacingOccurrences(of: "<br/>", with: "\n", options: .caseInsensitive)
                s = s.replacingOccurrences(of: "<br />", with: "\n", options: .caseInsensitive)
                s = s.replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
            } else {
                s = s.replacingOccurrences(of: "<br>", with: " · ", options: .caseInsensitive)
                s = s.replacingOccurrences(of: "<br/>", with: " · ", options: .caseInsensitive)
                s = s.replacingOccurrences(of: "<br />", with: " · ", options: .caseInsensitive)
            }
            if let rx = htmlTagRegex {
                s = rx.stringByReplacingMatches(
                    in: s,
                    range: NSRange(location: 0, length: (s as NSString).length),
                    withTemplate: " "
                )
            }
        }
        if s.contains("]("), let rx = markdownLinkRegex {
            s = rx.stringByReplacingMatches(
                in: s,
                range: NSRange(location: 0, length: (s as NSString).length),
                withTemplate: "$1"
            )
        }
        if s.contains("&") {
            s = decodeHTMLEntities(s)
        }
        if !preserveNewlines {
            s = s.replacingOccurrences(of: "\r", with: " ")
            s = s.replacingOccurrences(of: "\n", with: " ")
        }
        if let rx = multiSpaceRegex {
            s = rx.stringByReplacingMatches(
                in: s,
                range: NSRange(location: 0, length: (s as NSString).length),
                withTemplate: " "
            )
        }
        s = s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "|·•")))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if placeholderTokens.contains(s.lowercased()) {
            return nil
        }
        return s.precomposedStringWithCanonicalMapping
    }

    static func normalizeGenreLabel(_ raw: String) -> String? {
        guard var cleaned = cleanText(raw) else { return nil }
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "#,;/·•-"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= 42 else { return nil }
        let lower = cleaned.lowercased()
        if placeholderTokens.contains(lower) { return nil }
        if let acronym = preservedAcronyms[lower] { return acronym }
        if let mapped = canonicalVietnameseGenres[lower] { return mapped }
        // Sentence-case only if the whole label is lowercase (never mangle Vietnamese or acronyms like "Sci-Fi")
        if cleaned == lower, let first = cleaned.first {
            return String(first).uppercased() + cleaned.dropFirst()
        }
        return cleaned
    }

    static func cleanGenres(_ inputs: [String]) -> [String] {
        guard !inputs.isEmpty else { return [] }
        var seen: Set<String> = []
        var out: [String] = []
        for raw in inputs {
            guard let precleaned = cleanText(raw) else { continue }
            let expanded: [String]
            if precleaned.contains(",") || precleaned.contains(";") || precleaned.contains("/") || precleaned.contains("·") || precleaned.contains("|") || precleaned.contains("•") {
                expanded = precleaned.components(separatedBy: CharacterSet(charactersIn: ",;/|·•"))
            } else {
                expanded = [precleaned]
            }
            for token in expanded {
                guard let norm = normalizeGenreLabel(token) else { continue }
                let key = norm.lowercased()
                if seen.insert(key).inserted {
                    out.append(norm)
                }
            }
        }
        return out
    }

    static func cleanPersonList(_ inputs: [String]) -> [String] {
        guard !inputs.isEmpty else { return [] }
        var seen: Set<String> = []
        var out: [String] = []
        for raw in inputs {
            guard let precleaned = cleanText(raw) else { continue }
            let parts = precleaned.components(separatedBy: CharacterSet(charactersIn: ",;/|•"))
            for part in parts {
                guard let clean = cleanText(part), clean.count >= 2, clean.count <= 64 else { continue }
                let key = clean.lowercased()
                if seen.insert(key).inserted {
                    out.append(clean)
                }
            }
        }
        return out
    }

    static func normalizeRating(_ raw: Double?) -> Double? {
        guard let raw, raw.isFinite, raw > 0 else { return nil }
        if raw > 10.0 && raw <= 100.0 {
            let scaled = (raw / 10.0 * 10.0).rounded() / 10.0
            return scaled > 0 ? scaled : nil
        }
        if raw > 100.0 { return nil }
        return (raw * 10.0).rounded() / 10.0
    }

    static func normalizeYear(_ raw: String?) -> String? {
        guard let clean = cleanText(raw) else { return nil }
        if clean.count == 4, let y = Int(clean), (1900...2035).contains(y) {
            return clean
        }
        if let rx = yearRegex,
           let m = rx.firstMatch(in: clean, range: NSRange(location: 0, length: (clean as NSString).length)) {
            return (clean as NSString).substring(with: m.range(at: 1))
        }
        return nil
    }

    /// Reverse-extracts structured `Key: Value` pairs packed inside VBook `detail` or bloated plugin `status` strings.
    static func parseStructuredMetadataBlock(_ raw: String?) -> ParsedMetadataBlock {
        var result = ParsedMetadataBlock()
        guard let raw, !raw.isEmpty else { return result }

        let lineBroken = raw
            .replacingOccurrences(of: "<br>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<br/>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<br />", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "</div>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "</li>", with: "\n", options: .caseInsensitive)

        var segments: [String] = []
        for line in lineBroken.components(separatedBy: .newlines) {
            if line.contains(" - ") && line.contains(":") {
                segments.append(contentsOf: line.components(separatedBy: " - "))
            } else if line.contains(" | ") && line.contains(":") {
                segments.append(contentsOf: line.components(separatedBy: " | "))
            } else {
                segments.append(line)
            }
        }

        for seg in segments {
            guard let colonIdx = seg.firstIndex(of: ":") else { continue }
            let rawKey = String(seg[..<colonIdx])
            let rawVal = String(seg[seg.index(after: colonIdx)...])
            guard let key = cleanText(rawKey)?.lowercased(),
                  let val = cleanText(rawVal) else { continue }

            if key.contains("tác giả") || key.contains("tac gia") || key == "author" || key == "writer" {
                if result.author == nil { result.author = val }
            } else if key.contains("đạo diễn") || key.contains("dao dien") || key == "director" {
                if result.director == nil { result.director = val }
            } else if key.contains("diễn viên") || key.contains("dien vien") || key == "cast" || key == "actors" {
                result.cast.append(contentsOf: cleanPersonList([val]))
            } else if key.contains("thể loại") || key.contains("the loai") || key == "genre" || key == "genres" || key.contains("tag") {
                result.genres.append(contentsOf: cleanGenres([val]))
            } else if key.contains("trạng thái") || key.contains("trang thai") || key.contains("tình trạng") || key.contains("tinh trang") || key == "status" || key.contains("tập") {
                if result.status == nil { result.status = compactStatusBadge(val) }
            } else if key.contains("năm") || key.contains("phát hành") || key == "year" || key == "release" {
                if result.year == nil { result.year = normalizeYear(val) }
            } else if key.contains("tên khác") || key.contains("tên gốc") || key == "original" || key == "other name" {
                if result.originTitle == nil { result.originTitle = val }
            } else if key.contains("điểm") || key == "imdb" || key == "rating" || key == "score" {
                let numPart = val.components(separatedBy: "/").first?.trimmingCharacters(in: .whitespaces) ?? val
                if let d = Double(numPart), result.rating == nil {
                    result.rating = normalizeRating(d)
                }
            }
        }
        result.genres = cleanGenres(result.genres)
        result.cast = cleanPersonList(result.cast)
        return result
    }

    static func compactStatusBadge(_ raw: String?) -> String? {
        guard var clean = cleanText(raw) else { return nil }
        if clean.contains(":") && (clean.count > 36 || clean.contains(" - ")) {
            let parsed = parseStructuredMetadataBlock(raw)
            if let st = parsed.status { return st }
            // Keep first non-key-value clause if available
            let firstPart = clean.components(separatedBy: " - ").first ?? clean
            if !firstPart.contains(":") && firstPart.count <= 36 {
                return firstPart
            }
            return nil
        }
        let low = clean.lowercased()
        if low == "completed" || low == "full" || low == "complete" || low == "hoàn tất" || low == "hoàn thành" {
            return "Hoàn thành"
        }
        if low == "ongoing" || low == "airing" || low == "đang tiến hành" || low == "đang ra" {
            return "Đang ra"
        }
        if clean.count > 42 {
            clean = String(clean.prefix(40)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return clean
    }

    /// Prevents assigning a 2:3 vertical poster URL as a fake 16:9 `backdropURL`.
    static func distinctBackdropURL(_ candidate: String?, coverURL: String?) -> String? {
        guard let candidate = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
              !candidate.isEmpty else {
            return nil
        }
        if let cover = coverURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !cover.isEmpty {
            if candidate == cover { return nil }
            let candNoQuery = candidate.components(separatedBy: "?").first ?? candidate
            let coverNoQuery = cover.components(separatedBy: "?").first ?? cover
            if candNoQuery == coverNoQuery { return nil }
        }
        return candidate
    }

    /// Builds a crisp editorial subtitle without duplicating the long plot `synopsis` onto browse cards.
    static func polishedSubtitle(
        rawSubtitle: String?,
        title: String,
        synopsis: String?,
        originTitle: String? = nil,
        director: String? = nil,
        author: String? = nil,
        status: String? = nil,
        year: String? = nil,
        genres: [String] = []
    ) -> String {
        if let origin = cleanText(originTitle),
           origin.caseInsensitiveCompare(title) != .orderedSame,
           origin.count <= 72 {
            return origin
        }
        if let cleanSub = cleanText(rawSubtitle),
           cleanSub.caseInsensitiveCompare(title) != .orderedSame {
            let sameAsSynopsis: Bool = {
                guard let syn = cleanText(synopsis), !syn.isEmpty else { return false }
                if cleanSub == syn { return true }
                if syn.hasPrefix(cleanSub.prefix(min(40, cleanSub.count))) && cleanSub.count > 56 { return true }
                return false
            }()
            if !sameAsSynopsis && cleanSub.count <= 68 && !cleanSub.contains("Thể loại:") {
                return cleanSub
            }
        }
        var tokens: [String] = []
        if let st = compactStatusBadge(status) { tokens.append(st) }
        if let yr = normalizeYear(year) { tokens.append(yr) }
        if tokens.isEmpty {
            if let dir = cleanText(director) { tokens.append(dir) }
            else if let aut = cleanText(author) { tokens.append(aut) }
        }
        if tokens.count < 2, !genres.isEmpty {
            let gSlice = genres.prefix(2 - tokens.count)
            tokens.append(contentsOf: gSlice)
        }
        return tokens.joined(separator: " · ")
    }
}

// MARK: - Accurate Episode Number Extractor (Prevents Tập 1 -> Tập 5 Mismatch)

enum EpisodeNumberExtractor {
    private static let noiseStripRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)\b(?:2160p|1440p|1080p|720p|480p|360p|4k|8k|2d|3d|h\.?264|h\.?265|hevc|x264|x265|av1|aac\d*(?:\.\d+)?|ddp?\d*(?:\.\d+)?|bluray|web-?dl|hdr10\+?|fps\d+|(?:season|phần|phan|mùa|mua|ss|part)\s*\d+|fhd|hd|sd)\b|\(\s*(?:hd|fhd|sd|cam|ts|sub|vietsub|thuyết\s*minh|lồng\s*tiếng|full|end)\s*\)|\[\s*(?:hd|fhd|sd|vietsub|full|end)\s*\]"#
    )
    private static let yearNoiseRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\b(?:19[7-9]\d|20[0-3]\d)\b"#
    )
    private static let explicitEpisodeRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)(?:tập|tap|ep(?:isode)?|chương|chuong|chap(?:ter)?|bài|bai|phần\s*tập)\s*#?0*(\d{1,5})\b"#
    )
    private static let sXeYRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)\bs\d{1,2}\s*e0*(\d{1,4})\b"#
    )
    private static let pureNumberRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^\s*(?:[-–|/:.]+\s*)?(?:#|ep\.?|tập|tap)?\s*0*(\d{1,5})(?:\s*[-–|/:.]\s*(?:end|cuối|cuoi|full|vietsub|thuyết\s*minh|lồng\s*tiếng).*)?\s*$"#,
        options: .caseInsensitive
    )
    private static let slugEpisodeRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)(?:^|[-_/])(?:tap|ep|episode|chap|chapter|chuong)[-_]?0*(\d{1,5})(?:$|[-_/.?])"#
    )
    private static let specialUnnumberedRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)\b(?:ova|oad|ona|special|sp|ngoại\s*truyện|ngoai\s*truyen|preview|trailer|teaser|pv|ncop|nced)\b"#
    )
    private static let singleMovieRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)^\s*(?:full|full\s*hd|hd|fhd|4k|movie|phim\s*lẻ|phim\s*le|bản\s*đẹp|ban\s*dep|vietsub|thuyết\s*minh|lồng\s*tiếng|cam|uyết\s*minh)\s*$"#
    )

    static func isSingleMovieLabel(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let rx = singleMovieRegex else { return false }
        return rx.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)) != nil
    }

    static func extractExplicitNumber(fromTitle title: String, slug: String? = nil) -> Int? {
        var cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawTokens = cleaned.split(whereSeparator: \.isWhitespace)
        if rawTokens.count > 1, let yearRx = yearNoiseRegex {
            cleaned = yearRx.stringByReplacingMatches(
                in: cleaned,
                range: NSRange(location: 0, length: (cleaned as NSString).length),
                withTemplate: " "
            )
        }
        if let noiseRx = noiseStripRegex, !cleaned.isEmpty {
            cleaned = noiseRx.stringByReplacingMatches(
                in: cleaned,
                range: NSRange(location: 0, length: (cleaned as NSString).length),
                withTemplate: " "
            )
        }
        let ns = cleaned as NSString
        let range = NSRange(location: 0, length: ns.length)

        if let rx = explicitEpisodeRegex,
           let m = rx.firstMatch(in: cleaned, range: range),
           m.numberOfRanges >= 2,
           let val = Int(ns.substring(with: m.range(at: 1))),
           val > 0 {
            return val
        }
        if let rx = sXeYRegex,
           let m = rx.firstMatch(in: cleaned, range: range),
           m.numberOfRanges >= 2,
           let val = Int(ns.substring(with: m.range(at: 1))),
           val > 0 {
            return val
        }
        if let rx = pureNumberRegex,
           let m = rx.firstMatch(in: cleaned, range: range),
           m.numberOfRanges >= 2,
           let val = Int(ns.substring(with: m.range(at: 1))),
           val > 0 {
            return val
        }
        if let slug, !slug.isEmpty, let rx = slugEpisodeRegex {
            let slugNS = slug as NSString
            let matches = rx.matches(in: slug, range: NSRange(location: 0, length: slugNS.length))
            if let last = matches.last,
               last.numberOfRanges >= 2,
               let val = Int(slugNS.substring(with: last.range(at: 1))),
               val > 0 {
                return val
            }
        }
        return nil
    }

    static func extract(
        fromTitle title: String,
        slug: String? = nil,
        hasNumberedSiblings: Bool = false,
        totalCountInEdition: Int = 1,
        fallbackIndex: Int
    ) -> Int? {
        if let explicit = extractExplicitNumber(fromTitle: title, slug: slug) {
            return explicit
        }
        if totalCountInEdition == 1 && isSingleMovieLabel(title) {
            return 1
        }
        if let specialRx = specialUnnumberedRegex,
           specialRx.firstMatch(in: title, range: NSRange(location: 0, length: (title as NSString).length)) != nil {
            return hasNumberedSiblings ? nil : (fallbackIndex + 1)
        }
        return hasNumberedSiblings ? nil : (fallbackIndex + 1)
    }
}

// MARK: - Source-Provided Intro / Outro Skip Marker Parser

struct SourceSkipMarkerSpan: Sendable, Equatable, Codable {
    var introStart: Double?
    var introEnd: Double?
    var outroStart: Double?
    var outroEnd: Double?

    var isEmpty: Bool {
        introEnd == nil && outroStart == nil
    }
}

enum SourceSkipMarkerParser {
    private static let daterangeAttrRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"([A-Z0-9\-]+)=(?:"([^"]*)"|([^,\s]*))"#
    )

    static func parseTimestamp(_ anyVal: Any?, isMillisecondsKey: Bool = false, durationHint: Double? = nil) -> Double? {
        guard let anyVal else { return nil }
        var rawSeconds: Double?
        if let d = anyVal as? Double {
            rawSeconds = d
        } else if let i = anyVal as? Int {
            rawSeconds = Double(i)
        } else if let num = anyVal as? NSNumber {
            rawSeconds = num.doubleValue
        } else if let str = anyVal as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if trimmed.contains(":") {
                let parts = trimmed.split(separator: ":").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                if parts.count == 2 {
                    rawSeconds = parts[0] * 60.0 + parts[1]
                } else if parts.count == 3 {
                    rawSeconds = parts[0] * 3600.0 + parts[1] * 60.0 + parts[2]
                }
            } else if let d = Double(trimmed) {
                rawSeconds = d
            }
        }
        guard var val = rawSeconds, val.isFinite, val >= 0 else { return nil }
        if isMillisecondsKey {
            val /= 1000.0
        } else if val > 10_000 {
            let maxLikelySec = max(durationHint ?? 7_200, 7_200)
            if val > maxLikelySec {
                val /= 1000.0
            }
        }
        return val
    }

    private static func firstDictValue(_ dict: [String: Any], keys: [String]) -> Any? {
        for k in keys {
            if let v = dict[k] {
                return v
            }
        }
        return nil
    }

    static func parseRange(_ anyVal: Any?, durationHint: Double? = nil) -> (start: Double, end: Double?)? {
        guard let anyVal else { return nil }
        if let arr = anyVal as? [Any], !arr.isEmpty {
            guard let s = parseTimestamp(arr[0], durationHint: durationHint) else { return nil }
            let e = arr.count >= 2 ? parseTimestamp(arr[1], durationHint: durationHint) : nil
            if let e, e <= s { return nil }
            return (s, e)
        }
        if let dict = anyVal as? [String: Any] {
            let sMs = parseTimestamp(firstDictValue(dict, keys: ["startMs", "start_ms"]), isMillisecondsKey: true, durationHint: durationHint)
            let eMs = parseTimestamp(firstDictValue(dict, keys: ["endMs", "end_ms"]), isMillisecondsKey: true, durationHint: durationHint)
            let sSec = parseTimestamp(
                firstDictValue(dict, keys: ["start", "startTime", "start_time", "from", "begin", "s"]),
                durationHint: durationHint
            )
            let eSec = parseTimestamp(
                firstDictValue(dict, keys: ["end", "endTime", "end_time", "to", "stop", "e"]),
                durationHint: durationHint
            )
            let start = sMs ?? sSec
            var end = eMs ?? eSec
            if end == nil, let start,
               let dur = parseTimestamp(firstDictValue(dict, keys: ["duration", "len"]), durationHint: durationHint),
               dur > 1 {
                end = start + dur
            }
            guard let start else { return nil }
            if let end, end <= start { return (start, nil) }
            return (start, end)
        }
        if let str = anyVal as? String {
            let parts = str.components(separatedBy: CharacterSet(charactersIn: "-–~")).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if parts.count == 2,
               let s = parseTimestamp(parts[0], durationHint: durationHint),
               let e = parseTimestamp(parts[1], durationHint: durationHint),
               e > s {
                return (s, e)
            }
            if let single = parseTimestamp(str, durationHint: durationHint), single > 0 {
                return (single, nil)
            }
        }
        if let single = parseTimestamp(anyVal, durationHint: durationHint), single > 0 {
            return (single, nil)
        }
        return nil
    }

    static func parse(fromDict dict: [String: Any], durationHint: Double? = nil) -> SourceSkipMarkerSpan? {
        var span = SourceSkipMarkerSpan()

        func applyIntro(_ range: (start: Double, end: Double?)?) {
            guard let range else { return }
            if let end = range.end, end > range.start + 1 {
                span.introStart = range.start
                span.introEnd = end
            } else if range.start > 5 && range.start < 600 && span.introEnd == nil {
                // Single positive value for intro duration/end (e.g. `introEnd: 90` or `intro: 85`)
                span.introStart = 0
                span.introEnd = range.start
            }
        }

        func applyOutro(_ range: (start: Double, end: Double?)?) {
            guard let range, range.start > 30 else { return }
            span.outroStart = range.start
            if let end = range.end, end > range.start + 2 {
                span.outroEnd = end
            }
        }

        // 1. Flat keys
        if let iEnd = parseTimestamp(firstDictValue(dict, keys: ["introEnd", "intro_end", "opEnd", "op_end"]), durationHint: durationHint), iEnd > 1 {
            let iStart = parseTimestamp(firstDictValue(dict, keys: ["introStart", "intro_start", "opStart", "op_start"]), durationHint: durationHint) ?? 0
            if iEnd > iStart + 1 {
                span.introStart = iStart
                span.introEnd = iEnd
            }
        }
        if let oStart = parseTimestamp(firstDictValue(dict, keys: ["outroStart", "outro_start", "edStart", "ed_start"]), durationHint: durationHint), oStart > 30 {
            span.outroStart = oStart
            if let oEnd = parseTimestamp(firstDictValue(dict, keys: ["outroEnd", "outro_end", "edEnd", "ed_end"]), durationHint: durationHint), oEnd > oStart + 2 {
                span.outroEnd = oEnd
            }
        }

        // 2. Direct `intro` / `opening` / `op` & `outro` / `ending` / `ed`
        for key in ["intro", "opening", "op"] where span.introEnd == nil {
            applyIntro(parseRange(dict[key], durationHint: durationHint))
        }
        for key in ["outro", "ending", "ed", "credits"] where span.outroStart == nil {
            applyOutro(parseRange(dict[key], durationHint: durationHint))
        }

        // 3. Nested containers (`skipTimes`, `timeSkip`, `skip`, `timestamps`, `segments`, `chapters`)
        for containerKey in ["skipTimes", "skip_times", "timeSkip", "time_skip", "skip", "skips", "timestamps", "segments", "chapters"] {
            if let subDict = dict[containerKey] as? [String: Any] {
                if let subSpan = parse(fromDict: subDict, durationHint: durationHint) {
                    if span.introEnd == nil {
                        span.introStart = subSpan.introStart
                        span.introEnd = subSpan.introEnd
                    }
                    if span.outroStart == nil {
                        span.outroStart = subSpan.outroStart
                        span.outroEnd = subSpan.outroEnd
                    }
                }
            } else if let arr = dict[containerKey] as? [[String: Any]] {
                for entry in arr {
                    let rawType: String = {
                        for k in ["type", "kind", "title", "label", "name", "category"] {
                            if let s = entry[k] as? String, !s.isEmpty { return s.lowercased() }
                        }
                        return ""
                    }()
                    guard let r = parseRange(entry["interval"] ?? entry, durationHint: durationHint) else { continue }
                    if rawType.contains("intro") || rawType.contains("opening") || rawType == "op" || rawType == "mixed-op" {
                        applyIntro(r)
                    } else if rawType.contains("outro") || rawType.contains("ending") || rawType == "ed" || rawType == "mixed-ed" || rawType.contains("credit") {
                        applyOutro(r)
                    }
                }
            }
        }

        return span.isEmpty ? nil : span
    }

    /// Parses HLS `#EXT-X-DATERANGE` tags labeled as intro/opening or outro/ending/credits.
    static func parseHLSDateRanges(_ playlist: String) -> SourceSkipMarkerSpan? {
        guard playlist.contains("#EXT-X-DATERANGE"), let rx = daterangeAttrRegex else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

        func parseISO(_ s: String) -> Date? {
            iso.date(from: s) ?? isoPlain.date(from: s)
        }

        var programStart: Date?
        var span = SourceSkipMarkerSpan()

        for rawLine in playlist.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXT-X-PROGRAM-DATE-TIME:") {
                let ts = String(line.dropFirst("#EXT-X-PROGRAM-DATE-TIME:".count)).trimmingCharacters(in: .whitespaces)
                if programStart == nil { programStart = parseISO(ts) }
                continue
            }
            guard line.hasPrefix("#EXT-X-DATERANGE:") else { continue }
            let body = String(line.dropFirst("#EXT-X-DATERANGE:".count))
            let ns = body as NSString
            var attrs: [String: String] = [:]
            for m in rx.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
                let k = ns.substring(with: m.range(at: 1)).uppercased()
                let v: String
                if m.range(at: 2).location != NSNotFound {
                    v = ns.substring(with: m.range(at: 2))
                } else if m.range(at: 3).location != NSNotFound {
                    v = ns.substring(with: m.range(at: 3))
                } else {
                    v = ""
                }
                attrs[k] = v
            }
            var labelParts = ""
            for k in ["CLASS", "ID", "X-TITLE", "X-CHAPTER-TITLE", "X-TYPE"] {
                if let v = attrs[k] { labelParts += " " + v.lowercased() }
            }
            let startOffset: Double? = {
                if let xOff = attrs["X-START-OFFSET"], let d = Double(xOff) { return d }
                if let startStr = attrs["START-DATE"], let d = parseISO(startStr) {
                    if let base = programStart {
                        return max(0, d.timeIntervalSince(base))
                    }
                    // Many VOD playlists encode epoch-zero relative timestamps (`1970-01-01T00:01:25Z`)
                    let epoch = d.timeIntervalSince1970
                    if epoch >= 0 && epoch < 14_400 { return epoch }
                }
                return nil
            }()
            guard let start = startOffset else { continue }
            let dur: Double? = {
                if let dStr = attrs["DURATION"], let d = Double(dStr), d > 0 { return d }
                if let pStr = attrs["PLANNED-DURATION"], let d = Double(pStr), d > 0 { return d }
                if let endStr = attrs["END-DATE"],
                   let endD = parseISO(endStr),
                   let startStr = attrs["START-DATE"],
                   let startD = parseISO(startStr) {
                    let diff = endD.timeIntervalSince(startD)
                    return diff > 0 ? diff : nil
                }
                return nil
            }()
            if labelParts.contains("intro") || labelParts.contains("opening") || labelParts.contains(" op ") {
                if let dur, dur > 2 {
                    span.introStart = start
                    span.introEnd = start + dur
                }
            } else if labelParts.contains("outro") || labelParts.contains("ending") || labelParts.contains("credit") {
                if start > 30 {
                    span.outroStart = start
                    if let dur, dur > 2 { span.outroEnd = start + dur }
                }
            }
        }
        return span.isEmpty ? nil : span
    }
}

// MARK: - Full-Resolution Manga Image URL Upgrader (With Automatic 403/404 Fallback)

enum MangaImageURLUpgrader {
    private static let bloggerSizeRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"/(?:s|w|h)\d{2,4}(?:-[a-zA-Z0-9\-]+)?/"#
    )
    private static let wpSmallThumbSuffixRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"-(\d{2,4})x(\d{2,4})(?=\.(?:jpe?g|png|webp|avif)(?:\?|$))"#
    )
    private static let cloudinaryTransformRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(/image/upload/)(?:[^/]*\b(?:w_\d+|q_\d+|c_scale|c_thumb|c_fill)[^/]*/)"#
    )

    /// Picks the candidate with the highest `NNNw` / `NNNx` descriptor from an HTML `srcset` / `data-srcset`.
    static func selectHighestResolutionFromSrcset(_ srcset: String, baseURL: URL? = nil) -> String? {
        let trimmed = srcset.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var bestURL: String?
        var bestScore: Double = -1

        for rawEntry in trimmed.split(separator: ",") {
            let entry = rawEntry.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !entry.isEmpty else { continue }
            let parts = entry.split(whereSeparator: \.isWhitespace)
            guard let urlToken = parts.first else { continue }
            let rawCandidate = String(urlToken)
            if rawCandidate.hasPrefix("data:") { continue }

            var score: Double = 1.0
            if parts.count >= 2 {
                let desc = parts[1].lowercased()
                if desc.hasSuffix("w"), let w = Double(desc.dropLast()) {
                    score = w
                } else if desc.hasSuffix("x"), let x = Double(desc.dropLast()) {
                    score = x * 1000.0
                }
            }
            if score >= bestScore {
                bestScore = score
                bestURL = rawCandidate
            }
        }

        guard let chosen = bestURL else { return nil }
        if let baseURL, let resolved = URL(string: chosen, relativeTo: baseURL)?.absoluteString {
            return resolved
        }
        return chosen
    }

    /// Upgrades CDN-downscaled manga page URLs to full web resolution while preserving `fallbackOriginalURL`
    /// so `MangaPageDownloadCoordinator` transparently retries the original URL on HTTP 403/404.
    static func upgrade(_ rawURL: String, referer: String? = nil) -> (primaryURL: String, fallbackOriginalURL: String?) {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("data:"),
              let comps = URLComponents(string: trimmed),
              let host = comps.host?.lowercased() else {
            return (trimmed, nil)
        }

        // 1. Next.js `/_next/image?url=...&w=384&q=75` -> upgrade width to `1920&q=100` (preserves IPX signed/private bucket access)
        if comps.path.contains("/_next/image"), let items = comps.queryItems {
            var updated = comps
            var changed = false
            updated.queryItems = items.map { qi in
                let low = qi.name.lowercased()
                if low == "w" || low == "width" {
                    if let cur = Int(qi.value ?? ""), cur < 1920 {
                        changed = true
                        return URLQueryItem(name: qi.name, value: "1920")
                    }
                } else if low == "q" || low == "quality" {
                    if let cur = Int(qi.value ?? ""), cur < 95 {
                        changed = true
                        return URLQueryItem(name: qi.name, value: "100")
                    }
                }
                return qi
            }
            if changed, let upgraded = updated.string, upgraded != trimmed {
                return (upgraded, trimmed)
            }
        }

        // 2. Weserv / wsrv.nl image proxy (`images.weserv.nl/?url=...&w=400&q=65`) -> strip width/quality clamp
        if host.contains("weserv.nl") || host.contains("wsrv.nl"), let items = comps.queryItems {
            let stripKeys: Set<String> = ["w", "width", "h", "height", "q", "quality", "dpr"]
            let filtered = items.filter { !stripKeys.contains($0.name.lowercased()) }
            if filtered.count != items.count {
                var updated = comps
                updated.queryItems = filtered.isEmpty ? nil : filtered
                if let upgraded = updated.string, upgraded != trimmed {
                    return (upgraded, trimmed)
                }
            }
        }

        // 3. WordPress Photon / Jetpack (`i0.wp.com`, `i1.wp.com`, `i2.wp.com`, `i3.wp.com`)
        if (host.hasSuffix(".wp.com") && host.count <= 10) || comps.query?.contains("resize=") == true {
            if let items = comps.queryItems {
                let stripKeys: Set<String> = ["w", "width", "h", "height", "resize", "fit", "quality", "q", "zoom"]
                let filtered = items.filter { !stripKeys.contains($0.name.lowercased()) }
                if filtered.count != items.count {
                    var updated = comps
                    updated.queryItems = filtered.isEmpty ? nil : filtered
                    if let upgraded = updated.string, upgraded != trimmed {
                        return (upgraded, trimmed)
                    }
                }
            }
        }

        // 4. Blogger / Googleusercontent (`/s320/`, `/s640/`, `/w400-h600/` -> `/s0/` full unscaled original)
        if host.contains("googleusercontent.com") || host.contains("bp.blogspot.com") || host.contains("ggpht.com") {
            let path = comps.path
            if let rx = bloggerSizeRegex,
               let match = rx.firstMatch(in: path, range: NSRange(location: 0, length: (path as NSString).length)) {
                let matchedToken = (path as NSString).substring(with: match.range)
                if matchedToken != "/s0/" {
                    var updated = comps
                    updated.path = (path as NSString).replacingCharacters(in: match.range, with: "/s0/")
                    if let upgraded = updated.string, upgraded != trimmed {
                        return (upgraded, trimmed)
                    }
                }
            }
            if trimmed.contains("=w") || trimmed.contains("=s"),
               let eqRange = trimmed.range(of: #"=(?:w|s|h)\d{2,4}(?:-[a-zA-Z0-9\-]+)?$"#, options: .regularExpression) {
                var upgraded = trimmed
                upgraded.replaceSubrange(eqRange, with: "=s0")
                if upgraded != trimmed {
                    return (upgraded, trimmed)
                }
            }
        }

        // 5. Cloudinary transform strip (`/image/upload/w_400,q_60/v123/...` -> `/image/upload/v123/...`)
        if host.contains("cloudinary.com"),
           let rx = cloudinaryTransformRegex {
            let ns = trimmed as NSString
            let replaced = rx.stringByReplacingMatches(
                in: trimmed,
                range: NSRange(location: 0, length: ns.length),
                withTemplate: "$1"
            )
            if replaced != trimmed {
                return (replaced, trimmed)
            }
        }

        // 6. WordPress `/wp-content/uploads/` small thumbnail suffix `-300x450.jpg` (only when <= 900x1400, always keeps fallback!)
        if comps.path.contains("/wp-content/uploads/"),
           let rx = wpSmallThumbSuffixRegex {
            let path = comps.path
            let ns = path as NSString
            if let m = rx.firstMatch(in: path, range: NSRange(location: 0, length: ns.length)),
               m.numberOfRanges >= 3,
               let w = Int(ns.substring(with: m.range(at: 1))),
               let h = Int(ns.substring(with: m.range(at: 2))),
               w <= 900, h <= 1400 {
                var updated = comps
                updated.path = ns.replacingCharacters(in: m.range, with: "")
                if let upgraded = updated.string, upgraded != trimmed {
                    return (upgraded, trimmed)
                }
            }
        }

        _ = referer
        return (trimmed, nil)
    }
}
