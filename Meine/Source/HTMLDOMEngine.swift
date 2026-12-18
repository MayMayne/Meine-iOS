import Foundation

// MARK: - Lightweight Zero-Dependency HTML DOM & CSS Selector Engine (Swift 6)
// Powers both first-class CSS-Selector Web Sources (`.scraper`) and native iOS vBook JS plugins (`Html.parse` / `doc.select`).

final class HTMLNode: @unchecked Sendable {
    enum NodeKind: Sendable {
        case document
        case element(tag: String)
        case text(String)
    }

    var kind: NodeKind
    var attributes: [String: String]
    weak var parent: HTMLNode?
    var children: [HTMLNode]
    var baseURL: URL?
    var isRemoved: Bool = false

    init(kind: NodeKind, attributes: [String: String] = [:], parent: HTMLNode? = nil, children: [HTMLNode] = [], baseURL: URL? = nil) {
        self.kind = kind
        self.attributes = attributes
        self.parent = parent
        self.children = children
        self.baseURL = baseURL
    }

    var tagName: String {
        if case .element(let tag) = kind { return tag }
        return ""
    }

    var isElement: Bool {
        if case .element = kind { return !isRemoved }
        return false
    }

    var elementChildren: [HTMLNode] {
        children.filter { $0.isElement }
    }

    var resolvedBaseURL: URL? {
        if let baseURL { return baseURL }
        var cur = parent
        while let p = cur {
            if let b = p.baseURL { return b }
            cur = p.parent
        }
        return nil
    }

    /// Deep-clones this node and its subtree with detached `parent = nil`, pinning `resolvedBaseURL`
    /// so `.absUrl(...)`, `.attr(...)`, and `.select(...).remove()` on cloned nodes never mutate the original DOM.
    func deepClone() -> HTMLNode {
        func cloneRecursive(_ node: HTMLNode, isRoot: Bool) -> HTMLNode {
            let copy = HTMLNode(
                kind: node.kind,
                attributes: node.attributes,
                parent: nil,
                children: [],
                baseURL: isRoot ? node.resolvedBaseURL : node.baseURL
            )
            copy.isRemoved = node.isRemoved
            if !node.children.isEmpty {
                copy.children.reserveCapacity(node.children.count)
                for child in node.children {
                    let clonedChild = cloneRecursive(child, isRoot: false)
                    clonedChild.parent = copy
                    copy.children.append(clonedChild)
                }
            }
            return copy
        }
        return cloneRecursive(self, isRoot: true)
    }

    func attr(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.hasPrefix("abs:") {
            let stripped = String(lower.dropFirst(4))
            let raw = attr(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return "" }
            if let base = resolvedBaseURL,
               let resolved = DynamicAPIMapper.resolveAssetURL(raw, baseURL: nil, fallbackOrigin: base) {
                return resolved
            }
            return raw
        }
        if let v = attributes[lower] { return v }
        for (k, v) in attributes where k.lowercased() == lower {
            return v
        }
        return ""
    }

    func absUrl(_ name: String) -> String {
        attr("abs:\(name)")
    }

    func rawDataText() -> String {
        guard !isRemoved else { return "" }
        var out = ""
        for child in children where !child.isRemoved {
            switch child.kind {
            case .text(let s): out.append(s)
            case .element, .document: out.append(child.rawDataText())
            }
        }
        return out
    }

    func remove() {
        isRemoved = true
        parent?.children.removeAll { $0 === self }
    }

    func text() -> String {
        guard !isRemoved else { return "" }
        var chunks: [String] = []
        collectText(into: &chunks)
        let joined = chunks.joined()
        return HTMLParser.collapseWhitespace(joined)
    }

    func ownText() -> String {
        guard !isRemoved else { return "" }
        var chunks: [String] = []
        for child in children where !child.isRemoved {
            switch child.kind {
            case .text(let s):
                chunks.append(s)
            case .element(let tag):
                if tag == "br" { chunks.append("\n") }
            case .document:
                break
            }
        }
        return HTMLParser.collapseWhitespace(chunks.joined())
    }

    private func collectText(into chunks: inout [String]) {
        guard !isRemoved else { return }
        switch kind {
        case .text(let s):
            chunks.append(s)
        case .element(let tag):
            if tag == "script" || tag == "style" || tag == "noscript" { return }
            let blockBreak = Self.blockTags.contains(tag)
            if blockBreak && !chunks.isEmpty { chunks.append("\n") }
            if tag == "br" {
                chunks.append("\n")
                return
            }
            for child in children { child.collectText(into: &chunks) }
            if blockBreak { chunks.append("\n") }
        case .document:
            for child in children { child.collectText(into: &chunks) }
        }
    }

    func innerHTML() -> String {
        guard !isRemoved else { return "" }
        var out = ""
        for child in children where !child.isRemoved {
            child.appendOuterHTML(to: &out)
        }
        return out
    }

    func outerHTML() -> String {
        guard !isRemoved else { return "" }
        var out = ""
        appendOuterHTML(to: &out)
        return out
    }

    private func appendOuterHTML(to out: inout String) {
        guard !isRemoved else { return }
        switch kind {
        case .text(let s):
            out.append(s)
        case .document:
            for c in children where !c.isRemoved { c.appendOuterHTML(to: &out) }
        case .element(let tag):
            out.append("<")
            out.append(tag)
            if !attributes.isEmpty {
                for (k, v) in attributes.sorted(by: { $0.key < $1.key }) {
                    let escaped = v.replacingOccurrences(of: "\"", with: "&quot;")
                    out.append(" \(k)=\"\(escaped)\"")
                }
            }
            if HTMLParser.voidTags.contains(tag) {
                out.append(">")
                return
            }
            out.append(">")
            for c in children where !c.isRemoved { c.appendOuterHTML(to: &out) }
            out.append("</\(tag)>")
        }
    }

    private var cachedClassSource: String?
    private var cachedClassTokens: Set<String> = []

    func hasClass(_ cls: String) -> Bool {
        let raw = attributes["class"] ?? ""
        if raw.isEmpty { return false }
        if cachedClassSource != raw {
            cachedClassSource = raw
            cachedClassTokens = Set(raw.split(whereSeparator: \.isWhitespace).map(String.init))
        }
        return cachedClassTokens.contains(cls)
    }

    func select(_ selector: String) -> [HTMLNode] {
        CSSSelectorEngine.select(selector, in: self)
    }

    func selectFirst(_ selector: String) -> HTMLNode? {
        CSSSelectorEngine.selectFirst(selector, in: self)
    }

    static let blockTags: Set<String> = [
        "p", "div", "section", "article", "header", "footer", "main", "aside", "nav",
        "h1", "h2", "h3", "h4", "h5", "h6", "li", "ul", "ol", "tr", "blockquote", "pre", "hr",
        "table", "dl", "form", "figure", "fieldset"
    ]
}

// MARK: - Fast Resilient HTML Tokenizer & Tree Builder

enum HTMLParser {
    static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link",
        "meta", "param", "source", "track", "wbr"
    ]

    private static let autoCloseSameTags: Set<String> = ["a", "p", "li", "dt", "dd", "option", "tr", "td", "th"]
    private static let pClosingBlockTags: Set<String> = [
        "address", "article", "aside", "blockquote", "details", "div", "dl", "fieldset",
        "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6",
        "header", "hgroup", "hr", "main", "menu", "nav", "ol", "p", "pre", "section", "table", "ul"
    ]

    static func parse(_ html: String, baseURL: URL? = nil) -> HTMLNode {
        let root = HTMLNode(kind: .document, baseURL: baseURL)
        guard !html.isEmpty else { return root }

        var stack: [HTMLNode] = [root]
        var didApplyBaseHref = false
        let scalars = Array(html.unicodeScalars)
        let n = scalars.count
        var i = 0

        @inline(__always)
        func charAt(_ idx: Int) -> UnicodeScalar { scalars[idx] }

        @inline(__always)
        func isASCIIAlpha(_ s: UnicodeScalar) -> Bool {
            (s.value >= 65 && s.value <= 90) || (s.value >= 97 && s.value <= 122)
        }

        @inline(__always)
        func isTagNameChar(_ s: UnicodeScalar) -> Bool {
            isASCIIAlpha(s) || (s.value >= 48 && s.value <= 57) || s == "-" || s == "_" || s == ":"
        }

        @inline(__always)
        func isSpace(_ s: UnicodeScalar) -> Bool {
            s == " " || s == "\t" || s == "\n" || s == "\r" || s.value == 12
        }

        func slice(_ a: Int, _ b: Int) -> String {
            guard a < b else { return "" }
            var view = String.UnicodeScalarView()
            view.reserveCapacity(b - a)
            for k in a..<b { view.append(scalars[k]) }
            return String(view)
        }

        func appendText(_ raw: String) {
            guard !raw.isEmpty else { return }
            let decoded = decodeEntities(raw)
            guard !decoded.isEmpty else { return }
            let parent = stack.last ?? root
            let node = HTMLNode(kind: .text(decoded), parent: parent)
            parent.children.append(node)
        }

        while i < n {
            if charAt(i) != "<" {
                let start = i
                while i < n && charAt(i) != "<" { i += 1 }
                appendText(slice(start, i))
                continue
            }

            // Comment <!-- ... -->
            if i + 3 < n && charAt(i + 1) == "!" && charAt(i + 2) == "-" && charAt(i + 3) == "-" {
                i += 4
                while i + 2 < n {
                    if charAt(i) == "-" && charAt(i + 1) == "-" && charAt(i + 2) == ">" {
                        i += 3
                        break
                    }
                    i += 1
                }
                if i + 2 >= n { i = n }
                continue
            }

            // CDATA <![CDATA[ ... ]]>
            if i + 8 < n && charAt(i + 1) == "!" && slice(i + 2, i + 9).uppercased() == "[CDATA[" {
                i += 9
                let start = i
                while i + 2 < n {
                    if charAt(i) == "]" && charAt(i + 1) == "]" && charAt(i + 2) == ">" {
                        appendText(slice(start, i))
                        i += 3
                        break
                    }
                    i += 1
                }
                if i + 2 >= n {
                    appendText(slice(start, n))
                    i = n
                }
                continue
            }

            // DOCTYPE / XML processing instruction <! ... > or <? ... >
            if i + 1 < n && (charAt(i + 1) == "!" || charAt(i + 1) == "?") {
                i += 2
                while i < n && charAt(i) != ">" { i += 1 }
                if i < n { i += 1 }
                continue
            }

            // Closing tag </tag>
            if i + 1 < n && charAt(i + 1) == "/" {
                i += 2
                while i < n && isSpace(charAt(i)) { i += 1 }
                let tStart = i
                while i < n && isTagNameChar(charAt(i)) { i += 1 }
                let closeTag = slice(tStart, i).lowercased()
                while i < n && charAt(i) != ">" { i += 1 }
                if i < n { i += 1 }

                if !closeTag.isEmpty, let matchIdx = stack.lastIndex(where: { $0.tagName == closeTag }), matchIdx > 0 {
                    // Never let a stray non-document close tag unwind past <body> or <html>
                    let docBoundary = (closeTag == "body" || closeTag == "html")
                        ? 0
                        : (stack.lastIndex(where: { $0.tagName == "body" || $0.tagName == "html" }) ?? 0)
                    let isStructuralClose: Bool = {
                        switch closeTag {
                        case "div", "section", "article", "main", "header", "footer", "nav", "aside",
                             "ul", "ol", "dl", "form", "figure", "table", "tbody", "thead", "tfoot", "tr", "td", "th", "li",
                             "body", "html":
                            return true
                        default:
                            return false
                        }
                    }()
                    // Only unwind reasonably (avoid broken closing tags destroying the whole doc)
                    if matchIdx > docBoundary && (stack.count - matchIdx <= 12 || isStructuralClose) {
                        stack.removeSubrange(matchIdx..<stack.count)
                    }
                }
                continue
            }

            // Opening tag <tag ...>
            if i + 1 < n && isASCIIAlpha(charAt(i + 1)) {
                i += 1
                let tStart = i
                while i < n && isTagNameChar(charAt(i)) { i += 1 }
                let tag = slice(tStart, i).lowercased()

                var attrs: [String: String] = [:]
                var selfClosing = false

                while i < n {
                    while i < n && isSpace(charAt(i)) { i += 1 }
                    if i >= n { break }
                    if charAt(i) == ">" {
                        i += 1
                        break
                    }
                    if charAt(i) == "/" {
                        if i + 1 < n && charAt(i + 1) == ">" {
                            selfClosing = true
                            i += 2
                            break
                        }
                        i += 1
                        continue
                    }
                    // Recover from stray duplicate quotes before an attribute name (e.g. onerror="..."" alt="...")
                    if charAt(i) == "\"" || charAt(i) == "'" {
                        while i < n && (charAt(i) == "\"" || charAt(i) == "'") { i += 1 }
                        continue
                    }

                    let aStart = i
                    while i < n && !isSpace(charAt(i)) && charAt(i) != "=" && charAt(i) != ">" && charAt(i) != "/" {
                        i += 1
                    }
                    let attrName = slice(aStart, i).lowercased()
                    while i < n && isSpace(charAt(i)) { i += 1 }

                    var attrVal = ""
                    if i < n && charAt(i) == "=" {
                        i += 1
                        while i < n && isSpace(charAt(i)) { i += 1 }
                        if i < n && (charAt(i) == "\"" || charAt(i) == "'") {
                            let quote = charAt(i)
                            i += 1
                            let vStart = i
                            while i < n && charAt(i) != quote { i += 1 }
                            attrVal = decodeEntities(slice(vStart, i))
                            if i < n { i += 1 }
                        } else {
                            let vStart = i
                            while i < n && !isSpace(charAt(i)) && charAt(i) != ">" { i += 1 }
                            attrVal = decodeEntities(slice(vStart, i))
                        }
                    }
                    if !attrName.isEmpty {
                        attrs[attrName] = attrVal
                    }
                }

                // Honor first <base href="..."> for abs: attribute resolution
                if tag == "base" && !didApplyBaseHref,
                   let rawHref = attrs["href"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !rawHref.isEmpty {
                    if let resolvedBase = URL(string: rawHref, relativeTo: root.baseURL)?.absoluteURL ?? URL(string: rawHref) {
                        root.baseURL = resolvedBase
                        didApplyBaseHref = true
                    }
                }

                // HTML5 / JSoup implicit tag auto-closing rules
                if stack.count > 1 {
                    func unwindToFirst(_ targets: Set<String>, stopBoundaries: Set<String>) {
                        for idx in stride(from: stack.count - 1, through: 1, by: -1) {
                            let openTag = stack[idx].tagName
                            if targets.contains(openTag) {
                                stack.removeSubrange(idx..<stack.count)
                                return
                            }
                            if stopBoundaries.contains(openTag) {
                                return
                            }
                        }
                    }

                    if tag == "li" {
                        unwindToFirst(["li"], stopBoundaries: ["ul", "ol", "menu", "dir", "table", "body", "html"])
                    } else if tag == "tr" {
                        unwindToFirst(["tr"], stopBoundaries: ["tbody", "thead", "tfoot", "table", "body", "html"])
                    } else if tag == "td" || tag == "th" {
                        unwindToFirst(["td", "th"], stopBoundaries: ["tr", "tbody", "thead", "tfoot", "table", "body", "html"])
                    } else if tag == "dt" || tag == "dd" {
                        unwindToFirst(["dt", "dd"], stopBoundaries: ["dl", "table", "body", "html"])
                    } else if tag == "option" {
                        unwindToFirst(["option"], stopBoundaries: ["optgroup", "select", "datalist", "body", "html"])
                    } else if tag == "optgroup" {
                        unwindToFirst(["optgroup", "option"], stopBoundaries: ["select", "body", "html"])
                    } else if tag == "a" {
                        unwindToFirst(["a"], stopBoundaries: ["table", "body", "html"])
                    } else if pClosingBlockTags.contains(tag) {
                        unwindToFirst(["p"], stopBoundaries: ["table", "td", "th", "li", "dd", "dt", "body", "html"])
                    } else if autoCloseSameTags.contains(tag), let top = stack.last, top.tagName == tag {
                        stack.removeLast()
                    }
                }

                let parent = stack.last ?? root
                let elem = HTMLNode(kind: .element(tag: tag), attributes: attrs, parent: parent)
                parent.children.append(elem)

                // Raw text elements (<script>, <style>) — strict HTML5 §13.2.5.6 raw-text scan to matching close tag
                // (Never lex JS quotes/comments/regexes in HTML tokenizer: JS regexes like `/[^'"]/` or minified `//` comments must NEVER swallow `</script>`!)
                if (tag == "script" || tag == "style") && !selfClosing {
                    let closeNeedle = "</\(tag)"
                    let rawStart = i
                    var foundClose = false
                    while i < n {
                        let c = charAt(i)
                        if c == "<", i + closeNeedle.count < n,
                           slice(i, i + closeNeedle.count).lowercased() == closeNeedle {
                            let boundary = charAt(i + closeNeedle.count)
                            if boundary == ">" || boundary == "/" || isSpace(boundary) {
                                let rawText = slice(rawStart, i)
                                if !rawText.isEmpty {
                                    elem.children.append(HTMLNode(kind: .text(rawText), parent: elem))
                                }
                                while i < n && charAt(i) != ">" { i += 1 }
                                if i < n { i += 1 }
                                foundClose = true
                                break
                            }
                        }
                        i += 1
                    }
                    if !foundClose {
                        let rawText = slice(rawStart, n)
                        if !rawText.isEmpty {
                            elem.children.append(HTMLNode(kind: .text(rawText), parent: elem))
                        }
                        i = n
                    }
                    continue
                }

                if !selfClosing && !voidTags.contains(tag) {
                    stack.append(elem)
                }
                continue
            }

            // Stray '<' character
            appendText("<")
            i += 1
        }

        return root
    }

    static func decodeEntities(_ input: String) -> String {
        guard input.contains("&") else { return input }
        var out = ""
        out.reserveCapacity(input.count)
        var idx = input.startIndex
        while idx < input.endIndex {
            let ch = input[idx]
            if ch == "&", let semi = input[idx...].firstIndex(of: ";") {
                let dist = input.distance(from: idx, to: semi)
                if dist >= 2 && dist <= 32 {
                    let entity = String(input[input.index(after: idx)..<semi])
                    if let decoded = decodeSingleEntity(entity) {
                        out.append(decoded)
                        idx = input.index(after: semi)
                        continue
                    }
                }
            }
            out.append(ch)
            idx = input.index(after: idx)
        }
        return out
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "#39": "'", "nbsp": " ",
        "ndash": "–", "mdash": "—", "hellip": "…", "laquo": "«", "raquo": "»",
        "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "copy": "©", "reg": "®",
        "trade": "™", "deg": "°", "times": "×", "divide": "÷", "plusmn": "±",
        "bull": "•", "middot": "·", "euro": "€", "pound": "£", "yen": "¥", "cent": "¢",
        "sect": "§", "para": "¶", "larr": "←", "rarr": "→", "uarr": "↑", "darr": "↓",
        "harr": "↔", "hearts": "♥", "spades": "♠", "clubs": "♣", "diams": "♦",
        "agrave": "à", "aacute": "á", "acirc": "â", "atilde": "ã", "auml": "ä", "aring": "å",
        "egrave": "è", "eacute": "é", "ecirc": "ê", "euml": "ë",
        "igrave": "ì", "iacute": "í", "icirc": "î", "iuml": "ï",
        "ograve": "ò", "oacute": "ó", "ocirc": "ô", "otilde": "õ", "ouml": "ö",
        "ugrave": "ù", "uacute": "ú", "ucirc": "û", "uuml": "ü",
        "yacute": "ý", "yuml": "ÿ", "ccedil": "ç", "ntilde": "ñ", "szlig": "ß"
    ]

    private static func decodeSingleEntity(_ entity: String) -> String? {
        if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
            let hex = String(entity.dropFirst(2))
            if let code = UInt32(hex, radix: 16), let scalar = UnicodeScalar(code) {
                return String(scalar)
            }
            return nil
        }
        if entity.hasPrefix("#") {
            let dec = String(entity.dropFirst())
            if let code = UInt32(dec), let scalar = UnicodeScalar(code) {
                return String(scalar)
            }
            return nil
        }
        if let hit = namedEntities[entity] {
            return hit
        }
        let viaGrouper = MediaFolderGrouper.decodeHTMLEntities("&\(entity);")
        return viaGrouper != "&\(entity);" ? viaGrouper : nil
    }

    static func collapseWhitespace(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        var prevSpace = false
        var prevNewlines = 0
        for ch in s {
            if ch == "\n" || ch == "\r" {
                if prevNewlines < 2 && !out.isEmpty {
                    out.append("\n")
                    prevNewlines += 1
                }
                prevSpace = true
            } else if ch.isWhitespace {
                if !prevSpace && !out.isEmpty {
                    out.append(" ")
                    prevSpace = true
                }
            } else {
                out.append(ch)
                prevSpace = false
                prevNewlines = 0
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - CSS Selector Engine (JSoup / Browser-Compatible Subset for Web Sources & vBook JS)

enum CSSSelectorEngine {
    private enum Combinator {
        case descendant      // " "
        case child           // ">"
        case adjacentSibling // "+"
        case generalSibling  // "~"
    }

    private enum AttrOp {
        case exists
        case attrPrefix // [^data-]
        case equals
        case notEquals  // !=
        case prefix     // ^=
        case suffix     // $=
        case contains   // *=
        case dashPrefix // |=
        case wordOrRegex // ~= (CSS whitespace word OR JSoup regex)
    }

    private struct AttrCheck {
        let name: String
        let op: AttrOp
        let value: String
        let caseInsensitive: Bool
    }

    private enum PseudoCheck {
        case firstChild
        case lastChild
        case firstOfType
        case lastOfType
        case onlyChild
        case onlyOfType
        case empty
        case nthChild(Int)
        case nthChildModulo(step: Int, offset: Int)
        case nthOfType(Int)
        case containsText(String)
        case containsOwnText(String)
        case containsDataText(String)
        case contentAny([String])
        case matchesRegex(String, ownOnly: Bool)
        case hasSelector(String)
        case notSelector(String)
    }

    private enum ResultFilter {
        case first
        case last
        case eq(Int)
        case gt(Int)
        case lt(Int)
    }

    private final class RegexCache: @unchecked Sendable {
        private let lock = NSLock()
        private let capacity = 64
        private var store: [String: NSRegularExpression] = [:]

        func regex(for pattern: String) -> NSRegularExpression? {
            lock.lock()
            if let hit = store[pattern] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            guard let compiled = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
                return nil
            }
            lock.lock()
            if store.count >= capacity {
                store.removeAll(keepingCapacity: true)
            }
            store[pattern] = compiled
            lock.unlock()
            return compiled
        }
    }

    private static let regexCache = RegexCache()

    private static func regexMatches(_ pattern: String, in target: String) -> Bool {
        guard !pattern.isEmpty else { return true }
        if let rx = regexCache.regex(for: pattern) {
            let range = NSRange(target.startIndex..<target.endIndex, in: target)
            return rx.firstMatch(in: target, options: [], range: range) != nil
        }
        return false
    }

    private struct SimpleSelector {
        var tag: String? = nil
        var id: String? = nil
        var classes: [String] = []
        var attrs: [AttrCheck] = []
        var pseudos: [PseudoCheck] = []
        var resultFilters: [ResultFilter] = []

        func matches(_ node: HTMLNode) -> Bool {
            guard node.isElement else { return false }
            if let tag, tag != "*" && node.tagName != tag { return false }
            if let id, node.attr("id") != id { return false }
            if !classes.isEmpty {
                for cls in classes where !node.hasClass(cls) { return false }
            }
            for check in attrs {
                if check.op == .attrPrefix {
                    let pfx = check.name.lowercased()
                    let hit = node.attributes.keys.contains { $0.lowercased().hasPrefix(pfx) }
                    if !hit { return false }
                    continue
                }
                let exists = node.attributes.keys.contains { $0.caseInsensitiveCompare(check.name) == .orderedSame }
                if check.op == .notEquals {
                    if exists {
                        let val = node.attr(check.name)
                        let same = check.caseInsensitive
                            ? (val.caseInsensitiveCompare(check.value) == .orderedSame)
                            : (val == check.value)
                        if same { return false }
                    }
                    continue
                }
                if !exists { return false }
                let rawVal = node.attr(check.name)
                let val = check.caseInsensitive ? rawVal.lowercased() : rawVal
                let cmp = check.caseInsensitive ? check.value.lowercased() : check.value
                switch check.op {
                case .exists, .attrPrefix, .notEquals:
                    break
                case .equals:
                    if val != cmp { return false }
                case .prefix:
                    if !val.hasPrefix(cmp) { return false }
                case .suffix:
                    if !val.hasSuffix(cmp) { return false }
                case .contains:
                    if !val.contains(cmp) { return false }
                case .dashPrefix:
                    if val != cmp && !val.hasPrefix(cmp + "-") { return false }
                case .wordOrRegex:
                    let words = val.split(whereSeparator: \.isWhitespace).map(String.init)
                    if !words.contains(cmp) && !CSSSelectorEngine.regexMatches(check.value, in: rawVal) {
                        return false
                    }
                }
            }
            for pseudo in pseudos {
                switch pseudo {
                case .firstChild:
                    guard let sibs = node.parent?.elementChildren, sibs.first === node else { return false }
                case .lastChild:
                    guard let sibs = node.parent?.elementChildren, sibs.last === node else { return false }
                case .firstOfType:
                    guard let sibs = node.parent?.elementChildren.filter({ $0.tagName == node.tagName }),
                          sibs.first === node else { return false }
                case .lastOfType:
                    guard let sibs = node.parent?.elementChildren.filter({ $0.tagName == node.tagName }),
                          sibs.last === node else { return false }
                case .onlyChild:
                    guard let sibs = node.parent?.elementChildren, sibs.count == 1, sibs.first === node else { return false }
                case .onlyOfType:
                    guard let sibs = node.parent?.elementChildren.filter({ $0.tagName == node.tagName }),
                          sibs.count == 1, sibs.first === node else { return false }
                case .empty:
                    let hasContent = node.children.contains { ch in
                        if ch.isRemoved { return false }
                        if ch.isElement { return true }
                        if case .text(let s) = ch.kind { return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                        return false
                    }
                    if hasContent { return false }
                case .nthChild(let n):
                    guard n >= 1, let sibs = node.parent?.elementChildren, n <= sibs.count, sibs[n - 1] === node else { return false }
                case .nthChildModulo(let step, let offset):
                    guard let sibs = node.parent?.elementChildren,
                          let idx = sibs.firstIndex(where: { $0 === node }) else { return false }
                    let pos = idx + 1
                    if step == 0 {
                        if pos != offset { return false }
                    } else if step > 0 {
                        let diff = pos - offset
                        if diff < 0 || diff % step != 0 { return false }
                    } else {
                        let diff = pos - offset
                        if diff > 0 || diff % (-step) != 0 { return false }
                    }
                case .nthOfType(let n):
                    guard n >= 1,
                          let sibs = node.parent?.elementChildren.filter({ $0.tagName == node.tagName }),
                          n <= sibs.count,
                          sibs[n - 1] === node else { return false }
                case .containsText(let needle):
                    if !node.text().localizedCaseInsensitiveContains(needle) { return false }
                case .containsOwnText(let needle):
                    if !node.ownText().localizedCaseInsensitiveContains(needle) { return false }
                case .containsDataText(let needle):
                    if !node.rawDataText().localizedCaseInsensitiveContains(needle) { return false }
                case .contentAny(let needles):
                    let txt = node.text()
                    let rawData = node.rawDataText()
                    let matched = needles.contains { needle in
                        guard !needle.isEmpty else { return false }
                        return txt.localizedCaseInsensitiveContains(needle) || rawData.localizedCaseInsensitiveContains(needle)
                    }
                    if !matched { return false }
                case .matchesRegex(let pat, let ownOnly):
                    let target = ownOnly ? node.ownText() : node.text()
                    if !CSSSelectorEngine.regexMatches(pat, in: target) { return false }
                case .hasSelector(let sub):
                    let trimmedSub = sub.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmedSub.isEmpty else { return false }
                    let hasHit: Bool
                    if trimmedSub.hasPrefix(">") || trimmedSub.hasPrefix("+") || trimmedSub.hasPrefix("~") {
                        hasHit = !CSSSelectorEngine.select(trimmedSub, in: node).isEmpty
                    } else {
                        hasHit = CSSSelectorEngine.selectDescendantsOnlyFirst(trimmedSub, in: node) != nil
                    }
                    if !hasHit { return false }
                case .notSelector(let sub):
                    if CSSSelectorEngine.matchesAny(node: node, rawSelector: sub) { return false }
                }
            }
            return true
        }
    }

    private struct ComplexSelector {
        var parts: [(combinator: Combinator?, simple: SimpleSelector)]

        var hasResultFilters: Bool {
            parts.contains { !$0.simple.resultFilters.isEmpty }
        }

        var hasLeadingSiblingCombinator: Bool {
            guard let c = parts.first?.combinator else { return false }
            return c == .adjacentSibling || c == .generalSibling
        }
    }

    private struct CachedSelectorList {
        let groups: [ComplexSelector]
        let hasComplexFilters: Bool
    }

    private final class SelectorCache: @unchecked Sendable {
        private let lock = NSLock()
        private let capacity = 256
        private var entries: [String: (value: CachedSelectorList, stamp: UInt64)] = [:]
        private var clock: UInt64 = 0

        func get(_ key: String) -> CachedSelectorList? {
            lock.lock()
            defer { lock.unlock() }
            guard var entry = entries[key] else { return nil }
            clock &+= 1
            entry.stamp = clock
            entries[key] = entry
            return entry.value
        }

        func set(_ value: CachedSelectorList, for key: String) {
            lock.lock()
            defer { lock.unlock() }
            clock &+= 1
            if entries[key] == nil && entries.count >= capacity,
               let lruKey = entries.min(by: { $0.value.stamp < $1.value.stamp })?.key {
                entries.removeValue(forKey: lruKey)
            }
            entries[key] = (value, clock)
        }
    }

    private static let selectorCache = SelectorCache()

    private static func cachedParsedGroups(for rawSelector: String) -> CachedSelectorList? {
        let trimmed = rawSelector.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let hit = selectorCache.get(trimmed) {
            return hit
        }
        let groups = splitTopLevel(trimmed, by: ",")
        let parsedGroups = groups.compactMap { parseComplexSelector($0) }
        let hasComplex = parsedGroups.contains { $0.hasResultFilters || $0.hasLeadingSiblingCombinator }
        let list = CachedSelectorList(groups: parsedGroups, hasComplexFilters: hasComplex)
        if trimmed.count <= 512 {
            selectorCache.set(list, for: trimmed)
        }
        return list
    }

    static func matchesAny(node: HTMLNode, rawSelector: String) -> Bool {
        guard node.isElement else { return false }
        guard let cached = cachedParsedGroups(for: rawSelector), !cached.groups.isEmpty else { return false }
        var docRoot = node
        while let p = docRoot.parent { docRoot = p }
        for sel in cached.groups {
            if matchesComplex(node, selector: sel, stopAt: docRoot) {
                return true
            }
        }
        return false
    }

    private static func applyResultFilters(_ nodes: [HTMLNode], filters: [ResultFilter]) -> [HTMLNode] {
        var current = nodes
        for f in filters {
            guard !current.isEmpty else { return [] }
            switch f {
            case .first:
                current = [current[0]]
            case .last:
                current = [current[current.count - 1]]
            case .eq(let idx):
                current = (idx >= 0 && idx < current.count) ? [current[idx]] : []
            case .gt(let idx):
                let start = max(0, idx + 1)
                current = start < current.count ? Array(current[start...]) : []
            case .lt(let idx):
                let end = min(current.count, max(0, idx))
                current = end > 0 ? Array(current[..<end]) : []
            }
        }
        return current
    }

    private static func selectComplexWithFilters(_ sel: ComplexSelector, in root: HTMLNode) -> [HTMLNode] {
        var currentSet: [HTMLNode] = [root]
        for (idx, part) in sel.parts.enumerated() {
            var next: [HTMLNode] = []
            var seen = Set<ObjectIdentifier>()
            let comb = part.combinator ?? .descendant

            func collectDescendants(of base: HTMLNode, includeBaseIfFirst: Bool) {
                if includeBaseIfFirst && base.isElement {
                    if part.simple.matches(base), seen.insert(ObjectIdentifier(base)).inserted {
                        next.append(base)
                    }
                }
                for ch in base.children where ch.isElement {
                    if part.simple.matches(ch), seen.insert(ObjectIdentifier(ch)).inserted {
                        next.append(ch)
                    }
                    collectDescendants(of: ch, includeBaseIfFirst: false)
                }
            }

            for base in currentSet {
                switch comb {
                case .descendant:
                    collectDescendants(of: base, includeBaseIfFirst: idx == 0 && part.combinator == nil)
                case .child:
                    for ch in base.children where ch.isElement {
                        if part.simple.matches(ch), seen.insert(ObjectIdentifier(ch)).inserted {
                            next.append(ch)
                        }
                    }
                case .adjacentSibling:
                    if let sibs = base.parent?.elementChildren,
                       let pos = sibs.firstIndex(where: { $0 === base }),
                       pos + 1 < sibs.count {
                        let cand = sibs[pos + 1]
                        if part.simple.matches(cand), seen.insert(ObjectIdentifier(cand)).inserted {
                            next.append(cand)
                        }
                    }
                case .generalSibling:
                    if let sibs = base.parent?.elementChildren,
                       let pos = sibs.firstIndex(where: { $0 === base }),
                       pos + 1 < sibs.count {
                        for k in (pos + 1)..<sibs.count {
                            let cand = sibs[k]
                            if part.simple.matches(cand), seen.insert(ObjectIdentifier(cand)).inserted {
                                next.append(cand)
                            }
                        }
                    }
                }
            }
            currentSet = part.simple.resultFilters.isEmpty ? next : applyResultFilters(next, filters: part.simple.resultFilters)
            if currentSet.isEmpty { return [] }
        }
        return currentSet
    }

    private static func selectDescendantsOnlyFirst(_ rawSelector: String, in root: HTMLNode) -> HTMLNode? {
        guard let cached = cachedParsedGroups(for: rawSelector), !cached.groups.isEmpty else { return nil }
        let parsedGroups = cached.groups
        if cached.hasComplexFilters {
            return select(rawSelector, in: root).first { $0 !== root }
        }
        func visitFirst(_ node: HTMLNode) -> HTMLNode? {
            for child in node.children where child.isElement {
                for sel in parsedGroups {
                    if matchesComplex(child, selector: sel, stopAt: root) {
                        return child
                    }
                }
                if let hit = visitFirst(child) {
                    return hit
                }
            }
            return nil
        }
        return visitFirst(root)
    }

    static func selectFirst(_ rawSelector: String, in root: HTMLNode) -> HTMLNode? {
        guard let cached = cachedParsedGroups(for: rawSelector), !cached.groups.isEmpty else { return nil }
        let parsedGroups = cached.groups

        if cached.hasComplexFilters {
            return select(rawSelector, in: root).first
        }

        if root.isElement {
            for sel in parsedGroups where sel.parts.first?.combinator == nil {
                if matchesComplex(root, selector: sel, stopAt: root) {
                    return root
                }
            }
        }

        func visitFirst(_ node: HTMLNode) -> HTMLNode? {
            for child in node.children where child.isElement {
                for sel in parsedGroups {
                    if matchesComplex(child, selector: sel, stopAt: root) {
                        return child
                    }
                }
                if let hit = visitFirst(child) {
                    return hit
                }
            }
            return nil
        }
        return visitFirst(root)
    }

    static func select(_ rawSelector: String, in root: HTMLNode) -> [HTMLNode] {
        guard let cached = cachedParsedGroups(for: rawSelector), !cached.groups.isEmpty else { return [] }
        let parsedGroups = cached.groups

        if cached.hasComplexFilters {
            var results: [HTMLNode] = []
            var seenIDs = Set<ObjectIdentifier>()
            for sel in parsedGroups {
                let hits: [HTMLNode]
                if sel.hasResultFilters || sel.hasLeadingSiblingCombinator {
                    hits = selectComplexWithFilters(sel, in: root)
                } else {
                    var sub: [HTMLNode] = []
                    if root.isElement && sel.parts.first?.combinator == nil && matchesComplex(root, selector: sel, stopAt: root) {
                        sub.append(root)
                    }
                    func visitSub(_ node: HTMLNode) {
                        for ch in node.children where ch.isElement {
                            if matchesComplex(ch, selector: sel, stopAt: root) {
                                sub.append(ch)
                            }
                            visitSub(ch)
                        }
                    }
                    visitSub(root)
                    hits = sub
                }
                for h in hits where seenIDs.insert(ObjectIdentifier(h)).inserted {
                    results.append(h)
                }
            }
            return results
        }

        var results: [HTMLNode] = []
        var seenIDs = Set<ObjectIdentifier>()

        if root.isElement {
            for sel in parsedGroups where sel.parts.first?.combinator == nil {
                if matchesComplex(root, selector: sel, stopAt: root) {
                    if seenIDs.insert(ObjectIdentifier(root)).inserted {
                        results.append(root)
                    }
                    break
                }
            }
        }

        func visit(_ node: HTMLNode) {
            for child in node.children where child.isElement {
                for sel in parsedGroups {
                    if matchesComplex(child, selector: sel, stopAt: root) {
                        let oid = ObjectIdentifier(child)
                        if seenIDs.insert(oid).inserted {
                            results.append(child)
                        }
                        break
                    }
                }
                visit(child)
            }
        }
        visit(root)
        return results
    }

    private static func matchesComplex(_ node: HTMLNode, selector: ComplexSelector, stopAt: HTMLNode) -> Bool {
        guard !selector.parts.isEmpty else { return false }
        return matchStep(node: node, index: selector.parts.count - 1, parts: selector.parts, stopAt: stopAt)
    }

    private static func matchStep(
        node: HTMLNode,
        index: Int,
        parts: [(combinator: Combinator?, simple: SimpleSelector)],
        stopAt: HTMLNode
    ) -> Bool {
        let current = parts[index]
        guard current.simple.matches(node) else { return false }
        if index == 0 {
            if current.combinator == .child {
                return node.parent === stopAt
            }
            return true
        }
        if node === stopAt {
            return false
        }
        guard let comb = current.combinator else { return true }

        switch comb {
        case .child:
            guard let parent = node.parent else { return false }
            if parent === stopAt && !stopAt.isElement { return false }
            return matchStep(node: parent, index: index - 1, parts: parts, stopAt: stopAt)

        case .descendant:
            var cur = node.parent
            while let anc = cur {
                if anc.isElement && matchStep(node: anc, index: index - 1, parts: parts, stopAt: stopAt) {
                    return true
                }
                if anc === stopAt { break }
                cur = anc.parent
            }
            return false

        case .adjacentSibling:
            guard let sibs = node.parent?.elementChildren,
                  let pos = sibs.firstIndex(where: { $0 === node }),
                  pos > 0 else { return false }
            return matchStep(node: sibs[pos - 1], index: index - 1, parts: parts, stopAt: stopAt)

        case .generalSibling:
            guard let sibs = node.parent?.elementChildren,
                  let pos = sibs.firstIndex(where: { $0 === node }),
                  pos > 0 else { return false }
            for k in stride(from: pos - 1, through: 0, by: -1) {
                if matchStep(node: sibs[k], index: index - 1, parts: parts, stopAt: stopAt) {
                    return true
                }
            }
            return false
        }
    }

    private static func splitTopLevel(_ s: String, by sep: Character) -> [String] {
        var out: [String] = []
        var cur = ""
        var bracketDepth = 0
        var parenDepth = 0
        var quote: Character? = nil
        var escaped = false
        for ch in s {
            if escaped {
                cur.append(ch)
                escaped = false
                continue
            }
            if ch == "\\" {
                cur.append(ch)
                escaped = true
                continue
            }
            if let q = quote {
                cur.append(ch)
                if ch == q { quote = nil }
                continue
            }
            if ch == "\"" || ch == "'" {
                quote = ch
                cur.append(ch)
            } else if ch == "[" {
                bracketDepth += 1
                cur.append(ch)
            } else if ch == "]" {
                bracketDepth = max(0, bracketDepth - 1)
                cur.append(ch)
            } else if ch == "(" {
                parenDepth += 1
                cur.append(ch)
            } else if ch == ")" {
                parenDepth = max(0, parenDepth - 1)
                cur.append(ch)
            } else if ch == sep && bracketDepth == 0 && parenDepth == 0 {
                let t = cur.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { out.append(t) }
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        let t = cur.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { out.append(t) }
        return out
    }

    private static func parseComplexSelector(_ raw: String) -> ComplexSelector? {
        let chars = Array(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        let n = chars.count
        var i = 0
        var parts: [(combinator: Combinator?, simple: SimpleSelector)] = []
        var pendingCombinator: Combinator? = nil

        while i < n {
            var sawSpace = false
            while i < n && chars[i].isWhitespace {
                sawSpace = true
                i += 1
            }
            if i >= n { break }

            if chars[i] == ">" || chars[i] == "+" || chars[i] == "~" {
                switch chars[i] {
                case ">": pendingCombinator = .child
                case "+": pendingCombinator = .adjacentSibling
                default: pendingCombinator = .generalSibling
                }
                i += 1
                while i < n && chars[i].isWhitespace { i += 1 }
                continue
            }
            if sawSpace && !parts.isEmpty && pendingCombinator == nil {
                pendingCombinator = .descendant
            }

            // Read one simple selector chunk until unquoted top-level whitespace or combinator
            let start = i
            var bDepth = 0
            var pDepth = 0
            var quote: Character? = nil
            while i < n {
                let c = chars[i]
                if c == "\\", i + 1 < n {
                    i += 2
                    continue
                }
                if let q = quote {
                    if c == q { quote = nil }
                    i += 1
                    continue
                }
                if c == "\"" || c == "'" { quote = c; i += 1; continue }
                if c == "[" { bDepth += 1; i += 1; continue }
                if c == "]" { bDepth = max(0, bDepth - 1); i += 1; continue }
                if c == "(" { pDepth += 1; i += 1; continue }
                if c == ")" { pDepth = max(0, pDepth - 1); i += 1; continue }
                if bDepth == 0 && pDepth == 0 && (c.isWhitespace || c == ">" || c == "+" || c == "~") {
                    break
                }
                i += 1
            }
            let token = String(chars[start..<i])
            guard !token.isEmpty else { break }
            let simple = parseSimpleSelector(token)
            let comb: Combinator? = parts.isEmpty ? pendingCombinator : (pendingCombinator ?? .descendant)
            parts.append((combinator: comb, simple: simple))
            pendingCombinator = nil
        }

        return parts.isEmpty ? nil : ComplexSelector(parts: parts)
    }

    private static func parseSimpleSelector(_ raw: String) -> SimpleSelector {
        var sel = SimpleSelector()
        let chars = Array(raw)
        let n = chars.count
        var i = 0

        func readIdent() -> String {
            var out = ""
            while i < n {
                let c = chars[i]
                if c == "\\", i + 1 < n {
                    out.append(chars[i + 1])
                    i += 2
                } else if c.isLetter || c.isNumber || c == "-" || c == "_" || c == "*" {
                    out.append(c)
                    i += 1
                } else {
                    break
                }
            }
            return out
        }

        // Optional leading tag name or '*'
        if i < n && (chars[i].isLetter || chars[i] == "*") {
            let t = readIdent().lowercased()
            if !t.isEmpty { sel.tag = t }
        }

        while i < n {
            let c = chars[i]
            if c == "#" {
                i += 1
                let idVal = readIdent()
                if !idVal.isEmpty { sel.id = idVal }
            } else if c == "." {
                i += 1
                let clsVal = readIdent()
                if !clsVal.isEmpty { sel.classes.append(clsVal) }
            } else if c == "[" {
                i += 1
                let start = i
                var q: Character? = nil
                var bDepth = 1
                while i < n && bDepth > 0 {
                    let ch = chars[i]
                    if ch == "\\", i + 1 < n {
                        i += 2
                        continue
                    }
                    if let curQ = q {
                        if ch == curQ { q = nil }
                    } else if ch == "\"" || ch == "'" {
                        q = ch
                    } else if ch == "[" {
                        bDepth += 1
                    } else if ch == "]" {
                        bDepth -= 1
                        if bDepth == 0 { break }
                    }
                    i += 1
                }
                let inside = String(chars[start..<i]).trimmingCharacters(in: .whitespaces)
                if i < n && chars[i] == "]" { i += 1 }
                if let check = parseAttrCheck(inside) {
                    sel.attrs.append(check)
                }
            } else if c == ":" {
                i += 1
                if i < n && chars[i] == ":" { i += 1 } // ignore ::pseudo-element prefix
                let pName = readIdent().lowercased()
                var pArg: String? = nil
                if i < n && chars[i] == "(" {
                    i += 1
                    let aStart = i
                    var depth = 1
                    var q: Character? = nil
                    while i < n && depth > 0 {
                        let ch = chars[i]
                        if ch == "\\", i + 1 < n {
                            i += 2
                            continue
                        }
                        if let curQ = q {
                            if ch == curQ { q = nil }
                        } else if ch == "\"" || ch == "'" {
                            q = ch
                        } else if ch == "(" {
                            depth += 1
                        } else if ch == ")" {
                            depth -= 1
                            if depth == 0 { break }
                        }
                        i += 1
                    }
                    pArg = String(chars[aStart..<i]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if i < n && chars[i] == ")" { i += 1 }
                }
                switch pName {
                case "first-child":
                    sel.pseudos.append(.firstChild)
                case "first":
                    sel.resultFilters.append(.first)
                case "last-child":
                    sel.pseudos.append(.lastChild)
                case "last":
                    sel.resultFilters.append(.last)
                case "first-of-type":
                    sel.pseudos.append(.firstOfType)
                case "last-of-type":
                    sel.pseudos.append(.lastOfType)
                case "only-child":
                    sel.pseudos.append(.onlyChild)
                case "only-of-type":
                    sel.pseudos.append(.onlyOfType)
                case "empty":
                    sel.pseudos.append(.empty)
                case "nth-child":
                    if let arg = pArg?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                        if arg == "odd" {
                            sel.pseudos.append(.nthChildModulo(step: 2, offset: 1))
                        } else if arg == "even" {
                            sel.pseudos.append(.nthChildModulo(step: 2, offset: 0))
                        } else if let num = Int(arg) {
                            sel.pseudos.append(.nthChild(num))
                        } else if let nRange = arg.range(of: "n") {
                            let aPart = arg[..<nRange.lowerBound].trimmingCharacters(in: .whitespaces)
                            let bPart = arg[nRange.upperBound...].replacingOccurrences(of: " ", with: "")
                            let step: Int = {
                                if aPart.isEmpty || aPart == "+" { return 1 }
                                if aPart == "-" { return -1 }
                                return Int(aPart) ?? 1
                            }()
                            let off = bPart.isEmpty ? 0 : (Int(bPart) ?? 0)
                            if step != 0 || off > 0 {
                                sel.pseudos.append(.nthChildModulo(step: step, offset: off))
                            }
                        }
                    }
                case "nth-of-type":
                    if let arg = pArg, let num = Int(arg) {
                        sel.pseudos.append(.nthOfType(num))
                    }
                case "eq":
                    if let arg = pArg, let idx = Int(arg), idx >= 0 {
                        sel.resultFilters.append(.eq(idx))
                    }
                case "gt":
                    if let arg = pArg, let idx = Int(arg) {
                        sel.resultFilters.append(.gt(idx))
                    }
                case "lt":
                    if let arg = pArg, let idx = Int(arg) {
                        sel.resultFilters.append(.lt(idx))
                    }
                case "contains":
                    if let arg = pArg {
                        let unquoted = stripMatchingQuotes(arg)
                        if !unquoted.isEmpty { sel.pseudos.append(.containsText(unquoted)) }
                    }
                case "containsown":
                    if let arg = pArg {
                        let unquoted = stripMatchingQuotes(arg)
                        if !unquoted.isEmpty { sel.pseudos.append(.containsOwnText(unquoted)) }
                    }
                case "containsdata":
                    if let arg = pArg {
                        let unquoted = stripMatchingQuotes(arg)
                        if !unquoted.isEmpty { sel.pseudos.append(.containsDataText(unquoted)) }
                    }
                case "content":
                    if let arg = pArg {
                        let unquoted = stripMatchingQuotes(arg)
                        let parts = unquoted.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        if !parts.isEmpty {
                            sel.pseudos.append(.contentAny(parts))
                        }
                    }
                case "matches":
                    if let arg = pArg {
                        let unquoted = stripMatchingQuotes(arg)
                        if !unquoted.isEmpty { sel.pseudos.append(.matchesRegex(unquoted, ownOnly: false)) }
                    }
                case "matchesown":
                    if let arg = pArg {
                        let unquoted = stripMatchingQuotes(arg)
                        if !unquoted.isEmpty { sel.pseudos.append(.matchesRegex(unquoted, ownOnly: true)) }
                    }
                case "has":
                    if let arg = pArg, !arg.isEmpty {
                        sel.pseudos.append(.hasSelector(arg))
                    }
                case "not":
                    if let arg = pArg, !arg.isEmpty {
                        sel.pseudos.append(.notSelector(arg))
                    }
                default:
                    break
                }
            } else {
                i += 1
            }
        }
        return sel
    }

    private static func stripMatchingQuotes(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count >= 2, let q = t.first, (q == "\"" || q == "'"), t.last == q {
            let inner = String(t.dropFirst().dropLast())
            guard inner.contains("\\") else { return inner }
            var out = ""
            out.reserveCapacity(inner.count)
            var idx = inner.startIndex
            while idx < inner.endIndex {
                let ch = inner[idx]
                if ch == "\\" {
                    let nextIdx = inner.index(after: idx)
                    if nextIdx < inner.endIndex {
                        let next = inner[nextIdx]
                        if next == "\\" || next == q {
                            out.append(next)
                            idx = inner.index(after: nextIdx)
                            continue
                        }
                    }
                }
                out.append(ch)
                idx = inner.index(after: idx)
            }
            return out
        }
        return t
    }

    private static func parseAttrCheck(_ raw: String) -> AttrCheck? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("^") && !trimmed.contains("=") {
            let pfx = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
            guard !pfx.isEmpty else { return nil }
            return AttrCheck(name: pfx, op: .attrPrefix, value: "", caseInsensitive: false)
        }
        var inQuote: Character? = nil
        var eqIdx: String.Index? = nil
        var cur = trimmed.startIndex
        while cur < trimmed.endIndex {
            let ch = trimmed[cur]
            if let q = inQuote {
                if ch == q { inQuote = nil }
            } else if ch == "\"" || ch == "'" {
                inQuote = ch
            } else if ch == "=" {
                eqIdx = cur
                break
            }
            cur = trimmed.index(after: cur)
        }
        if let eq = eqIdx {
            var opStart = eq
            var op: AttrOp = .equals
            if eq > trimmed.startIndex {
                let prev = trimmed.index(before: eq)
                switch trimmed[prev] {
                case "^": op = .prefix; opStart = prev
                case "$": op = .suffix; opStart = prev
                case "*": op = .contains; opStart = prev
                case "~": op = .wordOrRegex; opStart = prev
                case "|": op = .dashPrefix; opStart = prev
                case "!": op = .notEquals; opStart = prev
                default: break
                }
            }
            let name = String(trimmed[..<opStart]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            var rhs = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            var caseInsensitive = false
            // Detect CSS4 `[attr="val" i]` / `[attr='val' i]` / `[attr=val i]`
            if rhs.count >= 3,
               (rhs.hasSuffix(" i") || rhs.hasSuffix(" I") || rhs.hasSuffix("\ti") || rhs.hasSuffix("\tI")) {
                let withoutFlag = String(rhs.dropLast(2)).trimmingCharacters(in: .whitespaces)
                if !withoutFlag.isEmpty {
                    rhs = withoutFlag
                    caseInsensitive = true
                }
            }
            let val = stripMatchingQuotes(rhs)
            return AttrCheck(name: name, op: op, value: val, caseInsensitive: caseInsensitive)
        }
        return AttrCheck(name: trimmed, op: .exists, value: "", caseInsensitive: false)
    }
}

// MARK: - First-Class CSS-Selector Web Scraper Engine + Live Site Auto-Inspector

struct WebScrapeTestResult: Sendable {
    var statusCode: Int
    var pageTitle: String
    var items: [CatalogItem]
    var suggestedItemSelector: String?
    var suggestedTitleSelector: String?
    var suggestedLinkSelector: String?
    var suggestedCoverSelector: String?
    var detectedStreams: [String]
    var errorMessage: String?
}

enum CSSWebScraperEngine {
    /// Extracts items from HTML using CSS selectors (primary) OR automatic smart card detection (when no selector is set).
    static func extractItems(
        html: String,
        originURL: URL,
        upstreamID: String,
        config: JSONValue,
        defaultKind: MediaKind
    ) -> [CatalogItem] {
        let doc = HTMLParser.parse(html, baseURL: originURL)
        let itemSelector = (config["itemSelector"]?.string ?? config["cssItem"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let titleSelector = (config["titleSelector"]?.string ?? config["cssTitle"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let linkSelector = (config["linkSelector"]?.string ?? config["cssLink"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let coverSelector = (config["coverSelector"]?.string ?? config["cssCover"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let coverAttr = (config["coverAttr"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let synopsisSelector = (config["synopsisSelector"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let badgeSelector = (config["badgeSelector"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let genreSelector = (config["genreSelector"]?.string ?? config["cssGenre"]?.string ?? ".genres a, .genre a, .tags a, .category a").trimmingCharacters(in: .whitespacesAndNewlines)
        let detailMode = config["detailURLMode"]?.bool ?? true

        let nodes: [HTMLNode]
        if !itemSelector.isEmpty {
            nodes = doc.select(itemSelector)
        } else {
            nodes = autoDetectCardNodes(in: doc)
        }

        struct CoalescedWebCard {
            var canonicalHref: String
            var rawTitle: String
            var coverURL: String?
            var synopsis: String?
            var badge: String?
            var cardGenres: [String]
        }

        var coalescedOrder: [String] = []
        var coalescedByHref: [String: CoalescedWebCard] = [:]

        for card in nodes {
            if LiveMangaSourceEngine.isCommentOrUserChromeNode(card, stopAt: doc) {
                continue
            }
            let candidateAnchors: [HTMLNode] = {
                if !linkSelector.isEmpty {
                    let matched = card.select(linkSelector)
                    if !matched.isEmpty { return matched }
                    return card.tagName == "a" ? [card] : []
                }
                if card.tagName == "a" { return [card] }
                return card.select("a[href]")
            }()
            guard !candidateAnchors.isEmpty else { continue }

            var validAnchors: [(node: HTMLNode, canonicalURL: String)] = []
            for a in candidateAnchors {
                if LiveMangaSourceEngine.isCommentOrUserChromeNode(a, stopAt: card) { continue }
                let rawHref = a.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !rawHref.isEmpty,
                      !rawHref.hasPrefix("#"),
                      !rawHref.lowercased().hasPrefix("javascript:"),
                      !LiveMangaSourceEngine.isPreCanonicalRejectedWorkHref(rawHref),
                      let resolvedRaw = DynamicAPIMapper.resolveAssetURL(rawHref, baseURL: nil, fallbackOrigin: originURL),
                      !LiveMangaSourceEngine.isPreCanonicalRejectedWorkHref(resolvedRaw) else {
                    continue
                }
                let canonical = LiveMangaSourceEngine.canonicalizeWorkURLString(resolvedRaw)
                guard !canonical.isEmpty else { continue }
                validAnchors.append((a, canonical))
            }
            guard let primaryURL = validAnchors.first?.canonicalURL else { continue }
            let matchingAnchors = validAnchors.filter { $0.canonicalURL == primaryURL }.map(\.node)

            // Title resolution (ignoring user/author/uploader/avatar/comment subtrees and deprioritizing chapter/CTA labels)
            var bestCardTitle = ""
            func considerTitle(_ candidate: String) {
                bestCardTitle = LiveMangaSourceEngine.pickBetterWorkTitle(existing: bestCardTitle, candidate: candidate)
            }

            if !titleSelector.isEmpty {
                for tn in card.select(titleSelector) where !LiveMangaSourceEngine.isInvalidTitleSubtreeNode(tn, stopAt: card) {
                    considerTitle(tn.text())
                    considerTitle(tn.attr("title"))
                }
            }
            for h in card.select(".film-name a, .film-name, figcaption h3 a, h1, h2, h3, h4, .story-title, .comic-title, .title a, .title, [class*='title'] a") {
                if LiveMangaSourceEngine.isInvalidTitleSubtreeNode(h, stopAt: card) { continue }
                considerTitle(h.text())
                considerTitle(h.attr("title"))
            }
            for a in matchingAnchors {
                considerTitle(a.attr("title"))
                considerTitle(a.attr("aria-label"))
                let lt = a.text()
                if lt.count >= 2 && lt.count <= 140 {
                    considerTitle(lt)
                }
            }
            if bestCardTitle.isEmpty, let alt = card.selectFirst("img")?.attr("alt"), !alt.isEmpty {
                considerTitle(alt)
            }

            // Universal cover resolution (`<img>`, `<picture><source>`, `/_next/image?url=...`, and CSS `background-image: url(...)` / `data-bg`)
            let resolvedCover: String? = {
                if !coverSelector.isEmpty, let nested = card.selectFirst(coverSelector) {
                    if let raw = resolveImageSrc(from: nested, preferredAttr: coverAttr),
                       let abs = DynamicAPIMapper.resolveAssetURL(raw, baseURL: nil, fallbackOrigin: originURL) {
                        return LiveMangaSourceEngine.unwrapNextImageURLIfNeeded(abs, relativeTo: originURL)
                    }
                    if let bg = LiveMangaSourceEngine.extractBackgroundImageURL(from: nested, relativeTo: originURL) {
                        return bg
                    }
                }
                if !coverAttr.isEmpty, let img = (card.tagName == "img" ? card : card.selectFirst("img")),
                   let raw = resolveImageSrc(from: img, preferredAttr: coverAttr),
                   let abs = DynamicAPIMapper.resolveAssetURL(raw, baseURL: nil, fallbackOrigin: originURL) {
                    return LiveMangaSourceEngine.unwrapNextImageURLIfNeeded(abs, relativeTo: originURL)
                }
                return LiveMangaSourceEngine.extractCardCoverURL(from: card, relativeTo: originURL)
            }()

            let synopsis = synopsisSelector.isEmpty ? nil : card.selectFirst(synopsisSelector)?.text()
            let badge = badgeSelector.isEmpty ? nil : card.selectFirst(badgeSelector)?.text()
            let rawGenres: [String] = genreSelector.isEmpty ? [] : card.select(genreSelector)
                .map { $0.text().trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.count >= 2 && $0.count <= 26 }
            let cardGenres = rawGenres.isEmpty ? [] : MovieGenreNormalizer.enrichCinemaGenres(baseGenres: rawGenres, kind: defaultKind)

            if var existing = coalescedByHref[primaryURL] {
                existing.rawTitle = LiveMangaSourceEngine.pickBetterWorkTitle(existing: existing.rawTitle, candidate: bestCardTitle)
                if existing.coverURL == nil, let resolvedCover {
                    existing.coverURL = resolvedCover
                }
                if (existing.synopsis?.isEmpty ?? true), let synopsis, !synopsis.isEmpty {
                    existing.synopsis = synopsis
                }
                if (existing.badge?.isEmpty ?? true), let badge, !badge.isEmpty {
                    existing.badge = badge
                }
                if existing.cardGenres.isEmpty && !cardGenres.isEmpty {
                    existing.cardGenres = cardGenres
                }
                coalescedByHref[primaryURL] = existing
            } else {
                coalescedOrder.append(primaryURL)
                coalescedByHref[primaryURL] = CoalescedWebCard(
                    canonicalHref: primaryURL,
                    rawTitle: bestCardTitle,
                    coverURL: resolvedCover,
                    synopsis: synopsis,
                    badge: badge,
                    cardGenres: cardGenres
                )
            }
            if coalescedOrder.count >= 140 { break }
        }

        var items: [CatalogItem] = []
        for (idx, href) in coalescedOrder.enumerated() {
            guard let entry = coalescedByHref[href] else { continue }
            let rawTitle = entry.rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard rawTitle.count >= 2 else { continue }
            let isDirectStream = isDirectPlayableMediaURL(entry.canonicalHref)
            let useDetail = detailMode && !isDirectStream
            let hash = String(StableHash.sha256Hex(of: entry.canonicalHref).prefix(10))

            items.append(CatalogItem(
                id: "\(upstreamID)-css-\(hash)-\(idx)",
                title: rawTitle,
                subtitle: originURL.host ?? "Trang Web",
                kind: defaultKind,
                symbol: defaultKind.symbol,
                streamURL: useDetail ? nil : entry.canonicalHref,
                coverURL: entry.coverURL,
                synopsis: (entry.synopsis?.isEmpty == false) ? entry.synopsis : nil,
                genres: entry.cardGenres,
                badge: (entry.badge?.isEmpty == false) ? String(entry.badge!.prefix(18)) : nil,
                seriesID: useDetail ? "\(upstreamID)-\(hash)" : nil,
                seriesTitle: useDetail ? rawTitle : nil,
                detailURL: useDetail ? entry.canonicalHref : nil
            ))
            if items.count >= 120 { break }
        }

        return items
    }

    private static func originString(for url: URL) -> String? {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        comps.path = ""
        comps.query = nil
        comps.fragment = nil
        return comps.url?.absoluteString
    }

    private static func configuredWebRequest(url: URL, config: JSONValue, refererURL: URL? = nil) -> URLRequest {
        var req = URLRequest(url: url)
        req.timeoutInterval = 14
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        if let hdrObj = config["headers"]?.object {
            for (k, v) in hdrObj {
                if let s = v.stringified, !s.isEmpty { req.setValue(s, forHTTPHeaderField: k) }
            }
        }
        if req.value(forHTTPHeaderField: "Referer") == nil {
            if let refererURL {
                req.setValue(refererURL.absoluteString, forHTTPHeaderField: "Referer")
            } else if let origin = originString(for: url) {
                req.setValue(origin + "/", forHTTPHeaderField: "Referer")
            }
        }
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        return req
    }

    private static func registerImageHeaders(for imageURLs: [String], originURL: URL, config: JSONValue) {
        let fullReferer: String = {
            var comps = URLComponents(url: originURL, resolvingAgainstBaseURL: false)
            comps?.fragment = nil
            if let full = comps?.url?.absoluteString, !full.isEmpty {
                return full
            }
            return (originString(for: originURL) ?? originURL.absoluteString)
        }()
        let syncedUA = WebViewCookieBridge.syncedUserAgent(forHost: originURL.host)
        var hdrs: [String: String] = [
            "Referer": fullReferer,
            "User-Agent": (syncedUA?.isEmpty == false ? syncedUA! : LiveMangaSourceEngine.browserUA)
        ]
        if let hdrObj = config["headers"]?.object {
            for (k, v) in hdrObj {
                if let s = v.stringified, !s.isEmpty {
                    hdrs[k] = s
                }
            }
        }
        var registeredHosts = Set<String>()
        for raw in imageURLs {
            guard let imgURL = URL(string: raw),
                  let host = imgURL.host?.lowercased(),
                  !CloudHTTPAuthRegistry.isPublicMultiTenantImageHost(host),
                  registeredHosts.insert(host).inserted else { continue }
            CloudHTTPAuthRegistry.shared.register(
                host: host,
                headers: hdrs,
                allowHTTP: imgURL.scheme?.lowercased() == "http"
            )
        }
    }

    private static func fetchWebHTML(url: URL, config: JSONValue) async -> (html: String, finalURL: URL)? {
        let rewrittenStr = RuntimeDomainRedirectRegistry.shared.rewriteURLString(url.absoluteString)
        let effectiveTargetURL = URL(string: rewrittenStr) ?? url
        guard !SharedDeadHostCache.shared.isDeadHost(effectiveTargetURL.host) else {
            return nil
        }
        var req = configuredWebRequest(url: effectiveTargetURL, config: config, refererURL: effectiveTargetURL)
        let refererHeader = req.value(forHTTPHeaderField: "Referer")
        let relayed = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)

        var shouldEscalate = false
        var escalationURL = effectiveTargetURL
        do {
            let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
            let http = resp as? HTTPURLResponse
            let code = http?.statusCode ?? 200
            let finalURL = relayed ? effectiveTargetURL : (resp.url ?? effectiveTargetURL)
            escalationURL = finalURL
            SharedDeadHostCache.shared.recordHealthyHost(finalURL.host ?? effectiveTargetURL.host)
            let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
            let cfMitigated = (http?.value(forHTTPHeaderField: "cf-mitigated") ?? "").lowercased().contains("challenge")
            if (200..<300).contains(code), let decoded, !decoded.isEmpty {
                if cfMitigated || HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: decoded, title: "") {
                    shouldEscalate = true
                } else {
                    return (decoded, finalURL)
                }
            } else if code == 403 || code == 503 || cfMitigated {
                shouldEscalate = true
            } else {
                return nil
            }
        } catch {
            SharedDeadHostCache.shared.recordTransportError(error, for: effectiveTargetURL)
            return nil
        }

        if shouldEscalate, !Task.isCancelled {
            if case .html(let rendered, let navURL) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                url: escalationURL,
                referer: refererHeader,
                timeout: 7.5
            ), !rendered.isEmpty,
               !HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: rendered, title: "") {
                SharedDeadHostCache.shared.recordHealthyHost(navURL.host ?? escalationURL.host)
                return (rendered, navURL)
            }
        }
        return nil
    }

    /// Resolves detail page (synopsis, genres, chapter/episode list, or direct video/audio streams) from a Web HTML page!
    static func fetchWebWorkDetail(
        work: CatalogWork,
        detailURL: URL,
        config: JSONValue,
        sourceName: String
    ) async -> CatalogWork? {
        guard let fetched = await fetchWebHTML(url: detailURL, config: config) else {
            return nil
        }
        let html = fetched.html
        let resolvedDetailURL = fetched.finalURL
        let doc = HTMLParser.parse(html, baseURL: resolvedDetailURL)
        var updated = work
        var didHydrateContent = false

        // Synopsis
        let synSel = config["detailSynopsisSelector"]?.string ?? ".description, .desc-text, .synopsis, .summary, .film-content, .story-detail-info, [itemprop=description], meta[name=description]"
        if let sn = doc.selectFirst(synSel) {
            let text = sn.tagName == "meta" ? sn.attr("content") : sn.text()
            if text.count >= 12 { updated.synopsis = text }
        }

        // Genres
        let genreSel = config["detailGenreSelector"]?.string ?? ".genres a, .genre a, .categories a, .tags a, .tag-list a"
        let genreTexts = doc.select(genreSel).map { $0.text() }.filter { $0.count >= 2 && $0.count <= 28 }
        if !genreTexts.isEmpty {
            updated.genres = Array(NSOrderedSet(array: genreTexts).compactMap { $0 as? String }.prefix(12))
        }

        // Check direct embedded media streams first (cinema/music web pages)
        let embeddedStreams = extractEmbeddedMediaStreams(html: html, doc: doc, originURL: resolvedDetailURL)
        if work.kind == .cinema || work.kind == .shortFilm || work.kind == .shorts || work.kind == .music {
            if let firstStream = embeddedStreams.first {
                var ep = updated.primaryItem
                ep.streamURL = firstStream
                ep.mirrors = Array(embeddedStreams.dropFirst().prefix(4))
                ep.synopsis = updated.synopsis ?? ep.synopsis
                ep.genres = updated.genres.isEmpty ? ep.genres : updated.genres
                updated.episodes = [ep]
                didHydrateContent = true
                // Continue scanning episode list below in case this is a series page!
            }
        }

        // Chapters / Episodes list (with H1.3 Universal Two-Pass Chapter Gate!)
        let chapSel = (config["chapterSelector"]?.string ?? config["detailChapterSelector"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveChapSel = chapSel.isEmpty
            ? ".chapter-list a[href], #list-chapter a[href], .list-chapter a[href], .episode-list a[href], .list-episode a[href], .wp-manga-chapter a[href], ul.version-chap a[href], #nt_listchapter a[href], .clstyle a[href], ul.chapters a[href], .episodes a[href], ul.overflow-y-auto a[href], div.overflow-y-auto a[href]"
            : chapSel

        let chapLinks = doc.select(effectiveChapSel)
        let isCinemaKind = (work.kind == .cinema || work.kind == .shortFilm || work.kind == .shorts)
        let normDetail = LiveMangaSourceEngine.normalizedChapterComparisonURL(resolvedDetailURL.absoluteString)
        var episodes: [CatalogItem] = []
        var seenPrimaryURLs = Set<String>()
        var ctaCandidates: [(resolved: String, title: String)] = []

        for a in chapLinks {
            let href = a.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
            let rawText = a.text().isEmpty ? a.attr("title") : a.text()
            guard !href.isEmpty,
                  !href.hasPrefix("#"),
                  !href.lowercased().hasPrefix("javascript:"),
                  let resolved = DynamicAPIMapper.resolveAssetURL(href, baseURL: nil, fallbackOrigin: resolvedDetailURL),
                  let resolvedObj = URL(string: resolved) else { continue }

            let verdict = LiveMangaSourceEngine.classifyChapterLink(
                rawHref: href,
                resolvedURL: resolvedObj,
                rawTitle: rawText,
                detailURL: resolvedDetailURL,
                isAnime: isCinemaKind,
                isFallbackAll: false
            )
            switch verdict {
            case .reject:
                continue
            case .cta:
                ctaCandidates.append((resolved: resolved, title: rawText))
                continue
            case .primary:
                break
            }
            let normCand = LiveMangaSourceEngine.normalizedChapterComparisonURL(resolved)
            guard seenPrimaryURLs.insert(normCand).inserted else { continue }
            let idx = episodes.count
            let chTitle = rawText.isEmpty ? "Chương \(idx + 1)" : rawText
            let hash = String(StableHash.sha256Hex(of: resolved).prefix(10))
            episodes.append(CatalogItem(
                id: "\(work.id)-ch-\(hash)-\(idx)",
                title: chTitle,
                subtitle: sourceName,
                kind: work.kind,
                symbol: work.kind.symbol,
                streamURL: isDirectPlayableMediaURL(resolved) ? resolved : nil,
                coverURL: updated.coverURL,
                backdropURL: updated.backdropURL,
                synopsis: updated.synopsis,
                genres: updated.genres,
                seriesID: work.id,
                seriesTitle: updated.title,
                episode: idx + 1,
                episodeTotal: chapLinks.count,
                detailURL: resolved
            ))
            if episodes.count >= 800 { break }
        }

        if episodes.isEmpty,
           let promoted = ctaCandidates.first(where: { cand in
               let norm = LiveMangaSourceEngine.normalizedChapterComparisonURL(cand.resolved)
               return !norm.isEmpty && norm != normDetail
           }) {
            let hash = String(StableHash.sha256Hex(of: promoted.resolved).prefix(10))
            episodes.append(CatalogItem(
                id: "\(work.id)-ch-cta-\(hash)",
                title: isCinemaKind ? "Full / Tập 1" : "Oneshot",
                subtitle: sourceName,
                kind: work.kind,
                symbol: work.kind.symbol,
                streamURL: isDirectPlayableMediaURL(promoted.resolved) ? promoted.resolved : nil,
                coverURL: updated.coverURL,
                backdropURL: updated.backdropURL,
                synopsis: updated.synopsis,
                genres: updated.genres,
                seriesID: work.id,
                seriesTitle: updated.title,
                episode: 1,
                episodeTotal: 1,
                detailURL: promoted.resolved
            ))
        }

        if !episodes.isEmpty {
            updated.episodes = episodes
            didHydrateContent = true
        } else if work.kind == .novel {
            // Single-page web article / chapter text
            let bodySel = (config["chapterTextSelector"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let bodyText = extractChapterText(doc: doc, selector: bodySel)
            if bodyText.count >= 24 {
                var single = updated.primaryItem
                single.chapters = [TextChapter(id: "\(work.id)-web-1", title: updated.title, body: bodyText)]
                updated.episodes = [single]
                didHydrateContent = true
            }
        } else if work.kind == .manga {
            let imgSel = (config["chapterImageSelector"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let pages = extractChapterImages(doc: doc, originURL: resolvedDetailURL, selector: imgSel, rawHTML: html)
            if !pages.isEmpty {
                registerImageHeaders(for: pages, originURL: resolvedDetailURL, config: config)
                var single = updated.primaryItem
                single.pageURLs = pages
                updated.episodes = [single]
                didHydrateContent = true
            }
        }

        guard didHydrateContent else { return nil }
        return updated
    }

    /// Fetches chapter images (Manga) OR chapter prose (Novel) OR video stream (Cinema) from an arbitrary chapter HTML page.
    static func fetchWebChapterImages(url: URL, config: JSONValue) async -> [String] {
        guard let fetched = await fetchWebHTML(url: url, config: config) else {
            return []
        }
        let html = fetched.html
        let finalURL = fetched.finalURL
        let doc = HTMLParser.parse(html, baseURL: finalURL)
        let sel = (config["chapterImageSelector"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let pages = extractChapterImages(doc: doc, originURL: finalURL, selector: sel, rawHTML: html)
        if !pages.isEmpty {
            registerImageHeaders(for: pages, originURL: finalURL, config: config)
        }
        return pages
    }

    static func fetchWebChapterText(url: URL, config: JSONValue) async -> String? {
        guard let fetched = await fetchWebHTML(url: url, config: config) else {
            return nil
        }
        let doc = HTMLParser.parse(fetched.html, baseURL: fetched.finalURL)
        let sel = (config["chapterTextSelector"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let text = extractChapterText(doc: doc, selector: sel)
        return text.isEmpty ? nil : text
    }

    /// Live diagnostic & auto-inspector for the "Trang Web" source creator tab!
    static func inspectAndTest(
        urlString: String,
        kind: MediaKind,
        itemSelector: String,
        titleSelector: String,
        linkSelector: String,
        coverSelector: String,
        headers: [String: String]
    ) async -> WebScrapeTestResult {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return WebScrapeTestResult(statusCode: 0, pageTitle: "", items: [], suggestedItemSelector: nil, suggestedTitleSelector: nil, suggestedLinkSelector: nil, suggestedCoverSelector: nil, detectedStreams: [], errorMessage: "URL trang web không hợp lệ.")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        CloudHTTPAuthRegistry.shared.apply(to: &req)

        do {
            let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
            guard (200..<300).contains(code) else {
                let hint = (code == 403 || code == 503) ? "Trang web bật Cloudflare/chặn bot — hãy mở WebView xác thực trước." : "Trang web phản hồi mã HTTP \(code)."
                return WebScrapeTestResult(statusCode: code, pageTitle: "", items: [], suggestedItemSelector: nil, suggestedTitleSelector: nil, suggestedLinkSelector: nil, suggestedCoverSelector: nil, detectedStreams: [], errorMessage: hint)
            }
            guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                return WebScrapeTestResult(statusCode: code, pageTitle: "", items: [], suggestedItemSelector: nil, suggestedTitleSelector: nil, suggestedLinkSelector: nil, suggestedCoverSelector: nil, detectedStreams: [], errorMessage: "Không giải mã được nội dung HTML.")
            }

            let doc = HTMLParser.parse(html, baseURL: url)
            let title = doc.selectFirst("title")?.text() ?? (url.host ?? "")
            let suggested = suggestSelectors(in: doc)
            let streams = extractEmbeddedMediaStreams(html: html, doc: doc, originURL: url)

            var cfgObj: [String: JSONValue] = [
                "url": .string(url.absoluteString),
                "kind": .string(kind.rawValue),
                "detailURLMode": .bool(true)
            ]
            let effItem = itemSelector.trimmingCharacters(in: .whitespacesAndNewlines)
            if !effItem.isEmpty { cfgObj["itemSelector"] = .string(effItem) }
            else if let s = suggested.item { cfgObj["itemSelector"] = .string(s) }
            if !titleSelector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { cfgObj["titleSelector"] = .string(titleSelector) }
            if !linkSelector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { cfgObj["linkSelector"] = .string(linkSelector) }
            if !coverSelector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { cfgObj["coverSelector"] = .string(coverSelector) }

            let items = extractItems(html: html, originURL: url, upstreamID: "web-preview", config: .object(cfgObj), defaultKind: kind)
            return WebScrapeTestResult(
                statusCode: code,
                pageTitle: title,
                items: items,
                suggestedItemSelector: suggested.item,
                suggestedTitleSelector: suggested.title,
                suggestedLinkSelector: suggested.link,
                suggestedCoverSelector: suggested.cover,
                detectedStreams: streams,
                errorMessage: (items.isEmpty && streams.isEmpty) ? "Đã tải trang (\(title)) nhưng chưa tìm thấy danh sách thẻ. Hãy điền CSS Selector hoặc mở WebView." : nil
            )
        } catch {
            return WebScrapeTestResult(statusCode: 0, pageTitle: "", items: [], suggestedItemSelector: nil, suggestedTitleSelector: nil, suggestedLinkSelector: nil, suggestedCoverSelector: nil, detectedStreams: [], errorMessage: "Lỗi kết nối trang web: \(error.localizedDescription)")
        }
    }

    // MARK: - Smart HTML Heuristics

    private static func bestURLFromSrcset(_ rawSrcset: String) -> String? {
        let entries = rawSrcset.split(separator: ",")
        var bestURL: String? = nil
        var bestScore = -1
        for entry in entries {
            let parts = entry.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace)
            guard let urlToken = parts.first else { continue }
            let u = String(urlToken)
            guard !u.isEmpty, !isPlaceholderImageToken(u) else { continue }
            var score = 0
            if parts.count >= 2 {
                let desc = String(parts[1]).lowercased()
                if desc.hasSuffix("w"), let w = Int(desc.dropLast()) {
                    score = w
                } else if desc.hasSuffix("x"), let x = Double(desc.dropLast()) {
                    score = Int(x * 1000)
                }
            }
            if bestURL == nil || score >= bestScore {
                bestURL = u
                bestScore = score
            }
        }
        return bestURL
    }

    private static func isPlaceholderImageToken(_ val: String) -> Bool {
        let lower = val.lowercased()
        let pathOnly = lower.components(separatedBy: "?").first ?? lower
        return lower.hasPrefix("data:image/gif")
            || lower.hasPrefix("data:image/svg")
            || lower.contains("blank.gif")
            || lower.contains("loading.gif")
            || lower.contains("placeholder.")
            || pathOnly.hasSuffix("/hidden.webp")
            || pathOnly.hasSuffix("/loading.png")
            || pathOnly.hasSuffix("/blank.png")
    }

    static func resolveImageSrc(from img: HTMLNode?, preferredAttr: String = "") -> String? {
        guard let img else { return nil }
        var candidates: [String] = []
        if !preferredAttr.isEmpty {
            candidates.append(preferredAttr)
        }
        candidates.append(contentsOf: [
            "data-original", "data-full-url", "data-large-file", "data-orig-file",
            "data-srcset", "srcset",
            "data-src", "data-lazy-src", "data-lazy-load",
            "data-image", "v-lazy", "data-lazy",
            "data-cdn", "data-sv1", "data-sv2", "data-cfsrc",
            "data-echo", "data-url", "data-bg", "data-background-image", "src"
        ])
        for attr in candidates {
            let raw = img.attr(attr).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { continue }
            if attr == "srcset" || attr == "data-srcset" {
                if let upgradedSrcset = MangaImageURLUpgrader.selectHighestResolutionFromSrcset(raw),
                   !isPlaceholderImageToken(upgradedSrcset) {
                    return upgradedSrcset
                }
                if let best = bestURLFromSrcset(raw) { return best }
                continue
            }
            if !isPlaceholderImageToken(raw) {
                return raw
            }
        }
        return nil
    }

    static func isProbableAdAssetURL(_ lowercasedURL: String) -> Bool {
        if lowercasedURL.contains("googlesyndication")
            || lowercasedURL.contains("doubleclick")
            || lowercasedURL.contains("adserver")
            || lowercasedURL.contains("popads") {
            return true
        }
        // Only reject obvious site-chrome asset filenames/static folders, NEVER manga title slugs like `/manga/avatar-the-last-airbender/01.jpg`!
        let pathOnly = lowercasedURL.split(separator: "?").first.map(String.init) ?? lowercasedURL
        let lastSeg = pathOnly.split(separator: "/").last.map(String.init) ?? pathOnly
        let chromeFilePrefixes = [
            "logo.", "logo-", "logo_", "site-logo", "header-logo", "favicon",
            "avatar.", "default-avatar", "no-avatar", "icon.", "icon-", "icon_",
            "banner-ad", "ad-banner", "hidden.webp"
        ]
        if chromeFilePrefixes.contains(where: { lastSeg.hasPrefix($0) }) || lastSeg == "hidden.webp" {
            return true
        }
        let chromeFolders = [
            "/wp-content/themes/", "/avatars/", "/icons/", "/logos/", "/favicon/",
            "/site-assets/", "/ads/", "/ad/", "/advert/", "/sponsor/", "/banners/"
        ]
        return chromeFolders.contains(where: { pathOnly.contains($0) })
    }

    static func isDirectPlayableMediaURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        let exts = [".m3u8", ".mp4", ".mkv", ".mov", ".ts", ".mp3", ".m4a", ".flac", ".wav", ".ogg", ".opus", ".aac", ".webm"]
        return exts.contains(where: { lower.contains($0) }) || lower.hasPrefix("rtmp://") || lower.hasPrefix("rtsp://")
    }

    static func extractEmbeddedMediaStreams(html: String, doc: HTMLNode, originURL: URL) -> [String] {
        var found: [String] = []
        var seen = Set<String>()
        func add(_ raw: String?) {
            guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
                  let resolved = DynamicAPIMapper.resolveAssetURL(raw, baseURL: nil, fallbackOrigin: originURL),
                  seen.insert(resolved).inserted else { return }
            found.append(resolved)
        }

        for node in doc.select("video source[src], video[src], audio source[src], audio[src]") {
            add(node.attr("src"))
        }

        // Scan inline scripts for .m3u8 / .mp4 / .mp3 direct URLs
        if let rx = try? NSRegularExpression(pattern: #"(?:https?:)?\\?/\\?/[^\s"'<>\\]+\.(?:m3u8|mp4|mp3|flac|m4a)(?:\?[^\s"'<>\\]*)?"#, options: [.caseInsensitive]) {
            let ns = html as NSString
            for m in rx.matches(in: html, range: NSRange(location: 0, length: min(ns.length, 300_000))) {
                let raw = ns.substring(with: m.range).replacingOccurrences(of: "\\/", with: "/")
                add(raw)
                if found.count >= 12 { break }
            }
        }
        return found
    }

    static func extractChapterImages(doc: HTMLNode, originURL: URL, selector: String, rawHTML: String? = nil) -> [String] {
        if selector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let rawHTML, !rawHTML.isEmpty {
            if originURL.host?.lowercased().contains("dualeotruyen") == true {
                let decoded = DuaLeoV10Decoder.extractPages(fromHTML: rawHTML, pageURL: originURL)
                if decoded.count >= 3 {
                    return decoded
                }
            }
            let detailed = MangaChapterPageResolver.extractHTMLChapterImagesDetailed(html: rawHTML, pageURL: originURL)
            if !detailed.pages.isEmpty {
                return detailed.pages
            }
        }
        let excludedContainers = ["header", "footer", "nav", "aside"]
        let excludedTokens = [
            "comment", "comments", "fb-comments", "disqus", "sidebar", "related",
            "recommend", "same-author", "other-manga", "hot-manga", "list-truyen",
            "manga-list", "box_list", "user-info", "avatar", "modal", "popup",
            "advert", "navbar", "breadcrumb", "pagination", "social", "widget"
        ]
        func inExcludedSubtree(_ node: HTMLNode) -> Bool {
            var cur: HTMLNode? = node
            var hops = 0
            while let n = cur, hops < 8 {
                let tag = n.tagName.lowercased()
                if tag == "body" || tag == "html" { break }
                if excludedContainers.contains(tag) { return true }
                let idCls = "\(n.attr("id")) \(n.attr("class"))".lowercased()
                if !idCls.trimmingCharacters(in: .whitespaces).isEmpty,
                   excludedTokens.contains(where: { idCls.contains($0) }) {
                    return true
                }
                cur = n.parent
                hops += 1
            }
            return false
        }
        let imgNodes: [HTMLNode]
        if !selector.isEmpty {
            imgNodes = doc.select(selector)
        } else {
            let containers = doc.select(".reading-content img, .chapter-content img, .page-break img, .reader-area img, .comic-content img, .list-image-detail img, .box_doc img, #chapter-content img, #chapter_content img, #image-list img, img.wp-manga-chapter-img, img.ts-main-image")
            imgNodes = containers.isEmpty ? doc.select("img") : containers
        }
        var out: [String] = []
        var seen = Set<String>()
        for img in imgNodes {
            if inExcludedSubtree(img) { continue }
            guard let raw = resolveImageSrc(from: img),
                  let resolvedRaw = DynamicAPIMapper.resolveAssetURL(raw, baseURL: nil, fallbackOrigin: originURL) else { continue }
            let unwrapped = LiveMangaSourceEngine.unwrapNextImageURLIfNeeded(resolvedRaw, relativeTo: originURL)
            let resolved = MangaImageURLUpgrader.upgrade(unwrapped).primaryURL
            let lower = resolved.lowercased()
            if isProbableAdAssetURL(lower)
                || MangaChapterPageResolver.isBannerOrPlaceholderImageURL(resolved)
                || lower.contains("gravatar.com")
                || lower.contains("fbcdn.net/v/")
                || lower.contains("googleusercontent.com/a/") {
                continue
            }
            if let w = Int(img.attr("width").trimmingCharacters(in: .whitespacesAndNewlines)), w > 0 && w < 160 { continue }
            if let h = Int(img.attr("height").trimmingCharacters(in: .whitespacesAndNewlines)), h > 0 && h < 160 { continue }
            if seen.insert(resolved).inserted {
                out.append(resolved)
            }
        }
        return out
    }

    static func extractChapterText(doc: HTMLNode, selector: String) -> String {
        for ad in doc.select("script, style, .ads, .advertisement, .chapter-nav, nav, footer") {
            ad.remove()
        }
        if !selector.isEmpty, let node = doc.selectFirst(selector) {
            return node.text()
        }
        let candidates = [".chapter-content", "#chapter-c", ".chapter-c", ".entry-content", ".reading-content", "article", "main"]
        for c in candidates {
            if let node = doc.selectFirst(c) {
                let t = node.text()
                if t.count >= 80 { return t }
            }
        }
        return doc.selectFirst("body")?.text() ?? doc.text()
    }

    private static func autoDetectCardNodes(in doc: HTMLNode) -> [HTMLNode] {
        let commonSelectors = [
            "ul.page-item li.item", ".thumb-item-flow", ".story-item", ".book-item", ".comic-item",
            ".manga-item", ".v2-manga-card", ".manga-vertical", ".film-item", ".movie-item",
            ".item-film", ".list-truyen .row", ".page-item-detail", "article", ".card",
            "li.item", "a.group", ".grid > div"
        ]
        var bestMatches: [HTMLNode] = []
        for sel in commonSelectors {
            let matches = doc.select(sel).filter { node in
                guard !LiveMangaSourceEngine.isCommentOrUserChromeNode(node, stopAt: doc) else { return false }
                return node.tagName == "a" || node.selectFirst("a[href]") != nil
            }
            if matches.count > bestMatches.count && matches.count >= 3 {
                bestMatches = matches
            }
        }
        if !bestMatches.isEmpty {
            return bestMatches
        }
        // Fallback: anchor tags that contain an image, CSS background cover, or heading
        let richLinks = doc.select("a[href]").filter { a in
            guard !LiveMangaSourceEngine.isCommentOrUserChromeNode(a, stopAt: doc) else { return false }
            let rawHref = a.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !LiveMangaSourceEngine.isPreCanonicalRejectedWorkHref(rawHref) else { return false }
            return a.selectFirst("img, h2, h3, h4, .film-name, .thumb-box, [style*='url('], [data-bg]") != nil
                || !a.attr("style").isEmpty
                || !a.attr("data-bg").isEmpty
        }
        if richLinks.count >= 3 { return richLinks }
        return doc.select("a[href]").filter { a in
            !LiveMangaSourceEngine.isCommentOrUserChromeNode(a, stopAt: doc)
                && !LiveMangaSourceEngine.isPreCanonicalRejectedWorkHref(a.attr("href"))
                && a.text().count >= 4
        }
    }

    private static func suggestSelectors(in doc: HTMLNode) -> (item: String?, title: String?, link: String?, cover: String?) {
        let candidates = [
            "ul.page-item li.item", ".thumb-item-flow", ".story-item", ".book-item", ".comic-item",
            ".manga-item", ".film-item", ".movie-item", ".page-item-detail", ".list-truyen .row",
            "article", ".card", "li.item", "a.group"
        ]
        var bestSel: String?
        var bestMatches: [HTMLNode] = []
        for sel in candidates {
            let matches = doc.select(sel).filter {
                !LiveMangaSourceEngine.isCommentOrUserChromeNode($0, stopAt: doc)
                    && ($0.tagName == "a" || $0.selectFirst("a[href]") != nil)
            }
            if matches.count >= 3 && matches.count > bestMatches.count {
                bestSel = sel
                bestMatches = matches
            }
        }
        if let sel = bestSel, let sample = bestMatches.first {
            let titleSel = [".film-name", "h3 a", "h2 a", ".title", "h3", "h2", "a"].first { sample.selectFirst($0) != nil }
            let coverSel: String? = {
                if sample.selectFirst("img") != nil { return "img" }
                if sample.selectFirst(".thumb-box") != nil { return ".thumb-box" }
                return nil
            }()
            return (sel, titleSel, "a[href]", coverSel)
        }
        return (nil, nil, "a[href]", "img")
    }
}
