import AVFoundation
import CryptoKit
import Foundation
import Combine
import UIKit

// MARK: - Heuristic Regex Chapter & Volume Splitter (Section 5.1 Tier 2)

enum HeuristicChapterSplitter {
    static let volumePattern = #"^(Quyển|Tập|Phần|Book|Volume)\s+([0-9IVXLCDM]+|[一二三四五六七八九十]+)[\s:：\-\.]?(.*)$"#
    static let chapterPattern = #"^(Chương|Hồi|Tiết|Thứ|Chapter|Chap)\s+([0-9IVXLCDM]+)[\s:：\-\.]?(.*)$"#

    private static let volumeRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: volumePattern,
        options: [.anchorsMatchLines, .caseInsensitive]
    )
    private static let chapterRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: chapterPattern,
        options: [.anchorsMatchLines, .caseInsensitive]
    )

    static func split(_ text: String) -> [TextChapter] {
        guard let volRegex = volumeRegex,
              let chapRegex = chapterRegex else {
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

    private static let manifestItemRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<item\b[^>]*>"#,
        options: [.caseInsensitive]
    )
    private static let spineItemRefRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<itemref\b[^>]*>"#,
        options: [.caseInsensitive]
    )
    private static let ncxTokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(<navPoint\b[^>]*>|</navPoint>|<text\b[^>]*>[\s\S]*?</text>|<content\b[^>]*>)"#,
        options: [.caseInsensitive]
    )
    private static let navLinkRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<a\b[^>]*href\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</a>"#,
        options: [.caseInsensitive]
    )
    private static let navVolumeRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: HeuristicChapterSplitter.volumePattern,
        options: [.caseInsensitive]
    )

    private static func parseManifest(_ opf: String) -> [String: String] {
        var map: [String: String] = [:]
        guard let regex = manifestItemRegex else { return map }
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
        guard let regex = spineItemRefRegex else { return [] }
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
        guard let regex = ncxTokenRegex else { return [] }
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
        guard let regex = navLinkRegex else { return [] }
        let ns = xml as NSString
        var rows: [(href: String, title: String, volume: String?)] = []
        var activeVolume: String?
        let volRegex = navVolumeRegex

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

struct NovelPageParagraphSlice: Equatable, Sendable {
    let paragraphIndex: Int
    let text: String
}

struct TextKitPage: Equatable, Sendable {
    var text: String
    var startParagraphIndex: Int
    var startCharOffset: Int
    var paragraphSlices: [NovelPageParagraphSlice]

    init(
        text: String,
        startParagraphIndex: Int,
        startCharOffset: Int,
        paragraphSlices: [NovelPageParagraphSlice] = []
    ) {
        self.text = text
        self.startParagraphIndex = startParagraphIndex
        self.startCharOffset = startCharOffset
        self.paragraphSlices = paragraphSlices
    }
}

typealias TextKit2Paginator = CharacterAnchorLock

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

    /// Computes the effective TextKit 2 reading box from the raw viewport size and independent horizontal/vertical margins.
    static func contentPageSize(
        viewportSize: CGSize,
        horizontalMargin: Double,
        verticalMargin: Double,
        maxReadingColumnWidth: CGFloat = 720
    ) -> CGSize {
        let clampedH = min(max(horizontalMargin, 8.0), 56.0)
        let clampedV = min(max(verticalMargin, 8.0), 64.0)
        let boundedOuterWidth = min(viewportSize.width, maxReadingColumnWidth)
        let contentW = max(boundedOuterWidth - CGFloat(clampedH * 2.0), 160)
        let contentH = max(viewportSize.height - CGFloat(136.0 + clampedV * 2.0), 200)
        return CGSize(width: contentW, height: contentH)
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
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: style]

        let contentStorage = NSTextContentStorage()
        let layoutManager = NSTextLayoutManager()
        contentStorage.addTextLayoutManager(layoutManager)
        let container = NSTextContainer(size: CGSize(width: usableWidth, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layoutManager.textContainer = container

        var pages: [TextKitPage] = []
        var bucket: [String] = []
        var bucketSlices: [NovelPageParagraphSlice] = []
        var bucketStartParagraph = 0
        var bucketStartOffset = 0
        var bucketHeight: CGFloat = 0
        var runningOffset = 0

        for (index, paragraph) in paragraphs.enumerated() {
            let measured = measureTextHeight(
                paragraph,
                font: font,
                attributes: attributes,
                contentStorage: contentStorage,
                layoutManager: layoutManager
            )
            let delta = measured + (bucket.isEmpty ? 0 : 14)

            if !bucket.isEmpty && bucketHeight + delta > usableHeight {
                pages.append(TextKitPage(
                    text: bucket.joined(separator: "\n\n"),
                    startParagraphIndex: bucketStartParagraph,
                    startCharOffset: bucketStartOffset,
                    paragraphSlices: bucketSlices
                ))
                bucket = [paragraph]
                bucketSlices = [NovelPageParagraphSlice(paragraphIndex: index, text: paragraph)]
                bucketStartParagraph = index
                bucketStartOffset = runningOffset
                bucketHeight = measured
            } else {
                if bucket.isEmpty {
                    bucketStartParagraph = index
                    bucketStartOffset = runningOffset
                }
                bucket.append(paragraph)
                bucketSlices.append(NovelPageParagraphSlice(paragraphIndex: index, text: paragraph))
                bucketHeight += delta
            }
            runningOffset += paragraph.utf16.count + 2
        }

        if !bucket.isEmpty {
            pages.append(TextKitPage(
                text: bucket.joined(separator: "\n\n"),
                startParagraphIndex: bucketStartParagraph,
                startCharOffset: bucketStartOffset,
                paragraphSlices: bucketSlices
            ))
        }
        return pages
    }

    static func pageIndex(forParagraph paragraphIndex: Int, in pages: [TextKitPage]) -> Int {
        guard !pages.isEmpty else { return 0 }
        for (idx, page) in pages.enumerated() where page.paragraphSlices.contains(where: { $0.paragraphIndex == paragraphIndex }) {
            return idx
        }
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
        font: UIFont,
        attributes: [NSAttributedString.Key: Any],
        contentStorage: NSTextContentStorage,
        layoutManager: NSTextLayoutManager
    ) -> CGFloat {
        guard !text.isEmpty else { return font.lineHeight }
        let attributed = NSAttributedString(string: text, attributes: attributes)
        if let textStorage = contentStorage.textStorage {
            contentStorage.performEditingTransaction {
                textStorage.setAttributedString(attributed)
            }
        } else {
            contentStorage.attributedString = attributed
        }
        let docRange = contentStorage.documentRange
        layoutManager.invalidateLayout(for: docRange)
        layoutManager.ensureLayout(for: docRange)

        var maxY: CGFloat = 0
        layoutManager.enumerateTextLayoutFragments(
            from: docRange.location,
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
    private static let dialogueQuoteRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"([“"«「][^”"»」]+[”"»」])"#
    )
    private static let quoteTrimCharacters = CharacterSet(charactersIn: "“”\"«»「」 ").union(.whitespacesAndNewlines)

    static func parse(_ paragraph: String, phoneticRules: [PhoneticRule] = []) -> [TTSSegment] {
        let rewritten = PhoneticMiddleware.rewrite(paragraph, customRules: phoneticRules)
        guard let regex = dialogueQuoteRegex else {
            return [TTSSegment(text: rewritten, isDialogue: false, pitchMultiplier: 1.0, rateMultiplier: 1.0, postDelay: 0.08)]
        }

        let ns = rewritten as NSString
        let allMatches = regex.matches(in: rewritten, range: NSRange(location: 0, length: ns.length))
        let matches = allMatches.filter { m in
            let inner = ns.substring(with: m.range).trimmingCharacters(in: quoteTrimCharacters)
            return inner.count >= 28 || (inner.count >= 10 && inner.contains(where: { ".!?…".contains($0) }))
        }
        guard !matches.isEmpty else {
            return [TTSSegment(text: rewritten, isDialogue: false, pitchMultiplier: 1.0, rateMultiplier: 1.0, postDelay: 0.09)]
        }

        var segments: [TTSSegment] = []
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                let narration = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !narration.isEmpty {
                    segments.append(TTSSegment(text: narration, isDialogue: false, pitchMultiplier: 1.0, rateMultiplier: 1.0, postDelay: 0.06))
                }
            }
            let quote = ns.substring(with: match.range)
                .trimmingCharacters(in: quoteTrimCharacters)
            if !quote.isEmpty {
                segments.append(TTSSegment(text: quote, isDialogue: true, pitchMultiplier: 1.08, rateMultiplier: 0.94, postDelay: 0.11))
            }
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            let tail = ns.substring(from: cursor).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty {
                segments.append(TTSSegment(text: tail, isDialogue: false, pitchMultiplier: 1.0, rateMultiplier: 1.0, postDelay: 0.09))
            }
        }
        return segments.isEmpty ? [TTSSegment(text: rewritten, isDialogue: false, pitchMultiplier: 1.0, rateMultiplier: 1.0, postDelay: 0.08)] : segments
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
    private final class AttrRegexCache: @unchecked Sendable {
        private let lock = NSLock()
        private var store: [String: NSRegularExpression] = {
            var map: [String: NSRegularExpression] = [:]
            for name in ["full-path", "href", "id", "idref", "src"] {
                if let rx = try? NSRegularExpression(
                    pattern: NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*["']([^"']+)["']"#,
                    options: [.caseInsensitive]
                ) {
                    map[name] = rx
                }
            }
            return map
        }()

        func regex(for name: String) -> NSRegularExpression? {
            let key = name.lowercased()
            lock.lock()
            if let hit = store[key] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            guard let compiled = try? NSRegularExpression(
                pattern: NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*["']([^"']+)["']"#,
                options: [.caseInsensitive]
            ) else { return nil }
            lock.lock()
            if store.count >= 64 { store.removeAll(keepingCapacity: true) }
            store[key] = compiled
            lock.unlock()
            return compiled
        }
    }

    private static let attrRegexCache = AttrRegexCache()

    static func attr(_ name: String, in xml: String) -> String? {
        guard let regex = attrRegexCache.regex(for: name) else { return nil }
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
    private static let brRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<br\s*/?>"#,
        options: [.caseInsensitive]
    )
    private static let closePRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"</p>"#,
        options: [.caseInsensitive]
    )
    private static let closeBlockRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"</(?:div|h[1-6]|li)>"#,
        options: [.caseInsensitive]
    )
    private static let stripTagsRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<[^>]+>"#,
        options: []
    )
    private static let namedEntities: [(String, String)] = [
        ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
        ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'")
    ]

    private static func replace(_ regex: NSRegularExpression?, in text: String, with template: String) -> String {
        guard let regex else { return text }
        let ns = text as NSString
        return regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }

    static func strip(_ raw: String) -> String {
        var text = raw
        if text.contains("<") {
            text = replace(brRegex, in: text, with: "\n")
            text = replace(closePRegex, in: text, with: "\n\n")
            text = replace(closeBlockRegex, in: text, with: "\n")
            text = replace(stripTagsRegex, in: text, with: "")
        }
        if text.contains("&") {
            for (key, value) in namedEntities {
                text = text.replacingOccurrences(of: key, with: value)
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - AI TTS Voice Presets & Procedural White-Noise / Ambient Reading Soundscapes

struct AIVoicePreset: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var subtitle: String

    static func presets(forInstance instance: AIProviderInstance) -> [AIVoicePreset] {
        guard instance.vendor == .localOnDevice else {
            return presets(for: instance.vendor)
        }
        let lowerModel = instance.selectedSpeechModel.lowercased()
        let lowerBase = instance.baseURL.lowercased()

        let isMeineVoices = instance.id == "localai.meine-voices"
            || lowerModel.contains("meine-clone")
            || lowerModel.contains("meine-voices")
            || lowerBase.contains("meine-voices")
        if isMeineVoices {
            let allPacks = LocalAIModelCatalog.allVoicePacksIncludingDisk()
            var installedRows: [AIVoicePreset] = []
            var downloadableRows: [AIVoicePreset] = []
            for pack in allPacks {
                let token = LocalAIModelCatalog.meineVoiceToken(for: pack.id)
                let code = LocalAIModelCatalog.displayVoiceCode(for: pack.id, extraPacks: allPacks)
                let genderTag = pack.gender == "female" ? "Nữ" : (pack.gender == "male" ? "Nam" : "Tùy chỉnh")
                if LocalAIModelManager.isVoicePackInstalledOnDisk(pack.id) {
                    installedRows.append(AIVoicePreset(id: token, name: pack.displayName, subtitle: "\(code) · Đã tải · \(genderTag)"))
                } else {
                    downloadableRows.append(AIVoicePreset(id: token, name: pack.displayName, subtitle: "\(code) · Tải rời \(pack.formattedSize) · \(genderTag)"))
                }
            }
            return installedRows + downloadableRows
        }

        let isStudio5 = instance.id == "localai.studio5"
            || lowerModel.contains("studio5")
            || lowerBase.contains("studio5")
        if isStudio5 {
            return LocalAIModelCatalog.studio5Voices.map { v in
                let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
                return AIVoicePreset(id: "studio:\(v.id)", name: shortName, subtitle: "Studio 5 · 257h BigVGAN Offline")
            }
        }

        let isKorva = instance.id == "localai.korva"
            || lowerModel.contains("korva")
            || lowerBase.contains("korva")
        if isKorva {
            var installedRows: [AIVoicePreset] = []
            var downloadableRows: [AIVoicePreset] = []
            for v in LocalAIModelCatalog.korvaVoices {
                let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
                let token = "korva:\(v.id)"
                if LocalAIModelManager.isKorvaVoiceInstalledOnDisk(v.id) {
                    installedRows.append(AIVoicePreset(id: token, name: shortName, subtitle: "Đã tải · KorvaTTS 44.1kHz"))
                } else {
                    downloadableRows.append(AIVoicePreset(id: token, name: shortName, subtitle: "Tải rời · KorvaTTS"))
                }
            }
            return installedRows + downloadableRows
        }

        let isVieNeu = instance.id == "localai.vieneu"
            || lowerModel.contains("vieneu")
            || lowerBase.contains("vieneu")
        if isVieNeu {
            return LocalAIModelCatalog.vieNeuNanoVoices.map { name in
                AIVoicePreset(id: name, name: name, subtitle: "VieNeu-TTS v3 · 24kHz Offline")
            }
        }

        // Surface all 17 authentic TTSVN Vietnamese voices (installed ones first, downloadable ones clearly badged)
        var installedRows: [AIVoicePreset] = []
        var downloadableRows: [AIVoicePreset] = []
        for v in LocalAIModelCatalog.ttsvnVoices {
            let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
            if LocalAIModelManager.isTTSVNVoiceInstalledOnDisk(v.id) {
                installedRows.append(AIVoicePreset(id: v.id, name: shortName, subtitle: "Đã tải · 22kHz Offline"))
            } else {
                downloadableRows.append(AIVoicePreset(id: v.id, name: shortName, subtitle: "~64 MB · Offline"))
            }
        }
        return installedRows + downloadableRows
    }

    static func presets(for vendor: AIProviderVendor) -> [AIVoicePreset] {
        switch vendor {
        case .localOnDevice:
            var list: [AIVoicePreset] = []
            for pack in LocalAIModelCatalog.allVoicePacksIncludingDisk() {
                let installed = LocalAIModelManager.isVoicePackInstalledOnDisk(pack.id)
                list.append(AIVoicePreset(
                    id: LocalAIModelCatalog.meineVoiceToken(for: pack.id),
                    name: pack.displayName,
                    subtitle: installed ? "Đã tải · Giọng Meine" : "Tải rời \(pack.formattedSize) · Giọng Meine"
                ))
            }
            let studio5Dir = LocalAIModelManager.packDirectory(for: "piper-vi-studio-5")
            if FileManager.default.fileExists(atPath: studio5Dir.appendingPathComponent("vi_VN-csa-voice-piper-v3-medium.onnx").path) {
                for v in LocalAIModelCatalog.studio5Voices {
                    let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
                    list.append(AIVoicePreset(id: "studio:\(v.id)", name: shortName, subtitle: "Đã tải · Studio 5 Offline"))
                }
            }
            let korvaDir = LocalAIModelManager.packDirectory(for: "korva-tts-onnx")
            if FileManager.default.fileExists(atPath: korvaDir.appendingPathComponent("duration_predictor.onnx").path) {
                for v in LocalAIModelCatalog.korvaVoices where LocalAIModelManager.isKorvaVoiceInstalledOnDisk(v.id) {
                    let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
                    list.append(AIVoicePreset(id: "korva:\(v.id)", name: shortName, subtitle: "Đã tải · KorvaTTS 44.1kHz"))
                }
            }
            for v in LocalAIModelCatalog.ttsvnVoices {
                let shortName = v.displayName.components(separatedBy: " (").first ?? v.displayName
                let installed = LocalAIModelManager.isTTSVNVoiceInstalledOnDisk(v.id)
                list.append(AIVoicePreset(
                    id: v.id,
                    name: shortName,
                    subtitle: installed ? "Đã tải · TTSVN Offline" : "Tải lẻ ~64 MB · TTSVN"
                ))
            }
            let vieNeuDir = LocalAIModelManager.packDirectory(for: "vieneu-tts-v3-nano")
            if FileManager.default.fileExists(atPath: vieNeuDir.appendingPathComponent("vector_estimator.onnx").path) {
                for name in LocalAIModelCatalog.vieNeuNanoVoices {
                    list.append(AIVoicePreset(id: name, name: name, subtitle: "VieNeu v3 · 24kHz Offline"))
                }
            }
            return list
        case .azureSpeech:
            return [
                AIVoicePreset(id: "vi-VN-HoaiMyNeural", name: "Hoài My", subtitle: "Nữ · Tiếng Việt tự nhiên"),
                AIVoicePreset(id: "vi-VN-NamMinhNeural", name: "Nam Minh", subtitle: "Nam · Tiếng Việt trầm ấm"),
                AIVoicePreset(id: "en-US-AvaMultilingualNeural", name: "Ava Multi", subtitle: "Nữ · Đa ngôn ngữ"),
                AIVoicePreset(id: "en-US-AndrewMultilingualNeural", name: "Andrew Multi", subtitle: "Nam · Đa ngôn ngữ")
            ]
        case .elevenLabs:
            return [
                AIVoicePreset(id: "21m00Tcm4TlvDq8ikWAM", name: "Rachel", subtitle: "Nữ · Kể chuyện êm dịu"),
                AIVoicePreset(id: "9BWtsMINqrJLrRacOk9x", name: "Aria", subtitle: "Nữ · Truyền cảm"),
                AIVoicePreset(id: "pNInz6obpgDQGcFmaJgB", name: "Adam", subtitle: "Nam · Giọng đọc sâu"),
                AIVoicePreset(id: "EXAVITQu4vr4xnSDxMaL", name: "Sarah", subtitle: "Nữ · Nhẹ nhàng")
            ]
        case .localTTS:
            return [
                AIVoicePreset(id: "af_heart", name: "Kokoro Heart", subtitle: "Nữ · Kokoro"),
                AIVoicePreset(id: "am_adam", name: "Kokoro Adam", subtitle: "Nam · Kokoro"),
                AIVoicePreset(id: "vi_VN-vais1000-medium", name: "Piper VN", subtitle: "Tiếng Việt · Piper")
            ]
        case .gemini, .antigravity:
            return [
                AIVoicePreset(id: "Kore", name: "Kore", subtitle: "Nữ · Rõ ràng, cân bằng"),
                AIVoicePreset(id: "Puck", name: "Puck", subtitle: "Nam · Tự nhiên"),
                AIVoicePreset(id: "Zephyr", name: "Zephyr", subtitle: "Nữ · Sáng và nhẹ"),
                AIVoicePreset(id: "Aoede", name: "Aoede", subtitle: "Nữ · Kể chuyện êm"),
                AIVoicePreset(id: "Charon", name: "Charon", subtitle: "Nam · Trầm ấm"),
                AIVoicePreset(id: "Fenrir", name: "Fenrir", subtitle: "Nam · Mạnh mẽ")
            ]
        case .groq:
            return [
                AIVoicePreset(id: "Fritz-PlayAI", name: "Fritz", subtitle: "Nam · PlayAI"),
                AIVoicePreset(id: "Arista-PlayAI", name: "Arista", subtitle: "Nữ · PlayAI"),
                AIVoicePreset(id: "Celeste-PlayAI", name: "Celeste", subtitle: "Nữ · Nhẹ nhàng"),
                AIVoicePreset(id: "Atlas-PlayAI", name: "Atlas", subtitle: "Nam · Kể chuyện")
            ]
        default:
            // OpenAI / OpenAI-Compatible `/v1/audio/speech` voices
            return [
                AIVoicePreset(id: "nova", name: "Nova", subtitle: "Nữ · Tự nhiên"),
                AIVoicePreset(id: "alloy", name: "Alloy", subtitle: "Trung tính"),
                AIVoicePreset(id: "coral", name: "Coral", subtitle: "Nữ · Ấm áp"),
                AIVoicePreset(id: "sage", name: "Sage", subtitle: "Điềm tĩnh"),
                AIVoicePreset(id: "onyx", name: "Onyx", subtitle: "Nam · Trầm ấm"),
                AIVoicePreset(id: "echo", name: "Echo", subtitle: "Nam · Thanh thoát"),
                AIVoicePreset(id: "fable", name: "Fable", subtitle: "Biểu cảm"),
                AIVoicePreset(id: "shimmer", name: "Shimmer", subtitle: "Nữ · Sáng nhẹ")
            ]
        }
    }
}

enum NovelAmbientSound: String, Codable, CaseIterable, Identifiable, Sendable {
    case off
    case whiteNoise
    case pinkNoise
    case brownNoise
    case rainWindow
    case fireplace
    case forestWind
    case oceanWaves
    case cafeWarm

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Tắt"
        case .whiteNoise: return "Nhiễu trắng"
        case .pinkNoise: return "Nhiễu hồng"
        case .brownNoise: return "Nhiễu nâu"
        case .rainWindow: return "Mưa rơi"
        case .fireplace: return "Lửa trại"
        case .forestWind: return "Gió rừng"
        case .oceanWaves: return "Sóng biển"
        case .cafeWarm: return "Quán khuya"
        }
    }

    var symbol: String {
        switch self {
        case .off: return "speaker.slash"
        case .whiteNoise: return "waveform.path"
        case .pinkNoise: return "waveform"
        case .brownNoise: return "water.waves"
        case .rainWindow: return "cloud.rain.fill"
        case .fireplace: return "flame.fill"
        case .forestWind: return "wind"
        case .oceanWaves: return "beach.umbrella.fill"
        case .cafeWarm: return "cup.and.saucer.fill"
        }
    }

    var subtitle: String {
        switch self {
        case .off: return "Tắt âm thanh nền khi đọc truyện"
        case .whiteNoise: return "Nhiễu trắng dịu nhẹ giúp lọc tạp âm xung quanh"
        case .pinkNoise: return "Nhiễu hồng cân bằng tự nhiên, êm tai khi đọc lâu"
        case .brownNoise: return "Âm trầm ấm sâu giúp tập trung đọc ban đêm"
        case .rainWindow: return "Tiếng mưa rơi tí tách bên khung cửa sổ"
        case .fireplace: return "Tiếng củi cháy lách tách & hơi ấm lò sưởi"
        case .forestWind: return "Gió thổi rì rào qua tán lá rừng yên tĩnh"
        case .oceanWaves: return "Nhịp sóng biển xô bờ êm đềm theo hơi thở"
        case .cafeWarm: return "Không gian quán cà phê đêm ấm áp dịu nhẹ"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = NovelAmbientSound(rawValue: raw) ?? .off
    }
}

/// Zero-allocation procedural stereo synthesizer for soothing reading white noise & ambient soundscapes.
struct NovelAmbientSynth: Sendable {
    private var rngL: UInt64 = 0x9E37_79B9_7F4A_7C15
    private var rngR: UInt64 = 0xBF58_476D_1CE4_E5B9

    // Paul Kellet pink-noise 7-pole state (L/R)
    private var pL0: Float = 0; private var pL1: Float = 0; private var pL2: Float = 0
    private var pL3: Float = 0; private var pL4: Float = 0; private var pL5: Float = 0; private var pL6: Float = 0
    private var pR0: Float = 0; private var pR1: Float = 0; private var pR2: Float = 0
    private var pR3: Float = 0; private var pR4: Float = 0; private var pR5: Float = 0; private var pR6: Float = 0

    // Lowpass / brown / raindrop / crackle / LFO states
    private var lpL: Float = 0
    private var lpR: Float = 0
    private var lp2L: Float = 0
    private var lp2R: Float = 0
    private var brownL: Float = 0
    private var brownR: Float = 0
    private var dropEnvL: Float = 0
    private var dropEnvR: Float = 0
    private var crackleEnvL: Float = 0
    private var crackleEnvR: Float = 0
    private var lfoPhaseA: Double = 0
    private var lfoPhaseB: Double = 1.2
    private var smoothGain: Float = 0

    @inline(__always)
    private static func nextWhite(_ state: inout UInt64) -> Float {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z = z ^ (z >> 31)
        let u = Float(z >> 40) * (1.0 / 16_777_216.0)
        return u * 2.0 - 1.0
    }

    @inline(__always)
    private mutating func nextPinkL(_ w: Float) -> Float {
        pL0 = 0.99886 * pL0 + w * 0.0555179
        pL1 = 0.99332 * pL1 + w * 0.0750759
        pL2 = 0.96900 * pL2 + w * 0.1538520
        pL3 = 0.86650 * pL3 + w * 0.3104856
        pL4 = 0.55000 * pL4 + w * 0.5329522
        pL5 = -0.7616 * pL5 - w * 0.0168980
        let out = (pL0 + pL1 + pL2 + pL3 + pL4 + pL5 + pL6 + w * 0.5362) * 0.11
        pL6 = w * 0.115926
        return out
    }

    @inline(__always)
    private mutating func nextPinkR(_ w: Float) -> Float {
        pR0 = 0.99886 * pR0 + w * 0.0555179
        pR1 = 0.99332 * pR1 + w * 0.0750759
        pR2 = 0.96900 * pR2 + w * 0.1538520
        pR3 = 0.86650 * pR3 + w * 0.3104856
        pR4 = 0.55000 * pR4 + w * 0.5329522
        pR5 = -0.7616 * pR5 - w * 0.0168980
        let out = (pR0 + pR1 + pR2 + pR3 + pR4 + pR5 + pR6 + w * 0.5362) * 0.11
        pR6 = w * 0.115926
        return out
    }

    /// Synthesizes `frameCount` stereo samples in real time (zero heap allocations, soft-limited).
    mutating func renderStereo(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frameCount: Int,
        sampleRate: Double,
        mode: NovelAmbientSound,
        targetGain: Float
    ) {
        let sr = max(sampleRate, 8000.0)
        let effTarget = (mode == .off) ? Float(0.0) : min(max(targetGain, 0.0), 1.0)
        if mode == .off && smoothGain < 1e-5 {
            for i in 0..<frameCount {
                left[i] = 0
                right[i] = 0
            }
            return
        }

        let gainCoeff: Float = Float(1.0 - exp(-1.0 / (0.04 * sr)))
        let twoPiOverSR = (2.0 * Double.pi) / sr

        for i in 0..<frameCount {
            smoothGain += (effTarget - smoothGain) * gainCoeff
            if smoothGain < 1e-6 && effTarget == 0 {
                left[i] = 0
                right[i] = 0
                continue
            }

            let wL = Self.nextWhite(&rngL)
            let wR = Self.nextWhite(&rngR)
            var outL: Float = 0
            var outR: Float = 0

            switch mode {
            case .off:
                outL = 0
                outR = 0

            case .whiteNoise:
                // Softly band-limited (~5.5 kHz) white noise so ears never fatigue
                let a: Float = 0.42
                lpL += a * (wL - lpL)
                lpR += a * (wR - lpR)
                outL = lpL * 0.24
                outR = lpR * 0.24

            case .pinkNoise:
                outL = nextPinkL(wL) * 0.42
                outR = nextPinkR(wR) * 0.42

            case .brownNoise:
                brownL = (brownL + 0.024 * wL) * 0.996
                brownR = (brownR + 0.024 * wR) * 0.996
                outL = brownL * 1.15
                outR = brownR * 1.15

            case .rainWindow:
                let pkL = nextPinkL(wL)
                let pkR = nextPinkR(wR)
                // Gentle rain sheet + stochastic crisp droplet pops
                lpL += 0.28 * (pkL - lpL)
                lpR += 0.28 * (pkR - lpR)
                if wL > 0.9965 { dropEnvL = min(1.0, dropEnvL + 0.65) }
                if wR > 0.9965 { dropEnvR = min(1.0, dropEnvR + 0.65) }
                dropEnvL *= 0.986
                dropEnvR *= 0.986
                outL = (pkL - lpL * 0.45) * 0.45 + wL * dropEnvL * 0.16
                outR = (pkR - lpR * 0.45) * 0.45 + wR * dropEnvR * 0.16

            case .fireplace:
                brownL = (brownL + 0.020 * wL) * 0.995
                brownR = (brownR + 0.020 * wR) * 0.995
                lpL += 0.03 * (brownL - lpL)
                lpR += 0.03 * (brownR - lpR)
                if wL > 0.9982 { crackleEnvL = min(1.0, crackleEnvL + 0.9) }
                if wR > 0.9982 { crackleEnvR = min(1.0, crackleEnvR + 0.9) }
                crackleEnvL *= 0.972
                crackleEnvR *= 0.972
                let crackL = (wL - lp2L) * crackleEnvL * 0.24
                let crackR = (wR - lp2R) * crackleEnvR * 0.24
                lp2L += 0.35 * (wL - lp2L)
                lp2R += 0.35 * (wR - lp2R)
                outL = lpL * 1.35 + crackL
                outR = lpR * 1.35 + crackR

            case .forestWind:
                lfoPhaseA += 0.13 * twoPiOverSR
                lfoPhaseB += 0.19 * twoPiOverSR
                if lfoPhaseA > 2.0 * Double.pi { lfoPhaseA -= 2.0 * Double.pi }
                if lfoPhaseB > 2.0 * Double.pi { lfoPhaseB -= 2.0 * Double.pi }
                let modL = Float(0.045 + 0.075 * (0.5 + 0.5 * sin(lfoPhaseA)))
                let modR = Float(0.045 + 0.075 * (0.5 + 0.5 * sin(lfoPhaseB)))
                let pkL = nextPinkL(wL)
                let pkR = nextPinkR(wR)
                lpL += modL * (pkL - lpL)
                lpR += modR * (pkR - lpR)
                lp2L += 0.008 * (lpL - lp2L)
                lp2R += 0.008 * (lpR - lp2R)
                let gustL = Float(0.65 + 0.35 * sin(lfoPhaseA * 0.5))
                let gustR = Float(0.65 + 0.35 * sin(lfoPhaseB * 0.5))
                outL = (lpL - lp2L) * 0.85 * gustL
                outR = (lpR - lp2R) * 0.85 * gustR

            case .oceanWaves:
                lfoPhaseA += 0.105 * twoPiOverSR
                lfoPhaseB += 0.112 * twoPiOverSR
                if lfoPhaseA > 2.0 * Double.pi { lfoPhaseA -= 2.0 * Double.pi }
                if lfoPhaseB > 2.0 * Double.pi { lfoPhaseB -= 2.0 * Double.pi }
                let sL = sin(lfoPhaseA)
                let sR = sin(lfoPhaseB)
                let waveL = Float(0.22 + 0.78 * sL * sL)
                let waveR = Float(0.22 + 0.78 * sR * sR)
                let pkL = nextPinkL(wL)
                let pkR = nextPinkR(wR)
                let cutL = Float(0.03 + 0.20 * waveL)
                let cutR = Float(0.03 + 0.20 * waveR)
                lpL += cutL * (pkL - lpL)
                lpR += cutR * (pkR - lpR)
                outL = lpL * 0.75 * waveL
                outR = lpR * 0.75 * waveR

            case .cafeWarm:
                lfoPhaseA += 0.23 * twoPiOverSR
                lfoPhaseB += 0.17 * twoPiOverSR
                if lfoPhaseA > 2.0 * Double.pi { lfoPhaseA -= 2.0 * Double.pi }
                if lfoPhaseB > 2.0 * Double.pi { lfoPhaseB -= 2.0 * Double.pi }
                let pkL = nextPinkL(wL)
                let pkR = nextPinkR(wR)
                lpL += 0.14 * (pkL - lpL)
                lpR += 0.14 * (pkR - lpR)
                brownL = (brownL + 0.015 * wL) * 0.994
                brownR = (brownR + 0.015 * wR) * 0.994
                let driftL = Float(0.85 + 0.15 * sin(lfoPhaseA))
                let driftR = Float(0.85 + 0.15 * cos(lfoPhaseB))
                outL = (lpL * 0.42 + brownL * 0.55) * driftL
                outR = (lpR * 0.42 + brownR * 0.55) * driftR
            }

            left[i] = tanh(outL * smoothGain)
            right[i] = tanh(outR * smoothGain)
        }
    }
}

private final class NovelAmbientRTBox: @unchecked Sendable {
    private let lock = NSLock()
    private var desiredSound: NovelAmbientSound = .off
    private var desiredGain: Float = 0.35
    private var cachedSound: NovelAmbientSound = .off
    private var cachedGain: Float = 0.35
    private var synth = NovelAmbientSynth()

    func update(sound: NovelAmbientSound, gain: Float) {
        lock.lock()
        desiredSound = sound
        desiredGain = min(max(gain, 0.0), 1.0)
        lock.unlock()
    }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int, sampleRate: Double) {
        if lock.try() {
            cachedSound = desiredSound
            cachedGain = desiredGain
            lock.unlock()
        }
        synth.renderStereo(
            left: left,
            right: right,
            frameCount: frameCount,
            sampleRate: sampleRate,
            mode: cachedSound,
            targetGain: cachedGain
        )
    }
}

@MainActor
final class NovelAmbientSoundEngine: ObservableObject {
    @Published var activeSound: NovelAmbientSound = .off
    @Published var volume: Double = 0.35
    @Published var isRunning = false

    private let rtBox = NovelAmbientRTBox()
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    deinit {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func configure(sound: NovelAmbientSound, volume: Double) {
        self.activeSound = sound
        self.volume = min(max(volume, 0.0), 1.0)
        rtBox.update(sound: sound, gain: Float(self.volume))
        if sound == .off {
            stop()
        } else {
            startIfNeeded()
        }
    }

    func updateVolume(_ newVolume: Double) {
        self.volume = min(max(newVolume, 0.0), 1.0)
        rtBox.update(sound: activeSound, gain: Float(self.volume))
    }

    func stop() {
        removeObservers()
        rtBox.update(sound: .off, gain: 0)
        if let eng = engine {
            eng.stop()
            if let node = sourceNode {
                eng.detach(node)
            }
        }
        sourceNode = nil
        engine = nil
        isRunning = false
        activeSound = .off
    }

    func resumeIfNeeded() {
        guard activeSound != .off else { return }
        if let eng = engine, !eng.isRunning {
            do {
                try eng.start()
                isRunning = true
            } catch {
                stop()
            }
        } else if !isRunning {
            startIfNeeded()
        }
    }

    private func installObservers(for eng: AVAudioEngine) {
        removeObservers()
        let nc = NotificationCenter.default
        let cfgToken = nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: eng, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeSound != .off else { return }
                guard AudioSessionCoordinator.shared.activeOwner == .novel || AudioSessionCoordinator.shared.policy == .ttsDuckedMusic else {
                    self.stop()
                    return
                }
                let desiredSound = self.activeSound
                let desiredVol = self.volume
                self.stop()
                self.configure(sound: desiredSound, volume: desiredVol)
            }
        }
        let policyToken = nc.addObserver(forName: Notification.Name("meine.audio.policy"), object: nil, queue: .main) { [weak self] note in
            let owner = note.userInfo?["owner"] as? String
            let token = note.userInfo?["policy"] as? String
            Task { @MainActor [weak self] in
                guard let self, self.activeSound != .off else { return }
                if owner != "novel" && (token == "videoExclusive" || token == "music" || token == "ttsSolo") {
                    self.stop()
                }
            }
        }
        let intToken = nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, self.activeSound != .off else { return }
                if let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) {
                    if type == .ended {
                        let opts = AVAudioSession.InterruptionOptions(rawValue: optRaw ?? 0)
                        if opts.contains(.shouldResume) || !self.isRunning {
                            self.resumeIfNeeded()
                        }
                    }
                }
            }
        }
        observers = [cfgToken, policyToken, intToken]
    }

    private func removeObservers() {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers.removeAll()
    }

    private func startIfNeeded() {
        guard !isRunning else { return }
        AudioSessionCoordinator.shared.applySynchronously(.ttsDuckedMusic, owner: .novel)

        let eng = AVAudioEngine()
        let outFormat = eng.outputNode.outputFormat(forBus: 0)
        let sr = outFormat.sampleRate > 8000 ? outFormat.sampleRate : 44_100
        guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else { return }

        let box = rtBox
        let node = AVAudioSourceNode(format: stereoFormat) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let count = Int(frameCount)
            if abl.count >= 2,
               let lPtr = abl[0].mData?.assumingMemoryBound(to: Float.self),
               let rPtr = abl[1].mData?.assumingMemoryBound(to: Float.self) {
                box.render(left: lPtr, right: rPtr, frameCount: count, sampleRate: sr)
            } else if abl.count == 1,
                      let lPtr = abl[0].mData?.assumingMemoryBound(to: Float.self) {
                box.render(left: lPtr, right: lPtr, frameCount: count, sampleRate: sr)
            }
            return noErr
        }

        eng.attach(node)
        eng.connect(node, to: eng.mainMixerNode, format: stereoFormat)
        eng.prepare()
        do {
            try eng.start()
            self.engine = eng
            self.sourceNode = node
            self.isRunning = true
            self.installObservers(for: eng)
        } catch {
            eng.stop()
            self.engine = nil
            self.sourceNode = nil
            self.isRunning = false
        }
    }
}

