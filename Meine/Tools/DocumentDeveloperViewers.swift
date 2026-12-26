import Foundation
import SQLite3
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

private struct ViewerSharePayload: Identifiable {
    let id = UUID()
    let items: [Any]
}

// MARK: - 1. Offline JSON Viewer & Interactive Tree (Trình xem JSON)

struct JSONObjectMember {
    let key: String
    let node: JSONTreeNode
}

enum JSONNodeKind {
    case object([JSONObjectMember])
    case array([JSONTreeNode])
    case string(String)
    case number(String)
    case bool(Bool)
    case null
}

final class JSONTreeNode: Identifiable {
    let id: String // Deterministic JSONPath, e.g. "$", "$.users[0].name"
    let keyLabel: String?
    let path: String
    let depth: Int
    let kind: JSONNodeKind

    init(keyLabel: String?, path: String, depth: Int, kind: JSONNodeKind) {
        self.id = path
        self.keyLabel = keyLabel
        self.path = path
        self.depth = depth
        self.kind = kind
    }

    var isContainer: Bool {
        switch kind {
        case .object, .array: return true
        default: return false
        }
    }

    var childCount: Int {
        switch kind {
        case .object(let pairs): return pairs.count
        case .array(let items): return items.count
        default: return 0
        }
    }

    var children: [JSONTreeNode] {
        switch kind {
        case .object(let pairs): return pairs.map { $0.node }
        case .array(let items): return items
        default: return []
        }
    }

    var badgeText: String {
        switch kind {
        case .object(let pairs): return "{\(pairs.count)}"
        case .array(let items): return "[\(items.count)]"
        case .string: return "String"
        case .number: return "Number"
        case .bool: return "Bool"
        case .null: return "null"
        }
    }

    var plainCopyValue: String {
        switch kind {
        case .string(let s): return s
        case .number(let n): return n
        case .bool(let b): return b ? "true" : "false"
        case .null: return "null"
        case .object, .array:
            return toPrettyJSONString()
        }
    }

    func toFoundation() -> Any {
        switch kind {
        case .object(let pairs):
            var dict: [String: Any] = [:]
            for pair in pairs {
                dict[pair.key] = pair.node.toFoundation()
            }
            return dict
        case .array(let items):
            return items.map { $0.toFoundation() }
        case .string(let s): return s
        case .number(let n):
            if let i = Int64(n) { return NSNumber(value: i) }
            if let d = Double(n) { return NSNumber(value: d) }
            return n
        case .bool(let b): return b
        case .null: return NSNull()
        }
    }

    func toPrettyJSONString() -> String {
        let obj = toFoundation()
        guard JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let str = String(data: data, encoding: .utf8) else {
            return plainCopyValue
        }
        return str
    }

    func matches(queryLower: String) -> Bool {
        if let key = keyLabel, key.lowercased().contains(queryLower) { return true }
        if path.lowercased().contains(queryLower) { return true }
        switch kind {
        case .string(let s): return s.lowercased().contains(queryLower)
        case .number(let n): return n.lowercased().contains(queryLower)
        case .bool(let b): return (b ? "true" : "false").contains(queryLower)
        case .null: return "null".contains(queryLower)
        case .object, .array: return false
        }
    }

    func subtreeMatches(queryLower: String) -> Bool {
        if matches(queryLower: queryLower) { return true }
        return children.contains { $0.subtreeMatches(queryLower: queryLower) }
    }
}

struct JSONParseOutcome {
    let root: JSONTreeNode?
    let prettyText: String?
    let minifiedText: String?
    let errorDescription: String?
    let totalNodes: Int
}

enum JSONViewerEngine {
    static let sampleJSON = """
    {
      "app": "Meine",
      "offline": true,
      "version": 2.4,
      "features": [
        {
          "id": 1,
          "name": "Cắt chủ thể AI",
          "engine": "Vision",
          "tags": ["image", "png", "offline"]
        },
        {
          "id": 2,
          "name": "Trình xem SQLite",
          "engine": "SQLite3",
          "readOnly": true,
          "notes": null
        }
      ],
      "stats": {
        "privacyScore": 100,
        "networkCalls": 0
      }
    }
    """

    static func parse(_ rawText: String, sortKeys: Bool = true) -> JSONParseOutcome {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return JSONParseOutcome(root: nil, prettyText: nil, minifiedText: nil, errorDescription: nil, totalNodes: 0)
        }
        guard let data = trimmed.data(using: .utf8) else {
            return JSONParseOutcome(root: nil, prettyText: nil, minifiedText: nil, errorDescription: "Mã hóa UTF-8 không hợp lệ.", totalNodes: 0)
        }

        do {
            let foundation = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            var count = 0
            let root = buildNode(
                from: foundation,
                keyLabel: nil,
                path: "$",
                depth: 0,
                sortKeys: sortKeys,
                counter: &count
            )

            let pretty: String
            let minified: String
            if JSONSerialization.isValidJSONObject(foundation) {
                var prettyOpts: JSONSerialization.WritingOptions = [.prettyPrinted, .withoutEscapingSlashes]
                var minOpts: JSONSerialization.WritingOptions = [.withoutEscapingSlashes]
                if sortKeys {
                    prettyOpts.insert(.sortedKeys)
                    minOpts.insert(.sortedKeys)
                }
                let pData = try JSONSerialization.data(withJSONObject: foundation, options: prettyOpts)
                let mData = try JSONSerialization.data(withJSONObject: foundation, options: minOpts)
                pretty = String(data: pData, encoding: .utf8) ?? trimmed
                minified = String(data: mData, encoding: .utf8) ?? trimmed
            } else {
                pretty = trimmed
                minified = trimmed
            }

            return JSONParseOutcome(
                root: root,
                prettyText: pretty,
                minifiedText: minified,
                errorDescription: nil,
                totalNodes: count
            )
        } catch let err as NSError {
            let detail = detailedJSONError(err, source: trimmed)
            return JSONParseOutcome(root: nil, prettyText: nil, minifiedText: nil, errorDescription: detail, totalNodes: 0)
        }
    }

    private static func buildNode(
        from raw: Any,
        keyLabel: String?,
        path: String,
        depth: Int,
        sortKeys: Bool,
        counter: inout Int
    ) -> JSONTreeNode {
        counter += 1
        if raw is NSNull {
            return JSONTreeNode(keyLabel: keyLabel, path: path, depth: depth, kind: .null)
        }
        if let dict = raw as? [String: Any] {
            let keys = sortKeys ? dict.keys.sorted() : Array(dict.keys)
            var pairs: [JSONObjectMember] = []
            pairs.reserveCapacity(keys.count)
            for k in keys {
                let childPath = formatKeyPath(parent: path, key: k)
                if let val = dict[k] {
                    let child = buildNode(from: val, keyLabel: k, path: childPath, depth: depth + 1, sortKeys: sortKeys, counter: &counter)
                    pairs.append(JSONObjectMember(key: k, node: child))
                }
            }
            return JSONTreeNode(keyLabel: keyLabel, path: path, depth: depth, kind: .object(pairs))
        }
        if let arr = raw as? [Any] {
            var children: [JSONTreeNode] = []
            children.reserveCapacity(arr.count)
            for (idx, item) in arr.enumerated() {
                let childPath = "\(path)[\(idx)]"
                let child = buildNode(from: item, keyLabel: "[\(idx)]", path: childPath, depth: depth + 1, sortKeys: sortKeys, counter: &counter)
                children.append(child)
            }
            return JSONTreeNode(keyLabel: keyLabel, path: path, depth: depth, kind: .array(children))
        }
        if let str = raw as? String {
            return JSONTreeNode(keyLabel: keyLabel, path: path, depth: depth, kind: .string(str))
        }
        if let num = raw as? NSNumber {
            // Distinguish CFBoolean accurately from numeric NSNumber
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return JSONTreeNode(keyLabel: keyLabel, path: path, depth: depth, kind: .bool(num.boolValue))
            }
            return JSONTreeNode(keyLabel: keyLabel, path: path, depth: depth, kind: .number(num.stringValue))
        }
        return JSONTreeNode(keyLabel: keyLabel, path: path, depth: depth, kind: .string("\(raw)"))
    }

    private static func formatKeyPath(parent: String, key: String) -> String {
        let simpleAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        if !key.isEmpty && key.unicodeScalars.allSatisfy({ simpleAllowed.contains($0) }) {
            return "\(parent).\(key)"
        }
        let escaped = key.replacingOccurrences(of: "\"", with: "\\\"")
        return "\(parent)[\"\(escaped)\"]"
    }

    private static func detailedJSONError(_ error: NSError, source: String) -> String {
        let debugDesc = (error.userInfo[NSDebugDescriptionErrorKey] as? String) ?? error.localizedDescription
        // Foundation often includes "around line X, column Y" or "around character N"
        if let range = debugDesc.range(of: #"around character (\d+)"#, options: .regularExpression),
           let numRange = debugDesc[range].range(of: #"\d+"#, options: .regularExpression),
           let charOffset = Int(debugDesc[numRange]) {
            let prefix = source.prefix(max(0, min(charOffset, source.count)))
            let lines = prefix.split(separator: "\n", omittingEmptySubsequences: false)
            let lineNum = max(1, lines.count)
            let colNum = (lines.last?.count ?? 0) + 1
            return "Lỗi cú pháp JSON tại dòng \(lineNum), cột \(colNum): \(debugDesc)"
        }
        return "Lỗi cú pháp JSON: \(debugDesc)"
    }

    static func collectAllContainerPaths(from node: JSONTreeNode) -> Set<String> {
        var set: Set<String> = []
        func walk(_ n: JSONTreeNode) {
            if n.isContainer {
                set.insert(n.path)
                for child in n.children { walk(child) }
            }
        }
        walk(node)
        return set
    }

    static func flattenVisibleRows(
        root: JSONTreeNode,
        expandedPaths: Set<String>,
        searchQuery: String
    ) -> [JSONTreeNode] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var out: [JSONTreeNode] = []

        func walk(_ node: JSONTreeNode) {
            if !q.isEmpty && !node.subtreeMatches(queryLower: q) {
                return
            }
            out.append(node)
            if node.isContainer && (!q.isEmpty || expandedPaths.contains(node.path)) {
                for child in node.children {
                    walk(child)
                }
            }
        }
        walk(root)
        return out
    }
}

struct JSONViewerToolView: View {
    enum ViewMode: String, CaseIterable, Identifiable {
        case tree = "Cây tương tác"
        case code = "Mã nguồn"
        var id: String { rawValue }
    }

    @Environment(\.optionalAppModel) private var app
    @State private var rawText: String = JSONViewerEngine.sampleJSON
    @State private var fileName: String = "sample.json"
    @State private var viewMode: ViewMode = .tree
    @State private var searchQuery: String = ""
    @State private var sortKeys: Bool = true
    @State private var expandedPaths: Set<String> = ["$", "$.features", "$.features[0]", "$.stats"]
    @State private var parseOutcome: JSONParseOutcome = JSONViewerEngine.parse(JSONViewerEngine.sampleJSON, sortKeys: true)
    @State private var showFileImporter = false
    @State private var statusBanner: String?
    @State private var sharePayload: ViewerSharePayload?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#177A94") }

    var body: some View {
        VStack(spacing: 0) {
            topControlsBar
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)

            if let err = parseOutcome.errorDescription {
                ToolboxStatusBanner(text: err, isError: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            } else if let statusBanner {
                ToolboxStatusBanner(text: statusBanner, isError: false)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            if viewMode == .tree {
                treeViewBody
            } else {
                codeViewBody
            }
        }
        .background(Color.clear)
        .navigationTitle("Trình xem JSON")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Mở tệp .json", systemImage: "folder")
                    }
                    Button {
                        if let clip = UIPasteboard.general.string, !clip.isEmpty {
                            rawText = clip
                            fileName = "clipboard.json"
                            reparse(resetExpansion: true)
                            flashStatus("Đã dán JSON từ bộ nhớ tạm.")
                        }
                    } label: {
                        Label("Dán từ Clipboard", systemImage: "doc.on.clipboard")
                    }
                    Button {
                        rawText = JSONViewerEngine.sampleJSON
                        fileName = "sample.json"
                        reparse(resetExpansion: true)
                    } label: {
                        Label("Nạp JSON mẫu", systemImage: "sparkles")
                    }
                    Divider()
                    Button {
                        if let pretty = parseOutcome.prettyText {
                            rawText = pretty
                            flashStatus("Đã định dạng đẹp (Prettify).")
                        }
                    } label: {
                        Label("Prettify (Định dạng đẹp)", systemImage: "text.alignleft")
                    }
                    .disabled(parseOutcome.prettyText == nil)

                    Button {
                        if let mini = parseOutcome.minifiedText {
                            rawText = mini
                            flashStatus("Đã thu gọn JSON (Minify).")
                        }
                    } label: {
                        Label("Minify (Thu gọn 1 dòng)", systemImage: "arrow.down.right.and.arrow.up.left")
                    }
                    .disabled(parseOutcome.minifiedText == nil)

                    Toggle(isOn: $sortKeys) {
                        Label("Sắp xếp khóa A-Z", systemImage: "arrow.up.arrow.down")
                    }

                    Divider()
                    Button {
                        exportJSON(pretty: true)
                    } label: {
                        Label("Xuất tệp .json (Pretty)", systemImage: "square.and.arrow.up")
                    }
                    .disabled(parseOutcome.prettyText == nil)

                    Button {
                        exportJSON(pretty: false)
                    } label: {
                        Label("Xuất tệp .json (Minified)", systemImage: "square.and.arrow.up")
                    }
                    .disabled(parseOutcome.minifiedText == nil)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .compatOnChange(of: rawText) { _, _ in
            reparse(resetExpansion: false)
        }
        .compatOnChange(of: sortKeys) { _, _ in
            reparse(resetExpansion: false)
        }
        .sheet(isPresented: $showFileImporter) {
            DocumentPicker(contentTypes: [.json, .plainText, .data]) { url in
                if let data = ToolboxMediaUtilities.loadPickedData(from: url),
                   let str = String(data: data, encoding: .utf8) {
                    fileName = url.lastPathComponent
                    rawText = str
                    reparse(resetExpansion: true)
                    flashStatus("Đã mở \(url.lastPathComponent) (\(ToolboxMediaUtilities.formatBytes(Int64(data.count)))).")
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
    }

    private var topControlsBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Picker("Chế độ xem", selection: $viewMode) {
                    ForEach(ViewMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)

                Button {
                    showFileImporter = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 40, height: 34)
                        .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Tìm kiếm khóa, giá trị hoặc JSONPath…", text: $searchQuery)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 8) {
                if parseOutcome.errorDescription == nil, parseOutcome.root != nil {
                    Label("Hợp lệ · \(parseOutcome.totalNodes) nút", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                } else if parseOutcome.errorDescription != nil {
                    Label("JSON lỗi cú pháp", systemImage: "xmark.octagon.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                Spacer()
                if viewMode == .tree, let root = parseOutcome.root {
                    Button("Mở hết") {
                        expandedPaths = JSONViewerEngine.collectAllContainerPaths(from: root)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)

                    Text("·").foregroundStyle(.secondary)

                    Button("Thu gọn") {
                        expandedPaths = ["$"]
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                }
            }
        }
    }

    private var treeViewBody: some View {
        Group {
            if let root = parseOutcome.root {
                let rows = JSONViewerEngine.flattenVisibleRows(
                    root: root,
                    expandedPaths: expandedPaths,
                    searchQuery: searchQuery
                )
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(rows) { node in
                            jsonNodeRow(node)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            } else {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "curlybraces")
                        .font(.system(size: 42, weight: .light))
                        .foregroundStyle(accent)
                    Text("Chuyển sang tab Mã nguồn để nhập/sửa JSON hoặc mở tệp .json")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(24)
            }
        }
    }

    private func jsonNodeRow(_ node: JSONTreeNode) -> some View {
        let isExpanded = !searchQuery.isEmpty || expandedPaths.contains(node.path)
        let indent = CGFloat(min(node.depth, 10)) * 16.0
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isHit = !q.isEmpty && node.matches(queryLower: q)

        return HStack(alignment: .top, spacing: 6) {
            if node.isContainer {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 14, height: 18)
            } else {
                Circle()
                    .fill(colorForNode(node).opacity(0.75))
                    .frame(width: 6, height: 6)
                    .padding(.top, 6)
                    .frame(width: 14)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let key = node.keyLabel {
                    Text(key)
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                        .foregroundStyle(accent)
                    Text(":")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else {
                    Text("root")
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                nodeValueView(node)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 8 + indent)
        .padding(.trailing, 10)
        .padding(.vertical, 7)
        .background(
            isHit ? Color.yellow.opacity(0.20) : Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if node.isContainer {
                HapticTap.light()
                if expandedPaths.contains(node.path) {
                    expandedPaths.remove(node.path)
                } else {
                    expandedPaths.insert(node.path)
                }
            } else {
                UIPasteboard.general.string = node.plainCopyValue
                HapticTap.success()
                flashStatus("Đã sao chép giá trị tại \(node.path)")
            }
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = node.plainCopyValue
                HapticTap.success()
                flashStatus("Đã sao chép giá trị.")
            } label: {
                Label("Sao chép giá trị", systemImage: "doc.on.doc")
            }

            Button {
                UIPasteboard.general.string = node.path
                HapticTap.success()
                flashStatus("Đã sao chép JSONPath: \(node.path)")
            } label: {
                Label("Sao chép JSONPath (\(node.path))", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
            }

            if node.isContainer {
                Button {
                    UIPasteboard.general.string = node.toPrettyJSONString()
                    HapticTap.success()
                    flashStatus("Đã sao chép nhánh JSON.")
                } label: {
                    Label("Sao chép nhánh JSON đẹp", systemImage: "curlybraces")
                }
            }
        }
    }

    @ViewBuilder
    private func nodeValueView(_ node: JSONTreeNode) -> some View {
        switch node.kind {
        case .object(let pairs):
            Text("Object {\(pairs.count)}")
                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.blue.opacity(0.14), in: Capsule())
                .foregroundStyle(.blue)
        case .array(let items):
            Text("Array [\(items.count)]")
                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.teal.opacity(0.14), in: Capsule())
                .foregroundStyle(.teal)
        case .string(let s):
            Text("\"\(s)\"")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.green)
                .lineLimit(3)
        case .number(let n):
            Text(n)
                .font(.system(.caption, design: .monospaced).weight(.medium))
                .foregroundStyle(.orange)
        case .bool(let b):
            Text(b ? "true" : "false")
                .font(.system(.caption, design: .monospaced).weight(.bold))
                .foregroundStyle(.purple)
        case .null:
            Text("null")
                .font(.system(.caption, design: .monospaced).italic())
                .foregroundStyle(.red)
        }
    }

    private func colorForNode(_ node: JSONTreeNode) -> Color {
        switch node.kind {
        case .object: return .blue
        case .array: return .teal
        case .string: return .green
        case .number: return .orange
        case .bool: return .purple
        case .null: return .red
        }
    }

    private var codeViewBody: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    if let pretty = parseOutcome.prettyText {
                        rawText = pretty
                        HapticTap.selection()
                        flashStatus("Đã Prettify JSON.")
                    }
                } label: {
                    Label("Prettify", systemImage: "text.alignleft")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(accent.opacity(0.15), in: Capsule())
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
                .disabled(parseOutcome.prettyText == nil)

                Button {
                    if let mini = parseOutcome.minifiedText {
                        rawText = mini
                        HapticTap.selection()
                        flashStatus("Đã Minify JSON.")
                    }
                } label: {
                    Label("Minify", systemImage: "arrow.down.right.and.arrow.up.left")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(parseOutcome.minifiedText == nil)

                Spacer()

                if !searchQuery.isEmpty {
                    let hits = countOccurrences(of: searchQuery, in: rawText)
                    Text("\(hits) khớp")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(accent)
                }

                Button {
                    UIPasteboard.general.string = rawText
                    HapticTap.success()
                    flashStatus("Đã sao chép toàn bộ JSON.")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.subheadline)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)

            TextEditor(text: $rawText)
                .font(.system(.footnote, design: .monospaced))
                .compatScrollContentBackground(.hidden)
                .padding(10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
    }

    private func reparse(resetExpansion: Bool) {
        let outcome = JSONViewerEngine.parse(rawText, sortKeys: sortKeys)
        parseOutcome = outcome
        if resetExpansion, let root = outcome.root {
            var initial: Set<String> = ["$"]
            for child in root.children.prefix(8) where child.isContainer {
                initial.insert(child.path)
            }
            expandedPaths = initial
        }
    }

    private func exportJSON(pretty: Bool) {
        guard let text = pretty ? parseOutcome.prettyText : parseOutcome.minifiedText,
              let data = text.data(using: .utf8) else { return }
        let stem = (fileName as NSString).deletingPathExtension
        let outName = "\(stem.isEmpty ? "data" : stem)_\(pretty ? "pretty" : "min").json"
        if let url = try? ToolboxMediaUtilities.writeTempExportFile(data: data, filename: outName) {
            sharePayload = ViewerSharePayload(items: [url])
        }
    }

    private func countOccurrences(of needle: String, in haystack: String) -> Int {
        let n = needle.lowercased()
        guard !n.isEmpty else { return 0 }
        let h = haystack.lowercased()
        var count = 0
        var searchStart = h.startIndex
        while let found = h.range(of: n, range: searchStart..<h.endIndex) {
            count += 1
            searchStart = found.upperBound
        }
        return count
    }

    private func flashStatus(_ text: String) {
        statusBanner = text
    }
}

// MARK: - 2. Offline Markdown + KaTeX LaTeX Viewer (Trình xem Markdown + KaTeX)

enum OfflineMarkdownKaTeXHTMLBuilder {
    static let sampleMarkdown = """
    # Ghi chú Markdown & Toán học KaTeX (100% Offline)

    Trình xem hỗ trợ đầy đủ **GitHub-Flavored Markdown** và công thức toán **LaTeX** chạy hoàn toàn *không cần Internet*.

    ## 1. Công thức Toán học nổi bật

    Phương trình bậc hai có nghiệm: $x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}$ và đồng nhất thức Euler $e^{i\\pi} + 1 = 0$.

    Tích phân Gauss & chuỗi Fourier:

    $$
    \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}, \\qquad \\sum_{n=1}^{\\infty} \\frac{1}{n^2} = \\frac{\\pi^2}{6}
    $$

    Ma trận biến đổi xoay trong $\\mathbb{R}^2$:

    \\[
    R(\\theta) = \\begin{pmatrix} \\cos\\theta & -\\sin\\theta \\\\ \\sin\\theta & \\cos\\theta \\end{pmatrix}, \\quad \\det(R) = 1
    \\]

    Hàm từng nhánh:

    $$
    f(x) = \\begin{cases} x^2 + 1 & x \\ge 0 \\\\ -x & x < 0 \\end{cases}
    $$

    ## 2. Bảng & Danh sách công việc

    | Tính năng | Trạng thái | Ghi chú |
    | :--- | :---: | ---: |
    | GFM Tables | ✅ | Căn trái / giữa / phải |
    | LaTeX Offline | ✅ | `\\frac`, `\\sqrt`, `\\sum`, `\\int`, ma trận |
    | Chế độ Tối | ✅ | Đồng bộ giao diện Meine |

    - [x] Mở tệp `.md` / `.markdown` trực tiếp từ Tệp
    - [x] Chuyển đổi nhanh **Xem trước / Chia đôi / Mã nguồn**
    - [ ] Xuất tệp HTML độc lập để chia sẻ

    > **Mẹo:** Bạn có thể dùng `$a_n + b^2$` cho công thức cùng dòng hoặc `$$...$$` cho công thức khối.

    ```swift
    func eulerIdentity() -> String {
        return "e^(i*pi) + 1 = 0"
    }
    ```
    """

    static func buildHTML(
        markdown: String,
        isDark: Bool,
        accentHex: String,
        allowOnlineKaTeXUpgrade: Bool
    ) -> String {
        let safeJSON: String
        if let encoded = try? JSONEncoder().encode(markdown),
           let str = String(data: encoded, encoding: .utf8) {
            safeJSON = str
                .replacingOccurrences(of: "</", with: "<\\/")
                .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
                .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        } else {
            safeJSON = "\"\""
        }

        let bg = isDark ? "#111319" : "#FFFFFF"
        let surface = isDark ? "#1B1F2A" : "#F5F7FA"
        let ink = isDark ? "#ECEFF4" : "#181B22"
        let muted = isDark ? "#9AA5B8" : "#5D6676"
        let border = isDark ? "rgba(255,255,255,0.12)" : "rgba(0,0,0,0.10)"
        let codeBg = isDark ? "#171B24" : "#F1F4F9"
        let upgradeFlag = allowOnlineKaTeXUpgrade ? "true" : "false"

        return """
        <!DOCTYPE html>
        <html lang="vi">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=3.0">
        <style>
          :root {
            --bg: \(bg);
            --surface: \(surface);
            --ink: \(ink);
            --muted: \(muted);
            --border: \(border);
            --code-bg: \(codeBg);
            --accent: \(accentHex);
          }
          * { box-sizing: border-box; }
          body {
            margin: 0;
            padding: 16px 18px 48px;
            background: var(--bg);
            color: var(--ink);
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
            font-size: 16px;
            line-height: 1.65;
            -webkit-text-size-adjust: 100%;
            word-wrap: break-word;
          }
          h1, h2, h3, h4, h5, h6 {
            margin: 1.25em 0 0.55em;
            line-height: 1.28;
            font-weight: 700;
            letter-spacing: -0.015em;
          }
          h1 { font-size: 1.75em; padding-bottom: 0.3em; border-bottom: 1px solid var(--border); }
          h2 { font-size: 1.38em; padding-bottom: 0.22em; border-bottom: 1px solid var(--border); }
          h3 { font-size: 1.16em; }
          p { margin: 0.7em 0; }
          a { color: var(--accent); text-decoration: none; }
          a:hover { text-decoration: underline; }
          hr { border: none; border-top: 1px solid var(--border); margin: 1.5em 0; }
          blockquote {
            margin: 1em 0;
            padding: 10px 14px;
            border-left: 3.5px solid var(--accent);
            background: var(--surface);
            border-radius: 0 10px 10px 0;
            color: var(--muted);
          }
          blockquote p { margin: 0.25em 0; }
          ul, ol { padding-left: 1.45em; margin: 0.6em 0; }
          li { margin: 0.25em 0; }
          li.task-item { list-style: none; margin-left: -1.25em; }
          li.task-item input[type="checkbox"] {
            margin-right: 8px;
            accent-color: var(--accent);
            transform: scale(1.08);
          }
          code {
            font-family: "SF Mono", ui-monospace, Menlo, monospace;
            font-size: 0.88em;
            background: var(--code-bg);
            padding: 2px 6px;
            border-radius: 6px;
            border: 1px solid var(--border);
          }
          pre {
            position: relative;
            margin: 1em 0;
            padding: 14px;
            background: var(--code-bg);
            border: 1px solid var(--border);
            border-radius: 12px;
            overflow-x: auto;
            line-height: 1.48;
          }
          pre code {
            background: none;
            border: none;
            padding: 0;
            font-size: 0.86em;
          }
          .code-lang {
            position: absolute;
            top: 6px;
            right: 10px;
            font-size: 11px;
            font-weight: 600;
            text-transform: uppercase;
            color: var(--muted);
            font-family: -apple-system, sans-serif;
          }
          .table-wrap { overflow-x: auto; margin: 1em 0; }
          table {
            width: 100%;
            border-collapse: collapse;
            font-size: 0.92em;
            border: 1px solid var(--border);
            border-radius: 10px;
            overflow: hidden;
          }
          th, td {
            padding: 8px 12px;
            border: 1px solid var(--border);
          }
          th {
            background: var(--surface);
            font-weight: 600;
          }
          img { max-width: 100%; border-radius: 10px; }

          /* Offline KaTeX-inspired Math Typesetting CSS */
          .math-block {
            display: block;
            text-align: center;
            margin: 1.1em 0;
            padding: 10px 8px;
            overflow-x: auto;
            background: var(--surface);
            border-radius: 12px;
            border: 1px solid var(--border);
          }
          .m-root {
            font-family: "STIXGeneral", "Cambria Math", "Times New Roman", Georgia, serif;
            font-size: 1.08em;
            line-height: 1.3;
            display: inline-flex;
            align-items: center;
            flex-wrap: wrap;
            gap: 0.04em;
            vertical-align: baseline;
          }
          .math-block .m-root { font-size: 1.24em; justify-content: center; }
          .m-var { font-style: italic; padding: 0 0.03em; }
          .m-op { font-style: normal; padding: 0 0.16em; }
          .m-fn { font-style: normal; padding: 0 0.12em; }
          .m-text { font-family: -apple-system, sans-serif; font-style: normal; font-size: 0.9em; padding: 0 0.15em; }
          .m-bold { font-weight: 700; font-style: normal; }
          .m-bb { font-weight: 700; font-style: normal; letter-spacing: 0.02em; }
          .m-frac {
            display: inline-flex;
            flex-direction: column;
            align-items: center;
            vertical-align: middle;
            margin: 0 0.18em;
            line-height: 1.1;
          }
          .m-frac > .m-num {
            padding: 0 0.22em 0.08em;
            border-bottom: 1.25px solid currentColor;
            font-size: 0.86em;
          }
          .m-frac > .m-den {
            padding: 0.08em 0.22em 0;
            font-size: 0.86em;
          }
          .m-binom {
            display: inline-flex;
            align-items: center;
            vertical-align: middle;
            margin: 0 0.12em;
          }
          .m-binom > .m-binom-mid {
            display: inline-flex;
            flex-direction: column;
            align-items: center;
            font-size: 0.86em;
            line-height: 1.12;
            padding: 0 0.12em;
          }
          .m-sqrt {
            display: inline-flex;
            align-items: stretch;
            vertical-align: middle;
            margin: 0 0.1em;
          }
          .m-sqrt-deg {
            font-size: 0.62em;
            align-self: flex-start;
            margin-right: -0.25em;
            margin-top: -0.15em;
          }
          .m-sqrt-rad {
            font-size: 1.18em;
            line-height: 1;
            transform: scaleY(1.12);
            margin-right: -0.05em;
          }
          .m-sqrt-body {
            border-top: 1.2px solid currentColor;
            padding: 0.08em 0.2em 0 0.16em;
          }
          .m-subsup {
            display: inline-flex;
            flex-direction: column;
            justify-content: space-between;
            vertical-align: middle;
            font-size: 0.68em;
            line-height: 1.0;
            margin-left: 0.04em;
            text-align: left;
          }
          .m-sup { font-size: 0.72em; vertical-align: super; line-height: 0; }
          .m-sub { font-size: 0.72em; vertical-align: sub; line-height: 0; }
          .m-bigop-stack {
            display: inline-flex;
            flex-direction: column;
            align-items: center;
            vertical-align: middle;
            margin: 0 0.16em;
            line-height: 1.02;
          }
          .m-bigop-sym { font-size: 1.48em; font-style: normal; line-height: 1.05; }
          .m-bigop-lim { font-size: 0.66em; }
          .m-over { text-decoration: overline; }
          .m-under { text-decoration: underline; }
          .m-accent {
            display: inline-flex;
            flex-direction: column;
            align-items: center;
            line-height: 0.9;
            vertical-align: baseline;
          }
          .m-accent-mark { font-size: 0.72em; margin-bottom: -0.22em; }
          .m-matrix-wrap {
            display: inline-flex;
            align-items: center;
            vertical-align: middle;
            margin: 0 0.15em;
          }
          .m-delim {
            font-size: 1.55em;
            font-weight: 300;
            line-height: 1;
            padding: 0 0.06em;
            transform: scaleY(1.35);
          }
          .m-matrix {
            display: inline-table;
            border-collapse: collapse;
            vertical-align: middle;
            margin: 0 0.12em;
            border: none;
          }
          .m-matrix td {
            border: none;
            padding: 2px 7px;
            text-align: center;
            background: transparent;
          }
          .m-cases td { text-align: left; padding: 2px 8px; }
          .m-space-thin { display: inline-block; width: 0.2em; }
          .m-space-quad { display: inline-block; width: 1.0em; }
          .m-space-qquad { display: inline-block; width: 2.0em; }
        </style>
        </head>
        <body>
        <article id="app"></article>
        <script>
        (function() {
          const RAW_MD = \(safeJSON);
          const ALLOW_ONLINE_UPGRADE = \(upgradeFlag);

          function escHTML(s) {
            return String(s)
              .replace(/&/g, "&amp;")
              .replace(/</g, "&lt;")
              .replace(/>/g, "&gt;")
              .replace(/"/g, "&quot;");
          }

          // ---- Offline LaTeX Parser & Typesetter ----
          const SYMBOLS = {
            alpha:"α", beta:"β", gamma:"γ", delta:"δ", epsilon:"ϵ", varepsilon:"ε",
            zeta:"ζ", eta:"η", theta:"θ", vartheta:"ϑ", iota:"ι", kappa:"κ",
            lambda:"λ", mu:"μ", nu:"ν", xi:"ξ", pi:"π", varpi:"ϖ", rho:"ρ", varrho:"ϱ",
            sigma:"σ", varsigma:"ς", tau:"τ", upsilon:"υ", phi:"ϕ", varphi:"φ",
            chi:"χ", psi:"ψ", omega:"ω",
            Gamma:"Γ", Delta:"Δ", Theta:"Θ", Lambda:"Λ", Xi:"Ξ", Pi:"Π",
            Sigma:"Σ", Upsilon:"Υ", Phi:"Φ", Psi:"Ψ", Omega:"Ω",
            infty:"∞", partial:"∂", nabla:"∇", hbar:"ℏ", ell:"ℓ", aleph:"ℵ",
            Re:"ℜ", Im:"ℑ", wp:"℘", emptyset:"∅", varnothing:"∅",
            pm:"±", mp:"∓", times:"×", div:"÷", cdot:"·", ast:"∗", star:"⋆",
            circ:"∘", bullet:"•", oplus:"⊕", otimes:"⊗", odot:"⊙",
            leq:"≤", le:"≤", geq:"≥", ge:"≥", neq:"≠", ne:"≠",
            approx:"≈", equiv:"≡", sim:"∼", simeq:"≃", cong:"≅", propto:"∝",
            ll:"≪", gg:"≫", doteq:"≐",
            in:"∈", notin:"∉", ni:"∋", subset:"⊂", subseteq:"⊆", supset:"⊃", supseteq:"⊇",
            cup:"∪", cap:"∩", setminus:"∖",
            forall:"∀", exists:"∃", nexists:"∄", neg:"¬", lnot:"¬", land:"∧", lor:"∨",
            to:"→", rightarrow:"→", leftarrow:"←", leftrightarrow:"↔",
            Rightarrow:"⇒", Leftarrow:"⇐", Leftrightarrow:"⇔",
            implies:"⟹", iff:"⟺", mapsto:"↦", uparrow:"↑", downarrow:"↓",
            cdots:"⋯", ldots:"…", dots:"…", vdots:"⋮", ddots:"⋱",
            angle:"∠", perp:"⊥", parallel:"∥", triangle:"△", prime:"′",
            deg:"°", langle:"⟨", rangle:"⟩", lfloor:"⌊", rfloor:"⌋", lceil:"⌈", rceil:"⌉",
            "{":"{", "}":"}", "%":"%", "&":"&", "#":"#", "_":"_", "|":"‖"
          };

          const BIG_OPS = {
            sum:"∑", prod:"∏", coprod:"∐", int:"∫", iint:"∬", iiint:"∭", oint:"∮",
            bigcup:"⋃", bigcap:"⋂", bigoplus:"⨁", bigotimes:"⨂", lim:"lim",
            sup:"sup", inf:"inf", max:"max", min:"min"
          };

          const FUNCTIONS = new Set([
            "sin","cos","tan","cot","sec","csc","arcsin","arccos","arctan",
            "sinh","cosh","tanh","coth","log","ln","exp","det","dim","ker",
            "gcd","deg","arg","Pr","mod","pmod","hom","rank","tr"
          ]);

          const BLACKBOARD = {
            R:"ℝ", N:"ℕ", Z:"ℤ", Q:"ℚ", C:"ℂ", P:"ℙ", E:"𝔼", F:"𝔽", H:"ℍ", K:"𝕂"
          };

          function tokenizeLatex(src) {
            const tokens = [];
            let i = 0;
            while (i < src.length) {
              const ch = src[i];
              if (/\\s/.test(ch)) { i++; continue; }
              if (ch === "\\\\") {
                if (i + 1 < src.length) {
                  const next = src[i + 1];
                  if (/[A-Za-z]/.test(next)) {
                    let j = i + 1;
                    while (j < src.length && /[A-Za-z]/.test(src[j])) j++;
                    tokens.push({ type: "cmd", val: src.slice(i + 1, j) });
                    i = j;
                  } else {
                    tokens.push({ type: "cmd", val: next });
                    i += 2;
                  }
                } else { i++; }
              } else if (ch === "{" || ch === "}" || ch === "^" || ch === "_" || ch === "&" || ch === "[" || ch === "]") {
                tokens.push({ type: ch, val: ch });
                i++;
              } else {
                tokens.push({ type: "char", val: ch });
                i++;
              }
            }
            return tokens;
          }

          function renderLatex(tex, displayMode) {
            const tokens = tokenizeLatex(tex);
            let pos = 0;

            function peek() { return tokens[pos]; }
            function next() { return tokens[pos++]; }

            function readGroup() {
              if (!peek()) return "";
              if (peek().type === "{") {
                next();
                let out = "";
                while (peek() && peek().type !== "}") {
                  out += parseAtom(false);
                }
                if (peek() && peek().type === "}") next();
                return out;
              }
              return parseSingleToken(false);
            }

            function readBracketGroup() {
              if (!peek() || peek().type !== "[") return null;
              next();
              let out = "";
              while (peek() && peek().type !== "]") {
                out += parseAtom(false);
              }
              if (peek() && peek().type === "]") next();
              return out;
            }

            function readRawGroupText() {
              if (!peek()) return "";
              if (peek().type === "{") {
                next();
                let depth = 1;
                let s = "";
                while (peek() && depth > 0) {
                  const t = next();
                  if (t.type === "{") { depth++; s += "{"; }
                  else if (t.type === "}") { depth--; if (depth > 0) s += "}"; }
                  else if (t.type === "cmd") s += "\\\\" + t.val;
                  else s += t.val;
                }
                return s;
              }
              const t = next();
              return t ? t.val : "";
            }

            function parseEnvironment(envName) {
              const rows = [[]];
              while (peek()) {
                const t = peek();
                if (t.type === "cmd" && t.val === "end") {
                  next();
                  readRawGroupText();
                  break;
                }
                if (t.type === "cmd" && t.val === "\\\\") {
                  next();
                  rows.push([]);
                  continue;
                }
                if (t.type === "&") {
                  next();
                  rows[rows.length - 1].push(null);
                  continue;
                }
                const cellArr = rows[rows.length - 1];
                if (cellArr.length === 0) cellArr.push("");
                if (cellArr[cellArr.length - 1] === null) cellArr[cellArr.length - 1] = "";
                cellArr[cellArr.length - 1] += parseAtom(false);
              }
              const isCases = envName === "cases";
              let tbl = '<table class="m-matrix' + (isCases ? ' m-cases' : '') + '">';
              for (const row of rows) {
                if (row.length === 0) continue;
                tbl += "<tr>";
                for (const cell of row) {
                  tbl += "<td>" + (cell || "") + "</td>";
                }
                tbl += "</tr>";
              }
              tbl += "</table>";
              const delims = {
                pmatrix: ["(", ")"],
                bmatrix: ["[", "]"],
                Bmatrix: ["{", "}"],
                vmatrix: ["|", "|"],
                Vmatrix: ["‖", "‖"],
                cases: ["{", ""]
              };
              const d = delims[envName];
              if (d) {
                return '<span class="m-matrix-wrap">'
                  + (d[0] ? '<span class="m-delim">' + d[0] + '</span>' : '')
                  + tbl
                  + (d[1] ? '<span class="m-delim">' + d[1] + '</span>' : '')
                  + '</span>';
              }
              return tbl;
            }

            function parseSingleToken(inDisplay) {
              const t = next();
              if (!t) return "";
              if (t.type === "{") {
                let out = "";
                while (peek() && peek().type !== "}") {
                  out += parseAtom(inDisplay);
                }
                if (peek() && peek().type === "}") next();
                return out;
              }
              if (t.type === "cmd") {
                const c = t.val;
                if (c === "frac" || c === "dfrac" || c === "tfrac") {
                  const num = readGroup();
                  const den = readGroup();
                  return '<span class="m-frac"><span class="m-num">' + num + '</span><span class="m-den">' + den + '</span></span>';
                }
                if (c === "binom" || c === "dbinom") {
                  const a = readGroup();
                  const b = readGroup();
                  return '<span class="m-binom"><span class="m-delim">(</span><span class="m-binom-mid"><span>' + a + '</span><span>' + b + '</span></span><span class="m-delim">)</span></span>';
                }
                if (c === "sqrt") {
                  const deg = readBracketGroup();
                  const body = readGroup();
                  return '<span class="m-sqrt">' + (deg ? '<span class="m-sqrt-deg">' + deg + '</span>' : '') + '<span class="m-sqrt-rad">√</span><span class="m-sqrt-body">' + body + '</span></span>';
                }
                if (c === "begin") {
                  const env = readRawGroupText().trim();
                  if (env === "array") { readRawGroupText(); }
                  return parseEnvironment(env);
                }
                if (c === "left" || c === "right") {
                  const dt = next();
                  if (!dt || dt.val === ".") return "";
                  const sym = dt.type === "cmd" ? (SYMBOLS[dt.val] || dt.val) : dt.val;
                  return '<span class="m-op">' + escHTML(sym) + '</span>';
                }
                if (c === "text" || c === "textrm" || c === "mbox") {
                  return '<span class="m-text">' + escHTML(readRawGroupText()) + '</span>';
                }
                if (c === "mathrm" || c === "operatorname") {
                  return '<span class="m-fn">' + escHTML(readRawGroupText()) + '</span>';
                }
                if (c === "mathbf" || c === "textbf" || c === "boldsymbol" || c === "bm") {
                  return '<span class="m-bold">' + readGroup() + '</span>';
                }
                if (c === "mathbb") {
                  const raw = readRawGroupText();
                  const mapped = Array.from(raw).map(ch => BLACKBOARD[ch] || ch).join("");
                  return '<span class="m-bb">' + escHTML(mapped) + '</span>';
                }
                if (c === "mathcal" || c === "mathfrak" || c === "mathit") {
                  return '<span class="m-var">' + readGroup() + '</span>';
                }
                if (c === "color") {
                  const col = readRawGroupText().replace(/[^#a-zA-Z0-9(),.% ]/g, "");
                  const body = readGroup();
                  return '<span style="color:' + col + '">' + body + '</span>';
                }
                if (c === "overline" || c === "bar") return '<span class="m-over">' + readGroup() + '</span>';
                if (c === "underline") return '<span class="m-under">' + readGroup() + '</span>';
                if (c === "hat" || c === "widehat") return '<span class="m-accent"><span class="m-accent-mark">^</span><span>' + readGroup() + '</span></span>';
                if (c === "vec") return '<span class="m-accent"><span class="m-accent-mark">→</span><span>' + readGroup() + '</span></span>';
                if (c === "tilde" || c === "widetilde") return '<span class="m-accent"><span class="m-accent-mark">~</span><span>' + readGroup() + '</span></span>';
                if (c === "dot") return '<span class="m-accent"><span class="m-accent-mark">˙</span><span>' + readGroup() + '</span></span>';
                if (c === "ddot") return '<span class="m-accent"><span class="m-accent-mark">¨</span><span>' + readGroup() + '</span></span>';
                if (c === "overbrace") return '<span class="m-accent"><span class="m-accent-mark">⏞</span><span>' + readGroup() + '</span></span>';
                if (c === "underbrace") return '<span class="m-under">' + readGroup() + '</span>';
                if (c === "," || c === ":" || c === ";") return '<span class="m-space-thin"></span>';
                if (c === "!") return "";
                if (c === "quad") return '<span class="m-space-quad"></span>';
                if (c === "qquad") return '<span class="m-space-qquad"></span>';
                if (c === "\\\\") return "<br>";
                if (c === "limits" || c === "nolimits" || c === "displaystyle" || c === "textstyle") return "";
                if (BIG_OPS[c]) {
                  return { __bigOp: BIG_OPS[c] };
                }
                if (FUNCTIONS.has(c)) return '<span class="m-fn">' + c + '</span>';
                if (SYMBOLS[c]) return '<span class="m-op">' + escHTML(SYMBOLS[c]) + '</span>';
                return '<span class="m-fn">' + escHTML(c) + '</span>';
              }
              if (t.type === "char") {
                const v = t.val;
                if (/[A-Za-z]/.test(v)) return '<span class="m-var">' + v + '</span>';
                if (/[=+\\-<>]/.test(v)) return '<span class="m-op">' + escHTML(v === "-" ? "−" : v) + '</span>';
                return escHTML(v);
              }
              return escHTML(t.val);
            }

            function parseAtom(inDisplay) {
              const base = parseSingleToken(inDisplay);
              let sub = null;
              let sup = null;
              while (peek() && (peek().type === "_" || peek().type === "^")) {
                const kind = next().type;
                const val = readGroup();
                if (kind === "_") sub = val; else sup = val;
              }
              if (base && typeof base === "object" && base.__bigOp) {
                const sym = base.__bigOp;
                if (inDisplay && (sub || sup)) {
                  return '<span class="m-bigop-stack">'
                    + '<span class="m-bigop-lim">' + (sup || '&nbsp;') + '</span>'
                    + '<span class="m-bigop-sym">' + escHTML(sym) + '</span>'
                    + '<span class="m-bigop-lim">' + (sub || '&nbsp;') + '</span>'
                    + '</span>';
                }
                let html = '<span class="m-bigop-sym">' + escHTML(sym) + '</span>';
                if (sub && sup) return html + '<span class="m-subsup"><span>' + sup + '</span><span>' + sub + '</span></span>';
                if (sup) return html + '<sup class="m-sup">' + sup + '</sup>';
                if (sub) return html + '<sub class="m-sub">' + sub + '</sub>';
                return html;
              }
              const baseStr = String(base || "");
              if (sub && sup) {
                return baseStr + '<span class="m-subsup"><span>' + sup + '</span><span>' + sub + '</span></span>';
              }
              if (sup) return baseStr + '<sup class="m-sup">' + sup + '</sup>';
              if (sub) return baseStr + '<sub class="m-sub">' + sub + '</sub>';
              return baseStr;
            }

            let html = "";
            while (pos < tokens.length) {
              html += parseAtom(displayMode);
            }
            return '<span class="m-root">' + html + '</span>';
          }

          // ---- Offline GFM Markdown Parser ----
          function parseMarkdown(md) {
            const mathBlocks = [];
            function storeMath(tex, display) {
              const idx = mathBlocks.length;
              mathBlocks.push({ tex: tex.trim(), display });
              return "@@MATH_" + idx + "@@";
            }

            // Protect fenced code blocks first so $ inside code isn't treated as math
            const codeBlocks = [];
            let text = md.replace(/\\r\\n/g, "\\n");
            text = text.replace(/```([^\\n`]*)\\n([\\s\\S]*?)```/g, (_, lang, code) => {
              const idx = codeBlocks.length;
              codeBlocks.push({ lang: lang.trim(), code });
              return "@@CODEBLOCK_" + idx + "@@";
            });

            // Extract display math $$...$$ and \\[...\\]
            text = text.replace(/\\$\\$([\\s\\S]+?)\\$\\$/g, (_, tex) => "\\n" + storeMath(tex, true) + "\\n");
            text = text.replace(/\\\\\\[([\\s\\S]+?)\\\\\\]/g, (_, tex) => "\\n" + storeMath(tex, true) + "\\n");
            // Extract inline math \\(...\\) and $...$
            text = text.replace(/\\\\\\((.+?)\\\\\\)/g, (_, tex) => storeMath(tex, false));
            text = text.replace(/(^|[^\\\\$])\\$([^\\n$]+?)\\$(?!\\d)/g, (m, pre, tex) => pre + storeMath(tex, false));

            function formatInline(raw) {
              const inlineCodes = [];
              let s = raw.replace(/`([^`]+)`/g, (_, c) => {
                const i = inlineCodes.length;
                inlineCodes.push("<code>" + escHTML(c) + "</code>");
                return "@@ICODE_" + i + "@@";
              });
              s = escHTML(s);
              // Images & Links
              s = s.replace(/!\\[([^\\]]*)\\]\\(([^)]+)\\)/g, '<img alt="$1" src="$2">');
              s = s.replace(/\\[([^\\]]+)\\]\\(([^)]+)\\)/g, '<a href="$2">$1</a>');
              // Bold + Italic, Bold, Italic, Strikethrough
              s = s.replace(/\\*\\*\\*(.+?)\\*\\*\\*/g, "<strong><em>$1</em></strong>");
              s = s.replace(/\\*\\*(.+?)\\*\\*/g, "<strong>$1</strong>");
              s = s.replace(/__(.+?)__/g, "<strong>$1</strong>");
              s = s.replace(/\\*(.+?)\\*/g, "<em>$1</em>");
              s = s.replace(/~~(.+?)~~/g, "<del>$1</del>");
              // Restore inline code
              s = s.replace(/@@ICODE_(\\d+)@@/g, (_, i) => inlineCodes[Number(i)] || "");
              // Restore inline math
              s = s.replace(/@@MATH_(\\d+)@@/g, (_, i) => {
                const item = mathBlocks[Number(i)];
                if (!item) return "";
                const cls = item.display ? "math-block" : "math-inline";
                return '<span class="' + cls + '" data-tex="' + escHTML(item.tex) + '" data-display="' + (item.display ? "1" : "0") + '">' + renderLatex(item.tex, item.display) + '</span>';
              });
              return s;
            }

            const lines = text.split("\\n");
            let html = "";
            let i = 0;
            while (i < lines.length) {
              const line = lines[i];
              const trimmed = line.trim();

              if (!trimmed) { i++; continue; }

              // Code block placeholder
              const cbMatch = trimmed.match(/^@@CODEBLOCK_(\\d+)@@$/);
              if (cbMatch) {
                const cb = codeBlocks[Number(cbMatch[1])];
                const badge = cb.lang ? '<span class="code-lang">' + escHTML(cb.lang) + '</span>' : "";
                html += "<pre>" + badge + "<code>" + escHTML(cb.code) + "</code></pre>";
                i++;
                continue;
              }

              // Standalone math block
              const mbMatch = trimmed.match(/^@@MATH_(\\d+)@@$/);
              if (mbMatch && mathBlocks[Number(mbMatch[1])]?.display) {
                const item = mathBlocks[Number(mbMatch[1])];
                html += '<div class="math-block" data-tex="' + escHTML(item.tex) + '" data-display="1">' + renderLatex(item.tex, true) + '</div>';
                i++;
                continue;
              }

              // Heading
              const hMatch = trimmed.match(/^(#{1,6})\\s+(.+)$/);
              if (hMatch) {
                const lvl = hMatch[1].length;
                html += "<h" + lvl + ">" + formatInline(hMatch[2]) + "</h" + lvl + ">";
                i++;
                continue;
              }

              // Horizontal rule
              if (/^(-{3,}|\\*{3,}|_{3,})$/.test(trimmed)) {
                html += "<hr>";
                i++;
                continue;
              }

              // Blockquote
              if (trimmed.startsWith(">")) {
                const qLines = [];
                while (i < lines.length && lines[i].trim().startsWith(">")) {
                  qLines.push(lines[i].trim().replace(/^>\\s?/, ""));
                  i++;
                }
                html += "<blockquote><p>" + qLines.map(formatInline).join("<br>") + "</p></blockquote>";
                continue;
              }

              // GFM Table
              if (trimmed.includes("|") && i + 1 < lines.length && /^\\|?\\s*:?-+:?\\s*(\\|\\s*:?-+:?\\s*)+\\|?$/.test(lines[i + 1].trim())) {
                const splitRow = r => r.trim().replace(/^\\|/, "").replace(/\\|$/, "").split("|").map(c => c.trim());
                const headers = splitRow(lines[i]);
                const aligns = splitRow(lines[i + 1]).map(s => {
                  if (s.startsWith(":") && s.endsWith(":")) return "center";
                  if (s.endsWith(":")) return "right";
                  return "left";
                });
                i += 2;
                let t = '<div class="table-wrap"><table><thead><tr>';
                headers.forEach((h, idx) => {
                  t += '<th style="text-align:' + (aligns[idx] || "left") + '">' + formatInline(h) + '</th>';
                });
                t += "</tr></thead><tbody>";
                while (i < lines.length && lines[i].trim().includes("|") && lines[i].trim() !== "") {
                  const cells = splitRow(lines[i]);
                  t += "<tr>";
                  headers.forEach((_, idx) => {
                    t += '<td style="text-align:' + (aligns[idx] || "left") + '">' + formatInline(cells[idx] || "") + '</td>';
                  });
                  t += "</tr>";
                  i++;
                }
                t += "</tbody></table></div>";
                html += t;
                continue;
              }

              // Unordered / Task list
              if (/^[-*+]\\s+/.test(trimmed)) {
                html += "<ul>";
                while (i < lines.length && /^\\s*[-*+]\\s+/.test(lines[i])) {
                  const content = lines[i].trim().replace(/^[-*+]\\s+/, "");
                  const task = content.match(/^\\[([ xX])\\]\\s+(.*)$/);
                  if (task) {
                    const checked = task[1].toLowerCase() === "x" ? " checked" : "";
                    html += '<li class="task-item"><input type="checkbox" disabled' + checked + '>' + formatInline(task[2]) + '</li>';
                  } else {
                    html += "<li>" + formatInline(content) + "</li>";
                  }
                  i++;
                }
                html += "</ul>";
                continue;
              }

              // Ordered list
              if (/^\\d+\\.\\s+/.test(trimmed)) {
                html += "<ol>";
                while (i < lines.length && /^\\s*\\d+\\.\\s+/.test(lines[i])) {
                  const content = lines[i].trim().replace(/^\\d+\\.\\s+/, "");
                  html += "<li>" + formatInline(content) + "</li>";
                  i++;
                }
                html += "</ol>";
                continue;
              }

              // Paragraph
              const pLines = [];
              while (
                i < lines.length &&
                lines[i].trim() !== "" &&
                !/^(#{1,6}\\s+|```|>|[-*+]\\s+|\\d+\\.\\s+|@@CODEBLOCK_|@@MATH_)/.test(lines[i].trim())
              ) {
                pLines.push(lines[i]);
                i++;
              }
              html += "<p>" + formatInline(pLines.join(" ")) + "</p>";
            }
            return html;
          }

          document.getElementById("app").innerHTML = parseMarkdown(RAW_MD);

          // Optional progressive online KaTeX upgrade if user explicitly enables it
          if (ALLOW_ONLINE_UPGRADE && navigator.onLine) {
            const link = document.createElement("link");
            link.rel = "stylesheet";
            link.href = "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css";
            document.head.appendChild(link);
            const script = document.createElement("script");
            script.src = "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js";
            script.onload = function() {
              if (!window.katex) return;
              document.querySelectorAll("[data-tex]").forEach(el => {
                try {
                  window.katex.render(el.getAttribute("data-tex") || "", el, {
                    displayMode: el.getAttribute("data-display") === "1",
                    throwOnError: false
                  });
                } catch (_) {}
              });
            };
            document.head.appendChild(script);
          }
        })();
        </script>
        </body>
        </html>
        """
    }
}

private struct MarkdownKaTeXWebView: UIViewRepresentable {
    let html: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        MeineSecurityHardening.hardenWebView(webView)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastHTML != html {
            context.coordinator.lastHTML = html
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastHTML: String = ""

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}

struct MarkdownKaTeXViewerView: View {
    enum LayoutMode: String, CaseIterable, Identifiable {
        case preview = "Xem trước"
        case split = "Chia đôi"
        case source = "Mã nguồn"
        var id: String { rawValue }
    }

    @Environment(\.optionalAppModel) private var app
    @Environment(\.colorScheme) private var colorScheme
    @State private var markdownText: String = OfflineMarkdownKaTeXHTMLBuilder.sampleMarkdown
    @State private var fileName: String = "notes.md"
    @State private var layoutMode: LayoutMode = .preview
    @State private var allowOnlineKaTeXUpgrade: Bool = false
    @State private var showFileImporter = false
    @State private var statusBanner: String?
    @State private var sharePayload: ViewerSharePayload?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#177A94") }

    private var renderedHTML: String {
        let isDark = (app?.theme.isDarkCanvas ?? (colorScheme == .dark))
        return OfflineMarkdownKaTeXHTMLBuilder.buildHTML(
            markdown: markdownText,
            isDark: isDark,
            accentHex: accent.toHexString(),
            allowOnlineKaTeXUpgrade: allowOnlineKaTeXUpgrade
        )
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Picker("Chế độ hiển thị", selection: $layoutMode) {
                    ForEach(LayoutMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Button {
                    showFileImporter = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 40, height: 34)
                        .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            if let statusBanner {
                ToolboxStatusBanner(text: statusBanner, isError: false)
                    .padding(.horizontal, 16)
            }

            Group {
                switch layoutMode {
                case .preview:
                    MarkdownKaTeXWebView(html: renderedHTML)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                        )
                        .padding(.horizontal, 14)
                        .padding(.bottom, 14)

                case .source:
                    markdownEditorBox
                        .padding(.horizontal, 14)
                        .padding(.bottom, 14)

                case .split:
                    GeometryReader { geo in
                        let isWide = geo.size.width >= 680
                        if isWide {
                            HStack(spacing: 10) {
                                markdownEditorBox
                                MarkdownKaTeXWebView(html: renderedHTML)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                                    )
                            }
                        } else {
                            VStack(spacing: 10) {
                                markdownEditorBox
                                    .frame(height: max(180, geo.size.height * 0.42))
                                MarkdownKaTeXWebView(html: renderedHTML)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                                    )
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
                }
            }
        }
        .background(Color.clear)
        .navigationTitle("Markdown + KaTeX")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Mở tệp .md / .markdown", systemImage: "folder")
                    }
                    Button {
                        if let clip = UIPasteboard.general.string, !clip.isEmpty {
                            markdownText = clip
                            fileName = "clipboard.md"
                            statusBanner = "Đã dán Markdown từ Clipboard."
                        }
                    } label: {
                        Label("Dán từ Clipboard", systemImage: "doc.on.clipboard")
                    }
                    Button {
                        markdownText = OfflineMarkdownKaTeXHTMLBuilder.sampleMarkdown
                        fileName = "notes.md"
                    } label: {
                        Label("Nạp mẫu Markdown + Toán", systemImage: "function")
                    }
                    Divider()
                    Toggle(isOn: $allowOnlineKaTeXUpgrade) {
                        Label("Nâng cấp KaTeX CDN khi có mạng", systemImage: "network")
                    }
                    Divider()
                    Button {
                        exportFile(content: markdownText, ext: "md")
                    } label: {
                        Label("Xuất tệp .md", systemImage: "doc.text")
                    }
                    Button {
                        exportFile(content: renderedHTML, ext: "html")
                    } label: {
                        Label("Xuất trang .html độc lập", systemImage: "globe")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showFileImporter) {
            let mdType = UTType(filenameExtension: "md") ?? .plainText
            DocumentPicker(contentTypes: [mdType, .plainText, .data, .item]) { url in
                if let data = ToolboxMediaUtilities.loadPickedData(from: url),
                   let str = String(data: data, encoding: .utf8) {
                    fileName = url.lastPathComponent
                    markdownText = str
                    statusBanner = "Đã mở \(url.lastPathComponent)."
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
    }

    private var markdownEditorBox: some View {
        TextEditor(text: $markdownText)
            .font(.system(.footnote, design: .monospaced))
            .compatScrollContentBackground(.hidden)
            .padding(10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )
    }

    private func exportFile(content: String, ext: String) {
        guard let data = content.data(using: .utf8) else { return }
        let stem = (fileName as NSString).deletingPathExtension
        let name = "\(stem.isEmpty ? "markdown_doc" : stem).\(ext)"
        if let url = try? ToolboxMediaUtilities.writeTempExportFile(data: data, filename: name) {
            sharePayload = ViewerSharePayload(items: [url])
        }
    }
}

// MARK: - 3. Offline SQLite Browser & Query Console (Trình xem SQLite)

struct SQLiteColumnSchema: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let type: String
    let notNull: Bool
    let isPrimaryKey: Bool
}

struct SQLiteTableInfo: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let objectType: String // "table" or "view"
    let createSQL: String
    let rowCount: Int
    let columns: [SQLiteColumnSchema]
}

enum SQLiteCellValue: Hashable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob(Int)

    var displayText: String {
        switch self {
        case .null: return "NULL"
        case .integer(let v): return "\(v)"
        case .real(let v): return String(format: "%g", v)
        case .text(let s): return s
        case .blob(let count): return "<BLOB \(count) B>"
        }
    }

    var jsonValue: Any {
        switch self {
        case .null: return NSNull()
        case .integer(let v): return v
        case .real(let v): return v
        case .text(let s): return s
        case .blob(let count): return "<BLOB \(count) bytes>"
        }
    }
}

struct SQLiteQueryResult {
    let columns: [String]
    let rows: [[SQLiteCellValue]]
    let totalMatchingRows: Int?
    let elapsedMilliseconds: Double
}

enum SQLiteBrowserError: LocalizedError {
    case copyFailed(String)
    case openFailed(String)
    case writeBlocked
    case queryFailed(String)

    var errorDescription: String? {
        switch self {
        case .copyFailed(let msg): return "Không thể sao chép cơ sở dữ liệu sang vùng đọc an toàn: \(msg)"
        case .openFailed(let msg): return "Không thể mở tệp SQLite: \(msg)"
        case .writeBlocked: return "Chỉ hỗ trợ truy vấn đọc (SELECT / WITH / PRAGMA / EXPLAIN) để bảo toàn dữ liệu gốc."
        case .queryFailed(let msg): return "Lỗi SQL: \(msg)"
        }
    }
}

final class SQLiteReadOnlySession {
    private var db: OpaquePointer?
    private let tempDirectory: URL
    let displayName: String
    let fileSizeBytes: Int64

    init(sourceURL: URL) throws {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine_sqlite_ro_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.tempDirectory = dir
        self.displayName = sourceURL.lastPathComponent

        let destDB = dir.appendingPathComponent(sourceURL.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: sourceURL, to: destDB)
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw SQLiteBrowserError.copyFailed(error.localizedDescription)
        }

        // Safely copy companion -wal / -shm files if present so WAL snapshots read cleanly without touching source
        let basePath = sourceURL.path
        for suffix in ["-wal", "-shm"] {
            let sibling = URL(fileURLWithPath: basePath + suffix)
            if FileManager.default.fileExists(atPath: sibling.path) {
                let destSibling = URL(fileURLWithPath: destDB.path + suffix)
                try? FileManager.default.copyItem(at: sibling, to: destSibling)
            }
        }

        self.fileSizeBytes = (try? FileManager.default.attributesOfItem(atPath: destDB.path)[.size] as? Int64) ?? 0

        var handle: OpaquePointer?
        let rc = sqlite3_open_v2(destDB.path, &handle, SQLITE_OPEN_READONLY, nil)
        guard rc == SQLITE_OK, let opened = handle else {
            let msg = handle.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "SQLite code \(rc)"
            if let handle { sqlite3_close(handle) }
            try? FileManager.default.removeItem(at: dir)
            throw SQLiteBrowserError.openFailed(msg)
        }
        self.db = opened
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    func fetchSchemaOverview() throws -> [SQLiteTableInfo] {
        let masterSQL = """
        SELECT name, type, COALESCE(sql, '')
        FROM sqlite_master
        WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%'
        ORDER BY type ASC, name ASC
        """
        let master = try runRawStatement(masterSQL, maxRows: 1000)
        var tables: [SQLiteTableInfo] = []

        for row in master.rows {
            guard row.count >= 3 else { continue }
            let name = row[0].displayText
            let objType = row[1].displayText
            let createSQL = row[2].displayText
            let quoted = Self.quoteIdentifier(name)

            let cols = (try? fetchColumns(quotedTable: quoted)) ?? []
            var countVal = 0
            if let countRes = try? runRawStatement("SELECT COUNT(*) FROM \(quoted)", maxRows: 1),
               let firstRow = countRes.rows.first,
               case .integer(let c) = firstRow.first {
                countVal = Int(c)
            }
            tables.append(SQLiteTableInfo(
                name: name,
                objectType: objType,
                createSQL: createSQL,
                rowCount: countVal,
                columns: cols
            ))
        }
        return tables
    }

    private func fetchColumns(quotedTable: String) throws -> [SQLiteColumnSchema] {
        let res = try runRawStatement("PRAGMA table_info(\(quotedTable))", maxRows: 500)
        return res.rows.compactMap { row -> SQLiteColumnSchema? in
            guard row.count >= 6 else { return nil }
            let name = row[1].displayText
            let colType = row[2].displayText
            let notNull: Bool = {
                if case .integer(let v) = row[3] { return v != 0 }
                return false
            }()
            let isPK: Bool = {
                if case .integer(let v) = row[5] { return v != 0 }
                return false
            }()
            return SQLiteColumnSchema(name: name, type: colType, notNull: notNull, isPrimaryKey: isPK)
        }
    }

    func fetchTablePage(
        table: SQLiteTableInfo,
        page: Int,
        pageSize: Int = 100,
        search: String
    ) throws -> SQLiteQueryResult {
        let quoted = Self.quoteIdentifier(table.name)
        let trimmedSearch = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let offset = max(0, page) * max(1, pageSize)

        var whereClause = ""
        if !trimmedSearch.isEmpty, !table.columns.isEmpty {
            let escaped = trimmedSearch
                .replacingOccurrences(of: "'", with: "''")
                .replacingOccurrences(of: "%", with: "\\%")
                .replacingOccurrences(of: "_", with: "\\_")
            let preds = table.columns.map { col in
                "CAST(\(Self.quoteIdentifier(col.name)) AS TEXT) LIKE '%\(escaped)%' ESCAPE '\\'"
            }
            whereClause = " WHERE " + preds.joined(separator: " OR ")
        }

        let totalMatching: Int
        if whereClause.isEmpty {
            totalMatching = table.rowCount
        } else {
            let cnt = try runRawStatement("SELECT COUNT(*) FROM \(quoted)\(whereClause)", maxRows: 1)
            if let first = cnt.rows.first?.first, case .integer(let n) = first {
                totalMatching = Int(n)
            } else {
                totalMatching = 0
            }
        }

        let sql = "SELECT * FROM \(quoted)\(whereClause) LIMIT \(pageSize) OFFSET \(offset)"
        let pageResult = try runRawStatement(sql, maxRows: pageSize)
        return SQLiteQueryResult(
            columns: pageResult.columns,
            rows: pageResult.rows,
            totalMatchingRows: totalMatching,
            elapsedMilliseconds: pageResult.elapsedMilliseconds
        )
    }

    func executeReadOnlyQuery(_ sql: String, maxRows: Int = 1000) throws -> SQLiteQueryResult {
        let trimmed = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SQLiteBrowserError.queryFailed("Truy vấn SQL đang trống.")
        }
        let upper = trimmed.uppercased()
        let allowedPrefixes = ["SELECT", "WITH", "PRAGMA", "EXPLAIN"]
        guard allowedPrefixes.contains(where: { upper.hasPrefix($0) }) else {
            throw SQLiteBrowserError.writeBlocked
        }
        return try runRawStatement(trimmed, maxRows: maxRows)
    }

    private func runRawStatement(_ sql: String, maxRows: Int) throws -> SQLiteQueryResult {
        guard let db else {
            throw SQLiteBrowserError.openFailed("Phiên SQLite đã đóng.")
        }
        let t0 = CFAbsoluteTimeGetCurrent()
        var stmt: OpaquePointer?
        let prepRC = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard prepRC == SQLITE_OK, let statement = stmt else {
            let errMsg = sqlite3_errmsg(db).map { String(cString: $0) } ?? "SQLite code \(prepRC)"
            throw SQLiteBrowserError.queryFailed(errMsg)
        }
        defer { sqlite3_finalize(statement) }

        let colCount = Int(sqlite3_column_count(statement))
        var columns: [String] = []
        columns.reserveCapacity(colCount)
        for i in 0..<colCount {
            if let cName = sqlite3_column_name(statement, Int32(i)) {
                columns.append(String(cString: cName))
            } else {
                columns.append("col_\(i)")
            }
        }

        var rows: [[SQLiteCellValue]] = []
        while rows.count < maxRows {
            let stepRC = sqlite3_step(statement)
            if stepRC == SQLITE_ROW {
                var rowVals: [SQLiteCellValue] = []
                rowVals.reserveCapacity(colCount)
                for i in 0..<colCount {
                    let idx = Int32(i)
                    switch sqlite3_column_type(statement, idx) {
                    case SQLITE_NULL:
                        rowVals.append(.null)
                    case SQLITE_INTEGER:
                        rowVals.append(.integer(sqlite3_column_int64(statement, idx)))
                    case SQLITE_FLOAT:
                        rowVals.append(.real(sqlite3_column_double(statement, idx)))
                    case SQLITE_TEXT:
                        if let ptr = sqlite3_column_text(statement, idx) {
                            rowVals.append(.text(String(cString: ptr)))
                        } else {
                            rowVals.append(.text(""))
                        }
                    case SQLITE_BLOB:
                        let byteCount = Int(sqlite3_column_bytes(statement, idx))
                        rowVals.append(.blob(byteCount))
                    default:
                        rowVals.append(.null)
                    }
                }
                rows.append(rowVals)
            } else if stepRC == SQLITE_DONE {
                break
            } else {
                let errMsg = sqlite3_errmsg(db).map { String(cString: $0) } ?? "SQLite step error \(stepRC)"
                throw SQLiteBrowserError.queryFailed(errMsg)
            }
        }

        let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        return SQLiteQueryResult(
            columns: columns,
            rows: rows,
            totalMatchingRows: rows.count,
            elapsedMilliseconds: elapsedMs
        )
    }

    static func quoteIdentifier(_ ident: String) -> String {
        let escaped = ident.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    static func exportCSV(result: SQLiteQueryResult) -> String {
        func csvEscape(_ raw: String) -> String {
            if raw.contains(",") || raw.contains("\"") || raw.contains("\n") || raw.contains("\r") {
                return "\"\(raw.replacingOccurrences(of: "\"", with: "\"\""))\""
            }
            return raw
        }
        var lines: [String] = []
        lines.append(result.columns.map(csvEscape).joined(separator: ","))
        for row in result.rows {
            lines.append(row.map { csvEscape($0 == .null ? "" : $0.displayText) }.joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    static func exportJSON(result: SQLiteQueryResult) -> String {
        var objects: [[String: Any]] = []
        objects.reserveCapacity(result.rows.count)
        for row in result.rows {
            var dict: [String: Any] = [:]
            for (idx, col) in result.columns.enumerated() where idx < row.count {
                dict[col] = row[idx].jsonValue
            }
            objects.append(dict)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: objects, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let str = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return str
    }

    /// Creates a real temporary SQLite sample database so users can try the browser offline immediately.
    static func createSampleDatabase() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine_sqlite_samples", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dbURL = dir.appendingPathComponent("meine_library_sample.sqlite")
        try? FileManager.default.removeItem(at: dbURL)

        var handle: OpaquePointer?
        guard sqlite3_open(dbURL.path, &handle) == SQLITE_OK, let db = handle else {
            throw SQLiteBrowserError.openFailed("Không thể tạo DB mẫu.")
        }
        defer { sqlite3_close(db) }

        let seedSQL = """
        CREATE TABLE authors (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            country TEXT
        );
        CREATE TABLE books (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            author_id INTEGER NOT NULL,
            published_year INTEGER,
            rating REAL,
            FOREIGN KEY (author_id) REFERENCES authors(id)
        );
        CREATE VIEW v_book_catalog AS
        SELECT b.id, b.title, a.name AS author, b.published_year, b.rating
        FROM books b
        JOIN authors a ON a.id = b.author_id;

        INSERT INTO authors (name, country) VALUES
            ('Nguyễn Nhật Ánh', 'Việt Nam'),
            ('Haruki Murakami', 'Nhật Bản'),
            ('Isaac Asimov', 'Mỹ');

        INSERT INTO books (title, author_id, published_year, rating) VALUES
            ('Mắt Biếc', 1, 1990, 4.9),
            ('Cho Tôi Xin Một Vé Đi Tuổi Thơ', 1, 2008, 4.8),
            ('Kafka Bên Bờ Biển', 2, 2002, 4.7),
            ('Rừng Na Uy', 2, 1987, 4.6),
            ('Foundation', 3, 1951, 4.9);
        """
        var errPtr: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, seedSQL, nil, nil, &errPtr)
        if rc != SQLITE_OK {
            let msg = errPtr.map { String(cString: $0) } ?? "Seed failed"
            if let errPtr { sqlite3_free(errPtr) }
            throw SQLiteBrowserError.queryFailed(msg)
        }
        return dbURL
    }
}

private struct SQLiteRowDetailPayload: Identifiable {
    let id = UUID()
    let rowIndex: Int
    let columns: [String]
    let values: [SQLiteCellValue]
}

struct SQLiteBrowserToolView: View {
    enum BrowserTab: String, CaseIterable, Identifiable {
        case tables = "Bảng"
        case data = "Dữ liệu"
        case query = "Truy vấn SQL"
        var id: String { rawValue }
    }

    @Environment(\.optionalAppModel) private var app
    @State private var session: SQLiteReadOnlySession?
    @State private var tables: [SQLiteTableInfo] = []
    @State private var selectedTable: SQLiteTableInfo?
    @State private var activeTab: BrowserTab = .tables

    // Data Grid pagination
    @State private var tableSearch: String = ""
    @State private var currentPage: Int = 0
    @State private var pageSize: Int = 100
    @State private var tableResult: SQLiteQueryResult?

    // SQL Console
    @State private var sqlText: String = "SELECT name, type FROM sqlite_master WHERE type IN ('table', 'view');"
    @State private var queryResult: SQLiteQueryResult?
    @State private var queryError: String?

    @State private var schemaSheetTable: SQLiteTableInfo?
    @State private var rowDetailPayload: SQLiteRowDetailPayload?
    @State private var showFileImporter = false
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var sharePayload: ViewerSharePayload?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#177A94") }

    var body: some View {
        VStack(spacing: 0) {
            if let session {
                loadedHeaderBar(session: session)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 8)

                if let statusMessage {
                    ToolboxStatusBanner(text: statusMessage, isError: statusIsError)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }

                switch activeTab {
                case .tables:
                    tablesListSection
                case .data:
                    dataGridSection
                case .query:
                    sqlConsoleSection
                }
            } else {
                emptyDatabaseView
            }
        }
        .background(Color.clear)
        .navigationTitle("Trình xem SQLite")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showFileImporter = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
            }
        }
        .compatOnChange(of: tableSearch) { _, _ in
            currentPage = 0
            reloadTablePage()
        }
        .sheet(isPresented: $showFileImporter) {
            let dbGeneric = UTType("public.database") ?? .data
            let sqliteType = UTType(filenameExtension: "sqlite") ?? .data
            let dbType = UTType(filenameExtension: "db") ?? .data
            let sqlite3Type = UTType(filenameExtension: "sqlite3") ?? .data
            DocumentPicker(contentTypes: [dbGeneric, sqliteType, dbType, sqlite3Type, .data, .item]) { url in
                openDatabase(at: url)
            }
        }
        .sheet(item: $schemaSheetTable) { table in
            CompatNavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Cấu trúc cột (\(table.columns.count))")
                            .font(.subheadline.weight(.semibold))

                        ForEach(table.columns) { col in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(col.name)
                                            .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                        if col.isPrimaryKey {
                                            Text("PK")
                                                .font(.caption2.weight(.bold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.orange.opacity(0.2), in: Capsule())
                                                .foregroundStyle(.orange)
                                        }
                                        if col.notNull {
                                            Text("NOT NULL")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                Spacer()
                                Text(col.type.isEmpty ? "ANY" : col.type)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(accent)
                            }
                            Divider().opacity(0.4)
                        }

                        Text("Câu lệnh CREATE")
                            .font(.subheadline.weight(.semibold))
                            .padding(.top, 6)

                        Text(table.createSQL.isEmpty ? "-- Không có SQL định nghĩa --" : table.createSQL)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(16)
                }
                .navigationTitle(table.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Đóng") { schemaSheetTable = nil }
                    }
                }
            }
        }
        .sheet(item: $rowDetailPayload) { detail in
            CompatNavigationStack {
                List {
                    ForEach(Array(detail.columns.enumerated()), id: \.offset) { idx, col in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(col)
                                .font(.caption.weight(.bold).monospaced())
                                .foregroundStyle(accent)
                            let val = idx < detail.values.count ? detail.values[idx] : .null
                            Text(val.displayText)
                                .font(.system(.subheadline, design: .monospaced))
                                .foregroundStyle(val == .null ? .secondary : .primary)
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 2)
                    }
                }
                .navigationTitle("Dòng #\(detail.rowIndex + 1)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Đóng") { rowDetailPayload = nil }
                    }
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
    }

    private var emptyDatabaseView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "cylinder.split.1x2.fill")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(accent)

            Text("Trình duyệt SQLite Read-Only")
                .font(.headline)

            Text("Mở tệp .sqlite, .db hoặc .sqlite3 ở chế độ chỉ đọc an toàn (tự sao chép tạm để không làm hỏng tệp gốc hoặc WAL/SHM).")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            if let statusMessage {
                ToolboxStatusBanner(text: statusMessage, isError: statusIsError)
                    .padding(.horizontal, 20)
            }

            VStack(spacing: 10) {
                Button {
                    showFileImporter = true
                } label: {
                    Label("Mở tệp SQLite từ Tệp", systemImage: "folder")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: 280)
                        .frame(height: 46)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                }
                .buttonStyle(.plain)

                Button {
                    loadSampleDatabase()
                } label: {
                    Label("Mở cơ sở dữ liệu mẫu", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: 280)
                        .frame(height: 44)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(16)
    }

    private func loadedHeaderBar(session: SQLiteReadOnlySession) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                MeineIconBadge(systemName: "cylinder.split.1x2", tint: accent, size: 34, cornerRadius: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.displayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("Read-Only · \(tables.count) bảng/view · \(ToolboxMediaUtilities.formatBytes(session.fileSizeBytes))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Đổi tệp") {
                    showFileImporter = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(accent)
            }

            Picker("Tab SQLite", selection: $activeTab) {
                ForEach(BrowserTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var tablesListSection: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(tables) { table in
                    HStack(spacing: 12) {
                        MeineIconBadge(
                            systemName: table.objectType == "view" ? "eye.fill" : "tablecells.fill",
                            tint: table.objectType == "view" ? .purple : accent,
                            size: 36,
                            cornerRadius: 10
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(table.name)
                                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                            Text("\(table.objectType.uppercased()) · \(table.columns.count) cột · \(table.rowCount) dòng")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()

                        Button {
                            schemaSheetTable = table
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.subheadline)
                                .padding(8)
                                .background(Color.primary.opacity(0.07), in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            selectedTable = table
                            currentPage = 0
                            tableSearch = ""
                            reloadTablePage()
                            activeTab = .data
                        } label: {
                            Text("Xem")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(accent, in: Capsule())
                                .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .meineSurface(.card, cornerRadius: 16)
                }
            }
            .padding(16)
        }
    }

    private var dataGridSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(tables) { tbl in
                        Button {
                            selectedTable = tbl
                            currentPage = 0
                            reloadTablePage()
                        } label: {
                            Text("\(tbl.name) (\(tbl.rowCount))")
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tablecells")
                        Text(selectedTable?.name ?? "Chọn bảng")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(accent)
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Lọc dòng…", text: $tableSearch)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                if let result = tableResult, !result.columns.isEmpty {
                    Menu {
                        Button("Xuất CSV trang hiện tại") { exportResult(result, asJSON: false, prefix: selectedTable?.name ?? "table") }
                        Button("Xuất JSON trang hiện tại") { exportResult(result, asJSON: true, prefix: selectedTable?.name ?? "table") }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 36, height: 34)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 16)

            if let result = tableResult {
                let total = result.totalMatchingRows ?? result.rows.count
                let totalPages = max(1, Int(ceil(Double(total) / Double(pageSize))))

                HStack {
                    Text("Trang \(currentPage + 1)/\(totalPages) · \(total) dòng (\(String(format: "%.1f", result.elapsedMilliseconds)) ms)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        if currentPage > 0 {
                            currentPage -= 1
                            reloadTablePage()
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .frame(width: 30, height: 28)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(currentPage == 0)

                    Button {
                        if currentPage + 1 < totalPages {
                            currentPage += 1
                            reloadTablePage()
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .frame(width: 30, height: 28)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(currentPage + 1 >= totalPages)
                }
                .padding(.horizontal, 16)

                sqliteDataGrid(result: result, rowOffset: currentPage * pageSize)
            } else {
                Spacer()
                Text("Chọn một bảng để xem dữ liệu.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    private var sqlConsoleSection: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                if let tbl = selectedTable ?? tables.first {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            quickSQLChip("SELECT * LIMIT 50") {
                                sqlText = "SELECT * FROM \(SQLiteReadOnlySession.quoteIdentifier(tbl.name)) LIMIT 50;"
                            }
                            quickSQLChip("COUNT(*)") {
                                sqlText = "SELECT COUNT(*) AS total_rows FROM \(SQLiteReadOnlySession.quoteIdentifier(tbl.name));"
                            }
                            quickSQLChip("PRAGMA table_info") {
                                sqlText = "PRAGMA table_info(\(SQLiteReadOnlySession.quoteIdentifier(tbl.name)));"
                            }
                            quickSQLChip("sqlite_master") {
                                sqlText = "SELECT type, name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%';"
                            }
                        }
                    }
                }

                TextEditor(text: $sqlText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(height: 108)
                    .compatScrollContentBackground(.hidden)
                    .padding(8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                    )

                HStack(spacing: 10) {
                    Button {
                        runCustomSQL()
                    } label: {
                        Label("Chạy truy vấn (Read-Only)", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(app?.theme.filledAccentInkColor ?? .white)
                    }
                    .buttonStyle(.plain)

                    if let qRes = queryResult, !qRes.columns.isEmpty {
                        Menu {
                            Button("Xuất CSV") { exportResult(qRes, asJSON: false, prefix: "query_result") }
                            Button("Xuất JSON") { exportResult(qRes, asJSON: true, prefix: "query_result") }
                        } label: {
                            Label("Xuất", systemImage: "square.and.arrow.up")
                                .font(.caption.weight(.semibold))
                                .frame(height: 40)
                                .padding(.horizontal, 14)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }
            .padding(.horizontal, 16)

            if let queryError {
                ToolboxStatusBanner(text: queryError, isError: true)
                    .padding(.horizontal, 16)
            }

            if let qRes = queryResult {
                HStack {
                    Text("\(qRes.rows.count) dòng · \(qRes.columns.count) cột · \(String(format: "%.2f", qRes.elapsedMilliseconds)) ms")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)

                sqliteDataGrid(result: qRes, rowOffset: 0)
            } else {
                Spacer()
            }
        }
    }

    private func quickSQLChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            HapticTap.selection()
            action()
        } label: {
            Text(title)
                .font(.caption2.weight(.semibold).monospaced())
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func sqliteDataGrid(result: SQLiteQueryResult, rowOffset: Int) -> some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                // Header row
                HStack(spacing: 0) {
                    Text("#")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 9)

                    ForEach(Array(result.columns.enumerated()), id: \.offset) { _, col in
                        Text(col)
                            .font(.system(.caption, design: .monospaced).weight(.bold))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                            .frame(width: 140, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 9)
                    }
                }
                .background(Color.primary.opacity(0.08))

                if result.rows.isEmpty {
                    Text("Không có dòng dữ liệu nào.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(18)
                } else {
                    ForEach(Array(result.rows.enumerated()), id: \.offset) { rIdx, row in
                        Button {
                            rowDetailPayload = SQLiteRowDetailPayload(
                                rowIndex: rowOffset + rIdx,
                                columns: result.columns,
                                values: row
                            )
                        } label: {
                            HStack(spacing: 0) {
                                Text("\(rowOffset + rIdx + 1)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .trailing)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 8)

                                ForEach(0..<result.columns.count, id: \.self) { cIdx in
                                    let cell = cIdx < row.count ? row[cIdx] : .null
                                    Text(cell.displayText)
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(cell == .null ? .secondary : .primary)
                                        .lineLimit(1)
                                        .frame(width: 140, alignment: .leading)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 8)
                                }
                            }
                            .background(rIdx.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.035))
                        }
                        .buttonStyle(.plain)
                        Divider().opacity(0.35)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
    }

    private func openDatabase(at url: URL) {
        statusMessage = nil
        queryError = nil
        do {
            let newSession = try SQLiteReadOnlySession(sourceURL: url)
            let overview = try newSession.fetchSchemaOverview()
            session = newSession
            tables = overview
            selectedTable = overview.first
            currentPage = 0
            tableSearch = ""
            if let first = overview.first {
                sqlText = "SELECT * FROM \(SQLiteReadOnlySession.quoteIdentifier(first.name)) LIMIT 50;"
                tableResult = try? newSession.fetchTablePage(table: first, page: 0, pageSize: pageSize, search: "")
            } else {
                tableResult = nil
            }
            queryResult = nil
            activeTab = .tables
            HapticTap.success()
            statusIsError = false
            statusMessage = "Đã mở an toàn (Read-Only): \(newSession.displayName)."
        } catch {
            HapticTap.warning()
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }

    private func loadSampleDatabase() {
        do {
            let sampleURL = try SQLiteReadOnlySession.createSampleDatabase()
            openDatabase(at: sampleURL)
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }

    private func reloadTablePage() {
        guard let session, let selectedTable else { return }
        do {
            tableResult = try session.fetchTablePage(
                table: selectedTable,
                page: currentPage,
                pageSize: pageSize,
                search: tableSearch
            )
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }

    private func runCustomSQL() {
        guard let session else { return }
        queryError = nil
        do {
            queryResult = try session.executeReadOnlyQuery(sqlText, maxRows: 1000)
            HapticTap.success()
        } catch {
            queryResult = nil
            queryError = error.localizedDescription
            HapticTap.warning()
        }
    }

    private func exportResult(_ result: SQLiteQueryResult, asJSON: Bool, prefix: String) {
        let content = asJSON
            ? SQLiteReadOnlySession.exportJSON(result: result)
            : SQLiteReadOnlySession.exportCSV(result: result)
        guard let data = content.data(using: .utf8) else { return }
        let ext = asJSON ? "json" : "csv"
        let safePrefix = prefix.replacingOccurrences(of: " ", with: "_")
        if let url = try? ToolboxMediaUtilities.writeTempExportFile(data: data, filename: "\(safePrefix)_\(Int(Date().timeIntervalSince1970)).\(ext)") {
            sharePayload = ViewerSharePayload(items: [url])
        }
    }
}
