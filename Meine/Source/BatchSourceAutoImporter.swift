import CryptoKit
import DataDetection
import Foundation
import UIKit

// MARK: - Batch Import Shared Models (V2 Hybrid Auto-Import Pipeline)

enum BatchImportOrigin: String, Sendable, Equatable {
    case foregroundClipboard
    case manualPaste
    case manualSingleURL
}

struct BatchMihonRepoRegistration: Sendable, Equatable {
    var name: String
    var repoURL: String
    var shortName: String
}

struct BatchResolvedManifestEntry: Sendable, Equatable {
    var manifest: SourceManifest
    var showNSFWOverride: Bool?
    var preserveDefaultSFW: Bool
    var isMergeBundle: Bool
    var savedMihonRepo: BatchMihonRepoRegistration?
    var preferredInitialUpstreamIDs: [String]?

    init(
        manifest: SourceManifest,
        showNSFWOverride: Bool? = nil,
        preserveDefaultSFW: Bool = true,
        isMergeBundle: Bool = false,
        savedMihonRepo: BatchMihonRepoRegistration? = nil,
        preferredInitialUpstreamIDs: [String]? = nil
    ) {
        self.manifest = manifest
        self.showNSFWOverride = showNSFWOverride
        self.preserveDefaultSFW = preserveDefaultSFW
        self.isMergeBundle = isMergeBundle
        self.savedMihonRepo = savedMihonRepo
        self.preferredInitialUpstreamIDs = preferredInitialUpstreamIDs
    }
}

enum BatchSourceOutcome: Sendable, Equatable {
    case resolved(BatchResolvedManifestEntry)
    case lyricsIntegratedNote(repoName: String, count: Int)
    case ignoredNonSource(label: String)
    case failed(label: String, reason: String)
}

struct BatchImportSummary: Sendable, Equatable {
    var addedSourceCount: Int = 0
    var updatedSourceCount: Int = 0
    var addedUpstreamCount: Int = 0
    var skippedAlreadyInstalledCount: Int = 0
    var lyricsIntegratedCount: Int = 0
    var ignoredNonSourceCount: Int = 0
    var failedCount: Int = 0
    var firstFailureReason: String? = nil
    var primaryImportedSourceID: SourceID? = nil
    var primaryImportedSourceName: String? = nil

    var hasAnyImportedOrUpdated: Bool {
        addedSourceCount > 0 || updatedSourceCount > 0 || lyricsIntegratedCount > 0
    }

    var hasAnyRecognizedSource: Bool {
        hasAnyImportedOrUpdated || skippedAlreadyInstalledCount > 0
    }
}

// MARK: - V2.1 Multi-Source Paragraph & Document Extractor (4-Pass Masked Scanner)

enum MultiSourceTextExtractor {
    enum ExtractedSourceCandidate: Equatable, Sendable {
        case remoteURL(url: String, canonicalKey: String, labelHint: String?)
        case inlineJSON(text: String, canonicalKey: String)
        case inlineM3U(text: String, canonicalKey: String, labelHint: String?)

        var canonicalKey: String {
            switch self {
            case .remoteURL(_, let key, _),
                 .inlineJSON(_, let key),
                 .inlineM3U(_, let key, _):
                return key
            }
        }
    }

    private struct PositionedCandidate {
        let offset: Int
        let candidate: ExtractedSourceCandidate
    }

    private static let fencedBlockRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?m)```([A-Za-z0-9_+-]*)[ \t]*\r?\n([\s\S]*?)```"#,
        options: []
    )

    private static let gluedDelimiterRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"[,;|](?=(?:https?|webdavs?|stremio|tachiyomi|mihon|meine(?:-vax|-music)?|rtmps?|rtsps?|mmsh?|udp|rtp|srt)://)"#,
        options: [.caseInsensitive]
    )

    private static let angleBracketURLRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<((?:https?|webdavs?|stremio|tachiyomi|mihon|meine(?:-vax|-music)?|rtmps?|rtsps?|mmsh?|udp|rtp|srt)://[^\s<>]+)>"#,
        options: [.caseInsensitive]
    )

    private static let markdownLinkOpenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\[([^\[\]\r\n]{1,140})\]\((?=(?:https?|webdavs?|stremio|tachiyomi|mihon|meine(?:-vax|-music)?|rtmps?|rtsps?|mmsh?|udp|rtp|srt)://)"#,
        options: [.caseInsensitive]
    )

    private static let bareURLRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9+.-])(?:https?|webdavs?|stremio|tachiyomi|mihon|meine(?:-vax|-music)?|rtmps?|rtsps?|mmsh?|udp|rtp|srt)://[^\s<>"'`\u201C\u201D\u2018\u2019«»]+"#,
        options: [.caseInsensitive]
    )

    private static let gitHubBlobOrRawRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^https?://(?:www\.)?github\.com/([^/]+)/([^/]+)/(?:blob|raw)/(?:refs/heads/)?([^/]+)/([^?#]+)(?:\?.*)?$"#,
        options: [.caseInsensitive]
    )

    private static let gitHubRawContentRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^https?://raw\.githubusercontent\.com/([^/]+)/([^/]+)/(?:refs/heads/)?([^/]+)/([^?#]+)(?:\?.*)?$"#,
        options: [.caseInsensitive]
    )

    private static let gitHubLegacyRawRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^https?://raw\.github\.com/([^/]+)/([^/]+)/(?:refs/heads/)?([^/]+)/([^?#]+)(?:\?.*)?$"#,
        options: [.caseInsensitive]
    )

    private static let jsDelivrGitHubRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^https?://cdn\.jsdelivr\.net/gh/([^/]+)/([^/@]+)@([^/]+)/([^?#]+)(?:\?.*)?$"#,
        options: [.caseInsensitive]
    )

    private static let sourceJSONIndicatorKeys: [String] = [
        "upstreams", "catalog", "plugins", "data", "catalogs", "resources", "sources", "schema", "scrapers", "publications", "api"
    ]

    private static let unconditionalTrailingStripScalars: Set<UnicodeScalar> = Set(
        [".", ",", ";", ":", "!", "\"", "'", "\u{201D}", "\u{2019}", "\u{201C}", "\u{2018}", "`", "\u{00BB}", ">",
         "。", "，", "；", "：", "、", "！", "？", "】", "」", "』", "）"].compactMap { $0.unicodeScalars.first }
    )

    private static let nonHTTPStreamSchemes: Set<String> = [
        "rtmp", "rtmps", "rtsp", "rtsps", "mms", "mmsh", "udp", "rtp", "srt"
    ]

    /// Extracts all distinct source candidates (inline JSON/YAML, inline M3U, and prose/Markdown/bullet URLs)
    /// in their original appearance order without shredding internal URLs inside embedded JSON or M3U documents.
    static func extract(from rawText: String) -> [ExtractedSourceCandidate] {
        let working = rawText
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{200C}", with: "")
            .replacingOccurrences(of: "\u{200D}", with: "")

        guard !working.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }

        let origNS = working as NSString
        var maskBuffer = Array(working.utf16)
        var collected: [PositionedCandidate] = []

        func maskRange(_ range: NSRange) {
            let start = max(0, range.location)
            let end = min(maskBuffer.count, range.location + range.length)
            guard start < end else { return }
            for i in start..<end {
                let u = maskBuffer[i]
                if u != 0x000A && u != 0x000D {
                    maskBuffer[i] = 0x0020
                }
            }
        }

        func currentMaskedString() -> String {
            String(decoding: maskBuffer, as: UTF16.self)
        }

        // Pass 1: Fenced code blocks (```json / ```jsonc / ```yaml / ```yml / ```m3u / ```m3u8, plus bare ``` containing M3U or source JSON)
        if working.contains("```"), let fencedBlockRegex {
            let fullRange = NSRange(location: 0, length: origNS.length)
            for match in fencedBlockRegex.matches(in: working, range: fullRange) where match.numberOfRanges >= 3 {
                let lang = origNS.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let inner = origNS.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !inner.isEmpty else { continue }

                if lang == "m3u" || lang == "m3u8" || (inner.contains("#EXTM3U") && inner.contains("#EXTINF")) {
                    if inner.contains("#EXTINF") {
                        let key = "inline.m3u.\(StableHash.sha256Hex(of: inner))"
                        collected.append(PositionedCandidate(
                            offset: match.range.location,
                            candidate: .inlineM3U(text: inner, canonicalKey: key, labelHint: nil)
                        ))
                        maskRange(match.range)
                    }
                } else if lang == "json" || lang == "jsonc" || lang == "yaml" || lang == "yml" {
                    let sanitized = SourceImporter.sanitizeJSONInput(inner)
                    let key = "inline.json.\(StableHash.sha256Hex(of: sanitized))"
                    collected.append(PositionedCandidate(
                        offset: match.range.location,
                        candidate: .inlineJSON(text: inner, canonicalKey: key)
                    ))
                    maskRange(match.range)
                } else if lang.isEmpty {
                    if looksLikeSourceJSONDocument(inner) {
                        let sanitized = SourceImporter.sanitizeJSONInput(inner)
                        let key = "inline.json.\(StableHash.sha256Hex(of: sanitized))"
                        collected.append(PositionedCandidate(
                            offset: match.range.location,
                            candidate: .inlineJSON(text: inner, canonicalKey: key)
                        ))
                        maskRange(match.range)
                    }
                    // Otherwise leave bare ``` blocks unmasked so Pass 4 extracts URL lists inside code fences!
                }
            }
        }

        // Pass 2: Balanced top-level `{...}` / `[...]` JSON documents in unmasked text
        if maskBuffer.contains(0x007B) || maskBuffer.contains(0x005B) {
            let jsonRanges = findTopLevelBalancedJSONRanges(in: maskBuffer)
            for range in jsonRanges {
                let candidateText = origNS.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
                if looksLikeSourceJSONDocument(candidateText) {
                    let sanitized = SourceImporter.sanitizeJSONInput(candidateText)
                    let key = "inline.json.\(StableHash.sha256Hex(of: sanitized))"
                    collected.append(PositionedCandidate(
                        offset: range.location,
                        candidate: .inlineJSON(text: candidateText, canonicalKey: key)
                    ))
                    maskRange(range)
                }
            }
        }

        // Pass 3: Inline `#EXTM3U` + `#EXTINF` blocks in unmasked text
        let maskedForM3U = currentMaskedString()
        if maskedForM3U.contains("#EXTM3U") {
            let m3uRanges = findInlineM3URanges(in: maskedForM3U)
            for range in m3uRanges {
                let blockText = origNS.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
                guard blockText.contains("#EXTM3U") && blockText.contains("#EXTINF") else { continue }
                let key = "inline.m3u.\(StableHash.sha256Hex(of: blockText))"
                collected.append(PositionedCandidate(
                    offset: range.location,
                    candidate: .inlineM3U(text: blockText, canonicalKey: key, labelHint: nil)
                ))
                maskRange(range)
            }
        }

        // Pass 4: Prose / bullet / Markdown `[Label](url)` (with balanced inner parentheses) & `<url>` scanner
        // 4a) Pre-split glued comma/semicolon/pipe URLs ONLY via scheme lookahead (1 UTF-16 char -> 1 space, preserving exact indices!)
        let preSplitCheck = currentMaskedString()
        if let gluedDelimiterRegex {
            let fullRange = NSRange(location: 0, length: (preSplitCheck as NSString).length)
            for match in gluedDelimiterRegex.matches(in: preSplitCheck, range: fullRange) {
                if match.range.length == 1 && match.range.location < maskBuffer.count {
                    maskBuffer[match.range.location] = 0x0020
                }
            }
        }

        // 4b) Markdown `[Label](url)` with balanced inner parentheses
        let maskedForMarkdown = currentMaskedString()
        if maskedForMarkdown.contains("]("), let markdownLinkOpenRegex {
            let mdNS = maskedForMarkdown as NSString
            let fullRange = NSRange(location: 0, length: mdNS.length)
            for match in markdownLinkOpenRegex.matches(in: maskedForMarkdown, range: fullRange) where match.numberOfRanges >= 2 {
                let rawLabel = origNS.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                let urlStart = match.range.location + match.range.length
                if let (urlEnd, _) = scanMarkdownLinkDestination(in: maskBuffer, start: urlStart) {
                    let urlRange = NSRange(location: urlStart, length: urlEnd - urlStart)
                    let rawURL = origNS.substring(with: urlRange)
                    let totalRange = NSRange(location: match.range.location, length: min(maskBuffer.count, urlEnd + 1) - match.range.location)
                    if let cleaned = cleanAndValidateExtractedURL(rawURL) {
                        let cleanLabel = sanitizeLabelHint(rawLabel, url: cleaned)
                        let key = canonicalSourceURLKey(cleaned)
                        collected.append(PositionedCandidate(
                            offset: match.range.location,
                            candidate: .remoteURL(url: cleaned, canonicalKey: key, labelHint: cleanLabel)
                        ))
                    }
                    maskRange(totalRange)
                }
            }
        }

        // 4c) Angle-bracket `<scheme://...>` links
        let maskedForAngles = currentMaskedString()
        if maskedForAngles.contains("<"), let angleBracketURLRegex {
            let angNS = maskedForAngles as NSString
            let fullRange = NSRange(location: 0, length: angNS.length)
            for match in angleBracketURLRegex.matches(in: maskedForAngles, range: fullRange) where match.numberOfRanges >= 2 {
                let rawURL = origNS.substring(with: match.range(at: 1))
                if let cleaned = cleanAndValidateExtractedURL(rawURL) {
                    let hint = inferLinePrefixLabelHint(in: origNS, matchLocation: match.range.location, url: cleaned)
                    let key = canonicalSourceURLKey(cleaned)
                    collected.append(PositionedCandidate(
                        offset: match.range.location,
                        candidate: .remoteURL(url: cleaned, canonicalKey: key, labelHint: hint)
                    ))
                }
                maskRange(match.range)
            }
        }

        // 4d) Bare URLs in remaining unmasked prose / bullets
        let maskedForBare = currentMaskedString()
        if maskedForBare.contains("://"), let bareURLRegex {
            let bareNS = maskedForBare as NSString
            let fullRange = NSRange(location: 0, length: bareNS.length)
            for match in bareURLRegex.matches(in: maskedForBare, range: fullRange) {
                let rawURL = bareNS.substring(with: match.range)
                if let cleaned = cleanAndValidateExtractedURL(rawURL) {
                    let hint = inferLinePrefixLabelHint(in: origNS, matchLocation: match.range.location, url: cleaned)
                    let key = canonicalSourceURLKey(cleaned)
                    collected.append(PositionedCandidate(
                        offset: match.range.location,
                        candidate: .remoteURL(url: cleaned, canonicalKey: key, labelHint: hint)
                    ))
                }
            }
        }

        // Sort by original appearance offset & deduplicate via canonicalKey preserving first appearance order
        collected.sort { $0.offset < $1.offset }
        var seenKeys = Set<String>()
        var deduplicated: [ExtractedSourceCandidate] = []
        deduplicated.reserveCapacity(collected.count)
        for item in collected {
            let key = item.candidate.canonicalKey
            guard !key.isEmpty, seenKeys.insert(key).inserted else { continue }
            deduplicated.append(item.candidate)
        }
        return deduplicated
    }

    // MARK: - Canonical URL Unification (All 5 GitHub/Alias Forms + Custom Schemes)

    /// Rewrites GitHub `/blob/`, `/raw/`, `/refs/heads/`, `raw.github.com`, and `cdn.jsdelivr.net/gh/...`
    /// into clean 4-segment `https://raw.githubusercontent.com/<owner>/<repo>/<branch>/<path>` when applicable.
    static func normalizeGitHubRawURLIfApplicable(_ rawURL: String) -> String {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let ns = trimmed as NSString
        let range = NSRange(location: 0, length: ns.length)

        for rx in [gitHubBlobOrRawRegex, gitHubRawContentRegex, gitHubLegacyRawRegex, jsDelivrGitHubRegex].compactMap({ $0 }) {
            if let m = rx.firstMatch(in: trimmed, range: range), m.numberOfRanges >= 5 {
                let owner = ns.substring(with: m.range(at: 1))
                var repo = ns.substring(with: m.range(at: 2))
                if repo.lowercased().hasSuffix(".git") {
                    repo = String(repo.dropLast(4))
                }
                let branch = ns.substring(with: m.range(at: 3))
                var path = ns.substring(with: m.range(at: 4))
                if owner.lowercased() == "maymayne" && repo.lowercased() == "meine-ios" {
                    if path.hasPrefix("sources/vax/") {
                        path = "sources/meine/" + path.dropFirst("sources/vax/".count)
                    } else if path.lowercased().hasPrefix("sources/vax/") {
                        path = "sources/meine/" + path.dropFirst("sources/vax/".count)
                    }
                }
                return "https://raw.githubusercontent.com/\(owner)/\(repo)/\(branch)/\(path)"
            }
        }
        return trimmed
    }

    static func canonicalSourceURLKey(_ rawURL: String) -> String {
        let (cleanPipeStripped, _) = IPTVExtendedParser.splitPipeHeaders(from: rawURL)
        var s = cleanPipeStripped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }

        let lower = s.lowercased()

        // 1) Unwrap `tachiyomi://add-repo?url=...` and `mihon://add-repo?url=...`
        if (lower.hasPrefix("tachiyomi://") || lower.hasPrefix("mihon://")),
           let comps = URLComponents(string: s),
           let embedded = comps.queryItems?.first(where: { $0.name.lowercased() == "url" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
           !embedded.isEmpty {
            return canonicalSourceURLKey(embedded)
        }

        // 2) Unwrap `meine://`, `meine-vax://`, and `meine-music://` repo aliases & deep links
        if lower.hasPrefix("meine://") || lower.hasPrefix("meine-vax://") || lower.hasPrefix("meine-music://") {
            if let comps = URLComponents(string: s),
               let embedded = comps.queryItems?.first(where: { $0.name.lowercased() == "url" || $0.name.lowercased() == "src" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
               !embedded.isEmpty {
                return canonicalSourceURLKey(embedded)
            }
            if MeineMusicRepoParser.isMusicRepoURL(s) {
                let resolved = MeineMusicRepoParser.normalizedIndexURL(from: s)
                if resolved != s {
                    return canonicalSourceURLKey(resolved)
                }
            }
            if lower == "meine://audio" || lower.hasPrefix("meine://audio/") {
                return canonicalSourceURLKey("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/audio.json")
            }
            if VaxRepoParser.isVaxRepoURL(s) {
                let resolved = VaxRepoParser.normalizedIndexURL(from: s)
                if resolved != s {
                    return canonicalSourceURLKey(resolved)
                }
            }
            if let schemeSep = s.range(of: "://") {
                let afterScheme = String(s[schemeSep.upperBound...])
                let hostPart = afterScheme.split(separator: "/", maxSplits: 1).first.map(String.init) ?? ""
                if hostPart.contains(".") {
                    return canonicalSourceURLKey("https://" + afterScheme)
                }
            }
        }

        // 3) Scheme canonicalization (`stremio://` -> `https://`, `webdavs://` -> `https://`, `webdav://` -> `http://`)
        if lower.hasPrefix("stremio://") {
            s = "https://" + s.dropFirst("stremio://".count)
        } else if lower.hasPrefix("webdavs://") {
            s = "https://" + s.dropFirst("webdavs://".count)
        } else if lower.hasPrefix("webdav://") {
            s = "http://" + s.dropFirst("webdav://".count)
        }

        // 4) Unify all 4 GitHub forms (`github.com/.../blob|raw/...`, `raw.githubusercontent.com`, `cdn.jsdelivr.net/gh/...`, `raw.github.com`)
        let ns = s as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        for rx in [gitHubBlobOrRawRegex, gitHubRawContentRegex, gitHubLegacyRawRegex, jsDelivrGitHubRegex].compactMap({ $0 }) {
            if let m = rx.firstMatch(in: s, range: fullRange), m.numberOfRanges >= 5 {
                let owner = ns.substring(with: m.range(at: 1)).lowercased()
                var repo = ns.substring(with: m.range(at: 2)).lowercased()
                if repo.hasSuffix(".git") {
                    repo = String(repo.dropLast(4))
                }
                let branch = ns.substring(with: m.range(at: 3))
                var path = ns.substring(with: m.range(at: 4))
                while path.hasSuffix("/") { path.removeLast() }
                if owner == "maymayne" && repo == "meine-ios" {
                    if path.lowercased().hasPrefix("sources/vax/") {
                        path = "sources/meine/" + path.dropFirst("sources/vax/".count)
                    }
                }
                return "https://raw.githubusercontent.com/\(owner)/\(repo)/\(branch)/\(path)"
            }
        }

        // 5) Keiyoushi web aliases -> canonical Keiyoushi index.json if exact repo root
        let lowerAfterScheme = s.lowercased()
        if lowerAfterScheme == "https://github.com/keiyoushi/extensions"
            || lowerAfterScheme == "https://github.com/keiyoushi/extensions/"
            || lowerAfterScheme.hasPrefix("https://keiyoushi.github.io") {
            return "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.json"
        }

        // 6) Standardize scheme/host casing, default ports, and trailing slash while preserving case-sensitive path/query tokens (e.g. Google Drive IDs)
        if var comps = URLComponents(string: s), let scheme = comps.scheme?.lowercased() {
            comps.scheme = scheme
            if let host = comps.host?.lowercased() {
                comps.host = host
            }
            if (scheme == "https" && comps.port == 443) || (scheme == "http" && comps.port == 80) {
                comps.port = nil
            }
            if comps.fragment?.isEmpty == true {
                comps.fragment = nil
            }
            if comps.path.count > 1 && comps.path.hasSuffix("/") {
                while comps.path.count > 1 && comps.path.hasSuffix("/") {
                    comps.path.removeLast()
                }
            } else if comps.path == "/" {
                comps.path = ""
            }
            if let out = comps.string {
                return out
            }
        }

        while s.count > 1 && s.hasSuffix("/") {
            s.removeLast()
        }
        return s
    }

    // MARK: - Pass Helpers

    private static func looksLikeSourceJSONDocument(_ raw: String) -> Bool {
        let sanitized = SourceImporter.sanitizeJSONInput(raw)
        guard (sanitized.hasPrefix("{") && sanitized.hasSuffix("}"))
            || (sanitized.hasPrefix("[") && sanitized.hasSuffix("]")) else {
            return false
        }
        guard sanitized.contains(":") && sanitized.contains("\"") else {
            return false
        }
        guard let data = sanitized.data(using: .utf8),
              let decoded = JSONValue.decodeFast(from: data) else {
            return false
        }
        if let obj = decoded.object {
            for key in sourceJSONIndicatorKeys where obj[key] != nil {
                return true
            }
            return false
        }
        if let arr = decoded.array, let firstObj = arr.first?.object {
            // Top-level array: `[CatalogItem]`, vBook `[ { "name", "path" } ]`, or Mihon `[ { "pkg", "sources" } ]`
            let itemKeys = ["title", "streamURL", "chapters", "pageURLs", "path", "pkg", "sources", "pluginZipURL", "url"]
            let hasTitleOrName = firstObj["title"]?.string != nil || firstObj["name"]?.string != nil
            return hasTitleOrName && itemKeys.contains(where: { k in k != "title" && firstObj[k] != nil })
        }
        return false
    }

    private static func findTopLevelBalancedJSONRanges(in units: [UInt16]) -> [NSRange] {
        var ranges: [NSRange] = []
        let count = units.count
        var i = 0

        let uOpenBrace: UInt16 = 0x007B   // {
        let uCloseBrace: UInt16 = 0x007D  // }
        let uOpenBrack: UInt16 = 0x005B   // [
        let uCloseBrack: UInt16 = 0x005D  // ]
        let uQuote: UInt16 = 0x0022       // "
        let uSmartOpen: UInt16 = 0x201C   // “
        let uSmartClose: UInt16 = 0x201D  // ”
        let uBackslash: UInt16 = 0x005C   // \
        let uSlash: UInt16 = 0x002F       // /
        let uStar: UInt16 = 0x002A        // *
        let uLF: UInt16 = 0x000A
        let uCR: UInt16 = 0x000D

        while i < count {
            let ch = units[i]
            guard ch == uOpenBrace || ch == uOpenBrack else {
                i += 1
                continue
            }
            // Quick reject for Markdown `[Label](url)`: `[` must have `{` or `"` soon after whitespace
            if ch == uOpenBrack {
                var look = i + 1
                while look < count && (units[look] == 0x0020 || units[look] == 0x0009 || units[look] == uLF || units[look] == uCR) {
                    look += 1
                }
                if look >= count || units[look] != uOpenBrace {
                    i += 1
                    continue
                }
            }

            var stack: [UInt16] = [ch == uOpenBrace ? uCloseBrace : uCloseBrack]
            var inString = false
            var escaped = false
            var sawColon = false
            var j = i + 1
            var matchedEnd: Int? = nil

            while j < count {
                let c = units[j]
                if inString {
                    if escaped {
                        escaped = false
                    } else if c == uBackslash {
                        escaped = true
                    } else if c == uQuote || c == uSmartClose || c == uSmartOpen {
                        inString = false
                    }
                    j += 1
                    continue
                }

                if c == uQuote || c == uSmartOpen {
                    inString = true
                    j += 1
                    continue
                }
                if c == uSlash && j + 1 < count {
                    if units[j + 1] == uSlash {
                        j += 2
                        while j < count && units[j] != uLF && units[j] != uCR { j += 1 }
                        continue
                    } else if units[j + 1] == uStar {
                        j += 2
                        while j + 1 < count && !(units[j] == uStar && units[j + 1] == uSlash) { j += 1 }
                        j = min(count, j + 2)
                        continue
                    }
                }
                if c == 0x003A { // ':'
                    sawColon = true
                } else if c == uOpenBrace {
                    stack.append(uCloseBrace)
                } else if c == uOpenBrack {
                    stack.append(uCloseBrack)
                } else if c == uCloseBrace || c == uCloseBrack {
                    if stack.last == c {
                        stack.removeLast()
                        if stack.isEmpty {
                            matchedEnd = j + 1
                            break
                        }
                    } else {
                        break
                    }
                }
                j += 1
            }

            if let end = matchedEnd, sawColon, end - i >= 16 {
                ranges.append(NSRange(location: i, length: end - i))
                i = end
            } else {
                i += 1
            }
        }
        return ranges
    }

    private static func findInlineM3URanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        var ranges: [NSRange] = []
        var searchStart = 0

        while searchStart < ns.length {
            let rem = NSRange(location: searchStart, length: ns.length - searchStart)
            let found = ns.range(of: "#EXTM3U", options: [], range: rem)
            guard found.location != NSNotFound else { break }

            // Verify `#EXTM3U` is at the start of a line (only whitespace before it on its line)
            var lineStart = found.location
            var onlyWSBefore = true
            while lineStart > 0 {
                let prev = ns.character(at: lineStart - 1)
                if prev == 0x000A || prev == 0x000D { break }
                if prev != 0x0020 && prev != 0x0009 {
                    onlyWSBefore = false
                }
                lineStart -= 1
            }
            guard onlyWSBefore else {
                searchStart = found.location + found.length
                continue
            }

            var cursor = found.location
            var lastValidM3UEnd = found.location + found.length
            var sawExtInf = false
            var consecutiveBlankLines = 0

            while cursor < ns.length {
                let lineRange = ns.lineRange(for: NSRange(location: cursor, length: 0))
                let rawLine = ns.substring(with: lineRange)
                let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)

                if trimmed.isEmpty {
                    consecutiveBlankLines += 1
                    if consecutiveBlankLines >= 2 && sawExtInf {
                        cursor = lineRange.location + lineRange.length
                        // Peek ahead: only continue if next non-empty line starts with `#EXT`
                        var peek = cursor
                        var nextIsExt = false
                        while peek < ns.length {
                            let pRange = ns.lineRange(for: NSRange(location: peek, length: 0))
                            let pTrim = ns.substring(with: pRange).trimmingCharacters(in: .whitespacesAndNewlines)
                            if !pTrim.isEmpty {
                                nextIsExt = pTrim.uppercased().hasPrefix("#EXT")
                                break
                            }
                            peek = pRange.location + pRange.length
                        }
                        if !nextIsExt { break }
                    }
                    cursor = lineRange.location + lineRange.length
                    continue
                }

                consecutiveBlankLines = 0
                let upper = trimmed.uppercased()
                if upper.hasPrefix("#EXTINF") {
                    sawExtInf = true
                    lastValidM3UEnd = lineRange.location + lineRange.length
                    cursor = lastValidM3UEnd
                } else if trimmed.hasPrefix("#") {
                    lastValidM3UEnd = lineRange.location + lineRange.length
                    cursor = lastValidM3UEnd
                } else if isLikelyM3UStreamLine(trimmed) {
                    lastValidM3UEnd = lineRange.location + lineRange.length
                    cursor = lastValidM3UEnd
                } else {
                    break
                }
            }

            if sawExtInf && lastValidM3UEnd > found.location {
                ranges.append(NSRange(location: found.location, length: lastValidM3UEnd - found.location))
                searchStart = lastValidM3UEnd
            } else {
                searchStart = found.location + found.length
            }
        }
        return ranges
    }

    private static func isLikelyM3UStreamLine(_ trimmed: String) -> Bool {
        let lower = trimmed.lowercased()
        let prefixes = [
            "http://", "https://", "rtmp://", "rtmps://", "rtsp://", "rtsps://",
            "mms://", "mmsh://", "udp://", "rtp://", "srt://"
        ]
        if prefixes.contains(where: { lower.hasPrefix($0) }) && !trimmed.contains(where: \.isWhitespace) {
            return true
        }
        return false
    }

    private static func scanMarkdownLinkDestination(in units: [UInt16], start: Int) -> (end: Int, closed: Bool)? {
        var depth = 0
        var i = start
        while i < units.count {
            let c = units[i]
            if c == 0x0020 || c == 0x0009 || c == 0x000A || c == 0x000D {
                return nil
            }
            if c == 0x0028 { // '('
                depth += 1
            } else if c == 0x0029 { // ')'
                if depth > 0 {
                    depth -= 1
                } else {
                    return i > start ? (i, true) : nil
                }
            }
            i += 1
        }
        return nil
    }

    private static func cleanAndValidateExtractedURL(_ rawCandidate: String) -> String? {
        var url = stripBalancedTrailingPunctuation(rawCandidate.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !url.isEmpty else { return nil }

        // Separate optional Kodi pipe headers (`|User-Agent=...`) before validating URL structure
        let (basePart, _) = IPTVExtendedParser.splitPipeHeaders(from: url)
        let cleanedBase = stripBalancedTrailingPunctuation(basePart)
        guard !cleanedBase.isEmpty else { return nil }
        if basePart != cleanedBase && !url.contains("|") {
            url = cleanedBase
        } else if basePart != cleanedBase, let pipeIdx = url.firstIndex(of: "|") {
            url = cleanedBase + String(url[pipeIdx...])
        }

        let lower = cleanedBase.lowercased()

        // Explicit exclusions: widget deep links, internal OAuth redirects, and OAuth callback URLs (`?code=...&state=...`)
        if lower == "meine://widget" || lower.hasPrefix("meine://widget/") || lower.hasPrefix("meine://widget?") {
            return nil
        }
        if lower == "meine://oauth" || lower.hasPrefix("meine://oauth/") || lower.hasPrefix("meine://oauth?") {
            return nil
        }
        if let comps = URLComponents(string: cleanedBase), let qItems = comps.queryItems {
            let hasCode = qItems.contains { $0.name.lowercased() == "code" && !($0.value ?? "").isEmpty }
            let hasState = qItems.contains { $0.name.lowercased() == "state" && !($0.value ?? "").isEmpty }
            if hasCode && hasState {
                return nil
            }
        }

        guard let schemeSep = cleanedBase.range(of: "://") else { return nil }
        let scheme = String(cleanedBase[..<schemeSep.lowerBound]).lowercased()
        let afterScheme = String(cleanedBase[schemeSep.upperBound...])
        guard !afterScheme.isEmpty else { return nil }

        if scheme == "meine" || scheme == "meine-vax" || scheme == "meine-music" {
            let hostToken = afterScheme.split(separator: "/").first.map(String.init)?.lowercased() ?? ""
            guard !hostToken.isEmpty, hostToken != "widget", hostToken != "oauth" else { return nil }
            return url
        }

        if scheme == "tachiyomi" || scheme == "mihon" {
            guard lower.contains("add-repo"),
                  let comps = URLComponents(string: cleanedBase),
                  let embedded = comps.queryItems?.first(where: { $0.name.lowercased() == "url" })?.value,
                  !embedded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return url
        }

        // Standard network schemes require a non-empty host
        let probeStr: String = {
            if scheme == "webdavs" || scheme == "stremio" {
                return "https://" + afterScheme
            } else if scheme == "webdav" {
                return "http://" + afterScheme
            }
            return cleanedBase
        }()
        if nonHTTPStreamSchemes.contains(scheme) {
            // `udp://@239.1.1.1:1234` or `rtmp://host/app/stream`
            let authority = afterScheme.split(separator: "/").first.map(String.init) ?? afterScheme
            guard authority.count >= 3 else { return nil }
            return url
        }
        guard let parsed = URL(string: probeStr),
              let host = parsed.host,
              !host.isEmpty,
              (host.contains(".") || host == "localhost" || host.contains(":")) else {
            return nil
        }
        return url
    }

    private static func stripBalancedTrailingPunctuation(_ input: String) -> String {
        var s = input
        while let lastScalar = s.unicodeScalars.last {
            if unconditionalTrailingStripScalars.contains(lastScalar) {
                s.unicodeScalars.removeLast()
                continue
            }
            if lastScalar == "?" {
                s.unicodeScalars.removeLast()
                continue
            }
            if lastScalar == ")" {
                let opens = s.unicodeScalars.reduce(0) { $0 + ($1 == "(" ? 1 : 0) }
                let closes = s.unicodeScalars.reduce(0) { $0 + ($1 == ")" ? 1 : 0) }
                if closes > opens {
                    s.unicodeScalars.removeLast()
                    continue
                }
                break
            }
            if lastScalar == "]" {
                let opens = s.unicodeScalars.reduce(0) { $0 + ($1 == "[" ? 1 : 0) }
                let closes = s.unicodeScalars.reduce(0) { $0 + ($1 == "]" ? 1 : 0) }
                if closes > opens {
                    s.unicodeScalars.removeLast()
                    continue
                }
                break
            }
            if lastScalar == "}" {
                let opens = s.unicodeScalars.reduce(0) { $0 + ($1 == "{" ? 1 : 0) }
                let closes = s.unicodeScalars.reduce(0) { $0 + ($1 == "}" ? 1 : 0) }
                if closes > opens {
                    s.unicodeScalars.removeLast()
                    continue
                }
                break
            }
            break
        }
        return s
    }

    private static func sanitizeLabelHint(_ rawLabel: String?, url: String) -> String? {
        guard var label = rawLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else {
            return nil
        }
        // Strip leading markdown/list bullets (`- `, `* `, `• `, `1. `, `1) `)
        if let bulletRx = try? NSRegularExpression(pattern: #"^(?:[-*•+▸▹👉🔗📌🎬🎵📚📺]+\s*|\d{1,3}[.)]\s*)+"#),
           let m = bulletRx.firstMatch(in: label, range: NSRange(location: 0, length: (label as NSString).length)) {
            label = (label as NSString).substring(from: m.range.length).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Strip trailing separators (`:`, `|`, `-`, `–`, `—`)
        let trailingSeps = CharacterSet(charactersIn: ":|-–— \t")
        label = label.trimmingCharacters(in: trailingSeps)
        guard !label.isEmpty,
              label.count <= 80,
              !label.lowercased().contains("://"),
              label.caseInsensitiveCompare(url) != .orderedSame else {
            return nil
        }
        return label
    }

    private static func inferLinePrefixLabelHint(in ns: NSString, matchLocation: Int, url: String) -> String? {
        let lineRange = ns.lineRange(for: NSRange(location: matchLocation, length: 0))
        guard matchLocation > lineRange.location else { return nil }
        let prefixRange = NSRange(location: lineRange.location, length: matchLocation - lineRange.location)
        let rawPrefix = ns.substring(with: prefixRange).trimmingCharacters(in: .whitespacesAndNewlines)
        // Only treat prefix as a label when it explicitly ends with `|`, `:`, `-`, `–`, or `—` and contains no earlier URL
        guard !rawPrefix.isEmpty,
              !rawPrefix.contains("://"),
              let last = rawPrefix.last,
              ["|", ":", "-", "–", "—"].contains(last) else {
            return nil
        }
        return sanitizeLabelHint(rawPrefix, url: url)
    }
}

// MARK: - V2.2 & V2.3 Foreground Clipboard Auto-Import Coordinator

@MainActor
final class ClipboardAutoImportCoordinator {
    nonisolated static let autoImportStorageKey = "meine.clipboard.autoImportOnForeground"
    private nonisolated static let lastChangeCountStorageKey = "meine.clipboard.lastChangeCount.v2"
    private nonisolated static let seenDigestsStorageKey = "meine.clipboard.seenDigests.v2"
    private nonisolated static let maxSeenDigests = 64
    private nonisolated static let defaultsLock = NSLock()

    static let shared = ClipboardAutoImportCoordinator()

    private var isAutoImportInFlight = false

    private init() {}

    /// Writes `string` to `UIPasteboard.general` AND stamps post-write `changeCount` + SHA-256 digest
    /// so `Meine` never re-imports text that the user copied inside `Meine` itself.
    nonisolated static func copyToPasteboard(_ string: String) {
        UIPasteboard.general.string = string
        let postWriteCount = UIPasteboard.general.changeCount
        stampClipboardState(changeCount: postWriteCount, consumedString: string)
    }

    /// Marks the current clipboard payload as consumed (e.g. after explicit manual paste) so subsequent
    /// foreground transitions will not auto-import the same clipboard again.
    nonisolated static func markClipboardConsumed(_ string: String) {
        let currentCount = UIPasteboard.general.changeCount
        stampClipboardState(changeCount: currentCount, consumedString: string)
    }

    private nonisolated static func stampClipboardState(changeCount: Int, consumedString: String) {
        let trimmed = consumedString.trimmingCharacters(in: .whitespacesAndNewlines)
        let digest: String? = trimmed.isEmpty ? nil : StableHash.sha256Hex(of: trimmed)
        defaultsLock.lock()
        defer { defaultsLock.unlock() }
        let defaults = UserDefaults.standard
        defaults.set(changeCount, forKey: lastChangeCountStorageKey)
        if let digest {
            var seen = (defaults.stringArray(forKey: seenDigestsStorageKey) ?? [])
            seen.removeAll { $0 == digest }
            seen.append(digest)
            if seen.count > maxSeenDigests {
                seen.removeFirst(seen.count - maxSeenDigests)
            }
            defaults.set(seen, forKey: seenDigestsStorageKey)
        }
    }

    private nonisolated static func loadSavedChangeCount() -> Int? {
        defaultsLock.lock()
        defer { defaultsLock.unlock() }
        return UserDefaults.standard.object(forKey: lastChangeCountStorageKey) as? Int
    }

    private nonisolated static func saveChangeCount(_ count: Int) {
        defaultsLock.lock()
        defer { defaultsLock.unlock() }
        UserDefaults.standard.set(count, forKey: lastChangeCountStorageKey)
    }

    /// Atomically checks whether `trimmedText`'s SHA-256 digest is already in the 64-entry FIFO `seenDigests` ring;
    /// returns `false` if already seen, or inserts and returns `true` when brand-new.
    private nonisolated static func recordDigestIfUnseen(_ trimmedText: String) -> Bool {
        let digest = StableHash.sha256Hex(of: trimmedText)
        defaultsLock.lock()
        defer { defaultsLock.unlock() }
        let defaults = UserDefaults.standard
        var seen = defaults.stringArray(forKey: seenDigestsStorageKey) ?? []
        if seen.contains(digest) {
            return false
        }
        seen.append(digest)
        if seen.count > maxSeenDigests {
            seen.removeFirst(seen.count - maxSeenDigests)
        }
        defaults.set(seen, forKey: seenDigestsStorageKey)
        return true
    }

    /// Zero-warning Swift 6 probability probe using `UIPasteboard.detectPatterns` (never triggers iOS paste permission banner!).
    @MainActor
    private static func pasteboardContainsProbableLinks(_ pb: UIPasteboard) async -> Bool {
        if pb.hasURLs {
            return true
        }
        let keyPaths: Set<PartialKeyPath<UIPasteboard.DetectedValues>> = [
            \.probableWebURL,
            \.links
        ]
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            pb.detectPatterns(for: keyPaths) { result in
                switch result {
                case .success(let matched):
                    continuation.resume(returning: !matched.isEmpty)
                case .failure:
                    continuation.resume(returning: false)
                }
            }
        }
    }

    private func shouldDeferForegroundClipboardCheck(app: AppModel) -> Bool {
        app.isSourceImportSheetPresented
            || app.isPresentingSystemPicker
            || app.isOAuthSheetPresented
            || app.isInMediaPlayer
            || app.presentMiniPlayer
            || app.cinemaSession.isFullscreenPresented
    }

    /// Safe non-blocking foreground entrypoint called when `scenePhase == .active`.
    @MainActor
    func checkAndAutoImportOnForeground(app: AppModel) {
        app.loadPersisted()

        let isEnabled = (UserDefaults.standard.object(forKey: Self.autoImportStorageKey) as? Bool) ?? true
        guard isEnabled else { return }

        guard !isAutoImportInFlight, !shouldDeferForegroundClipboardCheck(app: app) else {
            return
        }

        let pb = UIPasteboard.general
        let current = pb.changeCount
        if let saved = Self.loadSavedChangeCount() {
            if current < saved {
                Self.saveChangeCount(-1)
            } else if current == saved {
                return
            }
        }

        guard pb.numberOfItems > 0 else {
            return
        }
        if pb.hasImages {
            Self.saveChangeCount(current)
            return
        }
        guard pb.hasURLs || pb.hasStrings else {
            Self.saveChangeCount(current)
            return
        }

        isAutoImportInFlight = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isAutoImportInFlight = false }

            let hasProbableLinks = await Self.pasteboardContainsProbableLinks(pb)
            guard hasProbableLinks else {
                Self.saveChangeCount(current)
                return
            }

            guard !self.shouldDeferForegroundClipboardCheck(app: app) else {
                return
            }

            Self.saveChangeCount(current)
            guard let text = pb.string, !text.isEmpty, text.utf8.count <= 2_500_000 else {
                return
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }

            guard Self.recordDigestIfUnseen(trimmed) else {
                return
            }

            let extracted: [MultiSourceTextExtractor.ExtractedSourceCandidate] = await Task.detached(priority: .userInitiated) {
                MultiSourceTextExtractor.extract(from: text)
            }.value
            guard !extracted.isEmpty else { return }

            let installedCanonical = app.installedCanonicalSourceURLs()
            let pendingCandidates = extracted.filter { cand in
                switch cand {
                case .remoteURL(let url, let key, _):
                    if installedCanonical.contains(key) { return false }
                    if BatchSourceAutoImporter.isIgnoredConsumerURL(url) { return false }
                    return true
                case .inlineJSON, .inlineM3U:
                    return true
                }
            }
            guard !pendingCandidates.isEmpty else { return }

            app.activeBackgroundStatus = pendingCandidates.count == 1
                ? "Đang tự động nạp nguồn từ bộ nhớ tạm…"
                : "Đang tự động nạp \(pendingCandidates.count) nguồn từ bộ nhớ tạm…"

            let outcomes = await BatchSourceAutoImporter.resolveAll(
                pendingCandidates,
                origin: .foregroundClipboard
            ) { completed, total in
                guard total > 1 else { return }
                Task { @MainActor in
                    app.activeBackgroundStatus = "Đang tự động nạp nguồn (\(completed)/\(total))…"
                }
            }
            _ = app.commitBatchImport(outcomes, origin: .foregroundClipboard)
        }
    }

    /// Explicit 1-tap manual clipboard batch import entrypoint (bypasses `lastChangeCount` & `seenDigests` gates).
    @MainActor
    func pasteAndImportManually(app: AppModel) async {
        app.loadPersisted()
        guard let raw = UIPasteboard.general.string else {
            app.showHUD("Bộ nhớ tạm trống", duration: 3.5)
            return
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            app.showHUD("Bộ nhớ tạm trống", duration: 3.5)
            return
        }

        Self.markClipboardConsumed(raw)

        let extracted: [MultiSourceTextExtractor.ExtractedSourceCandidate] = await Task.detached(priority: .userInitiated) {
            MultiSourceTextExtractor.extract(from: raw)
        }.value

        if extracted.isEmpty {
            // Fallback for bare flat YAML manifest without code fences
            if let yamlManifest = try? SourceImporter.decode(trimmed),
               (!yamlManifest.upstreams.isEmpty || !yamlManifest.catalog.isEmpty || yamlManifest.home != nil) {
                let entry = BatchResolvedManifestEntry(manifest: yamlManifest)
                _ = app.commitBatchImport([.resolved(entry)], origin: .manualPaste)
                return
            }
            app.showHUD("Không tìm thấy liên kết hay dữ liệu nguồn hợp lệ trong bộ nhớ tạm", duration: 3.5)
            return
        }

        app.activeBackgroundStatus = extracted.count == 1
            ? "Đang phân tích & nạp nguồn từ bộ nhớ tạm…"
            : "Đang nạp \(extracted.count) nguồn từ bộ nhớ tạm…"

        let outcomes = await BatchSourceAutoImporter.resolveAll(
            extracted,
            origin: .manualPaste
        ) { completed, total in
            guard total > 1 else { return }
            Task { @MainActor in
                app.activeBackgroundStatus = "Đang nạp nguồn (\(completed)/\(total))…"
            }
        }
        _ = app.commitBatchImport(outcomes, origin: .manualPaste)
    }
}

// MARK: - V2.5, V2.6 & V2.7 Headless Multi-Ecosystem Batch Source Resolver

enum BatchSourceAutoImporter {
    private enum InternalItemResult: Sendable {
        case outcome(BatchSourceOutcome)
        case directMediaLine(line: String, isAudioOnly: Bool, labelHint: String?)
    }

    private static let ignoredConsumerHosts: [String] = [
        "facebook.com", "fb.com", "fb.watch", "messenger.com",
        "instagram.com", "threads.net",
        "x.com", "twitter.com",
        "tiktok.com",
        "t.me", "telegram.me", "telegram.org",
        "discord.gg", "discord.com",
        "zalo.me",
        "youtu.be",
        "reddit.com",
        "wikipedia.org",
        "apple.com"
    ]

    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "flac", "wav", "aac", "ogg", "opus", "alac"
    ]

    private static let directNonHLSExtensions: Set<String> = [
        "mp4", "mkv", "mov", "ts", "webm", "flv", "avi",
        "mp3", "m4a", "flac", "wav", "aac", "ogg", "opus", "alac"
    ]

    private static let manifestOrFeedExtensions: Set<String> = [
        "json", "jsonc", "yaml", "yml", "m3u", "m3u8", "pb", "zip", "js", "xml", "rss", "atom", "opds"
    ]

    /// Pre-fetch consumer social/chat/search/watch blocklist (`0` network calls).
    static func isIgnoredConsumerURL(_ rawURL: String) -> Bool {
        let (clean, _) = IPTVExtendedParser.splitPipeHeaders(from: rawURL)
        guard let url = CloudDriveDetector.normalizedHTTPURL(from: clean),
              let rawHost = url.host?.lowercased() else {
            return false
        }
        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
        let pathLower = url.path.lowercased()

        for domain in ignoredConsumerHosts {
            if host == domain || host.hasSuffix("." + domain) {
                return true
            }
        }
        if (host == "google.com" || host.hasSuffix(".google.com") || host.contains(".google.com."))
            && pathLower.hasPrefix("/search") {
            return true
        }
        if (host == "youtube.com" || host.hasSuffix(".youtube.com"))
            && (pathLower == "/watch" || pathLower.hasPrefix("/watch/") || pathLower.hasPrefix("/shorts/") || pathLower.hasPrefix("/@")) {
            return true
        }
        return false
    }

    /// Resolves all extracted candidates concurrently (`maxConcurrent = 5`, `12s` per-item timeout,
    /// `MeineFastCDN.edgeAcceleratedURLs` failover), preserving original input index ordering and coalescing direct media links.
    static func resolveAll(
        _ candidates: [MultiSourceTextExtractor.ExtractedSourceCandidate],
        origin: BatchImportOrigin,
        maxConcurrent: Int = 5,
        timeoutSeconds: TimeInterval = 12.0,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async -> [BatchSourceOutcome] {
        guard !candidates.isEmpty else { return [] }
        let concurrency = max(1, min(maxConcurrent, candidates.count))

        let indexedResults: [InternalItemResult] = await withTaskGroup(of: (Int, InternalItemResult).self) { group in
            var nextIndex = 0
            let total = candidates.count
            while nextIndex < concurrency {
                let idx = nextIndex
                let cand = candidates[idx]
                nextIndex += 1
                group.addTask {
                    let res = await resolveWithTimeout(cand, origin: origin, timeoutSeconds: timeoutSeconds)
                    return (idx, res)
                }
            }

            var buffer = Array<InternalItemResult?>(repeating: nil, count: total)
            var completed = 0
            for await (idx, res) in group {
                buffer[idx] = res
                completed += 1
                onProgress?(completed, total)
                if nextIndex < total {
                    let launchIdx = nextIndex
                    let cand = candidates[launchIdx]
                    nextIndex += 1
                    group.addTask {
                        let nextRes = await resolveWithTimeout(cand, origin: origin, timeoutSeconds: timeoutSeconds)
                        return (launchIdx, nextRes)
                    }
                }
            }
            return buffer.enumerated().map { idx, val in
                val ?? .outcome(.failed(label: "Nguồn #\(idx + 1)", reason: "Không nhận được phản hồi."))
            }
        }

        // Coalesce any standalone direct media links in original appearance order at the first direct link's slot
        var directLines: [String] = []
        var allDirectAreAudio = true
        var firstDirectSlot: Int? = nil
        var firstDirectHint: String? = nil

        for (idx, item) in indexedResults.enumerated() {
            if case .directMediaLine(let line, let isAudio, let hint) = item {
                if firstDirectSlot == nil {
                    firstDirectSlot = idx
                    firstDirectHint = hint
                }
                directLines.append(line)
                if !isAudio { allDirectAreAudio = false }
            }
        }

        var coalescedDirectOutcome: BatchSourceOutcome? = nil
        if !directLines.isEmpty {
            let joined = directLines.joined(separator: "\n")
            let kind: MediaKind = allDirectAreAudio ? .music : .cinema
            let customTitle: String = {
                if directLines.count == 1, let hint = firstDirectHint, !hint.isEmpty {
                    return hint
                }
                if directLines.count == 1,
                   let firstURL = URL(string: IPTVExtendedParser.splitPipeHeaders(from: directLines[0]).cleanURL),
                   let host = firstURL.host, !host.isEmpty {
                    return host
                }
                return allDirectAreAudio
                    ? "Luồng Âm thanh Trực tiếp (\(directLines.count))"
                    : "Link Phát Trực tiếp (\(directLines.count))"
            }()
            if let manifest = IPTVExtendedParser.makeDirectMediaManifest(
                name: customTitle,
                rawLinksText: joined,
                defaultKind: kind
            ) {
                coalescedDirectOutcome = .resolved(BatchResolvedManifestEntry(
                    manifest: manifest,
                    showNSFWOverride: nil,
                    preserveDefaultSFW: true,
                    isMergeBundle: false
                ))
            } else {
                coalescedDirectOutcome = .failed(label: customTitle, reason: "Liên kết phát trực tiếp không hợp lệ.")
            }
        }

        var finalOutcomes: [BatchSourceOutcome] = []
        finalOutcomes.reserveCapacity(indexedResults.count)
        for (idx, item) in indexedResults.enumerated() {
            switch item {
            case .outcome(let outcome):
                finalOutcomes.append(outcome)
            case .directMediaLine:
                if idx == firstDirectSlot, let coalesced = coalescedDirectOutcome {
                    finalOutcomes.append(coalesced)
                }
            }
        }
        return finalOutcomes
    }

    // MARK: - Timeout Wrapper

    private static func resolveWithTimeout(
        _ candidate: MultiSourceTextExtractor.ExtractedSourceCandidate,
        origin: BatchImportOrigin,
        timeoutSeconds: TimeInterval
    ) async -> InternalItemResult {
        let label: String = {
            switch candidate {
            case .remoteURL(let u, _, let hint): return hint ?? u
            case .inlineJSON: return "JSON nguồn"
            case .inlineM3U(_, _, let hint): return hint ?? "Danh sách #EXTM3U"
            }
        }()
        let timeoutNs = UInt64(max(2.0, timeoutSeconds) * 1_000_000_000)

        return await withTaskGroup(of: InternalItemResult?.self) { race in
            race.addTask {
                await resolveCandidate(candidate, origin: origin)
            }
            race.addTask {
                try? await Task.sleep(nanoseconds: timeoutNs)
                if Task.isCancelled { return nil }
                return .outcome(.failed(label: label, reason: "Quá thời gian kết nối (\(Int(timeoutSeconds))s)."))
            }
            for await finished in race {
                if let finished {
                    race.cancelAll()
                    return finished
                }
            }
            return .outcome(.failed(label: label, reason: "Không thể phân tích nguồn."))
        }
    }

    // MARK: - Candidate Dispatch

    private static func resolveCandidate(
        _ candidate: MultiSourceTextExtractor.ExtractedSourceCandidate,
        origin: BatchImportOrigin
    ) async -> InternalItemResult {
        switch candidate {
        case .inlineM3U(let text, _, let labelHint):
            return .outcome(resolveInlineM3U(text: text, labelHint: labelHint))

        case .inlineJSON(let text, _):
            return .outcome(resolveInlineJSON(text: text))

        case .remoteURL(let rawURL, _, let labelHint):
            return await resolveRemoteURL(rawURL: rawURL, labelHint: labelHint, origin: origin)
        }
    }

    // MARK: - Inline M3U & Inline JSON Resolvers

    private static func resolveInlineM3U(text: String, labelHint: String?) -> BatchSourceOutcome {
        let slug = String(StableHash.sha256Hex(of: text).prefix(10))
        let upID = "iptv-m3u-\(slug)"
        let parsed = IPTVExtendedParser.parseExtendedM3U(text, upstreamID: upID)
        guard !parsed.items.isEmpty else {
            return .failed(label: labelHint ?? "M3U", reason: "Nội dung #EXTM3U không có kênh phát hợp lệ.")
        }
        var cfg: [String: JSONValue] = ["m3uText": .string(text)]
        let epgList = parsed.epgURLs.isEmpty ? (parsed.epgURL.map { [$0] } ?? []) : parsed.epgURLs
        let combinedEPG = epgList.joined(separator: ",")
        if !combinedEPG.isEmpty {
            cfg["epgURL"] = .string(combinedEPG)
        }
        let title = (labelHint?.isEmpty == false) ? labelHint! : "IPTV Trực tuyến (\(parsed.items.count) kênh)"
        let manifest = SourceManifest(
            id: SourceID(rawValue: "iptv.paste.\(slug)"),
            name: title,
            version: "1.0",
            design: SourceDesignTheme(
                eyebrow: "IPTV · M3U PLAYLIST",
                tagline: "\(parsed.items.count) kênh IPTV · \(max(1, parsed.groups.count)) nhóm",
                iconSymbol: "tv.and.mediabox",
                accentHex: "#10B981",
                fontStyle: "cleanSans",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [UpstreamDescriptor(id: upID, kind: .iptvM3U, config: .object(cfg))],
            catalog: parsed.items
        )
        return .resolved(BatchResolvedManifestEntry(manifest: manifest))
    }

    private static func resolveInlineJSON(text: String) -> BatchSourceOutcome {
        let sanitized = SourceImporter.sanitizeJSONInput(text)
        let data = Data(sanitized.utf8)
        if let sniffed = sniffStructuredData(data: data, effectiveURLString: "pasted://inline.json", responseURL: nil, etag: nil, labelHint: nil) {
            return sniffed
        }
        do {
            let manifest = try SourceImporter.decode(text)
            guard !manifest.upstreams.isEmpty || !manifest.catalog.isEmpty || manifest.home != nil else {
                return .ignoredNonSource(label: "JSON")
            }
            return .resolved(BatchResolvedManifestEntry(manifest: manifest))
        } catch {
            return .failed(label: "JSON", reason: error.localizedDescription)
        }
    }

    // MARK: - Remote URL Multi-Ecosystem Resolver

    private static func formatDirectMediaLine(rawURL: String, labelHint: String?) -> String {
        if let hint = labelHint?.trimmingCharacters(in: .whitespacesAndNewlines),
           !hint.isEmpty,
           !rawURL.contains(" | ") {
            return "\(hint) | \(rawURL)"
        }
        return rawURL
    }

    private static func resolveRemoteURL(
        rawURL: String,
        labelHint: String?,
        origin: BatchImportOrigin
    ) async -> InternalItemResult {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .outcome(.ignoredNonSource(label: rawURL))
        }

        // 0) Pre-fetch consumer social/chat/search/watch blocklist (`0` network calls!)
        if isIgnoredConsumerURL(trimmed) {
            return .outcome(.ignoredNonSource(label: trimmed))
        }

        // 0b) Known E2E / anti-bot cloud hosts (MEGA, iCloud web, TeraBox, Fshare...)
        if let unsupported = CloudDriveDetector.unsupportedHostReason(for: trimmed) {
            if origin == .foregroundClipboard {
                return .outcome(.ignoredNonSource(label: trimmed))
            }
            return .outcome(.failed(label: labelHint ?? trimmed, reason: unsupported))
        }

        let (rawPipeCleanURL, pipeHeaders) = IPTVExtendedParser.splitPipeHeaders(from: trimmed)
        let pipeCleanURL: String = {
            let low = rawPipeCleanURL.lowercased()
            guard low.hasPrefix("meine://") || low.hasPrefix("meine-vax://") || low.hasPrefix("meine-music://") else {
                return rawPipeCleanURL
            }
            if let comps = URLComponents(string: rawPipeCleanURL),
               let embedded = comps.queryItems?.first(where: { $0.name.lowercased() == "url" || $0.name.lowercased() == "src" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
               !embedded.isEmpty {
                return embedded
            }
            if low == "meine://audio" || low.hasPrefix("meine://audio/") {
                return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/audio.json"
            }
            if let schemeSep = rawPipeCleanURL.range(of: "://") {
                let afterScheme = String(rawPipeCleanURL[schemeSep.upperBound...])
                let hostPart = afterScheme.split(separator: "/", maxSplits: 1).first.map(String.init) ?? ""
                if hostPart.contains(".") {
                    return "https://" + afterScheme
                }
            }
            return rawPipeCleanURL
        }()
        let lowerClean = pipeCleanURL.lowercased()

        // 1) Non-HTTP streaming protocols (`rtmp/rtsp/mms/udp/rtp/srt`) or explicit Kodi pipe headers -> Direct Media (`0` network calls!)
        let nonHTTPPrefixes = ["rtmp://", "rtmps://", "rtsp://", "rtsps://", "mms://", "mmsh://", "udp://", "rtp://", "srt://"]
        if nonHTTPPrefixes.contains(where: { lowerClean.hasPrefix($0) }) || !pipeHeaders.isEmpty {
            let ext = URL(string: pipeCleanURL)?.pathExtension.lowercased() ?? ""
            return .directMediaLine(
                line: formatDirectMediaLine(rawURL: trimmed, labelHint: labelHint),
                isAudioOnly: audioExtensions.contains(ext),
                labelHint: labelHint
            )
        }

        // 2) Xtream Codes `player_api.php` / `get.php` with `username` & `password` query items -> `XtreamCodesEngine.makeManifest`
        if let xtreamManifest = parseXtreamURLIfApplicable(pipeCleanURL, labelHint: labelHint) {
            return .outcome(.resolved(BatchResolvedManifestEntry(manifest: xtreamManifest)))
        }

        let isNativeCatalogURL = lowerClean.contains("/sources/catalog/") || lowerClean.contains("keiyoushi-meine.json")

        // 3) Hentai-Park repo URL
        if !isNativeCatalogURL && HentaiParkRepoParser.isHentaiParkRepoURL(pipeCleanURL) {
            let repo = await HentaiParkRepoParser.fetchIndex(from: pipeCleanURL)
            if !repo.sources.isEmpty {
                return .outcome(buildHentaiParkBundleOutcome(from: repo))
            }
        }

        // 4) Meine Music / Lyrics / MusicFree / LX / NuclearPlayer repo URL
        if !isNativeCatalogURL && MeineMusicRepoParser.isMusicRepoURL(pipeCleanURL) {
            do {
                let normalizedMusicURL = MultiSourceTextExtractor.normalizeGitHubRawURLIfApplicable(
                    MeineMusicRepoParser.normalizedIndexURL(from: pipeCleanURL)
                )
                let repo = try await MeineMusicRepoParser.fetchRepoIndex(from: normalizedMusicURL)
                return .outcome(buildMeineMusicBundleOutcome(from: repo))
            } catch {
                if !lowerClean.hasPrefix("http") {
                    return .outcome(.failed(label: labelHint ?? pipeCleanURL, reason: "Không tải được kho Nhạc: \(error.localizedDescription)"))
                }
            }
        }

        // 5) Vax / Meine Repo URL (`meine://novel|movie|anime|short|tv|clips`, `sources/meine/*.json`, `sources/vax/*.json`)
        if !isNativeCatalogURL && VaxRepoParser.isVaxRepoURL(pipeCleanURL) {
            do {
                let normalizedVaxURL = MultiSourceTextExtractor.normalizeGitHubRawURLIfApplicable(
                    VaxRepoParser.normalizedIndexURL(from: pipeCleanURL)
                )
                let repo = try await VaxRepoParser.fetchRepoIndex(from: normalizedVaxURL)
                return .outcome(buildVaxBundleOutcome(from: repo, canonicalURL: normalizedVaxURL))
            } catch {
                if !lowerClean.hasPrefix("http") {
                    return .outcome(.failed(label: labelHint ?? pipeCleanURL, reason: "Không tải được kho Meine: \(error.localizedDescription)"))
                }
            }
        }

        // 6) Mihon / Tachiyomi / Keiyoushi repo URL (`tachiyomi://add-repo?url=...`, `mihon://add-repo?url=...`, `.../index.pb`, `keiyoushi...`)
        // Note: For generic `/index.json` URLs that might actually be Hentai-Park or vBook, `isHentaiParkRepoURL` & `isVBookRepoURL` are checked appropriately.
        if !isNativeCatalogURL && (lowerClean.hasPrefix("tachiyomi://") || lowerClean.hasPrefix("mihon://")
            || lowerClean.contains("keiyoushi") || lowerClean.hasSuffix("/index.pb") || lowerClean.contains("/index.pb?")
            || lowerClean.hasSuffix("/index.min.json") || lowerClean.contains("/index.min.json?")) {
            do {
                let normalizedMihon = MultiSourceTextExtractor.normalizeGitHubRawURLIfApplicable(
                    MihonRepoParser.normalizedRepoURLString(from: pipeCleanURL)
                )
                let repo = try await MihonRepoParser.fetchAndParse(from: normalizedMihon)
                return .outcome(buildMihonBundleOutcome(from: repo, originalURL: normalizedMihon))
            } catch {
                if !lowerClean.hasPrefix("http") {
                    return .outcome(.failed(label: labelHint ?? pipeCleanURL, reason: "Không đọc được kho tiện ích: \(error.localizedDescription)"))
                }
            }
        }

        // 7) Direct non-HLS media file extensions (`.mp4`, `.mkv`, `.mp3`, `.flac`, etc.) -> Direct Media (`0` network calls!)
        let normalizedGitHubOrHTTP = MultiSourceTextExtractor.normalizeGitHubRawURLIfApplicable(pipeCleanURL)
        guard let targetURL = CloudDriveDetector.normalizedHTTPURL(from: normalizedGitHubOrHTTP) else {
            return .outcome(.failed(label: labelHint ?? pipeCleanURL, reason: "URL không hợp lệ."))
        }
        let pathExt = targetURL.pathExtension.lowercased()
        if directNonHLSExtensions.contains(pathExt) {
            return .directMediaLine(
                line: formatDirectMediaLine(rawURL: targetURL.absoluteString, labelHint: labelHint),
                isAudioOnly: audioExtensions.contains(pathExt),
                labelHint: labelHint
            )
        }

        // 8) `.zip` plugin URLs: immediate if matching vBook/plugin URL pattern; else download & verify `plugin.json` exists inside ZIP!
        if pathExt == "zip" {
            let cleanZipStr = VBookRepoParser.normalizeGitHubZipURL(targetURL.absoluteString)
            guard let zipURL = URL(string: cleanZipStr) else {
                return .outcome(.failed(label: labelHint ?? pipeCleanURL, reason: "URL tệp .zip không hợp lệ."))
            }
            let lowerZip = cleanZipStr.lowercased()
            if lowerZip.contains("vbook") || lowerZip.contains("plugin") {
                let manifest = VBookRepoParser.makeManifestFromPluginZipURL(zipURL, customName: labelHint)
                return .outcome(.resolved(BatchResolvedManifestEntry(manifest: manifest)))
            }
            return .outcome(await verifyAndBuildVBookZipOutcome(zipURL: zipURL, labelHint: labelHint))
        }

        // 9) Known Cloud Drives (`CloudDriveDetector.detect`) when URL does not point to a manifest/playlist/repo file
        if !manifestOrFeedExtensions.contains(pathExt),
           !pipeCleanURL.lowercased().hasPrefix("stremio://"),
           let detectedCloud = CloudDriveDetector.detect(pipeCleanURL) {
            let manifest = CloudDriveDetector.makeManifest(detection: detectedCloud, customName: labelHint)
            return .outcome(.resolved(BatchResolvedManifestEntry(manifest: manifest)))
        }

        // 10) Native MangaDex / Cứu Truyện site/API root URLs (when not pointing to a `.json` manifest file)
        if !manifestOrFeedExtensions.contains(pathExt),
           let mangaManifest = buildNativeMangaSiteManifestIfApplicable(url: targetURL, labelHint: labelHint) {
            return .outcome(.resolved(BatchResolvedManifestEntry(manifest: mangaManifest)))
        }

        // 11) Fetch remote payload with `MeineFastCDN.edgeAcceleratedURLs` failover (plus `/manifest.json` fallback for bare `stremio://` addon roots)
        var fetchSeedURLs: [String] = [targetURL.absoluteString]
        if pipeCleanURL.lowercased().hasPrefix("stremio://") && !targetURL.path.lowercased().hasSuffix("/manifest.json") {
            let base = targetURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            fetchSeedURLs.insert("\(base)/manifest.json", at: 0)
        }

        guard let fetched = await fetchPayloadWithCDNFailover(seedURLs: fetchSeedURLs) else {
            if pathExt == "m3u8" {
                // Tokenized or Referer-gated HLS `.m3u8` stream -> still allow direct playback!
                return .directMediaLine(
                    line: formatDirectMediaLine(rawURL: targetURL.absoluteString, labelHint: labelHint),
                    isAudioOnly: false,
                    labelHint: labelHint
                )
            }
            return .outcome(.failed(label: labelHint ?? pipeCleanURL, reason: "Không thể tải dữ liệu từ liên kết."))
        }

        let unzippedData = IPTVExtendedParser.gunzipIfNeeded(fetched.data)

        // 12) `.m3u` / `.m3u8` & `#EXTM3U` sniff: distinguish HLS single stream (`#EXT-X-`) from IPTV channel playlist (`#EXTINF`)!
        if let headText = String(data: unzippedData.prefix(4096), encoding: .utf8)
            ?? String(data: unzippedData.prefix(4096), encoding: .isoLatin1) {
            let upperHead = headText.uppercased()
            let isHLSStream = upperHead.contains("#EXT-X-STREAM-INF")
                || upperHead.contains("#EXT-X-TARGETDURATION")
                || upperHead.contains("#EXT-X-MEDIA-SEQUENCE")
                || upperHead.contains("#EXT-X-INDEPENDENT-SEGMENTS")
                || upperHead.contains("#EXT-X-MAP")
            if isHLSStream {
                return .directMediaLine(
                    line: formatDirectMediaLine(rawURL: fetched.finalURL.absoluteString, labelHint: labelHint),
                    isAudioOnly: false,
                    labelHint: labelHint
                )
            }
        }

        // 13) Sniff structured repo / manifest ecosystems (Hentai-Park, Music/Lyrics, Vax/Meine, vBook, Mihon/Protobuf, Nuvio, Stremio, OPDS, IPTV M3U, Podcast RSS, Native SourceManifest)
        if let structuredOutcome = sniffStructuredData(
            data: unzippedData,
            effectiveURLString: targetURL.absoluteString,
            responseURL: fetched.finalURL,
            etag: fetched.etag,
            labelHint: labelHint
        ) {
            return .outcome(structuredOutcome)
        }

        if pathExt == "m3u8" {
            return .directMediaLine(
                line: formatDirectMediaLine(rawURL: targetURL.absoluteString, labelHint: labelHint),
                isAudioOnly: false,
                labelHint: labelHint
            )
        }

        // 14) Strict Non-Source HTML Guard (`V2.7`)
        let isHTML = fetched.contentType.contains("text/html")
            || fetched.contentType.contains("application/xhtml")
            || {
                guard let head = String(data: unzippedData.prefix(512), encoding: .utf8)?.lowercased() else { return false }
                return head.contains("<!doctype html") || head.contains("<html") || head.contains("<head")
            }()

        if isHTML {
            // Only import HTML URLs in foreground/batch paste if CloudDriveDetector confirms an Alist/WebDAV/S3/Autoindex media directory!
            if let probedCloud = await CloudDriveDetector.probeUnknownURL(targetURL.absoluteString) {
                let manifest = CloudDriveDetector.makeManifest(detection: probedCloud, customName: labelHint)
                return .outcome(.resolved(BatchResolvedManifestEntry(manifest: manifest)))
            }
            if origin == .manualSingleURL, let host = targetURL.host, !host.isEmpty {
                let scheme = targetURL.scheme ?? "https"
                let cleanOrigin = "\(scheme)://\(host)"
                let displayHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                let entry = MihonSourceEntry(
                    id: "web-\(StableHash.sha256Hex(of: cleanOrigin).prefix(10))",
                    name: labelHint ?? displayHost,
                    lang: "vi",
                    baseURL: cleanOrigin,
                    mirrorURLs: [],
                    isAnime: false
                )
                var manifest = MihonRepoParser.buildMeineManifest(for: entry, ext: nil)
                if let hint = labelHint, !hint.isEmpty { manifest.name = hint }
                return .outcome(.resolved(BatchResolvedManifestEntry(manifest: manifest)))
            }
            return .outcome(.ignoredNonSource(label: pipeCleanURL))
        }

        // Unknown non-HTML response: still probe self-hosted Cloud/WebDAV/S3 once
        if let probedCloud = await CloudDriveDetector.probeUnknownURL(targetURL.absoluteString) {
            let manifest = CloudDriveDetector.makeManifest(detection: probedCloud, customName: labelHint)
            return .outcome(.resolved(BatchResolvedManifestEntry(manifest: manifest)))
        }

        return .outcome(.ignoredNonSource(label: pipeCleanURL))
    }

    // MARK: - Structured Payload Sniffer & Bundle Builders

    private static func sniffStructuredData(
        data: Data,
        effectiveURLString: String,
        responseURL: URL?,
        etag: String?,
        labelHint: String?
    ) -> BatchSourceOutcome? {
        guard !data.isEmpty else { return nil }
        let manifestURL = responseURL ?? URL(string: effectiveURLString)

        // 1) Hentai-Park `index.json` (requires `apiVersion` + `sources` with `.js` files so it never collides with Aidoku `sources`)
        if let rootObj = JSONValue.decodeFast(from: data)?.object,
           rootObj["apiVersion"]?.int != nil,
           let rawSources = rootObj["sources"]?.array,
           rawSources.contains(where: { ($0["file"]?.string ?? "").lowercased().hasSuffix(".js") }),
           let hpRepo = HentaiParkRepoParser.parse(data: data, repoURL: effectiveURLString) {
            return buildHentaiParkBundleOutcome(from: hpRepo)
        }

        // 2) Meine Music / Lyrics / MusicFree / LX / NuclearPlayer repo or raw `.js` plugin
        if let musicRepo = MeineMusicRepoParser.parseRepoIndex(data: data, repoURL: effectiveURLString) {
            return buildMeineMusicBundleOutcome(from: musicRepo)
        }

        // 3) Vax / Meine Repo (`meine.repo.v1` / `meine.vax.repo.v1`)
        if let vaxRepo = VaxRepoParser.parseRepoIndex(data: data, repoURL: effectiveURLString) {
            return buildVaxBundleOutcome(from: vaxRepo, canonicalURL: effectiveURLString)
        }

        // 4) vBook Repo (`data: [...]` / `vbook*.json` / `audio.json` / `plugin.json`)
        if let vbookRepo = VBookRepoParser.parseRepoIndex(data: data, repoURL: effectiveURLString) {
            return buildVBookBundleOutcome(from: vbookRepo, canonicalURL: effectiveURLString, labelHint: labelHint)
        }

        // 5) Mihon / Tachiyomi / Keiyoushi / Aidoku repo (`index.json`, `index.min.json`, `index.pb`)
        if let mihonRepo = MihonRepoParser.parse(data: data, repoURL: effectiveURLString),
           !mihonRepo.extensions.isEmpty {
            return buildMihonBundleOutcome(from: mihonRepo, originalURL: effectiveURLString)
        }

        // 6) NuvioMobile plugin repository (`scrapers: [...]`)
        if let nuvioManifest = NuvioPluginRepoParser.parseManifestIfNuvioRepo(data: data, manifestURL: manifestURL) {
            let allNSFW = !nuvioManifest.upstreams.isEmpty && nuvioManifest.upstreams.allSatisfy(\.isNSFW)
            return .resolved(BatchResolvedManifestEntry(
                manifest: nuvioManifest,
                showNSFWOverride: allNSFW ? true : nil,
                preserveDefaultSFW: !allNSFW,
                isMergeBundle: nuvioManifest.upstreams.count > 1
            ))
        }

        // 7) Stremio Addon `manifest.json` (`catalogs` + `resources`) — MUST run before `SourceImporter.decode`!
        if let manifestURL,
           var stremioManifest = StremioAddonEngine.parseManifestIfStremio(data: data, manifestURL: manifestURL) {
            stremioManifest.design?.fontStyle = "cleanSans"
            if let hint = labelHint, !hint.isEmpty { stremioManifest.name = hint }
            let isNSFW = !stremioManifest.upstreams.isEmpty && stremioManifest.upstreams.allSatisfy(\.isNSFW)
            return .resolved(BatchResolvedManifestEntry(
                manifest: stremioManifest,
                showNSFWOverride: isNSFW ? true : nil,
                preserveDefaultSFW: !isNSFW
            ))
        }

        // 8) OPDS 1.2 Atom XML / OPDS 2.0 JSON ebook catalog
        if let manifestURL,
           var opdsManifest = OPDSEngine.parseManifestIfOPDS(data: data, feedURL: manifestURL) {
            if let hint = labelHint, !hint.isEmpty { opdsManifest.name = hint }
            return .resolved(BatchResolvedManifestEntry(manifest: opdsManifest))
        }

        // 9) IPTV Extended M3U / M3U8 playlist (`#EXTM3U` + `#EXTINF`)
        if let manifestURL,
           var m3uManifest = IPTVM3UEngine.parseManifestIfM3U(data: data, playlistURL: manifestURL) {
            m3uManifest.design?.fontStyle = "cleanSans"
            m3uManifest.design?.defaultLayout = "auto"
            if m3uManifest.updateURL == nil { m3uManifest.updateURL = manifestURL }
            if let hint = labelHint, !hint.isEmpty { m3uManifest.name = hint }
            return .resolved(BatchResolvedManifestEntry(manifest: m3uManifest))
        }

        // 10) Podcast / Audio RSS 2.0 feed
        if let manifestURL,
           var rssManifest = PodcastRSSEngine.parseManifestIfPodcastRSS(data: data, feedURL: manifestURL) {
            rssManifest.design?.fontStyle = "cleanSans"
            if let hint = labelHint, !hint.isEmpty { rssManifest.name = hint }
            return .resolved(BatchResolvedManifestEntry(manifest: rssManifest))
        }

        // 11) Native Meine `SourceManifest` JSON / YAML or `[CatalogItem]` array
        if var manifest = try? SourceImporter.decode(data: data),
           (!manifest.upstreams.isEmpty || !manifest.catalog.isEmpty || manifest.home != nil) {
            if manifest.updateURL == nil, let manifestURL, manifestURL.scheme?.hasPrefix("http") == true {
                manifest.updateURL = manifestURL
            }
            if let etag, !etag.isEmpty {
                manifest.etag = etag
            }
            let allNSFW = !manifest.upstreams.isEmpty && manifest.upstreams.allSatisfy(\.isNSFW)
            return .resolved(BatchResolvedManifestEntry(
                manifest: manifest,
                showNSFWOverride: allNSFW ? true : nil,
                preserveDefaultSFW: !allNSFW,
                isMergeBundle: manifest.upstreams.count > 1
            ))
        }

        return nil
    }

    private static func buildVaxBundleOutcome(from repo: VaxRepoIndex, canonicalURL: String) -> BatchSourceOutcome {
        let cleanCanonical = canonicalURL.replacingOccurrences(of: "/sources/vax/", with: "/sources/meine/")
        let upstreams: [UpstreamDescriptor] = repo.plugins.map { entry in
            var up = entry.makeUpstreamDescriptor(rawBase: repo.rawBaseURL, category: repo.category)
            up.isNSFW = entry.effectiveNSFW
            if cleanCanonical.hasPrefix("http"), var cfg = up.config.object, cfg["repoURL"] == nil {
                cfg["repoURL"] = .string(cleanCanonical)
                up.config = .object(cfg)
            }
            return up
        }
        guard !upstreams.isEmpty else {
            return .failed(label: repo.name, reason: "Kho \(repo.name) không có plugin hợp lệ.")
        }
        let allNSFW = repo.plugins.allSatisfy(\.effectiveNSFW)
        let bundleID = AppModel.defaultVaxBundleID(for: repo.category)
        let updateURL = cleanCanonical.hasPrefix("http") ? URL(string: cleanCanonical) : nil
        let manifest = SourceManifest(
            id: bundleID,
            name: repo.category.displayTitle,
            version: "1.0",
            updateURL: updateURL,
            design: SourceDesignTheme(
                eyebrow: repo.category.eyebrow,
                tagline: "\(upstreams.count) plugin từ \(repo.category.displayTitle)",
                iconSymbol: repo.category.symbol,
                accentHex: repo.category.accentHex,
                fontStyle: repo.category == .novel ? "editorialSerif" : "cleanSans",
                cardStyle: repo.category == .short ? "posterBleed" : "glass",
                defaultLayout: "auto"
            ),
            upstreams: upstreams,
            catalog: []
        )
        return .resolved(BatchResolvedManifestEntry(
            manifest: manifest,
            showNSFWOverride: allNSFW ? true : nil,
            preserveDefaultSFW: !allNSFW,
            isMergeBundle: true
        ))
    }

    private static func buildVBookBundleOutcome(
        from repo: VBookRepoIndex,
        canonicalURL: String,
        labelHint: String?
    ) -> BatchSourceOutcome {
        let lowerURL = canonicalURL.lowercased()
        let allAudio = !repo.entries.isEmpty && repo.entries.allSatisfy { $0.mediaKind == .music }
        let isSpokenWord = (repo.defaultAudioMode?.lowercased() == "spokenword")
            || lowerURL.hasSuffix("/audio.json")
            || lowerURL.contains("vbook_audio.json")
            || allAudio
        let effectiveAudioMode: String? = isSpokenWord ? "spokenWord" : repo.defaultAudioMode
        let repoURLForConfig: String? = canonicalURL.hasPrefix("http") ? canonicalURL : nil

        var upstreams: [UpstreamDescriptor] = []
        upstreams.reserveCapacity(repo.entries.count)
        for entry in repo.entries {
            let single = VBookRepoParser.makeManifest(
                from: entry,
                repoURL: repoURLForConfig,
                repoDefaultAudioMode: effectiveAudioMode
            )
            if var up = single.upstreams.first {
                up.name = entry.name
                up.isNSFW = entry.isNSFW
                up.enabled = true
                upstreams.append(up)
            }
        }
        guard !upstreams.isEmpty else {
            return .failed(label: labelHint ?? "vBook Repo", reason: "Kho vBook không có tiện ích tương thích.")
        }

        let allNSFW = upstreams.allSatisfy(\.isNSFW)
        let updateURL = canonicalURL.hasPrefix("http") ? URL(string: canonicalURL) : nil

        if isSpokenWord {
            let manifest = SourceManifest(
                id: AppModel.defaultMeineAudioBundleID,
                name: "Meine Truyện Audio & ASMR",
                version: "1.0",
                updateURL: updateURL,
                design: SourceDesignTheme(
                    eyebrow: "MEINE · TRUYỆN AUDIO",
                    tagline: "Truyện audio, sách nói, truyện ma & ASMR (\(upstreams.count) nguồn)",
                    iconSymbol: "headphones",
                    accentHex: "#0D9488",
                    fontStyle: "cleanSans",
                    cardStyle: "glass",
                    defaultLayout: "auto"
                ),
                upstreams: upstreams,
                catalog: [],
                defaultAudioMode: "spokenWord"
            )
            return .resolved(BatchResolvedManifestEntry(
                manifest: manifest,
                showNSFWOverride: allNSFW ? true : nil,
                preserveDefaultSFW: !allNSFW,
                isMergeBundle: true
            ))
        }

        let canonicalKey = MultiSourceTextExtractor.canonicalSourceURLKey(canonicalURL)
        let hashBasis = canonicalKey.isEmpty ? canonicalURL : canonicalKey
        let slug = String(StableHash.sha256Hex(of: hashBasis).prefix(10))
        let author = repo.author.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseTitle = (labelHint?.isEmpty == false)
            ? labelHint!
            : ((author.isEmpty ? "Kho vBook" : author) + " (\(upstreams.count) trang)")
        let hasNovel = repo.entries.contains { $0.mediaKind == .novel }

        let manifest = SourceManifest(
            id: SourceID(rawValue: "vbook.bundle.\(slug)"),
            name: baseTitle,
            version: "1.0",
            updateURL: updateURL,
            design: SourceDesignTheme(
                eyebrow: "VBOOK ĐA NGUỒN",
                tagline: repo.description.isEmpty ? "\(upstreams.count) tiện ích mở rộng vBook" : repo.description,
                iconSymbol: "puzzlepiece.extension.fill",
                accentHex: "#D97706",
                fontStyle: hasNovel ? "editorialSerif" : "cleanSans",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: upstreams,
            catalog: [],
            defaultAudioMode: effectiveAudioMode
        )
        return .resolved(BatchResolvedManifestEntry(
            manifest: manifest,
            showNSFWOverride: allNSFW ? true : nil,
            preserveDefaultSFW: !allNSFW,
            isMergeBundle: true
        ))
    }

    private static func verifyAndBuildVBookZipOutcome(zipURL: URL, labelHint: String?) async -> BatchSourceOutcome {
        guard let fetched = await fetchPayloadWithCDNFailover(seedURLs: [zipURL.absoluteString], maxBytes: 16 * 1024 * 1024) else {
            return .failed(label: labelHint ?? zipURL.lastPathComponent, reason: "Không tải được tệp .zip.")
        }
        let data = fetched.data
        var foundPluginJSON = false
        var parsedMeta: VBookPluginManifest? = nil

        if let entries = try? ZIPStreamArchive.indexEntries(in: data) {
            if let pluginEntry = entries.first(where: {
                !$0.isDirectory && !$0.isSystemJunk
                    && ($0.name.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent.lowercased() == "plugin.json"
            }) {
                foundPluginJSON = true
                if let entryData = try? ZIPStreamArchive.readEntry(pluginEntry, from: data) {
                    parsedMeta = try? JSONDecoder().decode(VBookPluginManifest.self, from: entryData)
                }
            }
        } else if data.range(of: Data("plugin.json".utf8)) != nil {
            foundPluginJSON = true
        }

        guard foundPluginJSON else {
            return .ignoredNonSource(label: zipURL.absoluteString)
        }

        if let meta = parsedMeta?.metadata {
            let entry = VBookRepoEntry(
                name: (labelHint?.isEmpty == false) ? labelHint! : meta.name,
                author: meta.author ?? "vBook",
                path: zipURL.absoluteString,
                version: meta.version ?? 1,
                source: meta.source ?? "",
                icon: nil,
                description: meta.description ?? "Tiện ích mở rộng vBook (.zip)",
                type: meta.type ?? "novel",
                locale: meta.locale ?? "vi_VN",
                tag: meta.tag
            )
            var manifest = VBookRepoParser.makeManifest(from: entry)
            manifest.design?.defaultLayout = "auto"
            return .resolved(BatchResolvedManifestEntry(
                manifest: manifest,
                showNSFWOverride: entry.isNSFW ? true : nil,
                preserveDefaultSFW: !entry.isNSFW
            ))
        }

        var manifest = VBookRepoParser.makeManifestFromPluginZipURL(zipURL, customName: labelHint)
        manifest.design?.defaultLayout = "auto"
        return .resolved(BatchResolvedManifestEntry(manifest: manifest))
    }

    static func buildMeineMusicBundleOutcome(from repo: MeineMusicRepoIndex) -> BatchSourceOutcome {
        var seenKeys: Set<String> = []
        var seenURLs: Set<String> = []
        var installableEntries: [MeineMusicPluginEntry] = []
        installableEntries.reserveCapacity(repo.plugins.count)
        for entry in repo.plugins {
            let normKey = entry.key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let normURL = (entry.resolvedScriptURL(repoRawBase: repo.rawBaseURL) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !normKey.isEmpty && !seenKeys.insert(normKey).inserted {
                continue
            }
            if !normURL.isEmpty && !seenURLs.insert(normURL).inserted {
                continue
            }
            installableEntries.append(entry)
        }
        guard !installableEntries.isEmpty else {
            return .failed(label: repo.name, reason: "Kho nhạc không có plugin hợp lệ.")
        }

        let cleanRepoURL = MeineMusicRepoParser.normalizedIndexURL(from: repo.repoURL)
        let upstreams: [UpstreamDescriptor] = installableEntries.map { entry in
            var up = entry.makeUpstream(repoRawBase: repo.rawBaseURL)
            if cleanRepoURL.hasPrefix("http"), var cfg = up.config.object, cfg["repoURL"] == nil {
                cfg["repoURL"] = .string(cleanRepoURL)
                up.config = .object(cfg)
            }
            return up
        }
        let recommendedIDs = installableEntries
            .filter { $0.recommended && $0.role.canBrowseOrSearchAudio }
            .map { "meine.music.\($0.key)" }
        let fallbackBrowsableIDs = installableEntries
            .filter { $0.role.canBrowseOrSearchAudio }
            .map { "meine.music.\($0.key)" }
        let initialSelection: [String]? = (recommendedIDs.first ?? fallbackBrowsableIDs.first).map { [$0] }

        let updateURL: URL? = (cleanRepoURL.hasPrefix("http") && cleanRepoURL.lowercased().hasSuffix(".json"))
            ? URL(string: cleanRepoURL)
            : nil

        let manifest = SourceManifest(
            id: AppModel.defaultMeineMusicBundleID,
            name: repo.name.isEmpty ? "Meine Nhạc" : repo.name,
            version: "1.0",
            updateURL: updateURL,
            design: SourceDesignTheme(
                eyebrow: "MEINE · NHẠC & LỜI",
                tagline: "\(upstreams.count) plugin Nhạc · Lossless · Lời từng chữ",
                iconSymbol: "music.note.list",
                accentHex: "#FF375F",
                fontStyle: "cleanSans",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: upstreams,
            catalog: []
        )
        return .resolved(BatchResolvedManifestEntry(
            manifest: manifest,
            showNSFWOverride: nil,
            preserveDefaultSFW: true,
            isMergeBundle: true,
            savedMihonRepo: nil,
            preferredInitialUpstreamIDs: initialSelection
        ))
    }

    private static func buildMihonBundleOutcome(from repo: MihonRepoIndex, originalURL: String) -> BatchSourceOutcome {
        struct CandidatePair {
            let ext: MihonExtensionEntry
            let src: MihonSourceEntry
            let srcIdx: Int
            let tier: MihonRepoParser.CompatibilityTier
            let langRank: Int
        }

        func preferredLanguageRank(_ rawLang: String) -> Int? {
            let norm = rawLang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if norm == "vi" || norm.hasPrefix("vi-") || norm.hasPrefix("vi_") { return 0 }
            if norm.isEmpty || norm == "all" || norm == "multi" { return 1 }
            if norm == "en" || norm.hasPrefix("en-") || norm.hasPrefix("en_") { return 2 }
            return nil
        }

        let isLargeRepo = repo.extensions.count > 60
        var pairs: [CandidatePair] = []

        for ext in repo.extensions {
            for (srcIdx, src) in ext.sources.enumerated() {
                let tier = MihonRepoParser.compatibilityTier(for: src)
                if isLargeRepo {
                    guard tier.isRecommendedOnIOS, let lRank = preferredLanguageRank(src.lang) else {
                        continue
                    }
                    pairs.append(CandidatePair(ext: ext, src: src, srcIdx: srcIdx, tier: tier, langRank: lRank))
                } else {
                    let lRank = preferredLanguageRank(src.lang) ?? 3
                    pairs.append(CandidatePair(ext: ext, src: src, srcIdx: srcIdx, tier: tier, langRank: lRank))
                }
            }
        }

        // Fallback if a custom >60 repo had 0 VI/EN/Multi CMS entries
        if pairs.isEmpty {
            for ext in repo.extensions.prefix(60) {
                for (srcIdx, src) in ext.sources.enumerated() {
                    let tier = MihonRepoParser.compatibilityTier(for: src)
                    pairs.append(CandidatePair(ext: ext, src: src, srcIdx: srcIdx, tier: tier, langRank: 3))
                }
            }
        }

        pairs.sort { lhs, rhs in
            if lhs.langRank != rhs.langRank { return lhs.langRank < rhs.langRank }
            if lhs.tier != rhs.tier {
                return lhs.tier == .templateCMS || (lhs.tier == .nativeAPI && rhs.tier == .webViewOnly)
            }
            return lhs.src.name.localizedCaseInsensitiveCompare(rhs.src.name) == .orderedAscending
        }

        var upstreams: [UpstreamDescriptor] = []
        upstreams.reserveCapacity(pairs.count)
        for pair in pairs {
            let single = MihonRepoParser.buildMeineManifest(for: pair.src, ext: pair.ext)
            guard var up = single.upstreams.first else { continue }
            let uniq = String(StableHash.sha256Hex(of: "\(pair.ext.pkg)|\(pair.src.id)|\(pair.src.lang)|\(pair.src.baseURL)|\(pair.srcIdx)").prefix(10))
            up.id = "mihon-\(uniq)"
            up.name = pair.src.name
            up.category = pair.ext.isNSFW ? "18+ (NSFW)" : (pair.src.isAnime ? "Anime" : pair.tier.badgeLabel)
            up.isNSFW = pair.ext.isNSFW
            up.enabled = true
            upstreams.append(up)
        }

        guard !upstreams.isEmpty else {
            return .failed(label: repo.name, reason: "Kho tiện ích không có nguồn hợp lệ.")
        }

        let normalizedRepoURL = MihonRepoParser.normalizedRepoURLString(from: originalURL)
        let canonicalKey = MultiSourceTextExtractor.canonicalSourceURLKey(normalizedRepoURL)
        let slug = String(StableHash.sha256Hex(of: canonicalKey.isEmpty ? repo.name : canonicalKey).prefix(10))
        let allNSFW = upstreams.allSatisfy(\.isNSFW)
        let allAnime = pairs.allSatisfy { $0.src.isAnime }
        let repoRegistration: BatchMihonRepoRegistration? = normalizedRepoURL.hasPrefix("http")
            ? BatchMihonRepoRegistration(name: repo.name, repoURL: normalizedRepoURL, shortName: repo.shortName)
            : nil

        let manifest = SourceManifest(
            id: SourceID(rawValue: "mihon.bundle.\(slug)"),
            name: repo.name,
            version: "1.0",
            updateURL: normalizedRepoURL.hasPrefix("http") ? URL(string: normalizedRepoURL) : nil,
            design: SourceDesignTheme(
                eyebrow: allAnime ? "ANIME REPO" : "MANGA REPO",
                tagline: "\(upstreams.count) trang từ \(repo.name)",
                iconSymbol: allAnime ? "play.tv.fill" : "books.vertical.fill",
                accentHex: allAnime ? "#2563EB" : "#E11D48",
                fontStyle: allAnime ? "cleanSans" : "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: upstreams,
            catalog: []
        )
        return .resolved(BatchResolvedManifestEntry(
            manifest: manifest,
            showNSFWOverride: allNSFW ? true : nil,
            preserveDefaultSFW: !allNSFW,
            isMergeBundle: true,
            savedMihonRepo: repoRegistration
        ))
    }

    private static func buildHentaiParkBundleOutcome(from repo: HentaiParkRepoIndex) -> BatchSourceOutcome {
        let upstreams = repo.sources.map { $0.makeUpstreamDescriptor(rawBase: repo.rawBaseURL) }
        guard !upstreams.isEmpty else {
            return .failed(label: "Hentai-Park", reason: "Không tìm thấy nguồn hợp lệ trong kho Hentai-Park.")
        }
        let manifest = SourceManifest(
            id: AppModel.defaultHentaiParkBundleID,
            name: "Hentai-Park",
            version: "1.0",
            updateURL: repo.repoURL.hasPrefix("http") ? URL(string: repo.repoURL) : nil,
            design: SourceDesignTheme(
                eyebrow: "HENTAI-PARK",
                tagline: "\(upstreams.count) nguồn giải trí từ kho Hentai-Park",
                iconSymbol: "sparkles.rectangle.stack.fill",
                accentHex: "#EC4899",
                fontStyle: "cleanSans",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: upstreams,
            catalog: []
        )
        return .resolved(BatchResolvedManifestEntry(
            manifest: manifest,
            showNSFWOverride: true,
            preserveDefaultSFW: false,
            isMergeBundle: true
        ))
    }

    private static func parseXtreamURLIfApplicable(_ rawURL: String, labelHint: String?) -> SourceManifest? {
        guard let comps = URLComponents(string: rawURL),
              let scheme = comps.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = comps.host, !host.isEmpty,
              let qItems = comps.queryItems else {
            return nil
        }
        let lowerPath = comps.path.lowercased()
        guard lowerPath.hasSuffix("/player_api.php") || lowerPath.hasSuffix("/get.php")
            || lowerPath == "player_api.php" || lowerPath == "get.php" else {
            return nil
        }
        guard let username = qItems.first(where: { $0.name.lowercased() == "username" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
              let password = qItems.first(where: { $0.name.lowercased() == "password" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !username.isEmpty, !password.isEmpty else {
            return nil
        }

        let basePath: String = {
            if let r = comps.path.range(of: "/player_api.php", options: [.caseInsensitive, .backwards]) {
                return String(comps.path[..<r.lowerBound])
            }
            if let r = comps.path.range(of: "/get.php", options: [.caseInsensitive, .backwards]) {
                return String(comps.path[..<r.lowerBound])
            }
            return ""
        }()
        let authority = comps.port.map { "\(scheme)://\(host):\($0)" } ?? "\(scheme)://\(host)"
        let serverURL = (authority + basePath).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var manifest = XtreamCodesEngine.makeManifest(
            name: labelHint ?? host,
            serverURL: serverURL,
            username: username,
            password: password
        )
        manifest.design?.defaultLayout = "auto"
        return manifest
    }

    private static func buildNativeMangaSiteManifestIfApplicable(url: URL, labelHint: String?) -> SourceManifest? {
        guard let host = url.host?.lowercased() else { return nil }
        if host == "mangadex.org" || host.hasSuffix(".mangadex.org") {
            let apiBase = LiveMangaSourceEngine.normalizedMangaDexAPIBase(url.absoluteString)
            let slug = StableHash.sha256Hex(of: apiBase).prefix(8)
            return SourceManifest(
                id: SourceID(rawValue: "manga.mangadex.\(slug)"),
                name: labelHint ?? "MangaDex (API VI)",
                version: "5.16",
                design: SourceDesignTheme(
                    eyebrow: "NATIVE API · VI",
                    tagline: "MangaDex v5 REST API",
                    iconSymbol: "books.vertical.fill",
                    accentHex: "#FF6740",
                    fontStyle: "editorialSerif",
                    cardStyle: "glass",
                    defaultLayout: "auto"
                ),
                upstreams: [
                    UpstreamDescriptor(
                        id: "mangadex-vi-\(slug)",
                        kind: .mangadex,
                        config: .object([
                            "baseURL": .string(apiBase),
                            "lang": .string("vi"),
                            "name": .string("MangaDex (API VI)"),
                            "sourceName": .string("MangaDex (API VI)"),
                            "category": .string("Truyện tranh")
                        ]),
                        name: "MangaDex (API VI)",
                        category: "Truyện tranh"
                    )
                ],
                catalog: []
            )
        }
        if host.contains("cuutruyen") {
            let origin = "\(url.scheme ?? "https")://\(host)"
            let slug = StableHash.sha256Hex(of: origin).prefix(8)
            return SourceManifest(
                id: SourceID(rawValue: "manga.cuutruyen.\(slug)"),
                name: labelHint ?? "Cứu Truyện (API VI)",
                version: "5.16",
                design: SourceDesignTheme(
                    eyebrow: "NATIVE API · VI",
                    tagline: "Cứu Truyện API v2 + DRM Descrambler",
                    iconSymbol: "books.vertical.fill",
                    accentHex: "#0EA5E9",
                    fontStyle: "editorialSerif",
                    cardStyle: "glass",
                    defaultLayout: "auto"
                ),
                upstreams: [
                    UpstreamDescriptor(
                        id: "cuutruyen-vi-\(slug)",
                        kind: .cuutruyen,
                        config: .object([
                            "baseURL": .string("\(origin)/api/v2"),
                            "mirrors": .array([
                                .string("https://cuutruyen.net/api/v2"),
                                .string("https://hetcuutruyen.net/api/v2")
                            ]),
                            "lang": .string("vi"),
                            "name": .string("Cứu Truyện (API VI)"),
                            "sourceName": .string("Cứu Truyện (API VI)"),
                            "category": .string("Truyện tranh")
                        ]),
                        name: "Cứu Truyện (API VI)",
                        category: "Truyện tranh"
                    )
                ],
                catalog: []
            )
        }
        return nil
    }

    // MARK: - Fast CDN Failover HTTP Fetcher

    private struct FetchedPayload: Sendable {
        let data: Data
        let finalURL: URL
        let contentType: String
        let etag: String?
    }

    private static func fetchPayloadWithCDNFailover(
        seedURLs: [String],
        maxBytes: Int = 20 * 1024 * 1024
    ) async -> FetchedPayload? {
        var candidates: [String] = []
        for seed in seedURLs {
            let normalized = MultiSourceTextExtractor.normalizeGitHubRawURLIfApplicable(seed)
            for accel in MeineFastCDN.edgeAcceleratedURLs(for: normalized, preferOrigin: false) {
                if !candidates.contains(accel) {
                    candidates.append(accel)
                }
            }
            if !candidates.contains(seed) {
                candidates.append(seed)
            }
        }

        for cand in candidates {
            guard !Task.isCancelled, let url = CloudDriveDetector.normalizedHTTPURL(from: cand) else {
                continue
            }
            var req = URLRequest(url: url)
            req.timeoutInterval = 10.0
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json, application/opds+json, application/atom+xml, application/xml, text/plain, */*", forHTTPHeaderField: "Accept")
            MeineFastCDN.applyFastTransport(to: &req)

            do {
                let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                guard let http = resp as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode),
                      !data.isEmpty,
                      data.count <= maxBytes else {
                    continue
                }
                let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                let etag = http.value(forHTTPHeaderField: "ETag")
                return FetchedPayload(
                    data: data,
                    finalURL: http.url ?? url,
                    contentType: contentType,
                    etag: etag
                )
            } catch {
                continue
            }
        }
        return nil
    }
}
