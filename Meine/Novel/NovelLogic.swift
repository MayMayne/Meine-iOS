import CryptoKit
import Foundation
import UIKit

// MARK: - Heuristic Regex Chapter & Volume Splitter (Section 5.1 Tier 2)

enum HeuristicChapterSplitter {
    static let volumePattern = #"^(Quyển|Tập|Phần|Book|Volume)\s+([0-9IVXLCDM]+|[一二三四五六七八九十]+)[\s:：\-\.]?(.*)$"#
    static let chapterPattern = #"^(Chương|Hồi|Tiết|Thứ|Chapter|Chap)\s+([0-9IVXLCDM]+)[\s:：\-\.]?(.*)$"#

    static func split(_ text: String) -> [TextChapter] {
        guard let volRegex = try? NSRegularExpression(pattern: volumePattern, options: [.anchorsMatchLines, .caseInsensitive]),
              let chapRegex = try? NSRegularExpression(pattern: chapterPattern, options: [.anchorsMatchLines, .caseInsensitive]) else {
            return [TextChapter(id: "toan-van", title: "Toàn văn", body: text)]
        }

        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)

        enum MarkerKind { case volume, chapter }
        var hits: [(range: NSRange, title: String, kind: MarkerKind)] = []

        volRegex.enumerateMatches(in: text, range: full) { match, _, _ in
            guard let match else { return }
            let line = ns.substring(with: match.range).trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty { hits.append((match.range, line, .volume)) }
        }
        chapRegex.enumerateMatches(in: text, range: full) { match, _, _ in
            guard let match else { return }
            let line = ns.substring(with: match.range).trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty { hits.append((match.range, line, .chapter)) }
        }

        hits.sort { $0.range.location < $1.range.location }
        var unique: [(range: NSRange, title: String, kind: MarkerKind)] = []
        var seen = Set<Int>()
        for hit in hits where seen.insert(hit.range.location).inserted {
            unique.append(hit)
        }

        guard !unique.isEmpty else {
            let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return [TextChapter(id: "toan-van", title: "Toàn văn", body: body.isEmpty ? text : body)]
        }

        var chapters: [TextChapter] = []
        var activeVolume: String?

        for (index, hit) in unique.enumerated() {
            let bodyStart = hit.range.location + hit.range.length
            let bodyEnd = index + 1 < unique.count ? unique[index + 1].range.location : ns.length
            let length = max(0, bodyEnd - bodyStart)
            let body = ns.substring(with: NSRange(location: bodyStart, length: length))
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if hit.kind == .volume {
                activeVolume = hit.title
                // If volume has introductory prose directly underneath, keep it as a chapter
                if !body.isEmpty || unique.allSatisfy({ $0.kind == .volume }) {
                    chapters.append(TextChapter(
                        id: NovelSlug.make(hit.title, index: index),
                        title: hit.title,
                        body: body,
                        volumeTitle: activeVolume
                    ))
                }
            } else {
                chapters.append(TextChapter(
                    id: NovelSlug.make(hit.title, index: index),
                    title: hit.title,
                    body: body,
                    volumeTitle: activeVolume
                ))
            }
        }

        return chapters.isEmpty ? [TextChapter(id: "toan-van", title: "Toàn văn", body: text)] : chapters
    }

    static func groupVolumes(_ chapters: [TextChapter]) -> [NovelVolume] {
        var result: [NovelVolume] = []
        for chapter in chapters {
            let volName = chapter.volumeTitle ?? "Mục lục chính"
            if let idx = result.firstIndex(where: { $0.title == volName }) {
                result[idx].chapters.append(chapter)
            } else {
                result.append(NovelVolume(id: "vol-\(result.count)-\(volName)", title: volName, chapters: [chapter]))
            }
        }
        return result
    }
}

// MARK: - EPUB 2 & EPUB 3 Hierarchical TOC Parser + Lazy Extraction (Section 5.1)

enum EPUBTOCParser {
    /// Parses an in-memory EPUB archive (supporting BOTH Store & Deflate entries via Apple Compression).
    static func chapters(fromEPUB data: Data) -> [TextChapter] {
        guard let entries = try? ZIPStreamArchive.indexEntries(in: data) else { return [] }
        let entryMap = Dictionary(uniqueKeysWithValues: entries.map { ($0.name, $0) })

        func read(_ path: String) -> Data? {
            if let e = entryMap[path] { return try? ZIPStreamArchive.readEntry(e, from: data) }
            let clean = NovelPath.dropFragment(path).lowercased()
            if let match = entries.first(where: { $0.name.lowercased() == clean || $0.name.lowercased().hasSuffix("/" + clean) }) {
                return try? ZIPStreamArchive.readEntry(match, from: data)
            }
            return nil
        }

        let opfPath = containerOPFPath(entries: entries, read: read)
        let opf = opfPath.flatMap(read).flatMap { String(data: $0, encoding: .utf8) }
        let base = opfPath.map { NovelPath.parent($0) } ?? ""
        let manifest = opf.map { parseManifest($0) } ?? [:]
        let spine = opf.map { parseSpine($0, manifest: manifest) } ?? []
        let tocBytes = locateTOC(entries: entries, opf: opf, base: base, read: read)
        let tocEntries = tocBytes.flatMap { parseTOCEntries($0) } ?? []

        if tocEntries.isEmpty && spine.isEmpty { return [] }
        let items: [(href: String, title: String, volume: String?)] = tocEntries.isEmpty
            ? spine.enumerated().map { ($0.element, "Chương \($0.offset + 1)", nil) }
            : tocEntries

        var chapters: [TextChapter] = []
        for (index, item) in items.enumerated() {
            let resolved = NovelPath.resolve(item.href, base: base)
            let html = read(resolved) ?? read(item.href)
            let body = html.flatMap { String(data: $0, encoding: .utf8) }.map(NovelHTMLText.strip) ?? ""
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeTitle = title.isEmpty ? "Chương \(index + 1)" : title
            chapters.append(TextChapter(
                id: NovelSlug.make(safeTitle, index: index),
                title: safeTitle,
                body: body,
                volumeTitle: item.volume,
                archiveEntryPath: resolved
            ))
        }
        return chapters
    }

    /// Lazy TOC indexing directly from an EPUB file on disk:
    /// reads ONLY container.xml, OPF, and TOC without inflating any chapter XHTML into RAM.
    static func lazyIndexChapters(at url: URL) throws -> [TextChapter] {
        let entries = try ZIPStreamArchive.indexEntries(at: url)
        let entryMap = Dictionary(uniqueKeysWithValues: entries.map { ($0.name, $0) })

        func read(_ path: String) -> Data? {
            if let e = entryMap[path] { return try? ZIPStreamArchive.readEntry(e, from: url) }
            let clean = NovelPath.dropFragment(path).lowercased()
            if let match = entries.first(where: { $0.name.lowercased() == clean || $0.name.lowercased().hasSuffix("/" + clean) }) {
                return try? ZIPStreamArchive.readEntry(match, from: url)
            }
            return nil
        }

        let opfPath = containerOPFPath(entries: entries, read: read)
        let opf = opfPath.flatMap(read).flatMap { String(data: $0, encoding: .utf8) }
        let base = opfPath.map { NovelPath.parent($0) } ?? ""
        let manifest = opf.map { parseManifest($0) } ?? [:]
        let spine = opf.map { parseSpine($0, manifest: manifest) } ?? []
        let tocBytes = locateTOC(entries: entries, opf: opf, base: base, read: read)
        let tocEntries = tocBytes.flatMap { parseTOCEntries($0) } ?? []

        let items: [(href: String, title: String, volume: String?)] = tocEntries.isEmpty
            ? spine.enumerated().map { ($0.element, "Chương \($0.offset + 1)", nil) }
            : tocEntries

        return items.enumerated().map { index, item in
            let resolved = NovelPath.resolve(item.href, base: base)
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeTitle = title.isEmpty ? "Chương \(index + 1)" : title
            return TextChapter(
                id: NovelSlug.make(safeTitle, index: index),
                title: safeTitle,
                body: "",
                volumeTitle: item.volume,
                archiveEntryPath: resolved
            )
        }
    }

    /// On-demand single-chapter inflation from an EPUB archive on disk, reusing cached CD entries when provided.
    static func loadChapterBody(entryPath: String, from epubURL: URL, cachedEntries: [ZIPEntry]? = nil) -> String? {
        guard let entries = cachedEntries ?? (try? ZIPStreamArchive.indexEntries(at: epubURL)) else { return nil }
        let clean = NovelPath.dropFragment(entryPath).lowercased()
        guard let match = entries.first(where: {
            $0.name.lowercased() == clean || $0.name.lowercased().hasSuffix("/" + clean)
        }) else { return nil }
        guard let data = try? ZIPStreamArchive.readEntry(match, from: epubURL),
              let html = String(data: data, encoding: .utf8) else { return nil }
        return NovelHTMLText.strip(html)
    }

    private static func containerOPFPath(entries: [ZIPEntry], read: (String) -> Data?) -> String? {
        guard let match = entries.first(where: { $0.name.lowercased().hasSuffix("meta-inf/container.xml") }),
              let data = read(match.name),
              let xml = String(data: data, encoding: .utf8) else { return nil }
        return NovelXML.attr("full-path", in: xml)
    }

    private static func locateTOC(entries: [ZIPEntry], opf: String?, base: String, read: (String) -> Data?) -> Data? {
        if let opf {
            if let href = NovelXML.attr("href", near: "application/x-dtbncx+xml", in: opf)
                ?? NovelXML.attr("href", near: "properties=\"nav\"", in: opf)
                ?? NovelXML.attr("href", near: "nav", in: opf) {
                let path = NovelPath.resolve(href, base: base)
                if let data = read(path) ?? read(href) { return data }
            }
        }
        let preferred = entries.first {
            let lower = $0.name.lowercased()
            return lower.hasSuffix("toc.ncx") || lower.hasSuffix("nav.xhtml") || lower.hasSuffix("nav.html")
        }
        return preferred.flatMap { read($0.name) }
    }

    private static func parseTOCEntries(_ data: Data) -> [(href: String, title: String, volume: String?)] {
        guard let xml = String(data: data, encoding: .utf8) else { return [] }
        if xml.contains("<navPoint") || xml.contains("navPoint") {
            return parseNestedNCX(xml)
        }
        return parseNestedNav(xml)
    }

    private static func parseManifest(_ opf: String) -> [String: String] {
        var map: [String: String] = [:]
        guard let regex = try? NSRegularExpression(pattern: #"<item\b[^>]*>"#, options: [.caseInsensitive]) else { return map }
        let ns = opf as NSString
        regex.enumerateMatches(in: opf, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match else { return }
            let tag = ns.substring(with: match.range)
            guard let id = NovelXML.attr("id", in: tag), let href = NovelXML.attr("href", in: tag) else { return }
            map[id] = href
        }
        return map
    }

    private static func parseSpine(_ opf: String, manifest: [String: String]) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"<itemref\b[^>]*>"#, options: [.caseInsensitive]) else { return [] }
        let ns = opf as NSString
        var hrefs: [String] = []
        regex.enumerateMatches(in: opf, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match else { return }
            let tag = ns.substring(with: match.range)
            guard let idref = NovelXML.attr("idref", in: tag), let href = manifest[idref] else { return }
            hrefs.append(href)
        }
        return hrefs
    }

    /// Parses nested EPUB 2 `<navPoint>` hierarchy, promoting parent nodes to `volume` titles.
    private static func parseNestedNCX(_ xml: String) -> [(href: String, title: String, volume: String?)] {
        let tokenPattern = #"(<navPoint\b[^>]*>|</navPoint>|<text\b[^>]*>[\s\S]*?</text>|<content\b[^>]*>)"#
        guard let regex = try? NSRegularExpression(pattern: tokenPattern, options: [.caseInsensitive]) else { return [] }
        let ns = xml as NSString
        let matches = regex.matches(in: xml, range: NSRange(location: 0, length: ns.length))

        struct Frame {
            var title: String = ""
            var href: String = ""
            var hasChildren: Bool = false
        }

        var stack: [Frame] = []
        var results: [(href: String, title: String, volume: String?)] = []

        for match in matches {
            let token = ns.substring(with: match.range)
            let lower = token.lowercased()
            if lower.hasPrefix("<navpoint") {
                if !stack.isEmpty { stack[stack.count - 1].hasChildren = true }
                stack.append(Frame())
            } else if lower.hasPrefix("<text") {
                if !stack.isEmpty, stack[stack.count - 1].title.isEmpty {
                    stack[stack.count - 1].title = NovelHTMLText.strip(token)
                }
            } else if lower.hasPrefix("<content") {
                if !stack.isEmpty, stack[stack.count - 1].href.isEmpty {
                    stack[stack.count - 1].href = NovelXML.attr("src", in: token) ?? ""
                }
            } else if lower.hasPrefix("</navpoint") {
                guard let finished = stack.popLast() else { continue }
                let parentVolume = stack.first?.title.isEmpty == false ? stack.first?.title : nil
                if !finished.hasChildren, !finished.href.isEmpty {
                    results.append((finished.href, finished.title, parentVolume))
                } else if finished.hasChildren && !finished.href.isEmpty && results.last?.href != finished.href {
                    // Container volume had children already emitted
                }
            }
        }
        return results
    }

    /// Parses nested EPUB 3 `<ol>/<li>` navigation trees, capturing parent `<li>` labels as volume titles.
    private static func parseNestedNav(_ xml: String) -> [(href: String, title: String, volume: String?)] {
        let pattern = #"<a\b[^>]*href\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = xml as NSString
        var rows: [(href: String, title: String, volume: String?)] = []
        var activeVolume: String?
        let volRegex = try? NSRegularExpression(pattern: HeuristicChapterSplitter.volumePattern, options: [.caseInsensitive])

        regex.enumerateMatches(in: xml, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match, match.numberOfRanges >= 3 else { return }
            let href = ns.substring(with: match.range(at: 1))
            let title = NovelHTMLText.strip(ns.substring(with: match.range(at: 2)))
            guard !href.isEmpty else { return }
            if let volRegex,
               volRegex.firstMatch(in: title, range: NSRange(location: 0, length: (title as NSString).length)) != nil {
                activeVolume = title
            }
            rows.append((href, title, activeVolume))
        }
        return rows
    }
}

// MARK: - Translation Cache Key (Section 5.2C)

enum TranslationContinue {
    static func cacheKey(chapterID: String, original: String) -> String {
        sha256Hex("\(chapterID)|\(original)")
    }

    static func shouldSkip(storyID: String, chapterID: String, original: String, cacheKeys: Set<String>) -> Bool {
        _ = storyID
        return cacheKeys.contains(cacheKey(chapterID: chapterID, original: original))
    }

    static func sha256Hex(_ raw: String) -> String {
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - TextKit 2 Character Anchor Lock & Pagination (Section 5.3)

struct TextKitPage: Equatable, Sendable {
    var text: String
    var startParagraphIndex: Int
    var startCharOffset: Int
}

enum CharacterAnchorLock {
    static func paragraphIndex(offset: Int, in paragraphs: [String]) -> Int {
        guard !paragraphs.isEmpty else { return 0 }
        if offset <= 0 { return 0 }
        var cursor = 0
        for (index, paragraph) in paragraphs.enumerated() {
            let next = cursor + paragraph.utf16.count
            if offset < next { return index }
            cursor = next + 1
        }
        return paragraphs.count - 1
    }

    static func offsetFor(paragraphIndex: Int, in paragraphs: [String]) -> Int {
        guard !paragraphs.isEmpty else { return 0 }
        let clamped = min(max(paragraphIndex, 0), paragraphs.count - 1)
        var cursor = 0
        for index in 0..<clamped {
            cursor += paragraphs[index].utf16.count + 1
        }
        return cursor
    }

    /// Paginates paragraphs into screen-fitting pages using TextKit 2 (`NSTextContentStorage` + `NSTextLayoutManager`)
    /// so paginated reading fills the reader viewport accurately and preserves exact paragraph/character anchors.
    @MainActor
    static func paginate(
        paragraphs: [String],
        pageSize: CGSize,
        fontSize: CGFloat,
        lineSpacing: CGFloat
    ) -> [TextKitPage] {
        guard !paragraphs.isEmpty else { return [] }
        let usableWidth = max(pageSize.width, 160)
        let usableHeight = max(pageSize.height, 200)

        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        style.paragraphSpacing = 14
        let font = UIFont.systemFont(ofSize: fontSize)

        var pages: [TextKitPage] = []
        var bucket: [String] = []
        var bucketStartParagraph = 0
        var bucketStartOffset = 0
        var bucketHeight: CGFloat = 0
        var runningOffset = 0

        for (index, paragraph) in paragraphs.enumerated() {
            let measured = measureTextHeight(
                paragraph,
                width: usableWidth,
                font: font,
                style: style
            )
            let delta = measured + (bucket.isEmpty ? 0 : 14)

            if !bucket.isEmpty && bucketHeight + delta > usableHeight {
                pages.append(TextKitPage(
                    text: bucket.joined(separator: "\n\n"),
                    startParagraphIndex: bucketStartParagraph,
                    startCharOffset: bucketStartOffset
                ))
                bucket = [paragraph]
                bucketStartParagraph = index
                bucketStartOffset = runningOffset
                bucketHeight = measured
            } else {
                if bucket.isEmpty {
                    bucketStartParagraph = index
                    bucketStartOffset = runningOffset
                }
                bucket.append(paragraph)
                bucketHeight += delta
            }
            runningOffset += paragraph.utf16.count + 2
        }

        if !bucket.isEmpty {
            pages.append(TextKitPage(
                text: bucket.joined(separator: "\n\n"),
                startParagraphIndex: bucketStartParagraph,
                startCharOffset: bucketStartOffset
            ))
        }
        return pages
    }

    static func pageIndex(forParagraph paragraphIndex: Int, in pages: [TextKitPage]) -> Int {
        guard !pages.isEmpty else { return 0 }
        var matched = 0
        for (idx, page) in pages.enumerated() {
            if page.startParagraphIndex <= paragraphIndex {
                matched = idx
            } else {
                break
            }
        }
        return matched
    }

    @MainActor
    private static func measureTextHeight(
        _ text: String,
        width: CGFloat,
        font: UIFont,
        style: NSParagraphStyle
    ) -> CGFloat {
        let attributed = NSAttributedString(
            string: text,
            attributes: [.font: font, .paragraphStyle: style]
        )
        let contentStorage = NSTextContentStorage()
        contentStorage.attributedString = attributed
        let layoutManager = NSTextLayoutManager()
        contentStorage.addTextLayoutManager(layoutManager)
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layoutManager.textContainer = container
        layoutManager.ensureLayout(for: contentStorage.documentRange)

        var maxY: CGFloat = 0
        layoutManager.enumerateTextLayoutFragments(
            from: contentStorage.documentRange.location,
            options: [.ensuresLayout]
        ) { fragment in
            maxY = max(maxY, fragment.layoutFragmentFrame.maxY)
            return true
        }
        return max(maxY, font.lineHeight)
    }

    /// Uses TextKit 2 (`NSTextContentStorage` + `NSTextLayoutManager`) to calculate exact
    /// page index containing `anchorCharacterOffset` after text expansion from translation.
    @MainActor
    static func resolvedPageIndex(
        anchorOffset: Int,
        fullText: String,
        pageSize: CGSize,
        fontSize: CGFloat,
        lineSpacing: CGFloat
    ) -> Int {
        guard pageSize.width > 40, pageSize.height > 40, !fullText.isEmpty else { return 0 }
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        let attributed = NSAttributedString(
            string: fullText,
            attributes: [
                .font: UIFont.systemFont(ofSize: fontSize),
                .paragraphStyle: style
            ]
        )
        let contentStorage = NSTextContentStorage()
        contentStorage.attributedString = attributed
        let layoutManager = NSTextLayoutManager()
        contentStorage.addTextLayoutManager(layoutManager)
        let container = NSTextContainer(size: CGSize(width: pageSize.width, height: .greatestFiniteMagnitude))
        layoutManager.textContainer = container

        let clamped = min(max(anchorOffset, 0), max(attributed.length - 1, 0))
        guard let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: clamped) else {
            return 0
        }
        layoutManager.ensureLayout(for: NSTextRange(location: contentStorage.documentRange.location, end: location) ?? contentStorage.documentRange)
        if let fragment = layoutManager.textLayoutFragment(for: location) {
            return max(0, Int(fragment.layoutFragmentFrame.minY / pageSize.height))
        }
        return 0
    }
}

// MARK: - SSML Dialogue Parser for TTS Voice Modulation (Section 5.4)

struct TTSSegment: Equatable, Sendable {
    var text: String
    var isDialogue: Bool
    var pitchMultiplier: Float
    var rateMultiplier: Float
    var postDelay: TimeInterval
}

enum SSMLDialogueParser {
    static func parse(_ paragraph: String, phoneticRules: [PhoneticRule] = []) -> [TTSSegment] {
        let rewritten = PhoneticMiddleware.rewrite(paragraph, customRules: phoneticRules)
        let pattern = #"([“"«「][^”"»」]+[”"»」])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return [TTSSegment(text: rewritten, isDialogue: false, pitchMultiplier: 1.0, rateMultiplier: 1.0, postDelay: 0.25)]
        }

        let ns = rewritten as NSString
        let matches = regex.matches(in: rewritten, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else {
            return [TTSSegment(text: rewritten, isDialogue: false, pitchMultiplier: 1.0, rateMultiplier: 1.0, postDelay: 0.28)]
        }

        var segments: [TTSSegment] = []
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                let narration = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !narration.isEmpty {
                    segments.append(TTSSegment(text: narration, isDialogue: false, pitchMultiplier: 1.0, rateMultiplier: 1.0, postDelay: 0.22))
                }
            }
            let quote = ns.substring(with: match.range)
                .trimmingCharacters(in: CharacterSet(charactersIn: "“”\"«»「」 ").union(.whitespacesAndNewlines))
            if !quote.isEmpty {
                segments.append(TTSSegment(text: quote, isDialogue: true, pitchMultiplier: 1.12, rateMultiplier: 0.90, postDelay: 0.32))
            }
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            let tail = ns.substring(from: cursor).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty {
                segments.append(TTSSegment(text: tail, isDialogue: false, pitchMultiplier: 1.0, rateMultiplier: 1.0, postDelay: 0.28))
            }
        }
        return segments.isEmpty ? [TTSSegment(text: rewritten, isDialogue: false, pitchMultiplier: 1.0, rateMultiplier: 1.0, postDelay: 0.25)] : segments
    }
}

enum NovelGenrePresets {
    static let genrePresets: [String] = [
        "Tiên Hiệp Cổ Phong",
        "Đô Thị Hiện Đại",
        "Cổ Trang Cung Đấu",
        "Kỳ Ảo Tây Phương",
        "Khoa Huyễn"
    ]
}

// MARK: - Private Helpers

private enum NovelSlug {
    static func make(_ title: String, index: Int) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
        let allowed = folded.lowercased().map { ch -> Character in
            if ch.isLetter || ch.isNumber { return ch }
            return "-"
        }
        var slug = String(allowed)
        while slug.contains("--") { slug = slug.replacingOccurrences(of: "--", with: "-") }
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if slug.isEmpty { slug = "chuong" }
        return "\(index)-\(slug)"
    }
}

private enum NovelPath {
    static func parent(_ path: String) -> String {
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        guard let slash = trimmed.lastIndex(of: "/") else { return "" }
        return String(trimmed[..<slash])
    }

    static func dropFragment(_ href: String) -> String {
        guard let hash = href.firstIndex(of: "#") else { return href }
        return String(href[..<hash])
    }

    static func resolve(_ href: String, base: String) -> String {
        let clean = dropFragment(href).removingPercentEncoding ?? dropFragment(href)
        if clean.hasPrefix("/") { return String(clean.dropFirst()) }
        if base.isEmpty { return clean }
        return base + "/" + clean
    }
}

private enum NovelXML {
    static func attr(_ name: String, in xml: String) -> String? {
        let pattern = name + #"\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = xml as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: xml, range: range), match.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    static func attr(_ name: String, near marker: String, in xml: String) -> String? {
        let lower = xml.lowercased()
        guard let range = lower.range(of: marker.lowercased()) else { return attr(name, in: xml) }
        let start = xml.index(range.lowerBound, offsetBy: -240, limitedBy: xml.startIndex) ?? xml.startIndex
        let end = xml.index(range.upperBound, offsetBy: 240, limitedBy: xml.endIndex) ?? xml.endIndex
        return attr(name, in: String(xml[start..<end])) ?? attr(name, in: xml)
    }
}

private enum NovelHTMLText {
    static func strip(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)</p>", with: "\n\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)</(div|h[1-6]|li)>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let named: [String: String] = [
            "&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">",
            "&quot;": "\"", "&#39;": "'", "&apos;": "'"
        ]
        for (key, value) in named { text = text.replacingOccurrences(of: key, with: value) }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
