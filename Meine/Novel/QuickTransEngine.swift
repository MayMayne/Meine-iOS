import Foundation

// MARK: - QuickTrans Modes & Stats (v5.64)

enum QuickTransMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case pure
    case aiRearrange
    case aiFreedom

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .pure: return "QT thuần"
        case .aiRearrange: return "QT + AI sắp xếp"
        case .aiFreedom: return "QT + AI tùy biến %"
        }
    }

    var badgeLabel: String {
        switch self {
        case .pure: return "Online"
        case .aiRearrange: return "Chế độ 1"
        case .aiFreedom: return "Chế độ 2"
        }
    }

    var usesAI: Bool {
        self != .pure
    }
}

enum QuickTransProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto
    case sangTacViet
    case dichHanViet
    case custom

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .auto: return "Tự động"
        case .sangTacViet: return "SangTacViet"
        case .dichHanViet: return "DichHanViet"
        case .custom: return "Tùy chỉnh"
        }
    }
}

struct QuickTransDictionaryStats: Equatable, Sendable {
    var namesCount: Int = 0
    var vietPhraseCount: Int = 0
    var phienAmCount: Int = 0
    var luatNhanCount: Int = 0
    var hasImportedFiles: Bool = false
}

// MARK: - Fast Longest-Match Trie for QuickTrans (VietPhrase / Names / Hán-Việt)

private final class QTTrieNode {
    var children: [Character: QTTrieNode] = [:]
    var value: String?
}

private final class QTTrie {
    private let root = QTTrieNode()
    private(set) var count = 0

    func insert(_ key: String, value: String) {
        guard !key.isEmpty else { return }
        var cur = root
        for ch in key {
            if let next = cur.children[ch] {
                cur = next
            } else {
                let node = QTTrieNode()
                cur.children[ch] = node
                cur = node
            }
        }
        if cur.value == nil { count += 1 }
        cur.value = value
    }

    /// Returns `(matchedLengthInCharacters, mappedValue)` for the longest prefix starting at `index`.
    func longestMatch(in chars: [Character], from index: Int) -> (len: Int, value: String)? {
        var cur = root
        var bestLen = 0
        var bestVal: String? = nil
        var i = index
        let n = chars.count
        while i < n, let next = cur.children[chars[i]] {
            cur = next
            i += 1
            if let v = cur.value {
                bestLen = i - index
                bestVal = v
            }
        }
        if let bestVal { return (bestLen, bestVal) }
        return nil
    }
}

// MARK: - QuickTrans Engine (Pure VietPhrase + 2-Mode AI Hybrid)

final class QuickTransEngine: @unchecked Sendable {
    static let shared = QuickTransEngine()

    private let lock = NSLock()
    private var loaded = false
    private var namesTrie = QTTrie()
    private var importedNamesTrie = QTTrie()
    private var phraseTrie = QTTrie()
    private var phienAmMap: [Character: String] = [:]
    private var ignoredPhrases: Set<String> = []
    private var luatNhanRules: [(pattern: String, template: String)] = []
    private var hasImported = false
    private var importedVietPhraseCount = 0

    private static let providerDefaultsKey = "meine.qt.online.provider.v1"
    private static let customURLDefaultsKey = "meine.qt.online.customURL.v1"

    private init() {}

    var preferredProvider: QuickTransProvider {
        get {
            guard let raw = UserDefaults.standard.string(forKey: Self.providerDefaultsKey),
                  let parsed = QuickTransProvider(rawValue: raw) else {
                return .auto
            }
            return parsed
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.providerDefaultsKey)
        }
    }

    var customEndpointURL: String {
        get {
            UserDefaults.standard.string(forKey: Self.customURLDefaultsKey) ?? ""
        }
        set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.customURLDefaultsKey)
        }
    }

    static var storageDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("MeineQuickTrans", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - Dictionary Lifecycle & Import

    func stats() -> QuickTransDictionaryStats {
        ensureLoaded()
        return lock.withLock {
            QuickTransDictionaryStats(
                namesCount: namesTrie.count,
                vietPhraseCount: phraseTrie.count,
                phienAmCount: phienAmMap.count,
                luatNhanCount: luatNhanRules.count,
                hasImportedFiles: hasImported
            )
        }
    }

    func reload() {
        lock.withLock { loaded = false }
        ensureLoaded()
    }

    func resetImportedDictionaries() {
        let fm = FileManager.default
        let dir = Self.storageDirectory
        if let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in files { try? fm.removeItem(at: f) }
        }
        reload()
    }

    /// Imports a standard QuickTranslator `.txt` file (`Names.txt`, `VietPhrase.txt`, `ChinesePhienAmWords.txt`, `LuatNhan.txt`, `Pronouns.txt`, `IgnoredChinesePhrases.txt`)
    /// or a `.zip` pack containing them. Returns a concise summary of imported files.
    @discardableResult
    func importDictionary(from url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let destDir = Self.storageDirectory
        let ext = url.pathExtension.lowercased()

        if ext == "zip" {
            let entries = try ZipFileReader.extractTextEntries(from: url)
            var importedNames: [String] = []
            for (name, data) in entries {
                if let canonical = canonicalDictFileName(for: name) {
                    try data.write(to: destDir.appendingPathComponent(canonical), options: .atomic)
                    importedNames.append(canonical)
                }
            }
            guard !importedNames.isEmpty else {
                throw NSError(domain: "QuickTrans", code: 2, userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy tệp từ điển QuickTrans (.txt) trong file ZIP."])
            }
            reload()
            return "Đã nạp \(importedNames.count) từ điển (\(importedNames.prefix(3).joined(separator: ", ")))"
        }

        let canonical = canonicalDictFileName(for: url.lastPathComponent) ?? "VietPhrase.txt"
        let data = try Data(contentsOf: url)
        try data.write(to: destDir.appendingPathComponent(canonical), options: .atomic)
        reload()
        return "Đã nạp \(canonical)"
    }

    private func canonicalDictFileName(for rawName: String) -> String? {
        let base = (rawName as NSString).lastPathComponent.lowercased()
        guard base.hasSuffix(".txt") else { return nil }
        if base.contains("names2") { return "Names2.txt" }
        if base.contains("name") { return "Names.txt" }
        if base.contains("vietphrase") || base.contains("phrase") { return "VietPhrase.txt" }
        if base.contains("phienam") || base.contains("hanviet") { return "ChinesePhienAmWords.txt" }
        if base.contains("luatnhan") { return "LuatNhan.txt" }
        if base.contains("pronoun") { return "Pronouns.txt" }
        if base.contains("ignore") { return "IgnoredChinesePhrases.txt" }
        return nil
    }

    private func ensureLoaded() {
        let already = lock.withLock { loaded }
        if already { return }

        let newNames = QTTrie()
        let newImportedNames = QTTrie()
        let newPhrases = QTTrie()
        var newPhienAm: [Character: String] = [:]
        var newIgnored: Set<String> = []
        var newLuatNhan: [(String, String)] = []

        // 1) Built-in starter dictionaries (work out-of-the-box with 0 setup)
        for (k, v) in Self.starterPhienAm {
            if let ch = k.first { newPhienAm[ch] = v }
        }
        for (k, v) in Self.starterPronouns {
            newPhrases.insert(k, value: v)
        }
        for (k, v) in Self.starterVietPhrase {
            newPhrases.insert(k, value: v)
        }
        for (k, v) in Self.starterNames {
            newNames.insert(k, value: v)
        }
        newIgnored.formUnion(Self.starterIgnored)
        newLuatNhan.append(contentsOf: Self.starterLuatNhan)

        // 2) Overlay user-imported QuickTranslator .txt files from Application Support
        let fm = FileManager.default
        let dir = Self.storageDirectory
        var importedAny = false
        var importedVP = 0

        func loadPairs(fileName: String, into handler: (String, String) -> Void) {
            let fileURL = dir.appendingPathComponent(fileName)
            guard fm.fileExists(atPath: fileURL.path),
                  let data = try? Data(contentsOf: fileURL),
                  let text = decodeDictionaryText(data) else { return }
            importedAny = true
            for rawLine in text.split(whereSeparator: \.isNewline) {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !line.isEmpty, !line.hasPrefix("//"), !line.hasPrefix("#") else { continue }
                guard let eqIdx = line.firstIndex(of: "=") else { continue }
                let key = String(line[..<eqIdx]).trimmingCharacters(in: .whitespaces)
                let rawVal = String(line[line.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
                guard !key.isEmpty else { continue }
                let firstMeaning = rawVal.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? rawVal
                handler(key, firstMeaning.trimmingCharacters(in: .whitespaces))
            }
        }

        func insertName(_ k: String, _ v: String, into trie: QTTrie) {
            trie.insert(k, value: v)
            let simp = Self.toSimplifiedChinese(k)
            if simp != k { trie.insert(simp, value: v) }
        }

        loadPairs(fileName: "ChinesePhienAmWords.txt") { k, v in
            if let ch = k.first, !v.isEmpty { newPhienAm[ch] = v }
        }
        loadPairs(fileName: "Pronouns.txt") { k, v in
            if !v.isEmpty { newPhrases.insert(k, value: v) }
        }
        loadPairs(fileName: "VietPhrase.txt") { k, v in
            if !v.isEmpty {
                newPhrases.insert(k, value: v)
                importedVP += 1
            }
        }
        loadPairs(fileName: "Names2.txt") { k, v in
            if !v.isEmpty {
                insertName(k, v, into: newNames)
                insertName(k, v, into: newImportedNames)
            }
        }
        loadPairs(fileName: "Names.txt") { k, v in
            if !v.isEmpty {
                insertName(k, v, into: newNames)
                insertName(k, v, into: newImportedNames)
            }
        }
        loadPairs(fileName: "LuatNhan.txt") { k, v in
            if !k.isEmpty, !v.isEmpty { newLuatNhan.append((k, v)) }
        }

        let ignURL = dir.appendingPathComponent("IgnoredChinesePhrases.txt")
        if fm.fileExists(atPath: ignURL.path),
           let data = try? Data(contentsOf: ignURL),
           let text = decodeDictionaryText(data) {
            importedAny = true
            for rawLine in text.split(whereSeparator: \.isNewline) {
                let w = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if !w.isEmpty { newIgnored.insert(w) }
            }
        }

        lock.withLock {
            namesTrie = newNames
            importedNamesTrie = newImportedNames
            phraseTrie = newPhrases
            phienAmMap = newPhienAm
            ignoredPhrases = newIgnored
            luatNhanRules = newLuatNhan
            hasImported = importedAny
            importedVietPhraseCount = importedVP
            loaded = true
        }
    }

    private func decodeDictionaryText(_ data: Data) -> String? {
        if let s = String(data: data, encoding: .utf8) { return s }
        if let s = String(data: data, encoding: .utf16) { return s }
        let gbEnc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let s = String(data: data, encoding: String.Encoding(rawValue: gbEnc)) { return s }
        return String(data: data, encoding: .isoLatin1)
    }

    // MARK: - Pure QuickTrans Conversion (Offline, Instant)

    private static func buildStoryTrie(from glossary: [String: String]) -> QTTrie? {
        guard !glossary.isEmpty else { return nil }
        let t = QTTrie()
        for (k, v) in glossary {
            let ck = k.trimmingCharacters(in: .whitespacesAndNewlines)
            let cv = v.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ck.isEmpty && !cv.isEmpty else { continue }
            t.insert(ck, value: cv)
            let simp = toSimplifiedChinese(ck)
            if simp != ck { t.insert(simp, value: cv) }
        }
        return t.count > 0 ? t : nil
    }

    func translate(segments: [String], glossary: [String: String] = [:]) -> [String] {
        ensureLoaded()
        let storyTrie = Self.buildStoryTrie(from: glossary)
        return segments.map { translateParagraph($0, storyTrie: storyTrie) }
    }

    func translateParagraph(_ raw: String, glossary: [String: String] = [:]) -> String {
        translate(segments: [raw], glossary: glossary).first ?? raw
    }

    private func translateParagraph(_ raw: String, storyTrie: QTTrie?) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let (nTrie, pTrie, paMap, ignored, rules) = lock.withLock {
            (namesTrie, phraseTrie, phienAmMap, ignoredPhrases, luatNhanRules)
        }

        // Convert Traditional to Simplified Chinese first so idioms & phrases match cleanly.
        var working = Self.toSimplifiedChinese(trimmed)
        for (pat, tmpl) in rules where pat.contains("{0}") && tmpl.contains("{0}") {
            working = applySimpleLuatNhan(working, pattern: pat, template: tmpl)
        }

        let chars = Array(working)
        let n = chars.count
        var outTokens: [String] = []
        outTokens.reserveCapacity(n)

        var i = 0
        while i < n {
            let ch = chars[i]

            // Punctuation normalization
            if let mappedPunct = Self.chinesePunctuation[ch] {
                outTokens.append(mappedPunct)
                i += 1
                continue
            }

            // Preserve non-CJK runs (Latin, digits, already-Vietnamese words from LuatNhan)
            if !Self.isCJK(ch) {
                var j = i + 1
                while j < n && !Self.isCJK(chars[j]) && Self.chinesePunctuation[chars[j]] == nil {
                    j += 1
                }
                let run = String(chars[i..<j]).trimmingCharacters(in: .whitespaces)
                if !run.isEmpty { outTokens.append(run) }
                i = j
                continue
            }

            // Priority 1: Per-story Glossary
            if let storyTrie, let m = storyTrie.longestMatch(in: chars, from: i) {
                outTokens.append(m.value)
                i += m.len
                continue
            }

            // Priority 2: Names.txt / Names2.txt vs VietPhrase (pick longer match; tie goes to Names)
            let nameMatch = nTrie.longestMatch(in: chars, from: i)
            let phraseMatch = pTrie.longestMatch(in: chars, from: i)

            if let nm = nameMatch, (phraseMatch == nil || nm.len >= phraseMatch!.len) {
                outTokens.append(nm.value)
                i += nm.len
                continue
            }
            if let pm = phraseMatch {
                if !ignored.contains(String(chars[i..<(i + pm.len)])) {
                    outTokens.append(pm.value)
                }
                i += pm.len
                continue
            }

            // Priority 3: Ignored single particle
            let singleStr = String(ch)
            if ignored.contains(singleStr) {
                i += 1
                continue
            }

            // Priority 4: Hán-Việt single character lookup
            if let hv = paMap[ch] {
                outTokens.append(hv)
            } else {
                outTokens.append(singleStr)
            }
            i += 1
        }

        return formatVietnameseOutput(outTokens)
    }

    private func applySimpleLuatNhan(_ text: String, pattern: String, template: String) -> String {
        let parts = pattern.components(separatedBy: "{0}")
        guard parts.count == 2 else { return text }
        let prefix = parts[0]
        let suffix = parts[1]
        guard !prefix.isEmpty || !suffix.isEmpty else { return text }
        // Only apply when both literal anchors appear in the paragraph
        if !prefix.isEmpty && !text.contains(prefix) { return text }
        if !suffix.isEmpty && !text.contains(suffix) { return text }

        let escapedPre = NSRegularExpression.escapedPattern(for: prefix)
        let escapedSuf = NSRegularExpression.escapedPattern(for: suffix)
        let regexStr = "\(escapedPre)([\\p{Han}]{1,6})\(escapedSuf)"
        guard let rx = try? NSRegularExpression(pattern: regexStr) else { return text }
        let ns = text as NSString
        let matches = rx.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        var result = text
        for m in matches.reversed() {
            guard m.numberOfRanges >= 2,
                  let fullRange = Range(m.range, in: result),
                  let capRange = Range(m.range(at: 1), in: result) else { continue }
            let captured = String(result[capRange])
            let replacement = " " + template.replacingOccurrences(of: "{0}", with: " \(captured) ") + " "
            result.replaceSubrange(fullRange, with: replacement)
        }
        return result
    }

    private func formatVietnameseOutput(_ tokens: [String]) -> String {
        var result = ""
        result.reserveCapacity(tokens.count * 5)
        let noSpaceBefore: Set<String> = [",", ".", "!", "?", ":", ";", "”", "’", ")", "]", "»", "…"]
        let noSpaceAfter: Set<String> = ["“", "‘", "(", "[", "«"]
        var capitalizeNext = true

        for rawTok in tokens {
            let tok = rawTok.trimmingCharacters(in: .whitespaces)
            guard !tok.isEmpty else { continue }

            let isNoSpaceBefore = noSpaceBefore.contains(tok)
            let isNoSpaceAfter = noSpaceAfter.contains(tok)

            if !result.isEmpty && !isNoSpaceBefore {
                if let last = result.last, !noSpaceAfter.contains(String(last)) && last != " " {
                    result.append(" ")
                }
            }

            if capitalizeNext && !isNoSpaceBefore && !isNoSpaceAfter {
                if let first = tok.first {
                    result.append(String(first).uppercased(with: Locale(identifier: "vi_VN")))
                    result.append(contentsOf: tok.dropFirst())
                }
                capitalizeNext = false
            } else {
                result.append(tok)
            }

            if tok == "." || tok == "!" || tok == "?" || tok == "…" || tok == "“" {
                capitalizeNext = true
            }
        }
        return result
            .replacingOccurrences(of: "  +", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isCJK(_ ch: Character) -> Bool {
        for scalar in ch.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v)
                || (0x3400...0x4DBF).contains(v)
                || (0xF900...0xFAFF).contains(v) {
                return true
            }
        }
        return false
    }

    // MARK: - Online QuickTrans (SangTacViet + DichHanViet + Custom Endpoint)

    struct GlossaryPlaceholder: Equatable, Sendable {
        let token: String
        let value: String
    }

    struct ProtectedGlossaryResult: Equatable, Sendable {
        let protectedSegments: [String]
        let replacements: [GlossaryPlaceholder]
    }

    private struct DHVPlainOnly: Decodable {
        let plainVi: String?
    }

    private struct DHVTokenOnly: Decodable {
        struct Token: Decodable {
            let vi: String?
        }
        let tokens: [Token]?
    }

    private static let formAllowedCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )
    private static let sangTacVietEndpoint = URL(string: "https://sangtacviet.com/index.php?ngmar=trans&langhint=chinese")!
    private static let dichHanVietEndpoint = URL(string: "https://dichhanviet.com/api/translate")!

    /// Converts Traditional Chinese characters to Simplified Chinese using iOS's built-in ICU transform (zero bundle overhead).
    static func toSimplifiedChinese(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        if let converted = text.applyingTransform(StringTransform(rawValue: "Hant-Hans"), reverse: false) {
            return converted
        }
        if let converted = text.applyingTransform(StringTransform(rawValue: "Traditional-Simplified"), reverse: false) {
            return converted
        }
        return text
    }

    static func containsCJK(_ text: String) -> Bool {
        text.contains(where: isCJK)
    }

    static func countCJK(_ text: String) -> Int {
        text.reduce(0) { $0 + (isCJK($1) ? 1 : 0) }
    }

    static func formURLEncode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: formAllowedCharacters) ?? text
    }

    static func mergedGlossary(from context: StoryAIContext) -> [String: String] {
        var merged = context.glossary
        for entry in context.allGlossaryEntries {
            let k = entry.original.trimmingCharacters(in: .whitespacesAndNewlines)
            let v = entry.translated.trimmingCharacters(in: .whitespacesAndNewlines)
            if !k.isEmpty && !v.isEmpty {
                merged[k] = v
            }
        }
        return merged
    }

    static func protectGlossary(segments: [String], glossary: [String: String]) -> ProtectedGlossaryResult {
        protectGlossary(segments: segments, glossary: glossary, extraNames: nil)
    }

    private static func protectGlossary(
        segments: [String],
        glossary: [String: String],
        extraNames: QTTrie?
    ) -> ProtectedGlossaryResult {
        let storyTrie = buildStoryTrie(from: glossary)
        let hasExtra = (extraNames?.count ?? 0) > 0
        guard storyTrie != nil || hasExtra else {
            return ProtectedGlossaryResult(
                protectedSegments: segments.map { toSimplifiedChinese($0) },
                replacements: []
            )
        }

        let simplifiedSegments = segments.map { toSimplifiedChinese($0) }
        let prefix: String = {
            for candidate in ["ZZQTG", "YYQTG", "XXQTG", "WWQTG", "VVQTG"] {
                if !simplifiedSegments.contains(where: { $0.localizedCaseInsensitiveContains(candidate) }) {
                    return candidate
                }
            }
            return "ZZQTM"
        }()

        var tokenByValue: [String: String] = [:]
        var replacements: [GlossaryPlaceholder] = []
        var protectedSegments: [String] = []
        protectedSegments.reserveCapacity(simplifiedSegments.count)

        func tokenFor(_ value: String) -> String {
            if let existing = tokenByValue[value] { return existing }
            let tok = "\(prefix)\(replacements.count)ZZ"
            tokenByValue[value] = tok
            replacements.append(GlossaryPlaceholder(token: tok, value: value))
            return tok
        }

        for seg in simplifiedSegments {
            guard containsCJK(seg) else {
                protectedSegments.append(seg)
                continue
            }
            let chars = Array(seg)
            let n = chars.count
            var out = ""
            out.reserveCapacity(seg.count)
            var i = 0
            while i < n {
                let sMatch = storyTrie?.longestMatch(in: chars, from: i)
                let nMatch = hasExtra ? extraNames?.longestMatch(in: chars, from: i) : nil
                if let sm = sMatch, (nMatch == nil || sm.len >= nMatch!.len) {
                    out.append(tokenFor(sm.value))
                    i += sm.len
                } else if let nm = nMatch {
                    out.append(tokenFor(nm.value))
                    i += nm.len
                } else {
                    out.append(chars[i])
                    i += 1
                }
            }
            protectedSegments.append(out)
        }

        return ProtectedGlossaryResult(protectedSegments: protectedSegments, replacements: replacements)
    }

    static func restoreGlossary(_ text: String, replacements: [GlossaryPlaceholder]) -> String {
        guard !replacements.isEmpty, !text.isEmpty else { return text }
        var out = text
        for item in replacements.sorted(by: { $0.token.count > $1.token.count }) {
            out = out.replacingOccurrences(of: item.token, with: item.value, options: [.caseInsensitive])
        }
        return out
    }

    static func looksLikeHTMLOrErrorPage(_ text: String) -> Bool {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return true }
        if lower.hasPrefix("<!doctype") || lower.hasPrefix("<html") || lower.hasPrefix("<head") || lower.hasPrefix("<body") {
            return true
        }
        if lower.contains("cf-browser-verification") || lower.contains("just a moment...") || lower.contains("attention required! | cloudflare") {
            return true
        }
        return false
    }

    private static func splitAndNormalize(
        _ raw: String,
        delimiter: String?,
        expectedCount: Int,
        cleanSTV: Bool
    ) -> [String]? {
        var cleaned = raw
        while let first = cleaned.unicodeScalars.first, first.value > 65000 {
            cleaned.unicodeScalars.removeFirst()
        }
        guard !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !looksLikeHTMLOrErrorPage(cleaned) else {
            return nil
        }
        cleaned = cleaned.replacingOccurrences(of: "\r\n", with: "\n")

        func normalizePiece(_ s: String) -> String {
            var p = s
            if cleanSTV {
                p = p.replacingOccurrences(of: "\t", with: "")
                p = p.replacingOccurrences(of: " = ", with: " ")
            }
            return p.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        }

        if expectedCount <= 1 || delimiter == nil {
            return [normalizePiece(cleaned)]
        }
        let pieces = cleaned.components(separatedBy: delimiter!)
        guard pieces.count == expectedCount else { return nil }
        return pieces.map(normalizePiece)
    }

    static func parseSangTacVietResponse(_ raw: String, delimiter: String?, expectedCount: Int) -> [String]? {
        splitAndNormalize(raw, delimiter: delimiter, expectedCount: expectedCount, cleanSTV: true)
    }

    static func parseDichHanVietResponse(_ data: Data, delimiter: String?, expectedCount: Int) -> [String]? {
        if let plain = (try? JSONDecoder().decode(DHVPlainOnly.self, from: data))?.plainVi,
           !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return splitAndNormalize(plain, delimiter: delimiter, expectedCount: expectedCount, cleanSTV: false)
        }
        if let tokens = (try? JSONDecoder().decode(DHVTokenOnly.self, from: data))?.tokens, !tokens.isEmpty {
            let combined = tokens.compactMap(\.vi).joined()
            if !combined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return splitAndNormalize(combined, delimiter: delimiter, expectedCount: expectedCount, cleanSTV: false)
            }
        }
        return nil
    }

    static func parseCustomResponse(_ data: Data, delimiter: String?, expectedCount: Int) -> [String]? {
        if let json = try? JSONDecoder().decode(JSONValue.self, from: data) {
            for key in ["segments", "translations", "items", "results"] {
                if case .array(let arr) = json[key], arr.count == expectedCount {
                    let strings = arr.compactMap {
                        $0.string?.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
                    }
                    if strings.count == expectedCount { return strings }
                }
            }
            for key in ["plainVi", "text", "translated", "translation", "result", "data", "output"] {
                if let s = json[key]?.string {
                    return splitAndNormalize(s, delimiter: delimiter, expectedCount: expectedCount, cleanSTV: false)
                }
            }
            if let direct = json.string {
                return splitAndNormalize(direct, delimiter: delimiter, expectedCount: expectedCount, cleanSTV: false)
            }
            return nil
        }
        guard let raw = String(data: data, encoding: .utf8) else { return nil }
        return splitAndNormalize(raw, delimiter: delimiter, expectedCount: expectedCount, cleanSTV: false)
    }

    private static func pickDelimiter(for provider: QuickTransProvider, batch: [String]) -> (joiner: String, splitter: String) {
        let candidates: [(String, String)] = provider == .sangTacViet
            ? [("|||", "|||"), ("\n§§§\n", "§§§"), ("\n⟦QT⟧\n", "⟦QT⟧")]
            : [("\n§§§\n", "§§§"), ("\n⟦QT⟧\n", "⟦QT⟧"), ("|||", "|||")]
        for pair in candidates {
            if !batch.contains(where: { $0.contains(pair.1) }) {
                return pair
            }
        }
        return ("\n⟦QTS⟧\n", "⟦QTS⟧")
    }

    private static func hasExcessiveUntranslatedCJK(input: [String], output: [String]) -> Bool {
        let inCJK = input.reduce(0) { $0 + countCJK($1) }
        guard inCJK >= 12 else { return false }
        let outCJK = output.reduce(0) { $0 + countCJK($1) }
        return outCJK * 10 >= inCJK * 7
    }

    /// Translates segments via online QuickTrans (VietPhrase) servers with automatic Traditional → Simplified conversion,
    /// per-story glossary & optional imported Names protection, and automatic provider failover.
    func translateOnline(
        segments: [String],
        glossary: [String: String] = [:],
        provider overrideProvider: QuickTransProvider? = nil,
        customEndpoint overrideCustomURL: String? = nil
    ) async throws -> [String] {
        guard !segments.isEmpty else { return [] }

        let trimmed = segments.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let anyInputCJK = trimmed.contains(where: Self.containsCJK)
        if !anyInputCJK {
            return trimmed
        }

        ensureLoaded()
        let (extraNames, canOfflineFallback) = lock.withLock {
            (importedNamesTrie, hasImported && importedVietPhraseCount >= 500)
        }

        let protected = Self.protectGlossary(segments: trimmed, glossary: glossary, extraNames: extraNames)
        var result = trimmed
        var cjkIndices: [Int] = []
        var cjkTexts: [String] = []
        cjkIndices.reserveCapacity(trimmed.count)
        cjkTexts.reserveCapacity(trimmed.count)

        for (idx, text) in protected.protectedSegments.enumerated() {
            if text.isEmpty {
                result[idx] = ""
            } else if Self.containsCJK(text) {
                cjkIndices.append(idx)
                cjkTexts.append(text)
            } else {
                result[idx] = Self.restoreGlossary(text, replacements: protected.replacements)
            }
        }

        if cjkTexts.isEmpty {
            return result
        }

        let chosen = overrideProvider ?? preferredProvider
        let customURL = (overrideCustomURL ?? customEndpointURL).trimmingCharacters(in: .whitespacesAndNewlines)
        let chain: [QuickTransProvider] = {
            switch chosen {
            case .auto: return [.sangTacViet, .dichHanViet]
            case .sangTacViet: return [.sangTacViet]
            case .dichHanViet: return [.dichHanViet]
            case .custom: return [.custom]
            }
        }()

        var lastError: Error?
        var triedNames: [String] = []
        for candidate in chain {
            try Task.checkCancellation()
            triedNames.append(candidate.shortTitle)
            do {
                let translatedCJK = try await executeOnlineProvider(candidate, texts: cjkTexts, customURL: customURL)
                for (pos, origIdx) in cjkIndices.enumerated() {
                    let piece = translatedCJK[pos]
                    result[origIdx] = piece.isEmpty
                        ? trimmed[origIdx]
                        : Self.restoreGlossary(piece, replacements: protected.replacements)
                }
                return result
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }

        if canOfflineFallback && chosen != .custom {
            return translate(segments: segments, glossary: glossary)
        }

        let detail = (lastError as? AIGatewayError)?.hudText ?? lastError?.localizedDescription ?? "Lỗi kết nối."
        throw AIGatewayError.transport("Không dịch được QuickTrans online (\(triedNames.joined(separator: ", "))): \(detail)")
    }

    private func executeOnlineProvider(
        _ provider: QuickTransProvider,
        texts: [String],
        customURL: String
    ) async throws -> [String] {
        let maxBatchChars: Int = {
            switch provider {
            case .auto, .sangTacViet: return 5500
            case .dichHanViet: return 3000
            case .custom: return 4000
            }
        }()

        var output: [String] = []
        output.reserveCapacity(texts.count)
        var batch: [String] = []
        var batchChars = 0

        for text in texts {
            let cost = text.count + 6
            if !batch.isEmpty && batchChars + cost > maxBatchChars {
                let translated = try await translateBatchRecursive(provider: provider, batch: batch, customURL: customURL)
                output.append(contentsOf: translated)
                batch.removeAll(keepingCapacity: true)
                batchChars = 0
            }
            batch.append(text)
            batchChars += cost
        }
        if !batch.isEmpty {
            let translated = try await translateBatchRecursive(provider: provider, batch: batch, customURL: customURL)
            output.append(contentsOf: translated)
        }
        return output
    }

    private func translateBatchRecursive(
        provider: QuickTransProvider,
        batch: [String],
        customURL: String
    ) async throws -> [String] {
        try Task.checkCancellation()
        if let parsed = try await requestProvider(provider, batch: batch, customURL: customURL) {
            if Self.hasExcessiveUntranslatedCJK(input: batch, output: parsed) {
                throw AIGatewayError.transport("\(provider.shortTitle) trả về nội dung chưa dịch.")
            }
            return parsed
        }
        if batch.count > 1 {
            let mid = batch.count / 2
            let left = try await translateBatchRecursive(provider: provider, batch: Array(batch[..<mid]), customURL: customURL)
            let right = try await translateBatchRecursive(provider: provider, batch: Array(batch[mid...]), customURL: customURL)
            return left + right
        }
        throw AIGatewayError.transport("\(provider.shortTitle) trả dữ liệu không đúng định dạng.")
    }

    private func requestProvider(
        _ provider: QuickTransProvider,
        batch: [String],
        customURL: String
    ) async throws -> [String]? {
        let single = batch.count <= 1
        let delim = single ? nil : Self.pickDelimiter(for: provider, batch: batch)
        let joined = single ? (batch.first ?? "") : batch.joined(separator: delim!.joiner)
        let splitter = delim?.splitter
        let expected = batch.count

        switch provider {
        case .auto, .sangTacViet:
            return try await requestSangTacViet(joined: joined, splitter: splitter, expectedCount: expected)
        case .dichHanViet:
            return try await requestDichHanViet(joined: joined, splitter: splitter, expectedCount: expected)
        case .custom:
            return try await requestCustom(urlString: customURL, joined: joined, splitter: splitter, expectedCount: expected)
        }
    }

    private func requestSangTacViet(joined: String, splitter: String?, expectedCount: Int) async throws -> [String]? {
        var req = URLRequest(url: Self.sangTacVietEndpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 14
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://sangtacviet.com", forHTTPHeaderField: "Origin")
        req.setValue("https://sangtacviet.com/trans/", forHTTPHeaderField: "Referer")
        let formBody = "ajax=trans&nonodes=true&content=\(Self.formURLEncode(joined))"
        req.httpBody = Data(formBody.utf8)
        _ = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)

        let (data, response) = try await MeineNetwork.apiSession.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 { throw AIGatewayError.rateLimited(http: 429) }
        guard (200..<300).contains(code) else {
            throw AIGatewayError.transport("HTTP \(code).")
        }
        guard let raw = String(data: data, encoding: .utf8) else { return nil }
        return Self.parseSangTacVietResponse(raw, delimiter: splitter, expectedCount: expectedCount)
    }

    private func requestDichHanViet(joined: String, splitter: String?, expectedCount: Int) async throws -> [String]? {
        var req = URLRequest(url: Self.dichHanVietEndpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 14
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("gzip, deflate, br", forHTTPHeaderField: "Accept-Encoding")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONEncoder().encode(["text": joined])
        _ = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)

        let (data, response) = try await MeineNetwork.apiSession.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 { throw AIGatewayError.rateLimited(http: 429) }
        guard (200..<300).contains(code) else {
            throw AIGatewayError.transport("HTTP \(code).")
        }
        return Self.parseDichHanVietResponse(data, delimiter: splitter, expectedCount: expectedCount)
    }

    private func requestCustom(urlString: String, joined: String, splitter: String?, expectedCount: Int) async throws -> [String]? {
        guard !urlString.isEmpty,
              let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              let host = url.host, !host.isEmpty else {
            throw AIGatewayError.transport("Chưa nhập URL máy chủ QuickTrans tùy chỉnh hợp lệ.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 16
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/plain", forHTTPHeaderField: "Accept")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONEncoder().encode(["text": joined])
        _ = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)

        let (data, response) = try await MeineNetwork.apiSession.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 { throw AIGatewayError.rateLimited(http: 429) }
        guard (200..<300).contains(code) else {
            throw AIGatewayError.transport("HTTP \(code).")
        }
        return Self.parseCustomResponse(data, delimiter: splitter, expectedCount: expectedCount)
    }

    // MARK: - AI Hybrid Modes (Mode 1: Rearrange Only / Mode 2: Percentage Freedom 0...100%)

    static func buildHybridContext(
        base: StoryAIContext,
        mode: QuickTransMode,
        freedomPercent: Int
    ) -> StoryAIContext {
        var ctx = base
        let pct = min(100, max(0, freedomPercent))
        let qtInstruction: String
        switch mode {
        case .pure:
            qtInstruction = ""
        case .aiRearrange:
            qtInstruction = """
            [CHẾ ĐỘ QUICKTRANS + AI SẮP XẾP (CHẾ ĐỘ 1)]
            Mỗi đoạn gồm bản [Gốc] và bản [QT] (QuickTrans).
            Nhiệm vụ: CHỈ sắp xếp lại trật tự từ ngữ và câu cú từ bản [QT] cho đúng ngữ pháp tiếng Việt, mượt mà, dễ hiểu.
            BẮT BUỘC: Giữ nguyên 100% tên nhân vật, địa danh, cảnh giới, chiêu thức, xưng hô và nghĩa cốt lõi của bản [QT]. KHÔNG tự ý bịa thêm, bỏ bớt tình tiết hay viết lại theo hướng sáng tác mới. Chỉ xuất ra bản tiếng Việt đã sắp xếp (không giữ nhãn [Gốc]/[QT]).
            """
        case .aiFreedom:
            let tierRule: String
            switch pct {
            case 0...25:
                tierRule = "Mức chỉnh sửa \(pct)% (Rất sát QT): Giữ ~80–95% câu chữ và từ Hán-Việt của bản [QT], chỉ đảo lại cấu trúc ngược và bỏ từ nối gượng."
            case 26...55:
                tierRule = "Mức chỉnh sửa \(pct)% (Cân bằng QT & mượt mà): Dùng bản [QT] làm khung chính, biên tập lại câu văn trôi chảy tự nhiên theo văn phong truyện tiếng Việt, giữ nguyên toàn bộ tên riêng và thuật ngữ của [QT]."
            case 56...80:
                tierRule = "Mức chỉnh sửa \(pct)% (Dịch biên tập sâu): Dựa vào cả [Gốc] và nền [QT] để diễn đạt tự nhiên, giàu sắc thái truyện dịch Việt; vẫn giữ thống nhất tên nhân vật, địa danh, chiêu thức từ [QT]."
            default:
                tierRule = "Mức chỉnh sửa \(pct)% (Dịch văn học thoát ý): Dịch tự nhiên, trau chuốt như dịch giả chuyên nghiệp từ bản [Gốc], sử dụng bản [QT] làm nguồn tham chiếu chuẩn cho tên riêng và thuật ngữ."
            }
            qtInstruction = """
            [CHẾ ĐỘ QUICKTRANS + AI TÙY BIẾN \(pct)% (CHẾ ĐỘ 2)]
            Mỗi đoạn gồm bản [Gốc] và bản [QT] (QuickTrans).
            \(tierRule)
            Chỉ xuất ra bản dịch tiếng Việt hoàn chỉnh tương ứng từng đoạn, KHÔNG lặp lại nhãn [Gốc] hay [QT].
            """
        }
        if !qtInstruction.isEmpty {
            ctx.customPrompt = ctx.customPrompt.isEmpty
                ? qtInstruction
                : "\(qtInstruction)\n\n\(ctx.customPrompt)"
        }
        return ctx
    }

    static func buildHybridSegments(rawSegments: [String], qtSegments: [String]) -> [String] {
        zip(rawSegments, qtSegments).map { raw, qt in
            "[Gốc]: \(raw)\n[QT]: \(qt)"
        }
    }

    func translateWithMode(
        segments: [String],
        context: StoryAIContext,
        mode: QuickTransMode,
        freedomPercent: Int,
        previousContext: String? = nil
    ) async throws -> [String] {
        let merged = Self.mergedGlossary(from: context)
        let qtDraft = try await translateOnline(segments: segments, glossary: merged)
        if mode == .pure || (mode == .aiFreedom && freedomPercent <= 0) {
            return qtDraft
        }
        let hybridCtx = Self.buildHybridContext(base: context, mode: mode, freedomPercent: freedomPercent)
        let hybridInputs = Self.buildHybridSegments(rawSegments: segments, qtSegments: qtDraft)
        let aiOut = try await AIGatewayClient.shared.translate(
            segments: hybridInputs,
            context: hybridCtx,
            previousContext: previousContext
        )
        return aiOut.map { line in
            line
                .replacingOccurrences(of: #"^\s*\[(QT|Gốc|Dịch)\]\s*:?\s*"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    // MARK: - Minimal Built-In ZIP Text Extractor (for QuickTrans .zip dictionary packs)

    private enum ZipFileReader {
        static func extractTextEntries(from url: URL) throws -> [(name: String, data: Data)] {
            let fm = FileManager.default
            let tmpDir = fm.temporaryDirectory.appendingPathComponent("meine_qt_zip_\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tmpDir) }
            // Reuse existing ArchiveStreamEngine zip extraction if available, else read raw stored entries
            let raw = try Data(contentsOf: url)
            var out: [(String, Data)] = []
            // Minimal central-directory/local-header parser supporting stored (method 0) and deflate (method 8 via NSData.decompressed)
            let bytes = [UInt8](raw)
            let n = bytes.count
            var offset = 0
            while offset + 30 <= n {
                guard bytes[offset] == 0x50, bytes[offset + 1] == 0x4B,
                      bytes[offset + 2] == 0x03, bytes[offset + 3] == 0x04 else { break }
                let method = UInt16(bytes[offset + 8]) | (UInt16(bytes[offset + 9]) << 8)
                let compSize = Int(UInt32(bytes[offset + 18]) | (UInt32(bytes[offset + 19]) << 8) | (UInt32(bytes[offset + 20]) << 16) | (UInt32(bytes[offset + 21]) << 24))
                let nameLen = Int(UInt16(bytes[offset + 26]) | (UInt16(bytes[offset + 27]) << 8))
                let extraLen = Int(UInt16(bytes[offset + 28]) | (UInt16(bytes[offset + 29]) << 8))
                let nameStart = offset + 30
                let dataStart = nameStart + nameLen + extraLen
                let dataEnd = dataStart + compSize
                guard dataEnd <= n, compSize >= 0 else { break }
                let name = String(bytes: bytes[nameStart..<(nameStart + nameLen)], encoding: .utf8) ?? ""
                if name.lowercased().hasSuffix(".txt") && !name.contains("__MACOSX") {
                    let slice = Data(bytes[dataStart..<dataEnd])
                    if method == 0 {
                        out.append((name, slice))
                    } else if method == 8 {
                        if let decomp = try? (slice as NSData).decompressed(using: .zlib) as Data {
                            out.append((name, decomp))
                        }
                    }
                }
                offset = dataEnd
            }
            return out
        }
    }

    // MARK: - Built-in Starter Dictionaries (Punctuation, Ignored, LuatNhan, Pronouns, VietPhrase, Hán-Việt)

    private static let chinesePunctuation: [Character: String] = [
        "，": ",", "。": ".", "！": "!", "？": "?", "：": ":", "；": ";",
        "“": "“", "”": "”", "‘": "‘", "’": "’", "「": "“", "」": "”",
        "『": "“", "』": "”", "（": "(", "）": ")", "【": "[", "】": "]",
        "《": "«", "》": "»", "、": ",", "…": "…", "—": "—"
    ]

    private static let starterIgnored: Set<String> = ["的", "了", "着", "地", "得"]

    private static let starterLuatNhan: [(String, String)] = [
        ("把{0}给", "đem {0} cho"),
        ("被{0}打", "bị {0} đánh"),
        ("比{0}更", "so với {0} càng"),
        ("在{0}里", "ở trong {0}"),
        ("在{0}中", "ở trong {0}"),
        ("在{0}上", "ở trên {0}"),
        ("在{0}下", "ở dưới {0}"),
        ("从{0}中", "từ trong {0}"),
        ("对{0}说", "nói với {0}")
    ]

    private static let starterPronouns: [String: String] = [
        "我们": "chúng ta", "你们": "các ngươi", "他们": "bọn họ", "她们": "các nàng",
        "自己": "chính mình", "大家": "mọi người", "别人": "người khác", "阁下": "các hạ",
        "前辈": "tiền bối", "晚辈": "vãn bối", "在下": "tại hạ", "本座": "bản tọa",
        "老夫": "lão phu", "老子": "lão tử", "小人": "tiểu nhân", "师父": "sư phụ",
        "师兄": "sư huynh", "师姐": "sư tỷ", "师弟": "sư đệ", "师妹": "sư muội",
        "宗主": "tông chủ", "长老": "trưởng lão", "弟子": "đệ tử", "陛下": "bệ hạ",
        "殿下": "điện hạ", "公子": "công tử", "小姐": "tiểu thư", "姑娘": "cô nương",
        "大人": "đại nhân", "道友": "đạo hữu", "圣女": "thánh nữ", "少爷": "thiếu gia"
    ]

    private static let starterNames: [String: String] = [
        "九州": "Cửu Châu", "大荒": "Đại Hoang", "天界": "Thiên Giới", "仙界": "Tiên Giới",
        "魔界": "Ma Giới", "妖界": "Yêu Giới", "冥界": "Minh Giới", "修真界": "Tu Chân Giới",
        "炼气": "Luyện Khí", "筑基": "Trúc Cơ", "金丹": "Kim Đan", "元婴": "Nguyên Anh",
        "化神": "Hóa Thần", "渡劫": "Độ Kiếp", "大乘": "Đại Thừa", "飞升": "Phi Thăng",
        "斗气": "Đấu Khí", "灵气": "Linh Khí", "真元": "Chân Nguyên", "神识": "Thần Thức",
        "灵石": "Linh Thạch", "丹药": "Đan Dược", "法宝": "Pháp Bảo", "灵宝": "Linh Bảo",
        "功法": "Công Pháp", "秘籍": "Bí Tịch", "剑气": "Kiếm Khí", "剑意": "Kiếm Ý",
        "阵法": "Trận Pháp", "禁制": "Cấm Chế", "空间戒指": "Không Gian Giới Chỉ"
    ]

    private static let starterVietPhrase: [String: String] = [
        // Core grammar & connectors
        "因为": "bởi vì", "所以": "cho nên", "但是": "nhưng mà", "可是": "nhưng mà",
        "不过": "bất quá", "然而": "tuy nhiên", "如果": "nếu như", "要是": "nếu như",
        "虽然": "tuy rằng", "即使": "cho dù", "就算": "cho dù", "只要": "chỉ cần",
        "只有": "chỉ có", "无论": "bất luận", "不管": "bất kể", "而且": "hơn nữa",
        "并且": "đồng thời", "或者": "hoặc là", "还是": "hay là", "已经": "đã",
        "正在": "đang", "刚刚": "vừa mới", "刚才": "vừa nãy", "现在": "bây giờ",
        "以后": "sau này", "以前": "trước kia", "时候": "lúc", "突然": "đột nhiên",
        "忽然": "bỗng nhiên", "立刻": "lập tức", "马上": "lập tức", "终于": "cuối cùng",
        "竟然": "lại dám", "居然": "không ngờ", "果然": "quả nhiên", "原来": "hóa ra",
        "难道": "chẳng lẽ", "其实": "thật ra", "确实": "quả thật", "的确": "đích thực",
        "当然": "đương nhiên", "肯定": "khẳng định", "一定": "nhất định", "必须": "nhất định phải",
        "应该": "hẳn là", "可能": "có thể", "可以": "có thể", "能够": "có thể",
        "不能": "không thể", "不可": "không thể", "不会": "sẽ không", "没有": "không có",
        "不是": "không phải", "不要": "đừng", "别": "đừng", "怎么": "làm sao",
        "为什么": "tại sao", "什么": "cái gì", "哪里": "nơi nào", "这里": "nơi này",
        "那里": "nơi đó", "这么": "như vậy", "那么": "như thế", "这样": "như vậy",
        "那样": "như thế", "一样": "giống nhau", "一起": "cùng nhau", "一直": "luôn luôn",
        "一切": "tất cả", "所有": "tất cả", "非常": "vô cùng", "十分": "vô cùng",
        "极其": "cực kỳ", "稍微": "hơi", "有点": "có chút", "一点": "một chút",
        "一些": "một ít", "很多": "rất nhiều", "不少": "không ít", "几乎": "gần như",
        "完全": "hoàn toàn", "根本": "căn bản", "简直": "quả thực", "甚至": "thậm chí",
        "至少": "ít nhất", "最多": "nhiều nhất", "大概": "đại khái", "或许": "có lẽ",
        "恐怕": "e rằng", "幸好": "may mà", "可惜": "đáng tiếc", "真是": "thật là",
        // Common actions & storytelling verbs
        "知道": "biết", "明白": "hiểu rõ", "清楚": "rõ ràng", "觉得": "cảm thấy",
        "认为": "cho rằng", "以为": "tưởng rằng", "发现": "phát hiện", "看见": "nhìn thấy",
        "看到": "nhìn thấy", "看着": "nhìn chằm chằm", "看了一眼": "liếc nhìn một cái",
        "听见": "nghe thấy", "听到": "nghe thấy", "说道": "nói", "问道": "hỏi",
        "笑道": "cười nói", "冷笑": "cười lạnh", "微笑": "mỉm cười", "苦笑": "cười khổ",
        "大笑": "cười lớn", "怒喝": "quát lớn", "大喝": "quát lớn", "低声": "thấp giọng",
        "轻声": "nhẹ giọng", "沉声": "trầm giọng", "淡淡": "nhàn nhạt", "缓缓": "chậm rãi",
        "慢慢": "từ từ", "迅速": "nhanh chóng", "猛然": "mạnh mẽ", "顿时": "lập tức",
        "瞬间": "trong nháy mắt", "刹那": "chớp mắt", "片刻": "một lát", "良久": "hồi lâu",
        "点头": "gật đầu", "摇头": "lắc đầu", "皱眉": "nhíu mày", "叹气": "thở dài",
        "叹息": "thở dài", "转身": "xoay người", "起身": "đứng dậy", "站起": "đứng dậy",
        "坐下": "ngồi xuống", "走出": "bước ra", "走进": "bước vào", "离开": "rời đi",
        "出现": "xuất hiện", "消失": "biến mất", "回来": "trở về", "回去": "trở về",
        "开始": "bắt đầu", "结束": "kết thúc", "继续": "tiếp tục", "停止": "dừng lại",
        "准备": "chuẩn bị", "决定": "quyết định", "打算": "dự định", "希望": "hy vọng",
        "想要": "muốn", "需要": "cần", "愿意": "bằng lòng", "喜欢": "thích",
        "讨厌": "chán ghét", "害怕": "sợ hãi", "担心": "lo lắng", "震惊": "chấn kinh",
        "惊讶": "kinh ngạc", "惊骇": "kinh hãi", "愤怒": "phẫn nộ", "高兴": "vui mừng",
        "激动": "kích động", "平静": "bình tĩnh", "冷静": "bình tĩnh", "冰冷": "lạnh băng",
        "温暖": "ấm áp", "强大": "mạnh mẽ", "恐怖": "khủng bố", "可怕": "đáng sợ",
        "厉害": "lợi hại", "惊人": "kinh người", "神秘": "thần bí", "奇怪": "kỳ lạ",
        "普通": "bình thường", "简单": "đơn giản", "困难": "khó khăn", "危险": "nguy hiểm",
        "安全": "an toàn", "重要": "quan trọng", "真正": "chân chính", "直接": "trực tiếp",
        "出手": "ra tay", "动手": "động thủ", "攻击": "công kích", "防御": "phòng ngự",
        "抵挡": "chống đỡ", "闪避": "né tránh", "击杀": "đánh giết", "斩杀": "chém giết",
        "突破": "đột phá", "修炼": "tu luyện", "闭关": "bế quan", "气息": "khí tức",
        "力量": "lực lượng", "实力": "thực lực", "境界": "cảnh giới", "修为": "tu vi",
        "天赋": "thiên phú", "血脉": "huyết mạch", "灵魂": "linh hồn", "身体": "thân thể",
        "目光": "ánh mắt", "眼神": "ánh mắt", "脸色": "sắc mặt", "神色": "thần sắc",
        "表情": "biểu cảm", "声音": "âm thanh", "世界": "thế giới", "天地": "thiên địa",
        "虚空": "hư không", "光芒": "ánh sáng", "火焰": "ngọn lửa", "雷霆": "lôi đình",
        "剑光": "kiếm quang", "身影": "thân ảnh", "心中": "trong lòng", "心里": "trong lòng",
        "眼前": "trước mắt", "面前": "trước mặt", "身后": "phía sau", "周围": "xung quanh",
        "天下": "thiên hạ", "江湖": "giang hồ", "家族": "gia tộc", "宗门": "tông môn",
        "帝国": "đế quốc", "皇朝": "hoàng triều", "学院": "học viện", "城市": "thành phố",
        "房间": "căn phòng", "大殿": "đại điện", "山峰": "đỉnh núi", "森林": "rừng rậm",
        "系统": "hệ thống", "任务": "nhiệm vụ", "奖励": "phần thưởng", "属性": "thuộc tính",
        "等级": "đẳng cấp", "经验": "kinh nghiệm", "技能": "kỹ năng", "装备": "trang bị"
    ]

    private static let starterPhienAm: [String: String] = [
        "一": "nhất", "二": "nhị", "三": "tam", "四": "tứ", "五": "ngũ", "六": "lục", "七": "thất", "八": "bát", "九": "cửu", "十": "thập",
        "百": "bách", "千": "thiên", "万": "vạn", "亿": "ức", "零": "linh", "两": "lưỡng", "半": "bán",
        "我": "ta", "你": "ngươi", "他": "hắn", "她": "nàng", "它": "nó", "们": "các", "这": "này", "那": "kia",
        "人": "người", "大": "đại", "小": "tiểu", "多": "nhiều", "少": "ít", "长": "trường", "短": "đoản", "高": "cao", "低": "thấp",
        "好": "tốt", "坏": "xấu", "新": "mới", "老": "lão", "快": "nhanh", "慢": "chậm", "强": "cường", "弱": "nhược",
        "天": "thiên", "地": "địa", "日": "nhật", "月": "nguyệt", "星": "tinh", "风": "phong", "云": "vân", "雨": "vũ", "雪": "tuyết", "雷": "lôi",
        "电": "điện", "光": "quang", "影": "ảnh", "火": "hỏa", "水": "thủy", "木": "mộc", "金": "kim", "土": "thổ", "山": "sơn", "海": "hải",
        "河": "hà", "江": "giang", "湖": "hồ", "林": "lâm", "石": "thạch", "玉": "ngọc", "铁": "thiết", "剑": "kiếm", "刀": "đao", "枪": "thương",
        "弓": "cung", "箭": "tiễn", "拳": "quyền", "掌": "chưởng", "指": "chỉ", "腿": "thối", "身": "thân", "心": "tâm", "手": "tay", "足": "túc",
        "头": "đầu", "目": "mục", "眼": "mắt", "口": "khẩu", "耳": "nhĩ", "鼻": "tị", "血": "huyết", "骨": "cốt", "肉": "nhục", "气": "khí",
        "神": "thần", "仙": "tiên", "魔": "ma", "妖": "yêu", "鬼": "quỷ", "佛": "phật", "道": "đạo", "圣": "thánh", "帝": "đế", "皇": "hoàng",
        "王": "vương", "尊": "tôn", "主": "chủ", "宗": "tông", "门": "môn", "派": "phái", "教": "giáo", "族": "tộc", "家": "gia", "国": "quốc",
        "城": "thành", "宫": "cung", "殿": "điện", "阁": "các", "楼": "lâu", "塔": "tháp", "洞": "động", "府": "phủ", "院": "viện", "村": "thôn",
        "龙": "long", "凤": "phượng", "虎": "hổ", "狼": "lang", "蛇": "xà", "鹰": "ưng", "马": "mã", "牛": "ngưu", "兽": "thú", "灵": "linh",
        "魂": "hồn", "魄": "phách", "丹": "đan", "药": "dược", "宝": "bảo", "器": "khí", "阵": "trận", "符": "phù", "印": "ấn", "法": "pháp",
        "术": "thuật", "功": "công", "诀": "quyết", "经": "kinh", "书": "thư", "卷": "quyển", "章": "chương", "第": "đệ", "回": "hồi", "集": "tập",
        "是": "là", "有": "có", "无": "vô", "不": "không", "非": "phi", "在": "ở", "来": "đến", "去": "đi", "出": "ra", "入": "vào",
        "上": "trên", "下": "dưới", "左": "trái", "右": "phải", "前": "trước", "后": "sau", "内": "trong", "外": "ngoài", "中": "trung", "间": "gian",
        "东": "đông", "西": "tây", "南": "nam", "北": "bắc", "里": "trong", "边": "bên", "处": "chỗ", "方": "phương", "向": "hướng", "位": "vị",
        "看": "nhìn", "见": "thấy", "听": "nghe", "说": "nói", "问": "hỏi", "答": "đáp", "笑": "cười", "哭": "khóc", "怒": "nộ", "惊": "kinh",
        "喜": "hỉ", "悲": "bi", "爱": "ái", "恨": "hận", "怕": "sợ", "想": "nghĩ", "知": "biết", "觉": "giác", "悟": "ngộ", "修": "tu",
        "炼": "luyện", "战": "chiến", "斗": "đấu", "杀": "sát", "斩": "trảm", "破": "phá", "灭": "diệt", "生": "sinh", "死": "tử", "活": "sống",
        "伤": "thương", "痛": "đau", "打": "đánh", "击": "kích", "挡": "đỡ", "闪": "né", "逃": "chạy", "追": "đuổi", "飞": "bay", "走": "đi",
        "跑": "chạy", "跳": "nhảy", "落": "rơi", "站": "đứng", "坐": "ngồi", "卧": "nằm", "睡": "ngủ", "醒": "tỉnh", "吃": "ăn", "喝": "uống",
        "拿": "cầm", "放": "đặt", "开": "mở", "关": "đóng", "给": "cho", "取": "lấy", "得": "được", "失": "mất", "用": "dùng", "做": "làm",
        "为": "vì", "以": "lấy", "与": "cùng", "和": "và", "及": "cùng", "或": "hoặc", "但": "nhưng", "却": "lại", "而": "mà", "则": "thì",
        "若": "nếu", "如": "như", "似": "tựa", "像": "giống", "比": "so", "更": "càng", "最": "nhất", "极": "cực", "太": "quá", "很": "rất",
        "真": "thật", "假": "giả", "虚": "hư", "实": "thực", "空": "không", "满": "đầy", "全": "toàn", "皆": "đều", "都": "đều", "只": "chỉ",
        "就": "liền", "便": "liền", "才": "mới", "又": "lại", "再": "lại", "还": "còn", "也": "cũng", "已": "đã", "将": "sẽ", "要": "muốn",
        "会": "sẽ", "能": "có thể", "可": "có thể", "当": "đương", "应": "ứng", "必": "tất", "须": "cần", "把": "đem", "被": "bị", "让": "khiến",
        "叫": "gọi", "令": "khiến", "使": "khiến", "对": "đối", "从": "từ", "到": "đến", "至": "tới", "于": "tại", "之": "của",
        "其": "kỳ", "此": "này", "彼": "kia", "何": "hà", "谁": "ai", "哪": "nào", "几": "mấy", "每": "mỗi", "各": "các", "众": "chúng",
        "年": "năm", "岁": "tuổi", "时": "giờ", "刻": "khắc", "息": "tức", "瞬": "thuấn", "今": "nay", "明": "minh", "昨": "hôm qua", "古": "cổ",
        "白": "trắng", "黑": "đen", "红": "đỏ", "青": "thanh", "蓝": "lam", "紫": "tím", "黄": "vàng", "绿": "lục", "灰": "xám", "银": "bạc",
        "冷": "lạnh", "热": "nóng", "寒": "hàn", "炎": "viêm", "暗": "ám", "亮": "sáng", "深": "sâu", "浅": "nông", "远": "xa", "近": "gần",
        "男": "nam", "女": "nữ", "父": "phụ", "母": "mẫu", "兄": "huynh", "弟": "đệ", "姐": "tỷ", "妹": "muội", "子": "tử", "儿": "nhi",
        "师": "sư", "徒": "đồ", "友": "hữu", "敌": "địch", "兵": "binh", "军": "quân", "客": "khách", "官": "quan", "民": "dân",
        "吧": "thôi", "呢": "nhỉ", "吗": "sao", "啊": "a", "呀": "nha", "嘛": "mà", "哦": "ồ", "嗯": "ừ"
    ]
}
