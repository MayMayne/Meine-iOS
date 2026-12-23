import Foundation
import Combine
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Reader Annotation & Bookmark Models

enum ReaderAnnotationKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case highlight
    case underline
    case note

    var id: String { rawValue }

    var title: String {
        switch self {
        case .highlight: return "Tô sáng"
        case .underline: return "Gạch chân"
        case .note: return "Ghi chú"
        }
    }

    var symbol: String {
        switch self {
        case .highlight: return "highlighter"
        case .underline: return "underline"
        case .note: return "note.text"
        }
    }
}

enum ReaderHighlightColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case amber
    case mint
    case sky
    case rose
    case lavender
    case coral

    var id: String { rawValue }

    var title: String {
        switch self {
        case .amber: return "Hổ phách"
        case .mint: return "Bạc hà"
        case .sky: return "Xanh trời"
        case .rose: return "Hồng phấn"
        case .lavender: return "Oải hương"
        case .coral: return "San hô"
        }
    }

    var hex: String {
        switch self {
        case .amber: return "#F5C84C"
        case .mint: return "#4CD4A0"
        case .sky: return "#58B8F5"
        case .rose: return "#F279A0"
        case .lavender: return "#A78BFA"
        case .coral: return "#FB8560"
        }
    }

    var color: Color {
        Color(hex: hex)
    }

    /// Translucent highlight wash tuned to remain crisp across light, sepia, and dark reader papers.
    var highlightBackgroundColor: Color {
        color.opacity(0.30)
    }

    var underlineColor: Color {
        color.opacity(0.88)
    }

    var markdownSwatch: String {
        switch self {
        case .amber: return "🟡"
        case .mint: return "🟢"
        case .sky: return "🔵"
        case .rose: return "🩷"
        case .lavender: return "🟣"
        case .coral: return "🟠"
        }
    }
}

struct ReaderAnnotation: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var workKey: String
    var workTitle: String
    var chapterID: String
    var chapterTitle: String
    var paragraphIndex: Int
    var rangeLocation: Int
    var rangeLength: Int
    var excerpt: String
    var kind: ReaderAnnotationKind
    var color: ReaderHighlightColor
    var noteText: String
    var createdAt: Date
    var updatedAt: Date

    init(
        id: String = UUID().uuidString,
        workKey: String,
        workTitle: String,
        chapterID: String,
        chapterTitle: String,
        paragraphIndex: Int,
        rangeLocation: Int = 0,
        rangeLength: Int = 0,
        excerpt: String,
        kind: ReaderAnnotationKind = .highlight,
        color: ReaderHighlightColor = .amber,
        noteText: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.workKey = workKey
        self.workTitle = workTitle
        self.chapterID = chapterID
        self.chapterTitle = chapterTitle
        self.paragraphIndex = max(0, paragraphIndex)
        self.rangeLocation = max(0, rangeLocation)
        self.rangeLength = max(0, rangeLength)
        self.excerpt = excerpt
        self.kind = kind
        self.color = color
        self.noteText = noteText
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var hasNoteText: Bool {
        !noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct ReaderBookmark: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var workKey: String
    var workTitle: String
    var chapterID: String
    var chapterTitle: String
    var pageIndex: Int
    var paragraphIndex: Int
    var previewText: String
    var label: String
    var createdAt: Date

    init(
        id: String = UUID().uuidString,
        workKey: String,
        workTitle: String,
        chapterID: String,
        chapterTitle: String,
        pageIndex: Int = 0,
        paragraphIndex: Int = 0,
        previewText: String = "",
        label: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.workKey = workKey
        self.workTitle = workTitle
        self.chapterID = chapterID
        self.chapterTitle = chapterTitle
        self.pageIndex = max(0, pageIndex)
        self.paragraphIndex = max(0, paragraphIndex)
        self.previewText = previewText
        self.label = label
        self.createdAt = createdAt
    }

    var resolvedLabel: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return "Trang \(pageIndex + 1) · Đoạn \(paragraphIndex + 1)"
    }
}

enum ReaderAnnotationExportFormat: String, CaseIterable, Identifiable, Sendable {
    case markdown
    case plainText
    case json

    var id: String { rawValue }

    var title: String {
        switch self {
        case .markdown: return "Markdown (.md)"
        case .plainText: return "Văn bản thuần (.txt)"
        case .json: return "Dữ liệu JSON (.json)"
        }
    }

    var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .plainText: return "txt"
        case .json: return "json"
        }
    }

    var symbol: String {
        switch self {
        case .markdown: return "doc.richtext"
        case .plainText: return "doc.plaintext"
        case .json: return "curlybraces"
        }
    }
}

// MARK: - Observable Store with Debounced Atomic Persistence

@MainActor
final class ReaderAnnotationsStore: ObservableObject {
    static let shared = ReaderAnnotationsStore()

    @Published private(set) var annotations: [ReaderAnnotation] = []
    @Published private(set) var bookmarks: [ReaderBookmark] = []
    @Published private(set) var revision: Int = 0

    private let storageURL: URL
    private var pendingSaveTask: Task<Void, Never>?
    private let debounceNanoseconds: UInt64 = 350_000_000

    private struct DiskPayload: Codable, Sendable {
        var version: Int
        var annotations: [ReaderAnnotation]
        var bookmarks: [ReaderBookmark]
    }

    private struct ExportJSONPayload: Codable, Sendable {
        var workKey: String
        var workTitle: String
        var exportedAt: Date
        var annotations: [ReaderAnnotation]
        var bookmarks: [ReaderBookmark]
    }

    init(storageURL: URL? = nil) {
        self.storageURL = storageURL ?? Self.defaultStorageURL()
        loadFromDisk()
    }

    private static func defaultStorageURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("reader_annotations_v1.json")
    }

    // MARK: Annotation CRUD

    @discardableResult
    func addAnnotation(_ annotation: ReaderAnnotation) -> ReaderAnnotation {
        var copy = annotation
        let now = Date()
        copy.updatedAt = now
        annotations.append(copy)
        markDirtyAndScheduleSave()
        return copy
    }

    @discardableResult
    func addAnnotation(
        workKey: String,
        workTitle: String,
        chapterID: String,
        chapterTitle: String,
        paragraphIndex: Int,
        rangeLocation: Int = 0,
        rangeLength: Int = 0,
        excerpt: String,
        kind: ReaderAnnotationKind = .highlight,
        color: ReaderHighlightColor = .amber,
        noteText: String = ""
    ) -> ReaderAnnotation {
        let item = ReaderAnnotation(
            workKey: workKey,
            workTitle: workTitle,
            chapterID: chapterID,
            chapterTitle: chapterTitle,
            paragraphIndex: paragraphIndex,
            rangeLocation: rangeLocation,
            rangeLength: rangeLength,
            excerpt: excerpt,
            kind: kind,
            color: color,
            noteText: noteText
        )
        return addAnnotation(item)
    }

    func updateAnnotation(_ annotation: ReaderAnnotation) {
        guard let idx = annotations.firstIndex(where: { $0.id == annotation.id }) else {
            _ = addAnnotation(annotation)
            return
        }
        var updated = annotation
        updated.updatedAt = Date()
        annotations[idx] = updated
        markDirtyAndScheduleSave()
    }

    func deleteAnnotation(id: String) {
        let before = annotations.count
        annotations.removeAll { $0.id == id }
        if annotations.count != before {
            markDirtyAndScheduleSave()
        }
    }

    func deleteAnnotations(for workKey: String) {
        let before = annotations.count
        annotations.removeAll { $0.workKey == workKey }
        if annotations.count != before {
            markDirtyAndScheduleSave()
        }
    }

    func annotations(for workKey: String, chapterID: String? = nil) -> [ReaderAnnotation] {
        annotations
            .filter { item in
                guard item.workKey == workKey else { return false }
                if let chapterID {
                    return item.chapterID == chapterID
                }
                return true
            }
            .sorted { lhs, rhs in
                if lhs.chapterID == rhs.chapterID {
                    if lhs.paragraphIndex != rhs.paragraphIndex {
                        return lhs.paragraphIndex < rhs.paragraphIndex
                    }
                    if lhs.rangeLocation != rhs.rangeLocation {
                        return lhs.rangeLocation < rhs.rangeLocation
                    }
                }
                return lhs.createdAt > rhs.createdAt
            }
    }

    func annotations(for workKey: String, chapterID: String, paragraphIndex: Int) -> [ReaderAnnotation] {
        annotations
            .filter { $0.workKey == workKey && $0.chapterID == chapterID && $0.paragraphIndex == paragraphIndex }
            .sorted { lhs, rhs in
                if lhs.rangeLocation != rhs.rangeLocation {
                    return lhs.rangeLocation < rhs.rangeLocation
                }
                return lhs.createdAt < rhs.createdAt
            }
    }

    // MARK: Bookmark CRUD

    @discardableResult
    func addBookmark(_ bookmark: ReaderBookmark) -> ReaderBookmark {
        bookmarks.insert(bookmark, at: 0)
        markDirtyAndScheduleSave()
        return bookmark
    }

    func updateBookmarkLabel(id: String, label: String) {
        guard let idx = bookmarks.firstIndex(where: { $0.id == id }) else { return }
        bookmarks[idx].label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        markDirtyAndScheduleSave()
    }

    func deleteBookmark(id: String) {
        let before = bookmarks.count
        bookmarks.removeAll { $0.id == id }
        if bookmarks.count != before {
            markDirtyAndScheduleSave()
        }
    }

    func deleteBookmarks(for workKey: String) {
        let before = bookmarks.count
        bookmarks.removeAll { $0.workKey == workKey }
        if bookmarks.count != before {
            markDirtyAndScheduleSave()
        }
    }

    func bookmarks(for workKey: String, chapterID: String? = nil) -> [ReaderBookmark] {
        bookmarks
            .filter { item in
                guard item.workKey == workKey else { return false }
                if let chapterID {
                    return item.chapterID == chapterID
                }
                return true
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func isPageBookmarked(workKey: String, chapterID: String, pageIndex: Int, paragraphIndex: Int) -> Bool {
        bookmarks.contains { b in
            b.workKey == workKey
                && b.chapterID == chapterID
                && (b.pageIndex == pageIndex && b.paragraphIndex == paragraphIndex)
        }
    }

    /// Toggles a bookmark at the current chapter/page/paragraph position. Returns `true` if added, `false` if removed.
    @discardableResult
    func togglePageBookmark(
        workKey: String,
        workTitle: String,
        chapterID: String,
        chapterTitle: String,
        pageIndex: Int,
        paragraphIndex: Int,
        previewText: String,
        label: String = ""
    ) -> Bool {
        if let existingIdx = bookmarks.firstIndex(where: {
            $0.workKey == workKey
                && $0.chapterID == chapterID
                && $0.pageIndex == pageIndex
                && $0.paragraphIndex == paragraphIndex
        }) {
            bookmarks.remove(at: existingIdx)
            markDirtyAndScheduleSave()
            return false
        }

        let cleanPreview = previewText
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let bookmark = ReaderBookmark(
            workKey: workKey,
            workTitle: workTitle,
            chapterID: chapterID,
            chapterTitle: chapterTitle,
            pageIndex: pageIndex,
            paragraphIndex: paragraphIndex,
            previewText: String(cleanPreview.prefix(160)),
            label: label
        )
        bookmarks.insert(bookmark, at: 0)
        markDirtyAndScheduleSave()
        return true
    }

    // MARK: Export (Markdown / Plain Text / JSON / File for Share Sheet)

    func exportMarkdown(for workKey: String, title: String) -> String {
        let items = annotations(for: workKey)
        let savedBookmarks = bookmarks(for: workKey)
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Sách đọc trên Meine" : title
        let dateText = Self.formattedTimestamp(Date())

        var lines: [String] = []
        lines.append("# \(cleanTitle)")
        lines.append("")
        lines.append("> Xuất từ Meine · \(dateText) · \(items.count) đánh dấu · \(savedBookmarks.count) dấu trang")
        lines.append("")

        if !items.isEmpty {
            lines.append("## Tô sáng & Ghi chú")
            lines.append("")
            let grouped = groupAnnotationsByChapter(items)
            for group in grouped {
                lines.append("### \(group.chapterTitle)")
                lines.append("")
                for item in group.items {
                    lines.append("- **\(item.color.markdownSwatch) \(item.kind.title)** *(Đoạn \(item.paragraphIndex + 1) · \(Self.formattedTimestamp(item.updatedAt)))*")
                    let quotedLines = item.excerpt
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .components(separatedBy: .newlines)
                        .map { "  > \($0)" }
                    lines.append(contentsOf: quotedLines)
                    if item.hasNoteText {
                        lines.append("")
                        lines.append("  **Ghi chú:** \(item.noteText.trimmingCharacters(in: .whitespacesAndNewlines))")
                    }
                    lines.append("")
                }
            }
        }

        if !savedBookmarks.isEmpty {
            lines.append("## Dấu trang")
            lines.append("")
            for bm in savedBookmarks {
                lines.append("- **\(bm.resolvedLabel)** — *\(bm.chapterTitle)* (\(Self.formattedTimestamp(bm.createdAt)))")
                if !bm.previewText.isEmpty {
                    lines.append("  > \(bm.previewText)")
                }
            }
            lines.append("")
        }

        if items.isEmpty && savedBookmarks.isEmpty {
            lines.append("_Chưa có tô sáng, ghi chú hay dấu trang nào._")
        }

        return lines.joined(separator: "\n")
    }

    func exportPlainText(for workKey: String, title: String) -> String {
        let items = annotations(for: workKey)
        let savedBookmarks = bookmarks(for: workKey)
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Sách đọc trên Meine" : title

        var lines: [String] = []
        lines.append(cleanTitle.uppercased())
        lines.append(String(repeating: "=", count: min(max(cleanTitle.count, 16), 60)))
        lines.append("Xuất từ Meine · \(Self.formattedTimestamp(Date()))")
        lines.append("")

        if !items.isEmpty {
            let grouped = groupAnnotationsByChapter(items)
            for group in grouped {
                lines.append("[\(group.chapterTitle)]")
                for item in group.items {
                    lines.append("• [\(item.kind.title) · \(item.color.title) · Đoạn \(item.paragraphIndex + 1)]")
                    lines.append("  \"\(item.excerpt.trimmingCharacters(in: .whitespacesAndNewlines))\"")
                    if item.hasNoteText {
                        lines.append("  Ghi chú: \(item.noteText.trimmingCharacters(in: .whitespacesAndNewlines))")
                    }
                    lines.append("")
                }
            }
        }

        if !savedBookmarks.isEmpty {
            lines.append("DẤU TRANG")
            lines.append("---------")
            for bm in savedBookmarks {
                lines.append("• \(bm.resolvedLabel) — \(bm.chapterTitle)")
                if !bm.previewText.isEmpty {
                    lines.append("  \(bm.previewText)")
                }
            }
        }

        return lines.joined(separator: "\n")
    }

    func exportJSON(for workKey: String, title: String) -> Data {
        let payload = ExportJSONPayload(
            workKey: workKey,
            workTitle: title,
            exportedAt: Date(),
            annotations: annotations(for: workKey),
            bookmarks: bookmarks(for: workKey)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(payload)) ?? Data("{}".utf8)
    }

    func writeExportFile(
        for workKey: String,
        title: String,
        format: ReaderAnnotationExportFormat
    ) throws -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let exportDir = caches.appendingPathComponent("MeineAnnotationExports", isDirectory: true)
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)

        let safeTitle = Self.sanitizeExportFilename(title)
        let fileURL = exportDir.appendingPathComponent("\(safeTitle)-notes.\(format.fileExtension)")

        let data: Data
        switch format {
        case .markdown:
            data = Data(exportMarkdown(for: workKey, title: title).utf8)
        case .plainText:
            data = Data(exportPlainText(for: workKey, title: title).utf8)
        case .json:
            data = exportJSON(for: workKey, title: title)
        }
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }

    // MARK: SwiftUI AttributedString Paragraph Renderer

    /// Renders highlights, underlines, and a subtle inline note indicator cleanly inside SwiftUI `Text`.
    nonisolated static func attributedParagraph(
        _ text: String,
        annotations: [ReaderAnnotation],
        includeNoteBadge: Bool = true
    ) -> AttributedString {
        guard !annotations.isEmpty, !text.isEmpty else {
            return AttributedString(text)
        }

        var attributed = AttributedString(text)
        let utf16Length = text.utf16.count
        var noteCount = 0
        var lastNoteColor: ReaderHighlightColor = .amber

        for annotation in annotations {
            let strRange = resolveStringRange(for: annotation, in: text, utf16Length: utf16Length)
            let startCharOffset = text.distance(from: text.startIndex, to: strRange.lowerBound)
            let endCharOffset = text.distance(from: text.startIndex, to: strRange.upperBound)
            guard let attrLower = attributed.characters.index(
                      attributed.startIndex,
                      offsetBy: startCharOffset,
                      limitedBy: attributed.endIndex
                  ),
                  let attrUpper = attributed.characters.index(
                      attributed.startIndex,
                      offsetBy: endCharOffset,
                      limitedBy: attributed.endIndex
                  ),
                  attrLower < attrUpper else {
                continue
            }
            let attrRange = attrLower..<attrUpper
            var container = AttributeContainer()

            switch annotation.kind {
            case .highlight:
                container.swiftUI.backgroundColor = annotation.color.highlightBackgroundColor
                if annotation.hasNoteText {
                    noteCount += 1
                    lastNoteColor = annotation.color
                }
            case .underline:
                container.swiftUI.underlineStyle = Text.LineStyle(pattern: .solid, color: annotation.color.underlineColor)
                if annotation.hasNoteText {
                    noteCount += 1
                    lastNoteColor = annotation.color
                }
            case .note:
                container.swiftUI.backgroundColor = annotation.color.color.opacity(0.18)
                container.swiftUI.underlineStyle = Text.LineStyle(pattern: .dot, color: annotation.color.underlineColor)
                noteCount += 1
                lastNoteColor = annotation.color
            }

            attributed[attrRange].mergeAttributes(container, mergePolicy: .keepNew)
        }

        if includeNoteBadge && noteCount > 0 {
            var badge = AttributedString(noteCount > 1 ? " ✎\(noteCount)" : " ✎")
            var badgeContainer = AttributeContainer()
            badgeContainer.swiftUI.foregroundColor = lastNoteColor.color
            badgeContainer.swiftUI.font = Font.caption.weight(.semibold)
            badge.mergeAttributes(badgeContainer, mergePolicy: .keepNew)
            attributed.append(badge)
        }

        return attributed
    }

    nonisolated private static func resolveStringRange(
        for annotation: ReaderAnnotation,
        in text: String,
        utf16Length: Int
    ) -> Range<String.Index> {
        let fullRange = text.startIndex..<text.endIndex
        let trimmedExcerpt = annotation.excerpt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedExcerpt.isEmpty,
           trimmedExcerpt == text.trimmingCharacters(in: .whitespacesAndNewlines) {
            return fullRange
        }

        guard annotation.rangeLength > 0 else {
            if !trimmedExcerpt.isEmpty,
               trimmedExcerpt.count < text.count,
               let exact = text.range(of: trimmedExcerpt) {
                return exact
            }
            return fullRange
        }

        let clampedLoc = max(0, min(annotation.rangeLocation, utf16Length))
        let clampedLen = max(0, min(annotation.rangeLength, utf16Length - clampedLoc))
        if clampedLen > 0,
           let direct = Range(NSRange(location: clampedLoc, length: clampedLen), in: text) {
            if trimmedExcerpt.isEmpty || String(text[direct]).contains(trimmedExcerpt.prefix(min(16, trimmedExcerpt.count))) {
                return direct
            }
            if let relocated = text.range(of: trimmedExcerpt) {
                return relocated
            }
            return direct
        }

        if !trimmedExcerpt.isEmpty, let matched = text.range(of: trimmedExcerpt) {
            return matched
        }
        return fullRange
    }

    // MARK: Persistence Engine (Debounced Background Atomic Write)

    func flushPendingSave() {
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        let snapshot = DiskPayload(version: 1, annotations: annotations, bookmarks: bookmarks)
        let targetURL = storageURL
        Task.detached(priority: .utility) {
            Self.writePayloadAtomically(snapshot, to: targetURL)
        }
    }

    private func markDirtyAndScheduleSave() {
        revision &+= 1
        pendingSaveTask?.cancel()
        let delay = debounceNanoseconds
        let targetURL = storageURL
        pendingSaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled, let self else { return }
            let snapshot = DiskPayload(version: 1, annotations: self.annotations, bookmarks: self.bookmarks)
            await Task.detached(priority: .utility) {
                Self.writePayloadAtomically(snapshot, to: targetURL)
            }.value
        }
    }

    private func loadFromDisk() {
        guard FileManager.default.fileExists(atPath: storageURL.path),
              let data = try? Data(contentsOf: storageURL),
              !data.isEmpty else {
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let payload = try? decoder.decode(DiskPayload.self, from: data) {
            self.annotations = payload.annotations
            self.bookmarks = payload.bookmarks
        }
    }

    nonisolated private static func writePayloadAtomically(_ payload: DiskPayload, to url: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(payload) else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    private func groupAnnotationsByChapter(_ items: [ReaderAnnotation]) -> [(chapterTitle: String, items: [ReaderAnnotation])] {
        var order: [String] = []
        var titles: [String: String] = [:]
        var buckets: [String: [ReaderAnnotation]] = [:]
        for item in items {
            if buckets[item.chapterID] == nil {
                order.append(item.chapterID)
                titles[item.chapterID] = item.chapterTitle.isEmpty ? "Chương" : item.chapterTitle
            }
            buckets[item.chapterID, default: []].append(item)
        }
        return order.map { cid in
            let sorted = (buckets[cid] ?? []).sorted { lhs, rhs in
                lhs.paragraphIndex != rhs.paragraphIndex
                    ? lhs.paragraphIndex < rhs.paragraphIndex
                    : lhs.rangeLocation < rhs.rangeLocation
            }
            return (titles[cid] ?? "Chương", sorted)
        }
    }

    nonisolated private static func sanitizeExportFilename(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: forbidden)
            .joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: "- "))
        return cleaned.isEmpty ? "meine-reader" : String(cleaned.prefix(48))
    }

    nonisolated private static func formattedTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "dd/MM/yyyy HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - SwiftUI Sheet 1: Annotation Editor (Highlight / Underline / Note)

struct ReaderAnnotationEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existing: ReaderAnnotation?
    let workKey: String
    let workTitle: String
    let chapterID: String
    let chapterTitle: String
    let paragraphIndex: Int
    let rangeLocation: Int
    let rangeLength: Int
    let excerpt: String
    let store: ReaderAnnotationsStore
    var onSave: ((ReaderAnnotation) -> Void)?
    var onDelete: ((ReaderAnnotation) -> Void)?

    @State private var selectedKind: ReaderAnnotationKind
    @State private var selectedColor: ReaderHighlightColor
    @State private var noteText: String
    @FocusState private var noteFocused: Bool

    @MainActor
    init(
        existing: ReaderAnnotation? = nil,
        workKey: String,
        workTitle: String,
        chapterID: String,
        chapterTitle: String,
        paragraphIndex: Int,
        rangeLocation: Int = 0,
        rangeLength: Int = 0,
        excerpt: String,
        initialKind: ReaderAnnotationKind = .highlight,
        initialColor: ReaderHighlightColor = .amber,
        store: ReaderAnnotationsStore? = nil,
        onSave: ((ReaderAnnotation) -> Void)? = nil,
        onDelete: ((ReaderAnnotation) -> Void)? = nil
    ) {
        self.existing = existing
        self.workKey = existing?.workKey ?? workKey
        self.workTitle = existing?.workTitle ?? workTitle
        self.chapterID = existing?.chapterID ?? chapterID
        self.chapterTitle = existing?.chapterTitle ?? chapterTitle
        self.paragraphIndex = existing?.paragraphIndex ?? paragraphIndex
        self.rangeLocation = existing?.rangeLocation ?? rangeLocation
        self.rangeLength = existing?.rangeLength ?? rangeLength
        self.excerpt = existing?.excerpt ?? excerpt
        self.store = store ?? .shared
        self.onSave = onSave
        self.onDelete = onDelete
        _selectedKind = State(initialValue: existing?.kind ?? initialKind)
        _selectedColor = State(initialValue: existing?.color ?? initialColor)
        _noteText = State(initialValue: existing?.noteText ?? "")
    }

    private var previewAnnotation: ReaderAnnotation {
        ReaderAnnotation(
            id: existing?.id ?? "preview",
            workKey: workKey,
            workTitle: workTitle,
            chapterID: chapterID,
            chapterTitle: chapterTitle,
            paragraphIndex: paragraphIndex,
            rangeLocation: 0,
            rangeLength: 0,
            excerpt: excerpt,
            kind: selectedKind,
            color: selectedColor,
            noteText: noteText
        )
    }

    var body: some View {
        CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    excerptPreviewCard
                    kindPickerSection
                    colorPickerSection
                    noteEditorSection
                    if let existing {
                        deleteButton(for: existing)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
            }
            .navigationTitle(existing == nil ? "Đánh dấu & Ghi chú" : "Chỉnh sửa đánh dấu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { saveAndDismiss() }
                        .compatFontWeight(.semibold)
                }
            }
            .onAppear {
                if selectedKind == .note && existing == nil {
                    noteFocused = true
                }
            }
        }
        .compatPresentationDetents([.medium, .large])
        .compatPresentationDragIndicator(.visible)
    }

    private var excerptPreviewCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: selectedKind.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(selectedColor.color)
                Text(chapterTitle.isEmpty ? "Đoạn \(paragraphIndex + 1)" : "\(chapterTitle) · Đoạn \(paragraphIndex + 1)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
            }
            Text(ReaderAnnotationsStore.attributedParagraph(excerpt, annotations: [previewAnnotation]))
                .font(.subheadline)
                .lineSpacing(4)
                .lineLimit(5)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(selectedColor.color.opacity(0.42), lineWidth: 1)
        )
    }

    private var kindPickerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Kiểu đánh dấu")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            HStack(spacing: 10) {
                ForEach(ReaderAnnotationKind.allCases) { kind in
                    let isSelected = (kind == selectedKind)
                    Button {
                        HapticTap.selection()
                        selectedKind = kind
                        if kind == .note { noteFocused = true }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: kind.symbol)
                                .font(.subheadline.weight(.semibold))
                            Text(kind.title)
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .foregroundStyle(isSelected ? Color.contrastingInk(forHex: selectedColor.hex) : Color.primary)
                        .background(
                            isSelected ? AnyShapeStyle(selectedColor.color) : AnyShapeStyle(Material.ultraThinMaterial),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(isSelected ? Color.clear : Color.primary.opacity(0.10), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var colorPickerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Màu mực")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                Text(selectedColor.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 14) {
                ForEach(ReaderHighlightColor.allCases) { swatch in
                    let isSelected = (swatch == selectedColor)
                    Button {
                        HapticTap.selection()
                        selectedColor = swatch
                    } label: {
                        ZStack {
                            Circle()
                                .fill(swatch.color)
                                .frame(width: 36, height: 36)
                            if isSelected {
                                Circle()
                                    .strokeBorder(Color.primary, lineWidth: 2.5)
                                    .frame(width: 44, height: 44)
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color.contrastingInk(forHex: swatch.hex))
                            }
                        }
                        .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Màu \(swatch.title)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var noteEditorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(selectedKind == .note ? "Nội dung ghi chú" : "Ghi chú thêm (tùy chọn)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                if !noteText.isEmpty {
                    Text("\(noteText.count) ký tự")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            ZStack(alignment: .topLeading) {
                if noteText.isEmpty {
                    Text("Viết cảm nhận, phân tích nhân vật hoặc chi tiết cần nhớ…")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $noteText)
                    .font(.subheadline)
                    .focused($noteFocused)
                    .compatScrollContentBackground(.hidden)
                    .frame(minHeight: 112)
                    .padding(6)
            }
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(noteFocused ? selectedColor.color : Color.primary.opacity(0.10), lineWidth: 1)
            )
        }
    }

    private func deleteButton(for annotation: ReaderAnnotation) -> some View {
        Button(role: .destructive) {
            HapticTap.warning()
            store.deleteAnnotation(id: annotation.id)
            onDelete?(annotation)
            dismiss()
        } label: {
            Label("Xóa đánh dấu này", systemImage: "trash")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .padding(.top, 4)
    }

    private func saveAndDismiss() {
        HapticTap.success()
        let cleanedNote = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        if var edited = existing {
            edited.kind = selectedKind
            edited.color = selectedColor
            edited.noteText = cleanedNote
            edited.updatedAt = Date()
            store.updateAnnotation(edited)
            onSave?(edited)
        } else {
            let created = store.addAnnotation(
                workKey: workKey,
                workTitle: workTitle,
                chapterID: chapterID,
                chapterTitle: chapterTitle,
                paragraphIndex: paragraphIndex,
                rangeLocation: rangeLocation,
                rangeLength: rangeLength,
                excerpt: excerpt,
                kind: selectedKind,
                color: selectedColor,
                noteText: cleanedNote
            )
            onSave?(created)
        }
        dismiss()
    }
}

// MARK: - SwiftUI Sheet 2: Annotations Manager (Filter, Jump, Edit/Delete, ShareLink Export)

struct ReaderAnnotationsManagerSheet: View {
    @Environment(\.dismiss) private var dismiss

    enum FilterKind: String, CaseIterable, Identifiable {
        case all
        case highlight
        case underline
        case note

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "Tất cả"
            case .highlight: return "Tô sáng"
            case .underline: return "Gạch chân"
            case .note: return "Ghi chú"
            }
        }
    }

    let workKey: String
    let workTitle: String
    let store: ReaderAnnotationsStore
    let onJump: (ReaderAnnotation) -> Void
    var onEdit: ((ReaderAnnotation) -> Void)?

    @State private var selectedFilter: FilterKind = .all
    @State private var searchQuery = ""
    @State private var editingAnnotation: ReaderAnnotation?
    @State private var markdownExportURL: URL?
    @State private var plainTextExportURL: URL?
    @State private var jsonExportURL: URL?

    @MainActor
    init(
        workKey: String,
        workTitle: String,
        store: ReaderAnnotationsStore? = nil,
        onJump: @escaping (ReaderAnnotation) -> Void,
        onEdit: ((ReaderAnnotation) -> Void)? = nil
    ) {
        self.workKey = workKey
        self.workTitle = workTitle
        self.store = store ?? .shared
        self.onJump = onJump
        self.onEdit = onEdit
    }

    private var allWorkAnnotations: [ReaderAnnotation] {
        store.annotations(for: workKey)
    }

    private var filteredAnnotations: [ReaderAnnotation] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allWorkAnnotations.filter { item in
            let matchesKind: Bool = {
                switch selectedFilter {
                case .all: return true
                case .highlight: return item.kind == .highlight
                case .underline: return item.kind == .underline
                case .note: return item.kind == .note || item.hasNoteText
                }
            }()
            guard matchesKind else { return false }
            if query.isEmpty { return true }
            return item.excerpt.lowercased().contains(query)
                || item.noteText.lowercased().contains(query)
                || item.chapterTitle.lowercased().contains(query)
        }
    }

    private func count(for filter: FilterKind) -> Int {
        switch filter {
        case .all: return allWorkAnnotations.count
        case .highlight: return allWorkAnnotations.filter { $0.kind == .highlight }.count
        case .underline: return allWorkAnnotations.filter { $0.kind == .underline }.count
        case .note: return allWorkAnnotations.filter { $0.kind == .note || $0.hasNoteText }.count
        }
    }

    var body: some View {
        CompatNavigationStack {
            VStack(spacing: 0) {
                filterBar
                Divider()
                if filteredAnnotations.isEmpty {
                    CompatContentUnavailableView(
                        allWorkAnnotations.isEmpty ? "Chưa có đánh dấu nào" : "Không tìm thấy kết quả",
                        systemImage: allWorkAnnotations.isEmpty ? "highlighter" : "magnifyingglass",
                        description: Text(
                            allWorkAnnotations.isEmpty
                                ? "Nhấn giữ đoạn văn khi đọc để tô sáng, gạch chân hoặc thêm ghi chú."
                                : "Thử đổi bộ lọc hoặc từ khóa tìm kiếm."
                        )
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(filteredAnnotations) { annotation in
                            annotationRow(annotation)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    HapticTap.light()
                                    onJump(annotation)
                                    dismiss()
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        HapticTap.warning()
                                        store.deleteAnnotation(id: annotation.id)
                                    } label: {
                                        Label("Xóa", systemImage: "trash")
                                    }
                                    Button {
                                        openEditor(for: annotation)
                                    } label: {
                                        Label("Sửa", systemImage: "pencil")
                                    }
                                    .tint(.indigo)
                                }
                                .contextMenu {
                                    Button {
                                        onJump(annotation)
                                        dismiss()
                                    } label: {
                                        Label("Đi tới đoạn này", systemImage: "arrow.right.circle")
                                    }
                                    Button {
                                        openEditor(for: annotation)
                                    } label: {
                                        Label("Chỉnh sửa", systemImage: "pencil")
                                    }
                                    Button {
                                        let text = annotation.hasNoteText
                                            ? "\"\(annotation.excerpt)\"\n\nGhi chú: \(annotation.noteText)"
                                            : annotation.excerpt
                                        UIPasteboard.general.string = text
                                        HapticTap.success()
                                    } label: {
                                        Label("Sao chép trích dẫn", systemImage: "doc.on.doc")
                                    }
                                    Divider()
                                    Button(role: .destructive) {
                                        store.deleteAnnotation(id: annotation.id)
                                    } label: {
                                        Label("Xóa", systemImage: "trash")
                                    }
                                }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Tô sáng & Ghi chú")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchQuery, prompt: "Tìm trích dẫn hoặc ghi chú")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    exportMenu
                }
            }
            .task(id: store.revision) {
                refreshExportFiles()
            }
            .sheet(item: $editingAnnotation) { annotation in
                ReaderAnnotationEditorSheet(
                    existing: annotation,
                    workKey: annotation.workKey,
                    workTitle: annotation.workTitle,
                    chapterID: annotation.chapterID,
                    chapterTitle: annotation.chapterTitle,
                    paragraphIndex: annotation.paragraphIndex,
                    rangeLocation: annotation.rangeLocation,
                    rangeLength: annotation.rangeLength,
                    excerpt: annotation.excerpt,
                    store: store
                )
            }
        }
        .compatPresentationDetents([.medium, .large])
        .compatPresentationDragIndicator(.visible)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FilterKind.allCases) { filter in
                    let isSelected = (filter == selectedFilter)
                    let itemCount = count(for: filter)
                    Button {
                        HapticTap.selection()
                        selectedFilter = filter
                    } label: {
                        HStack(spacing: 5) {
                            Text(filter.title)
                                .font(.caption.weight(.semibold))
                            Text("\(itemCount)")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    isSelected ? Color.white.opacity(0.24) : Color.primary.opacity(0.08),
                                    in: Capsule()
                                )
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .background(
                            isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Material.ultraThinMaterial),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func annotationRow(_ annotation: ReaderAnnotation) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(annotation.color.color)
                .frame(width: 4)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: annotation.kind.symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(annotation.color.color)
                    Text(annotation.chapterTitle.isEmpty ? "Chương" : annotation.chapterTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text("Đoạn \(annotation.paragraphIndex + 1)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Text(ReaderAnnotationsStore.attributedParagraph(
                    annotation.excerpt,
                    annotations: [annotation],
                    includeNoteBadge: false
                ))
                    .font(.subheadline)
                    .lineSpacing(3)
                    .lineLimit(4)

                if annotation.hasNoteText {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "text.bubble.fill")
                            .font(.caption2)
                            .foregroundStyle(annotation.color.color)
                            .padding(.top, 2)
                        Text(annotation.noteText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(4)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(annotation.color.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                Text(annotation.updatedAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }

    private var exportMenu: some View {
        Menu {
            if let mdURL = markdownExportURL {
                CompatShareLink(
                    item: mdURL,
                    subject: Text("\(workTitle) — Ghi chú Markdown"),
                    message: Text("Xuất từ Meine")
                ) {
                    Label(ReaderAnnotationExportFormat.markdown.title, systemImage: ReaderAnnotationExportFormat.markdown.symbol)
                }
            } else {
                CompatShareLink(
                    item: store.exportMarkdown(for: workKey, title: workTitle),
                    subject: Text("\(workTitle) — Ghi chú Markdown")
                ) {
                    Label(ReaderAnnotationExportFormat.markdown.title, systemImage: ReaderAnnotationExportFormat.markdown.symbol)
                }
            }

            if let txtURL = plainTextExportURL {
                CompatShareLink(
                    item: txtURL,
                    subject: Text("\(workTitle) — Ghi chú TXT")
                ) {
                    Label(ReaderAnnotationExportFormat.plainText.title, systemImage: ReaderAnnotationExportFormat.plainText.symbol)
                }
            } else {
                CompatShareLink(
                    item: store.exportPlainText(for: workKey, title: workTitle),
                    subject: Text("\(workTitle) — Ghi chú TXT")
                ) {
                    Label(ReaderAnnotationExportFormat.plainText.title, systemImage: ReaderAnnotationExportFormat.plainText.symbol)
                }
            }

            if let jsonURL = jsonExportURL {
                CompatShareLink(
                    item: jsonURL,
                    subject: Text("\(workTitle) — Ghi chú JSON")
                ) {
                    Label(ReaderAnnotationExportFormat.json.title, systemImage: ReaderAnnotationExportFormat.json.symbol)
                }
            }
        } label: {
            Label("Xuất", systemImage: "square.and.arrow.up")
        }
        .disabled(allWorkAnnotations.isEmpty && store.bookmarks(for: workKey).isEmpty)
    }

    private func openEditor(for annotation: ReaderAnnotation) {
        if let onEdit {
            onEdit(annotation)
        } else {
            editingAnnotation = annotation
        }
    }

    private func refreshExportFiles() {
        guard !allWorkAnnotations.isEmpty || !store.bookmarks(for: workKey).isEmpty else {
            markdownExportURL = nil
            plainTextExportURL = nil
            jsonExportURL = nil
            return
        }
        markdownExportURL = try? store.writeExportFile(for: workKey, title: workTitle, format: .markdown)
        plainTextExportURL = try? store.writeExportFile(for: workKey, title: workTitle, format: .plainText)
        jsonExportURL = try? store.writeExportFile(for: workKey, title: workTitle, format: .json)
    }
}

// MARK: - SwiftUI Sheet 3: Detailed Bookmarks Manager

struct ReaderBookmarksManagerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let workKey: String
    let workTitle: String
    var currentChapterID: String?
    var currentChapterTitle: String?
    var currentPageIndex: Int
    var currentParagraphIndex: Int
    var currentPreviewText: String
    let store: ReaderAnnotationsStore
    let onJump: (ReaderBookmark) -> Void

    @State private var renamingBookmark: ReaderBookmark?
    @State private var renameDraft = ""

    @MainActor
    init(
        workKey: String,
        workTitle: String,
        currentChapterID: String? = nil,
        currentChapterTitle: String? = nil,
        currentPageIndex: Int = 0,
        currentParagraphIndex: Int = 0,
        currentPreviewText: String = "",
        store: ReaderAnnotationsStore? = nil,
        onJump: @escaping (ReaderBookmark) -> Void
    ) {
        self.workKey = workKey
        self.workTitle = workTitle
        self.currentChapterID = currentChapterID
        self.currentChapterTitle = currentChapterTitle
        self.currentPageIndex = currentPageIndex
        self.currentParagraphIndex = currentParagraphIndex
        self.currentPreviewText = currentPreviewText
        self.store = store ?? .shared
        self.onJump = onJump
    }

    private var savedBookmarks: [ReaderBookmark] {
        store.bookmarks(for: workKey)
    }

    private var isCurrentPositionBookmarked: Bool {
        guard let cid = currentChapterID else { return false }
        return store.isPageBookmarked(
            workKey: workKey,
            chapterID: cid,
            pageIndex: currentPageIndex,
            paragraphIndex: currentParagraphIndex
        )
    }

    var body: some View {
        CompatNavigationStack {
            Group {
                if savedBookmarks.isEmpty {
                    CompatContentUnavailableView(
                        "Chưa có dấu trang",
                        systemImage: "bookmark",
                        description: Text("Lưu lại trang hoặc đoạn đang đọc để quay lại nhanh bất cứ lúc nào.")
                    )
                } else {
                    List {
                        ForEach(savedBookmarks) { bookmark in
                            bookmarkRow(bookmark)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    HapticTap.light()
                                    onJump(bookmark)
                                    dismiss()
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        HapticTap.warning()
                                        store.deleteBookmark(id: bookmark.id)
                                    } label: {
                                        Label("Xóa", systemImage: "trash")
                                    }
                                    Button {
                                        renameDraft = bookmark.label
                                        renamingBookmark = bookmark
                                    } label: {
                                        Label("Đổi tên", systemImage: "pencil")
                                    }
                                    .tint(.indigo)
                                }
                                .contextMenu {
                                    Button {
                                        onJump(bookmark)
                                        dismiss()
                                    } label: {
                                        Label("Nhảy tới dấu trang", systemImage: "arrow.right.circle")
                                    }
                                    Button {
                                        renameDraft = bookmark.label
                                        renamingBookmark = bookmark
                                    } label: {
                                        Label("Đổi tên nhãn", systemImage: "pencil")
                                    }
                                    Divider()
                                    Button(role: .destructive) {
                                        store.deleteBookmark(id: bookmark.id)
                                    } label: {
                                        Label("Xóa dấu trang", systemImage: "trash")
                                    }
                                }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Dấu trang")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                if let cid = currentChapterID {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            let added = store.togglePageBookmark(
                                workKey: workKey,
                                workTitle: workTitle,
                                chapterID: cid,
                                chapterTitle: currentChapterTitle ?? "Chương hiện tại",
                                pageIndex: currentPageIndex,
                                paragraphIndex: currentParagraphIndex,
                                previewText: currentPreviewText
                            )
                            if added { HapticTap.success() } else { HapticTap.light() }
                        } label: {
                            Label(
                                isCurrentPositionBookmarked ? "Bỏ dấu trang" : "Đánh dấu vị trí này",
                                systemImage: isCurrentPositionBookmarked ? "bookmark.fill" : "bookmark.badge.plus"
                            )
                        }
                    }
                }
            }
            .alert(
                "Đổi tên dấu trang",
                isPresented: Binding(
                    get: { renamingBookmark != nil },
                    set: { if !$0 { renamingBookmark = nil } }
                )
            ) {
                TextField("Nhãn dấu trang (vd: Cao trào trận chiến)", text: $renameDraft)
                Button("Hủy", role: .cancel) {
                    renamingBookmark = nil
                }
                Button("Lưu") {
                    if let target = renamingBookmark {
                        store.updateBookmarkLabel(id: target.id, label: renameDraft)
                        HapticTap.success()
                    }
                    renamingBookmark = nil
                }
            } message: {
                Text("Đặt tên ngắn gọn để dễ tìm lại đoạn này sau.")
            }
        }
        .compatPresentationDetents([.medium, .large])
        .compatPresentationDragIndicator(.visible)
    }

    private func bookmarkRow(_ bookmark: ReaderBookmark) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "bookmark.fill")
                .font(.subheadline)
                .foregroundStyle(Color.accentColor)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(bookmark.resolvedLabel)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text(bookmark.createdAt, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Text("\(bookmark.chapterTitle.isEmpty ? "Chương" : bookmark.chapterTitle) · Trang \(bookmark.pageIndex + 1) · Đoạn \(bookmark.paragraphIndex + 1)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if !bookmark.previewText.isEmpty {
                    Text(bookmark.previewText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
