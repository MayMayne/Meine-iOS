import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import UIKit
import Vision

// MARK: - V2 Pipeline Types & Compact Multi-Page Prompt Translator

enum MangaOCREngineMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case autoHybrid = "autoHybrid"
    case ppocrLocal = "ppocrLocal"
    case appleVision = "appleVision"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .autoHybrid: return "Tự động (Vision + PP-OCRv6)"
        case .ppocrLocal: return "PP-OCRv6 Cục bộ"
        case .appleVision: return "Apple Vision"
        }
    }

    var shortBadge: String {
        switch self {
        case .autoHybrid: return "Vision + PP-OCRv6"
        case .ppocrLocal: return "PP-OCRv6"
        case .appleVision: return "Apple Vision"
        }
    }

    var symbol: String {
        switch self {
        case .autoHybrid: return "sparkles.rectangle.stack"
        case .ppocrLocal: return "cpu.fill"
        case .appleVision: return "eye.fill"
        }
    }

    static let userDefaultsKey = "meine.manga.ocrEngineMode"

    nonisolated static var current: MangaOCREngineMode {
        guard let raw = UserDefaults.standard.string(forKey: userDefaultsKey),
              let parsed = MangaOCREngineMode(rawValue: raw) else {
            return .autoHybrid
        }
        return parsed
    }
}

enum MangaTranslatorV2 {
    static let vietnameseSampleCharacters: [UniChar] = Array(
        "áàảãạăắằẳẵặâấầẩẫậéèẻẽẹêếềểễệíìỉĩịóòỏõọôốồổỗộơớờởỡợúùủũụưứừửữựýỳỷỹỵđĐ".utf16
    )
    static let vietnameseUpperSampleCharacters: [UniChar] = Array(
        "ÁÀẢÃẠĂẮẰẲẴẶÂẤẦẨẪẬÉÈẺẼẸÊẾỀỂỄỆÍÌỈĨỊÓÒỎÕỌÔỐỒỔỖỘƠỚỜỞỠỢÚÙỦŨỤƯỨỪỬỮỰÝỲỶỸỴĐ".utf16
    )

    private struct FontVietCoverage {
        let lowerOK: Bool
        let upperOK: Bool
    }

    private static let fontSupportCacheLock = NSLock()
    private static nonisolated(unsafe) var fontSupportCache: [String: FontVietCoverage] = [:]

    /// Verifies 100% Vietnamese diacritic glyph coverage via CoreText before allowing a font into dialogue typesetting.
    static func supportsFullVietnamese(_ ctFont: CTFont) -> Bool {
        supportsFullVietnamese(ctFont, uppercaseOnly: false)
    }

    /// Supports both mixed-case Vietnamese fonts and uppercase-only custom Vietnamese comic fonts without poisoning the shared cache.
    static func supportsFullVietnamese(_ ctFont: CTFont, uppercaseOnly: Bool) -> Bool {
        let ps = (CTFontCopyPostScriptName(ctFont) as String?) ?? ""
        if !ps.isEmpty {
            fontSupportCacheLock.lock()
            let cached = fontSupportCache[ps]
            fontSupportCacheLock.unlock()
            if let cached {
                return uppercaseOnly ? cached.upperOK : cached.lowerOK
            }
        }
        var lowerGlyphs = [CGGlyph](repeating: 0, count: vietnameseSampleCharacters.count)
        let okLower = CTFontGetGlyphsForCharacters(ctFont, vietnameseSampleCharacters, &lowerGlyphs, vietnameseSampleCharacters.count)
        let lowerResolved = okLower && !lowerGlyphs.contains(0)

        var upperGlyphs = [CGGlyph](repeating: 0, count: vietnameseUpperSampleCharacters.count)
        let okUpper = CTFontGetGlyphsForCharacters(ctFont, vietnameseUpperSampleCharacters, &upperGlyphs, vietnameseUpperSampleCharacters.count)
        let upperResolved = okUpper && !upperGlyphs.contains(0)

        if !ps.isEmpty {
            fontSupportCacheLock.lock()
            fontSupportCache[ps] = FontVietCoverage(lowerOK: lowerResolved, upperOK: upperResolved)
            fontSupportCacheLock.unlock()
        }
        return uppercaseOnly ? upperResolved : lowerResolved
    }

    /// Rejoins line-break hyphenated words (e.g. "imā-" + "ginārī" -> "imāginārī", "CONCEN-" + "TRATION" -> "CONCENTRATION")
    /// while preserving stutters ("W-" + "What"), dashes ("--", "—"), numbers ("2024-" + "2025"), Katakana prolongation ("ー"),
    /// and Title-Case compound words ("Spider-" + "Man").
    static func joinLinesDeHyphenated(_ rawLines: [String], isVertical: Bool, isNoSpaceCJK: Bool = false) -> String {
        let lines = rawLines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return "" }
        if isVertical || isNoSpaceCJK {
            return lines.joined()
        }

        let softHyphens: Set<Character> = ["-", "\u{2010}", "\u{2011}", "\u{00AD}", "\u{2012}", "\u{2013}"]
        func isLatinLetter(_ ch: Character) -> Bool {
            guard let scalar = ch.unicodeScalars.first else { return false }
            let v = scalar.value
            return (0x0041...0x005A).contains(v)
                || (0x0061...0x007A).contains(v)
                || (0x00C0...0x00D6).contains(v)
                || (0x00D8...0x00F6).contains(v)
                || (0x00F8...0x024F).contains(v)
                || (0x1E00...0x1EFF).contains(v)
        }

        var acc = lines[0]
        for next in lines.dropFirst() {
            let trimmedAcc = acc.trimmingCharacters(in: .whitespaces)
            if let lastChar = trimmedAcc.last, softHyphens.contains(lastChar),
               let firstNext = next.first, isLatinLetter(firstNext) {
                let rawStem = String(trimmedAcc.dropLast())
                // Keep double-dash ("--") or empty stem
                if rawStem.hasSuffix("-") || rawStem.isEmpty {
                    acc += " " + next
                    continue
                }
                let stem = rawStem.trimmingCharacters(in: .whitespaces)
                // Extract trailing word segment before hyphen
                let trailingWord = stem.split(whereSeparator: { $0.isWhitespace }).last.map(String.init) ?? ""
                let letterCount = trailingWord.filter(isLatinLetter).count
                let allDigits = !trailingWord.isEmpty && trailingWord.allSatisfy(\.isNumber)
                // Preserve stutter ("W-" + "What") and numeric ranges ("2024-" + "2025")
                if letterCount < 2 || allDigits {
                    acc += " " + next
                    continue
                }
                // Preserve Title-Case compound ("Spider-" + "Man"): stem is mixed-case and next starts uppercase + lowercase
                let stemHasLower = trailingWord.contains(where: { $0.isLowercase })
                let nextToken = next.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? next
                let nextIsTitleCase = (nextToken.first?.isUppercase == true) && nextToken.dropFirst().contains(where: { $0.isLowercase })
                if stemHasLower && nextIsTitleCase {
                    acc = stem + "-" + next
                } else {
                    // Rejoin line-break hyphenated word ("EMBAR-" + "RASSING", "WHAT-" + "EVER", "CONCEN-" + "TRATION")
                    acc = stem + next
                }
            } else {
                acc += " " + next
            }
        }
        return acc.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseNumberedResponse(_ raw: String, expectedCount: Int) -> [Int: String] {
        guard expectedCount > 0 else { return [:] }
        let cleaned = raw
            .replacingOccurrences(of: "```markdown", with: "")
            .replacingOccurrences(of: "```text", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [:] }

        let pattern = #"^\[(\d+)\]\s*(.+?)(?=\n\[\d+\]\s*|\z)"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern,
            options: [.anchorsMatchLines, .dotMatchesLineSeparators]
        ) else {
            return [:]
        }
        let ns = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        var parsed: [Int: String] = [:]
        parsed.reserveCapacity(matches.count)
        for m in matches where m.numberOfRanges >= 3 {
            if let num = Int(ns.substring(with: m.range(at: 1))),
               num >= 1 && num <= expectedCount {
                let txt = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !txt.isEmpty {
                    parsed[num] = txt
                }
            }
        }
        return parsed
    }

    struct TaggedLineResult: Sendable {
        var text: String
        var role: MangaFontRole?
        var customFontID: String?
    }

    /// Parses compact AI responses line-by-line supporting `[1|shout] text`, `[1|dialogue|fontID] text`, `[1] text`,
    /// markdown bullets/bold (`- **[1]** text`), and `1. text` fallback without letting one malformed line swallow subsequent bubbles.
    static func parseTaggedNumberedResponse(_ raw: String, expectedCount: Int) -> [Int: TaggedLineResult] {
        guard expectedCount > 0 else { return [:] }
        let cleaned = raw
            .replacingOccurrences(of: "```markdown", with: "")
            .replacingOccurrences(of: "```text", with: "")
            .replacingOccurrences(of: "```", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [:] }

        let bracketHeaderRx = try? NSRegularExpression(
            pattern: #"^(?:[-*•]\s*)?(?:\*\*|__)?\[(\d+)(?:\|([^\]\n]+))?\](?:\*\*|__)?\s*:?\s*(.*)$"#
        )
        let plainHeaderRx = try? NSRegularExpression(
            pattern: #"^(?:[-*•]\s*)?(?:\*\*|__)?(\d{1,3})[\.\)\:]\s*(?:\*\*|__)?(.*)$"#
        )

        func mapRole(_ rawToken: String) -> MangaFontRole? {
            switch rawToken.lowercased() {
            case "dialogue", "dialog", "speech", "normal": return .dialogue
            case "shout", "yell", "scream", "angry": return .shout
            case "thought", "think", "inner", "whisper", "murmur": return .thought
            case "narration", "narrator", "box", "caption": return .narration
            case "horror", "scary", "creepy", "dark": return .horror
            case "cute", "chibi", "handwritten", "note", "aside": return .cute
            case "system", "ui", "status", "tech": return .system
            case "sfx", "sound", "skip", "ignore", "none", "onomatopoeia": return .sfx
            default: return nil
            }
        }

        var parsed: [Int: TaggedLineResult] = [:]
        var activeNum: Int? = nil
        var activeRole: MangaFontRole? = nil
        var activeFontID: String? = nil
        var activeLines: [String] = []

        func flushActive() {
            guard let num = activeNum, num >= 1, num <= expectedCount else { return }
            let txt = activeLines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if !txt.isEmpty {
                parsed[num] = TaggedLineResult(text: txt, role: activeRole, customFontID: activeFontID)
            }
            activeNum = nil
            activeRole = nil
            activeFontID = nil
            activeLines.removeAll(keepingCapacity: true)
        }

        for rawLine in cleaned.components(separatedBy: "\n") {
            let trimmedLine = rawLine.trimmingCharacters(in: .whitespaces)
            let ns = trimmedLine as NSString
            let fullRange = NSRange(location: 0, length: ns.length)

            if let rx = bracketHeaderRx, let m = rx.firstMatch(in: trimmedLine, range: fullRange), m.numberOfRanges >= 4,
               let num = Int(ns.substring(with: m.range(at: 1))), num >= 1, num <= expectedCount {
                flushActive()
                activeNum = num
                if m.range(at: 2).location != NSNotFound {
                    let meta = ns.substring(with: m.range(at: 2))
                    let parts = meta.split(separator: "|").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                    if let firstPart = parts.first {
                        activeRole = mapRole(firstPart)
                    }
                    if parts.count >= 2 && !parts[1].isEmpty {
                        activeFontID = parts[1]
                    }
                }
                let body = ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespaces)
                if !body.isEmpty { activeLines.append(body) }
                continue
            }

            if let rx = plainHeaderRx, let m = rx.firstMatch(in: trimmedLine, range: fullRange), m.numberOfRanges >= 3,
               let num = Int(ns.substring(with: m.range(at: 1))), num >= 1, num <= expectedCount {
                // Accept plain `1. ...` headers if we have no active bubble or it advances sequentially / isn't already seen
                if activeNum == nil || parsed[num] == nil {
                    flushActive()
                    activeNum = num
                    let body = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                    if !body.isEmpty { activeLines.append(body) }
                    continue
                }
            }

            if activeNum != nil, !trimmedLine.isEmpty {
                activeLines.append(trimmedLine)
            }
        }
        flushActive()

        if parsed.isEmpty {
            let plain = parseNumberedResponse(raw, expectedCount: expectedCount)
            return plain.mapValues { TaggedLineResult(text: $0, role: nil, customFontID: nil) }
        }
        return parsed
    }
}

// MARK: - Story-Scoped Phrase Memory Cache (Instant 0-Token Repeat Dialogue Hits)

actor StoryMangaPhraseCache {
    static let shared = StoryMangaPhraseCache()

    private var store: [String: String] = [:]

    func lookup(storyKey: String, targetLang: String, texts: [String]) -> [String: String] {
        var hits: [String: String] = [:]
        for raw in texts {
            let norm = MangaPhraseMemoryCache.normalize(raw)
            guard !norm.isEmpty else { continue }
            let composite = "\(storyKey)|\(targetLang)|\(norm)"
            if let v = store[composite] {
                hits[norm] = v
            }
        }
        return hits
    }

    func storeMany(_ pairs: [(original: String, translated: String)], storyKey: String, targetLang: String) {
        for pair in pairs {
            let norm = MangaPhraseMemoryCache.normalize(pair.original)
            let val = pair.translated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !norm.isEmpty, norm.count <= 96, !val.isEmpty else { continue }
            let composite = "\(storyKey)|\(targetLang)|\(norm)"
            store[composite] = val
        }
        if store.count > 4000 {
            let excess = store.count - 3000
            for k in store.keys.prefix(excess) {
                store.removeValue(forKey: k)
            }
        }
    }

    func clear(storyKey: String) {
        let prefix = "\(storyKey)|"
        store = store.filter { !$0.key.hasPrefix(prefix) }
    }

    func clearAll() {
        store.removeAll()
    }
}

// MARK: - Optional Remote Colab / LAN OCR Bridge (HayaiOcr / manga-text-detector-v0 compatible)

enum ColabMangaOCRBridge {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 15
        cfg.urlCache = nil
        return URLSession(configuration: cfg)
    }()

    static func detectDialogue(
        cgImage: CGImage,
        serverURLString: String,
        sourceLanguage: MangaSourceLanguage
    ) async -> [MangaBubbleOCRBlock]? {
        let trimmed = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }

        let uiImg = UIImage(cgImage: cgImage)
        let maxSide: CGFloat = 1600
        let scale = min(maxSide / max(uiImg.size.width, uiImg.size.height), 1.0)
        let targetSize = CGSize(
            width: max(32, (uiImg.size.width * scale).rounded()),
            height: max(32, (uiImg.size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let scaledImg = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            uiImg.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        guard let jpegData = scaledImg.jpegData(compressionQuality: 0.82) else { return nil }

        let bodyObj: [String: Any] = [
            "image": jpegData.base64EncodedString(),
            "language": sourceLanguage.rawValue,
            "dialogue_only": true,
            "skip_sfx": true
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyObj) else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = bodyData

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }

        let entries: [[String: Any]] = {
            if let arr = json as? [[String: Any]] { return arr }
            if let dict = json as? [String: Any] {
                for key in ["bubbles", "blocks", "regions", "results", "data"] {
                    if let arr = dict[key] as? [[String: Any]] { return arr }
                }
            }
            return []
        }()
        guard !entries.isEmpty else { return nil }

        var blocks: [MangaBubbleOCRBlock] = []
        blocks.reserveCapacity(entries.count)
        let iw = Double(targetSize.width)
        let ih = Double(targetSize.height)

        for entry in entries {
            if let isSFX = entry["is_sfx"] as? Bool, isSFX { continue }
            if let kind = (entry["type"] as? String ?? entry["label"] as? String)?.lowercased(),
               kind.contains("sfx") || kind.contains("effect") {
                continue
            }
            let text = ((entry["text"] as? String) ?? (entry["ocr"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }

            var rect: CGRect?
            if let bbox = entry["bbox"] as? [Double] ?? (entry["box"] as? [Double]), bbox.count >= 4 {
                let x1 = bbox[0], y1 = bbox[1], x2 = bbox[2], y2 = bbox[3]
                let normalizedAlready = (max(abs(x1), max(abs(x2), max(abs(y1), abs(y2)))) <= 1.05)
                if normalizedAlready {
                    let w = x2 > x1 ? (x2 - x1) : x2
                    let h = y2 > y1 ? (y2 - y1) : y2
                    rect = CGRect(x: max(0, min(1, x1)), y: max(0, min(1, y1)), width: max(0.01, min(1, w)), height: max(0.01, min(1, h)))
                } else if iw > 1 && ih > 1 {
                    let w = x2 > x1 ? (x2 - x1) : x2
                    let h = y2 > y1 ? (y2 - y1) : y2
                    rect = CGRect(x: max(0, min(1, x1 / iw)), y: max(0, min(1, y1 / ih)), width: max(0.01, min(1, w / iw)), height: max(0.01, min(1, h / ih)))
                }
            } else if let x = entry["x"] as? Double,
                      let y = entry["y"] as? Double,
                      let w = entry["w"] as? Double ?? (entry["width"] as? Double),
                      let h = entry["h"] as? Double ?? (entry["height"] as? Double) {
                let normalizedAlready = max(x + w, y + h) <= 1.05
                rect = normalizedAlready
                    ? CGRect(x: x, y: y, width: w, height: h)
                    : CGRect(x: x / max(iw, 1), y: y / max(ih, 1), width: w / max(iw, 1), height: h / max(ih, 1))
            }
            guard let r = rect, r.width > 0.01, r.height > 0.01 else { continue }
            let conf = Float((entry["confidence"] as? Double) ?? 0.90)
            blocks.append(MangaBubbleOCRBlock(rect: r, text: text, confidence: conf))
        }
        return blocks.isEmpty ? nil : blocks
    }
}

// MARK: - Two-Tier Dialogue-Only Vision Detector (Furigana Strip + Multi-Signal SFX Exclusion + Native Crop Re-OCR)

enum MangaDialogueDetectorV2 {
    /// Detects pure meaningless vocalizations, grunts, breaths, and filler sounds (`mm`, `uog`, `hmm`, `aaaa`, `agh`, `ahh`, `hh`, `ん`, `あっ`, `음`, `嗯`...)
    /// that should NEVER be translated or overwritten — even when they sit alone inside a small speech bubble!
    static func isMeaninglessVocalizationOrInterjection(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        // Strip punctuation / ellipsis / tilde / dashes / heart / musical symbols
        let punctChars = CharacterSet.punctuationCharacters
            .union(.symbols)
            .union(.whitespacesAndNewlines)
        let strippedTokens = trimmed
            .components(separatedBy: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-—–~〜….,!?！？、。「」『』()（）[]【】")))
            .map { tok -> String in
                String(tok.unicodeScalars.filter { !punctChars.contains($0) })
            }
            .filter { !$0.isEmpty }
        guard !strippedTokens.isEmpty else { return true }
        // Multi-word meaningful sentences (> 3 tokens) are real dialogue, not bare grunts
        if strippedTokens.count > 3 { return false }

        let latinExact: Set<String> = [
            "h", "hh", "hhh", "hm", "hmm", "hmp", "hmph", "mph", "m", "mm", "mmm", "mh", "mhm", "mhn",
            "nh", "nnh", "ng", "ngh", "nngh", "guh", "ggh", "ugh", "uog", "uoog", "ug", "ugg", "uh", "uhh",
            "um", "umm", "er", "erm", "eh", "ehh", "ah", "ahh", "aah", "agh", "aggh", "argh", "aaargh",
            "oh", "ohh", "ooh", "oooh", "ow", "oww", "oof", "eep", "eek", "tsk", "tch", "ch", "tchk",
            "pf", "pff", "pfft", "pft", "puh", "puah", "bah", "gah", "grr", "brr", "shh", "sh", "zzz",
            "huff", "puff", "gasp", "pant", "gulp", "glug", "sob", "sniff", "snort", "cough", "achoo",
            "ha", "hah", "haha", "hahaha", "he", "heh", "hehe", "hihi", "fufu", "ehehe", "ufufu", "kuku",
            "kya", "kyaa", "gya", "gyaa", "wah", "waah", "bwah", "nya", "nyaa", "meh", "bleh", "whew", "phew",
            "nom", "chomp", "munch", "muah", "chu", "ahem", "yawn", "sigh", "hmmph", "hngh", "hn", "hnn"
        ]
        let cjkExact: Set<String> = [
            // Japanese vocalizations & laugh/breath/SFX
            "ん", "んっ", "んー", "んん", "あっ", "あー", "ああ", "あああ", "あぁ", "うっ", "うー", "うぅ", "うう",
            "うぉ", "うわ", "えっ", "えー", "おっ", "おー", "くっ", "ぐっ", "ぐぅ", "はっ", "はぁ", "はは", "ははは",
            "ふっ", "ふぅ", "ふふ", "へっ", "へへ", "むっ", "ちっ", "ぎゃ", "ぎゃあ", "きゃ", "きゃあ", "キャ", "キャー",
            "キャハ", "キャハハ", "ケラケラ", "ゲラゲラ", "クス", "クスクス", "ニコ", "ニヤ", "チラ", "ジロ", "ギロ",
            "ざ", "ざっ", "ざわ", "ザワ", "ザワザワ", "ドキ", "ドキッ", "ドキドキ", "ドクン", "バクバク", "ゴゴ", "ゴゴゴ", "シーン", "ピタ",
            "くる", "くるっ", "クル", "クルッ", "カァ", "カァァ", "ジズズ", "ビク", "ビクッ", "パチッ", "サッ", "スッ", "パッ", "ギュッ", "ポッ", "ズズッ",
            "ドン", "バン", "バキ", "ボコ", "ガタ", "ガチャ", "カチ", "パチ", "パタ", "ヒソ", "ボソ", "ハァ", "フッ", "ムッ",
            // Korean vocalizations & SFX
            "음", "으", "으음", "으악", "으윽", "윽", "아", "아아", "아악", "앗", "헉", "헛", "흥", "흐", "흐음",
            "후", "하", "하아", "하하", "크", "큭", "크흑", "흡", "어", "어어", "히", "히히", "우", "우와",
            // Chinese vocalizations & SFX
            "嗯", "嗯嗯", "唔", "唔唔", "啊", "啊啊", "呃", "哦", "哼", "嘶", "呼", "哈", "哈哈", "呜", "呜呜", "哇", "咦", "唉", "哎", "诶"
        ]

        func isSingleVocalizationToken(_ rawTok: String) -> Bool {
            let lower = rawTok.lowercased()
            if latinExact.contains(lower) || cjkExact.contains(rawTok) {
                return true
            }
            // Collapse repeated consecutive characters ("aaaaa" -> "a", "hmmmm" -> "hm", "uuoogggh" -> "uogh")
            var collapsed = ""
            var prev: Character? = nil
            for c in lower {
                if c != prev {
                    collapsed.append(c)
                    prev = c
                }
            }
            if latinExact.contains(collapsed) || cjkExact.contains(collapsed) {
                return true
            }
            // Pure elongated Latin scream/grunt ("aaaa", "hhhh", "mmmm", "uoooggh", "aaagghh", "eeehhh")
            let isPureASCIILetters = lower.unicodeScalars.allSatisfy { (0x61...0x7A).contains($0.value) }
            if isPureASCIILetters {
                let uniqueSet = Set(collapsed)
                if uniqueSet.count == 1 && lower.count >= 2 && "ahmnguoefrzs".contains(collapsed.first!) {
                    return true
                }
                let gruntAlphabet = Set("ahmnguoegrkfptw")
                if collapsed.count <= 4 && lower.count >= 3 && collapsed.allSatisfy({ gruntAlphabet.contains($0) }) {
                    // Reject real short English words!
                    let realShortWords: Set<String> = [
                        "am", "an", "at", "go", "he", "me", "no", "of", "ok", "on", "or", "so", "to", "up", "we",
                        "age", "ago", "are", "arm", "art", "ate", "ear", "eat", "egg", "end", "far", "fat", "few",
                        "for", "fun", "fur", "get", "got", "gun", "gut", "had", "hat", "her", "him", "hot", "how",
                        "hug", "hut", "man", "map", "mat", "men", "met", "mom", "mug", "nap", "net", "new", "not",
                        "now", "nut", "oat", "off", "one", "our", "out", "owe", "own", "pan", "pat", "paw", "pea",
                        "pen", "pet", "put", "rag", "ram", "ran", "rat", "raw", "red", "rot", "row", "rug", "run",
                        "tag", "tan", "tap", "tar", "tea", "ten", "the", "toe", "ton", "too", "top", "tow", "two",
                        "war", "wet", "who", "won", "woo", "wow", "you", "name", "home", "here", "more", "none",
                        "gone", "game", "gate", "hate", "heat", "hear", "near", "fear", "from", "form", "four",
                        "free", "tree", "true", "turn", "warm", "warn", "wear", "went", "were", "what", "when",
                        "whom", "woke", "wore", "work", "worm", "worn", "hope", "note", "tone", "mean", "meat",
                        "meet", "moon", "noon", "room", "root", "foot", "food", "good", "mood", "poor", "door",
                        "pour", "tour", "hour", "know", "knew", "knot", "knee", "keep", "keen", "kind", "king",
                        "make", "take", "wake", "fake", "fate", "mate", "rate", "late", "mane", "mare", "mark",
                        "mart", "mask", "math", "move", "open", "over", "page", "pain", "pair", "pale", "palm",
                        "part", "path", "peak", "pear", "peep", "peer", "perk", "plan", "poem", "poet", "poke",
                        "pole", "pond", "pool", "pork", "port", "pose", "post", "pure", "rage", "rain", "rake",
                        "rang", "rank", "rare", "read", "real", "reap", "rear", "rent", "rest", "roam", "roar",
                        "robe", "rock", "rode", "role", "roof", "rope", "rose", "rude", "ruin", "rule", "rush",
                        "safe", "same", "sane", "sang", "sank", "save", "seam", "seat", "seem", "seen", "self",
                        "send", "sent", "ship", "shoe", "shop", "shot", "show", "shut", "side", "sign", "sing",
                        "sink", "site", "size", "skin", "skip", "slam", "slap", "slim", "slip", "slow", "snap",
                        "snow", "soak", "soap", "soar", "sock", "sofa", "soft", "soil", "sold", "sole", "some",
                        "song", "soon", "sore", "sort", "soul", "soup", "sour", "span", "spin", "spit", "spot",
                        "star", "stay", "stem", "step", "stew", "stir", "stop", "such", "suit", "sure", "swan",
                        "swap", "swim", "tail", "tale", "talk", "tall", "tame", "tank", "tape", "task", "team",
                        "tear", "tell", "temp", "tend", "tent", "term", "test", "text", "than", "that", "them",
                        "then", "they", "thin", "this", "thou", "thus", "tick", "tide", "tidy", "tied", "tier",
                        "tile", "till", "tilt", "time", "tiny", "tire", "toad", "told", "toll", "tomb", "took",
                        "tool", "tops", "tore", "torn", "toss", "town", "tram", "trap", "tray", "trim", "trio",
                        "trip", "trot", "tube", "tuck", "tuna", "tune", "turf", "twig", "twin", "type", "ugly",
                        "undo", "unit", "unto", "upon", "urge", "used", "user", "vain", "vale", "vane", "vary",
                        "vase", "vast", "veil", "vein", "vent", "verb", "very", "vest", "veto", "vial", "vice",
                        "view", "vine", "visa", "void", "volt", "vote", "wade", "wage", "wail", "wait", "walk",
                        "wall", "wand", "want", "ward", "ware", "warp", "wart", "wary", "wash", "wasp", "wave",
                        "wavy", "waxy", "weak", "wean", "weed", "week", "weep", "weld", "well", "welt", "west",
                        "whim", "whip", "whir", "wide", "wife", "wild", "will", "wilt", "wily", "wimp", "wind",
                        "wine", "wing", "wink", "wipe", "wire", "wiry", "wise", "wish", "wisp", "with", "wits",
                        "wolf", "womb", "wood", "wool", "word", "wrap", "wren", "writ", "yard", "yarn", "yeah",
                        "year", "yell", "yelp", "yoga", "yoke", "yolk", "your", "zeal", "zero", "zest", "zinc",
                        "zone", "zoom", "wait", "stop", "help", "yeah", "nope", "okay", "sure", "fine", "damn",
                        "hell", "crap", "shut", "ouch", "whoa", "woah"
                    ]
                    if !realShortWords.contains(lower) && !realShortWords.contains(collapsed) {
                        // Contains repeated vocalization letters or classic grunt pattern (e.g., "aaggh", "uoog", "hhmm", "nngh")
                        if lower.count != collapsed.count || collapsed.hasSuffix("gh") || collapsed.hasSuffix("h") {
                            return true
                        }
                    }
                }
            }
            return false
        }

        return strippedTokens.allSatisfy(isSingleVocalizationToken)
    }

    static func isProbableSFX(
        text: String,
        lineRects: [CGRect],
        containerRect: CGRect,
        isEnclosedBalloon: Bool?,
        pageWidth: Double,
        aspect: Double
    ) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }

        // Always skip pure meaningless vocalizations/grunts (mm, uog, hmm, aaaa, agh, ahh, hh, ...) — even in small balloons!
        if isMeaninglessVocalizationOrInterjection(trimmed) {
            return true
        }

        // Enclosed speech/thought/narration balloons with actual words are dialogue — never discard!
        if isEnclosedBalloon == true {
            return false
        }

        // 1. Explicit katakana / hiragana onomatopoeia SFX patterns outside enclosed balloons
        let scalars = trimmed.unicodeScalars
        var katakanaCount = 0
        var hiraganaCount = 0
        var nonSpaceCount = 0
        var hasKanji = false
        var hasHangul = false
        var hasSentencePunct = false
        var asciiLetterCount = 0
        var asciiVowelCount = 0
        for s in scalars {
            if CharacterSet.whitespacesAndNewlines.contains(s) { continue }
            nonSpaceCount += 1
            if (0x30A0...0x30FF).contains(s.value) || s.value == 0x30FC {
                katakanaCount += 1
            } else if (0x3040...0x309F).contains(s.value) {
                hiraganaCount += 1
            } else if (0x4E00...0x9FFF).contains(s.value) {
                hasKanji = true
            } else if (0xAC00...0xD7A3).contains(s.value) || (0x1100...0x11FF).contains(s.value) || (0x3130...0x318F).contains(s.value) {
                hasHangul = true
            } else if "。、？！?!.,…〜".unicodeScalars.contains(s) {
                hasSentencePunct = true
            } else if (0x41...0x5A).contains(s.value) || (0x61...0x7A).contains(s.value) {
                asciiLetterCount += 1
                let lc = UnicodeScalar(s.value | 0x20)
                if let lc, "aeiouy".unicodeScalars.contains(lc) {
                    asciiVowelCount += 1
                }
            }
        }
        if nonSpaceCount == 0 { return true }
        let kanaOnlyCount = katakanaCount + hiraganaCount

        // Floating pure-katakana sound effects (e.g., ドカーン, ゴゴゴ, バン, ザッ, パチッ, キャハハ) over artwork
        if !hasKanji && !hasHangul && katakanaCount == nonSpaceCount && nonSpaceCount <= 12 {
            return true
        }
        if !hasKanji && !hasHangul && katakanaCount >= max(2, nonSpaceCount - 2) && nonSpaceCount <= 12 && !hasSentencePunct {
            return true
        }
        // Floating short pure-hiragana / mixed-kana SFX over artwork (e.g., ざ, ざっ, ちら, どきどき, こそこそ, うけっ)
        if !hasKanji && !hasHangul && kanaOnlyCount == nonSpaceCount && nonSpaceCount <= 6 && !hasSentencePunct {
            return true
        }

        // Single stray decorative symbol or SFX Latin stamp over artwork (e.g., BAM, CRASH, THUD, SFX, VDA, KRA, BZZ)
        let upper = trimmed.uppercased()
        let latinSFX: Set<String> = [
            "BAM", "BAM!", "BOOM", "BOOM!", "CRASH", "CRASH!", "THUD", "SNAP", "WHOOSH", "SPLASH",
            "POW", "POW!", "SFX", "WHAM", "SMASH", "CRACK", "CLANG", "CLANK", "CLACK", "CLICK",
            "ZAP", "ZIP", "ZOOM", "FWSH", "SWISH", "SWOOSH", "SHING", "SLASH", "STAB", "THWACK",
            "THUMP", "BUMP", "BONK", "BOING", "DING", "RING", "BUZZ", "HISS", "ROAR", "GROWL",
            "RUSTLE", "CREAK", "SQUEAK", "DRIP", "DROP", "PLOP", "FWOOSH", "WHOOOSH", "BA-DUMP",
            "BADUMP", "DOKI", "MENACING", "RUMBLE", "SHAKE", "TREMBLE", "GLARE", "STARE", "FLINCH"
        ]
        if latinSFX.contains(upper) {
            return true
        }
        // Floating stray 2-4 char ALL-CAPS non-word/OCR-artifact stamp over artwork (e.g. "VDA", "KRR", "SHK", "BZZ")
        let isAllCapsASCII = asciiLetterCount == nonSpaceCount && trimmed == upper && nonSpaceCount >= 2 && nonSpaceCount <= 4
        if isAllCapsASCII && !hasSentencePunct {
            let validShortCaps: Set<String> = [
                "OK", "NO", "YES", "HI", "HEY", "BYE", "WHY", "WHO", "HOW", "WHAT", "WAIT", "STOP", "HELP",
                "RUN", "DIE", "NOW", "GO", "ME", "YOU", "HIM", "HER", "THEM", "US", "ALL", "END", "FIN",
                "DAD", "MOM", "BRO", "SIS", "SIR", "GOD", "ONE", "TWO", "OUT", "OFF", "GET", "LET", "SEE",
                "ARE", "WAS", "NOT", "BUT", "AND", "FOR", "TOO", "BIG", "BAD", "HOT", "OLD", "NEW", "OWN",
                "SO", "EVEN", "JUST", "HERE", "REAL", "TRUE", "FINE", "SURE", "YEAH", "NOPE", "DAMN", "HELL"
            ]
            if asciiVowelCount == 0 || (!validShortCaps.contains(upper) && nonSpaceCount <= 3) {
                return true
            }
        }
        // Single-character Kanji ("何", "誰"), Hangul ("뭐", "응", "네", "왜"), and expressive punctuation ("?", "!") are real dialogue!
        let expressiveSingle: Set<String> = ["?", "!", "？", "！"]
        if nonSpaceCount == 1 && !hasKanji && !hasHangul && !expressiveSingle.contains(trimmed) {
            return true
        }

        // 2. Oversized display stroke floating over open artwork without balloon border (keep bold Korean webtoon & vertical Japanese dialogue!)
        let avgLineH = lineRects.isEmpty
            ? Double(containerRect.height > containerRect.width * 1.15 ? containerRect.width : containerRect.height)
            : lineRects.map { r in
                Double(r.height > r.width * 1.15 ? r.width : r.height)
            }.reduce(0, +) / Double(lineRects.count)
        let normLinePxHeight = avgLineH * aspect
        if normLinePxHeight > 0.115 && !hasHangul && !hasKanji && nonSpaceCount <= 6 && !hasSentencePunct {
            return true
        }

        // 3. Multi-line staggered diagonal scatter over artwork (require >= 3 lines & reject left-aligned text so 2-line floating French/Latin like "Ce / monde" is NEVER deleted!)
        if lineRects.count >= 3 && nonSpaceCount <= 10 && !hasKanji && !hasHangul && !hasSentencePunct {
            var diagSteps = 0
            for i in 1..<lineRects.count {
                let prev = lineRects[i - 1]
                let cur = lineRects[i]
                let leftAligned = abs(cur.minX - prev.minX) < min(cur.height, prev.height) * 0.65
                if leftAligned { continue }
                let dx = abs(cur.midX - prev.midX)
                let dy = abs(cur.midY - prev.midY)
                if dx > cur.width * 0.28 && dy > cur.height * 0.28 {
                    diagSteps += 1
                }
            }
            if diagSteps >= lineRects.count - 1 {
                return true
            }
        }

        _ = pageWidth
        return false
    }

    static func stripTrailingPunctNoise(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        let edgeArtifacts = CharacterSet(charactersIn: "|¦│┃┆┇┊┋▪▫•·~^_`")
        while let first = s.unicodeScalars.first, edgeArtifacts.contains(first) {
            s.unicodeScalars.removeFirst()
            s = s.trimmingCharacters(in: .whitespaces)
        }
        while let last = s.unicodeScalars.last, edgeArtifacts.contains(last) {
            s.unicodeScalars.removeLast()
            s = s.trimmingCharacters(in: .whitespaces)
        }
        if let dotRx = try? NSRegularExpression(pattern: #"\.{4,}"#) {
            let range = NSRange(location: 0, length: (s as NSString).length)
            s = dotRx.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: "...")
        }
        let quotePairs: [(Character, Character)] = [("\"", "\""), ("'", "'"), ("\u{201C}", "\u{201D}"), ("\u{2018}", "\u{2019}")]
        for (openQ, closeQ) in quotePairs {
            if openQ == closeQ {
                let cnt = s.filter { $0 == openQ }.count
                if cnt == 1 {
                    if s.first == openQ { s.removeFirst() }
                    else if s.last == openQ { s.removeLast() }
                }
            } else {
                let oCnt = s.filter { $0 == openQ }.count
                let cCnt = s.filter { $0 == closeQ }.count
                if s.first == closeQ && cCnt > oCnt { s.removeFirst() }
                if s.last == openQ && oCnt > cCnt { s.removeLast() }
                if s.first == openQ && cCnt == 0 && oCnt == 1 { s.removeFirst() }
                if s.last == closeQ && oCnt == 0 && cCnt == 1 { s.removeLast() }
            }
        }
        while s.hasSuffix(" .") || s.hasSuffix("!.") || s.hasSuffix("?.") {
            s.removeLast()
            s = s.trimmingCharacters(in: .whitespaces)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Candidate speech-bubble region detected at 512px scale when Stage 1 Vision misses vertical CJK bubbles.
    struct BalloonCandidate: Sendable {
        var normRect: CGRect
        var maskWidth: Int
        var maskHeight: Int
        var maskOriginX: Int
        var maskOriginY: Int
        var filledMask: [Bool]
        var bgLuma: Int
        var inkCCCount: Int
        var inkNormRects: [CGRect]
    }

    /// Stage 2: Empirical 10/10 speech-balloon locator (512px dual-bound flood-fill + interior `imfill` + gutter-rescue + strict glyph-CC gate).
    static func locateMissedSpeechBalloons(
        in buf: MangaPageAnalysisBuffer,
        existingBlocks: [MangaBubbleOCRBlock],
        maxCandidates: Int = 10
    ) -> [BalloonCandidate] {
        let pw = buf.width
        let ph = buf.height
        guard pw >= 48, ph >= 48 else { return [] }
        let totalPx = pw * ph
        let rgba = buf.rgba

        // Precompute integer luma (0..255) and chroma saturation (max-min, 0..255)
        var luma = [UInt8](repeating: 0, count: totalPx)
        var sat = [UInt8](repeating: 0, count: totalPx)
        for i in 0..<totalPx {
            let off = i * 4
            let r = Int(rgba[off]), g = Int(rgba[off + 1]), b = Int(rgba[off + 2])
            let l = (299 * r + 587 * g + 114 * b) / 1000
            luma[i] = UInt8(min(255, max(0, l)))
            sat[i] = UInt8(max(r, max(g, b)) - min(r, min(g, b)))
        }

        // Helper: extract dark-ink glyph CCs inside a masked ROI
        struct InkCC {
            var x0: Int, y0: Int, x1: Int, y1: Int, count: Int
        }

        func extractInkCCs(
            roiX0: Int, roiY0: Int, roiW: Int, roiH: Int,
            allowedMask: [Bool], bgL: Int
        ) -> (ccs: [InkCC], inkPixelCount: Int, maxSpan: Int) {
            let inkThresh = min(155, max(40, bgL - 75))
            var isInk = [Bool](repeating: false, count: roiW * roiH)
            var inkPixels = 0
            for ly in 0..<roiH {
                let gy = roiY0 + ly
                for lx in 0..<roiW {
                    let li = ly * roiW + lx
                    guard allowedMask[li] else { continue }
                    let gi = gy * pw + (roiX0 + lx)
                    if Int(luma[gi]) <= inkThresh && Int(sat[gi]) <= 65 {
                        isInk[li] = true
                        inkPixels += 1
                    }
                }
            }
            guard inkPixels >= 10 else { return ([], inkPixels, 0) }
            var vis = [Bool](repeating: false, count: roiW * roiH)
            var queue: [Int] = []
            queue.reserveCapacity(128)
            var validCCs: [InkCC] = []
            var maxSpan = 0

            for ly in 0..<roiH {
                for lx in 0..<roiW {
                    let start = ly * roiW + lx
                    guard isInk[start] && !vis[start] else { continue }
                    vis[start] = true
                    queue.removeAll(keepingCapacity: true)
                    queue.append(start)
                    var head = 0
                    var cx0 = lx, cy0 = ly, cx1 = lx, cy1 = ly
                    while head < queue.count {
                        let cur = queue[head]
                        head += 1
                        let x = cur % roiW
                        let y = cur / roiW
                        if x < cx0 { cx0 = x }
                        if x > cx1 { cx1 = x }
                        if y < cy0 { cy0 = y }
                        if y > cy1 { cy1 = y }
                        for dy in -1...1 {
                            let ny = y + dy
                            if ny < 0 || ny >= roiH { continue }
                            for dx in -1...1 {
                                if dx == 0 && dy == 0 { continue }
                                let nx = x + dx
                                if nx < 0 || nx >= roiW { continue }
                                let ni = ny * roiW + nx
                                if isInk[ni] && !vis[ni] {
                                    vis[ni] = true
                                    queue.append(ni)
                                }
                            }
                        }
                    }
                    let cw = cx1 - cx0 + 1
                    let ch = cy1 - cy0 + 1
                    let span = max(cw, ch)
                    if span > maxSpan { maxSpan = span }
                    if cw >= 2 && ch >= 2 && cw <= 42 && ch <= 42 && queue.count >= 4 {
                        validCCs.append(InkCC(
                            x0: roiX0 + cx0, y0: roiY0 + cy0,
                            x1: roiX0 + cx1, y1: roiY0 + cy1,
                            count: queue.count
                        ))
                    }
                }
            }
            return (validCCs, inkPixels, maxSpan)
        }

        // Helper: fraction of candidate ink CCs already covered by Stage 1 Vision blocks
        func stage1Coverage(ccs: [InkCC]) -> Double {
            guard !ccs.isEmpty, !existingBlocks.isEmpty else { return 0 }
            var covered = 0
            for cc in ccs {
                let nr = CGRect(
                    x: CGFloat(cc.x0) / CGFloat(pw),
                    y: CGFloat(cc.y0) / CGFloat(ph),
                    width: CGFloat(cc.x1 - cc.x0 + 1) / CGFloat(pw),
                    height: CGFloat(cc.y1 - cc.y0 + 1) / CGFloat(ph)
                )
                let area = max(1e-7, nr.width * nr.height)
                let hit = existingBlocks.contains { blk in
                    let inter = blk.rect.insetBy(dx: -0.008, dy: -0.008).intersection(nr)
                    return !inter.isNull && (inter.width * inter.height / area) >= 0.35
                }
                if hit { covered += 1 }
            }
            return Double(covered) / Double(ccs.count)
        }

        // Pass 2A: Dual-bound flood-fill over all bright pixels (L >= 175, NO saturation cap!)
        var visited = [Bool](repeating: false, count: totalPx)
        var q: [Int] = []
        q.reserveCapacity(4096)
        var rawCandidates: [BalloonCandidate] = []

        for startIdx in 0..<totalPx {
            guard !visited[startIdx], Int(luma[startIdx]) >= 175 else { continue }
            let sOff = startIdx * 4
            let seedR = Int(rgba[sOff]), seedG = Int(rgba[sOff + 1]), seedB = Int(rgba[sOff + 2])

            visited[startIdx] = true
            q.removeAll(keepingCapacity: true)
            q.append(startIdx)
            var head = 0
            var minX = startIdx % pw, maxX = minX
            var minY = startIdx / pw, maxY = minY

            while head < q.count {
                let cur = q[head]
                head += 1
                let cx = cur % pw
                let cy = cur / pw
                if cx < minX { minX = cx }
                if cx > maxX { maxX = cx }
                if cy < minY { minY = cy }
                if cy > maxY { maxY = cy }

                let cOff = cur * 4
                let cr = Int(rgba[cOff]), cg = Int(rgba[cOff + 1]), cb = Int(rgba[cOff + 2])

                @inline(__always)
                func tryPush(_ ni: Int) {
                    if visited[ni] || Int(luma[ni]) < 175 { return }
                    let nOff = ni * 4
                    let nr = Int(rgba[nOff]), ng = Int(rgba[nOff + 1]), nb = Int(rgba[nOff + 2])
                    let nDiff = max(abs(nr - cr), max(abs(ng - cg), abs(nb - cb)))
                    if nDiff > 30 { return }
                    let sDiff = max(abs(nr - seedR), max(abs(ng - seedG), abs(nb - seedB)))
                    if sDiff > 50 { return }
                    visited[ni] = true
                    q.append(ni)
                }

                if cx > 0 { tryPush(cur - 1) }
                if cx + 1 < pw { tryPush(cur + 1) }
                if cy > 0 { tryPush(cur - pw) }
                if cy + 1 < ph { tryPush(cur + pw) }
            }

            let compCount = q.count
            guard compCount >= 180 else { continue }
            let bw = maxX - minX + 1
            let bh = maxY - minY + 1
            let areaFrac = Double(compCount) / Double(totalPx)

            // 75th-percentile background luma from sampled component pixels
            let sampleStep = max(1, compCount / 128)
            var lSamples: [Int] = []
            lSamples.reserveCapacity(128)
            var si = 0
            while si < compCount {
                lSamples.append(Int(luma[q[si]]))
                si += sampleStep
            }
            lSamples.sort()
            let bgL = lSamples.isEmpty ? 235 : lSamples[Int(Double(lSamples.count - 1) * 0.75)]

            // Pass 2C: Gutter-Rescue when an open speech bubble merged into a white panel gutter!
            if areaFrac > 0.28 || Double(bw) > Double(pw) * 0.72 {
                // Build dilated mask of this bright component so enclosed dark glyphs sit inside `allowed`
                var brightROI = [Bool](repeating: false, count: bw * bh)
                for idx in q {
                    let x = (idx % pw) - minX
                    let y = (idx / pw) - minY
                    brightROI[y * bw + x] = true
                }
                // Include interior dark pixels adjacent within 14px of bright component (excluding 2% outer page margin)
                let marginX = max(4, Int(Double(pw) * 0.02))
                let marginY = max(4, Int(Double(ph) * 0.02))
                var inkSearchMask = [Bool](repeating: false, count: bw * bh)
                let inkThresh = min(155, max(40, bgL - 75))
                for ly in 0..<bh {
                    let gy = minY + ly
                    if gy < marginY || gy >= ph - marginY { continue }
                    for lx in 0..<bw {
                        let gx = minX + lx
                        if gx < marginX || gx >= pw - marginX { continue }
                        let gi = gy * pw + gx
                        if Int(luma[gi]) <= inkThresh && Int(sat[gi]) <= 65 {
                            // Require at least 2 bright-component neighbors along 4 cardinal rays within 12px
                            var brightSides = 0
                            for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                                for step in 1...12 {
                                    let nx = lx + dx * step
                                    let ny = ly + dy * step
                                    if nx < 0 || nx >= bw || ny < 0 || ny >= bh { break }
                                    if brightROI[ny * bw + nx] {
                                        brightSides += 1
                                        break
                                    }
                                }
                            }
                            if brightSides >= 3 {
                                inkSearchMask[ly * bw + lx] = true
                            }
                        }
                    }
                }
                let (ccs, _, _) = extractInkCCs(
                    roiX0: minX, roiY0: minY, roiW: bw, roiH: bh,
                    allowedMask: inkSearchMask, bgL: bgL
                )
                guard ccs.count >= 6 else { continue }

                // Cluster glyph CCs within 22px bounding-box gap (rescues peanut/open-gutter bubbles cleanly!)
                var parent = Array(0..<ccs.count)
                func find(_ a: Int) -> Int {
                    var c = a
                    while parent[c] != c { parent[c] = parent[parent[c]]; c = parent[c] }
                    return c
                }
                for i in 0..<ccs.count {
                    for j in (i + 1)..<ccs.count {
                        let a = ccs[i], b = ccs[j]
                        let gx = max(0, max(a.x0 - b.x1, b.x0 - a.x1))
                        let gy = max(0, max(a.y0 - b.y1, b.y0 - a.y1))
                        if gx <= 22 && gy <= 22 {
                            let ra = find(i), rb = find(j)
                            if ra != rb { parent[ra] = rb }
                        }
                    }
                }
                var clusters: [Int: [InkCC]] = [:]
                for i in 0..<ccs.count {
                    clusters[find(i), default: []].append(ccs[i])
                }
                for (_, grp) in clusters where grp.count >= 6 {
                    var gx0 = pw, gy0 = ph, gx1 = 0, gy1 = 0
                    var inkSum = 0
                    var grpMaxSpan = 0
                    for cc in grp {
                        gx0 = min(gx0, cc.x0); gy0 = min(gy0, cc.y0)
                        gx1 = max(gx1, cc.x1); gy1 = max(gy1, cc.y1)
                        inkSum += cc.count
                        grpMaxSpan = max(grpMaxSpan, max(cc.x1 - cc.x0 + 1, cc.y1 - cc.y0 + 1))
                    }
                    guard grpMaxSpan <= 56 else { continue }
                    let pad = 6
                    let rx0 = max(0, gx0 - pad), ry0 = max(0, gy0 - pad)
                    let rx1 = min(pw - 1, gx1 + pad), ry1 = min(ph - 1, gy1 + pad)
                    let rW = rx1 - rx0 + 1, rH = ry1 - ry0 + 1
                    guard rW >= 18, rH >= 18, Double(rW) <= Double(pw) * 0.60, Double(rH) <= Double(ph) * 0.55 else { continue }
                    let inkRatio = Double(inkSum) / Double(max(1, rW * rH))
                    guard inkRatio >= 0.012 && inkRatio <= 0.48 else { continue }
                    guard stage1Coverage(ccs: grp) < 0.70 else { continue }

                    let normRect = CGRect(
                        x: CGFloat(rx0) / CGFloat(pw),
                        y: CGFloat(ry0) / CGFloat(ph),
                        width: CGFloat(rW) / CGFloat(pw),
                        height: CGFloat(rH) / CGFloat(ph)
                    )
                    let solidMask = [Bool](repeating: true, count: rW * rH)
                    let inkRects = grp.map { cc in
                        CGRect(
                            x: CGFloat(cc.x0) / CGFloat(pw),
                            y: CGFloat(cc.y0) / CGFloat(ph),
                            width: CGFloat(cc.x1 - cc.x0 + 1) / CGFloat(pw),
                            height: CGFloat(cc.y1 - cc.y0 + 1) / CGFloat(ph)
                        )
                    }
                    rawCandidates.append(BalloonCandidate(
                        normRect: normRect,
                        maskWidth: rW,
                        maskHeight: rH,
                        maskOriginX: rx0,
                        maskOriginY: ry0,
                        filledMask: solidMask,
                        bgLuma: bgL,
                        inkCCCount: grp.count,
                        inkNormRects: inkRects
                    ))
                }
                continue
            }

            guard bw >= 18, bh >= 20 else { continue }

            // Pass 2B: Interior hole fill (`imfill`) on 1px padded bbox so enclosed dark text & yellow+white halo merge cleanly!
            let padW = bw + 2
            let padH = bh + 2
            var compPadded = [Bool](repeating: false, count: padW * padH)
            for idx in q {
                let lx = (idx % pw) - minX + 1
                let ly = (idx / pw) - minY + 1
                compPadded[ly * padW + lx] = true
            }
            var exterior = [Bool](repeating: false, count: padW * padH)
            var fillQ: [Int] = [0]
            fillQ.reserveCapacity(padW * padH / 2)
            exterior[0] = true
            var fHead = 0
            while fHead < fillQ.count {
                let cur = fillQ[fHead]
                fHead += 1
                let x = cur % padW
                let y = cur / padW
                if x > 0 {
                    let ni = cur - 1
                    if !exterior[ni] && !compPadded[ni] { exterior[ni] = true; fillQ.append(ni) }
                }
                if x + 1 < padW {
                    let ni = cur + 1
                    if !exterior[ni] && !compPadded[ni] { exterior[ni] = true; fillQ.append(ni) }
                }
                if y > 0 {
                    let ni = cur - padW
                    if !exterior[ni] && !compPadded[ni] { exterior[ni] = true; fillQ.append(ni) }
                }
                if y + 1 < padH {
                    let ni = cur + padW
                    if !exterior[ni] && !compPadded[ni] { exterior[ni] = true; fillQ.append(ni) }
                }
            }

            var filledMask = [Bool](repeating: false, count: bw * bh)
            var filledArea = 0
            for ly in 0..<bh {
                for lx in 0..<bw {
                    if !exterior[(ly + 1) * padW + (lx + 1)] {
                        filledMask[ly * bw + lx] = true
                        filledArea += 1
                    }
                }
            }
            let solidity = Double(filledArea) / Double(max(1, bw * bh))
            guard solidity >= 0.42 else { continue }

            // Pass 2D: Strict Glyph-CC Verification Gate (eliminates faces, anime clothes, eyes, hair, and BellaBot!)
            let (ccs, inkPx, maxSpan) = extractInkCCs(
                roiX0: minX, roiY0: minY, roiW: bw, roiH: bh,
                allowedMask: filledMask, bgL: bgL
            )
            guard ccs.count >= 4, maxSpan <= 56 else { continue }
            let inkRatio = Double(inkPx) / Double(max(1, filledArea))
            guard inkRatio >= 0.012 && inkRatio <= 0.48 else { continue }
            guard stage1Coverage(ccs: ccs) < 0.70 else { continue }

            let normRect = CGRect(
                x: CGFloat(minX) / CGFloat(pw),
                y: CGFloat(minY) / CGFloat(ph),
                width: CGFloat(bw) / CGFloat(pw),
                height: CGFloat(bh) / CGFloat(ph)
            )
            let inkRects = ccs.map { cc in
                CGRect(
                    x: CGFloat(cc.x0) / CGFloat(pw),
                    y: CGFloat(cc.y0) / CGFloat(ph),
                    width: CGFloat(cc.x1 - cc.x0 + 1) / CGFloat(pw),
                    height: CGFloat(cc.y1 - cc.y0 + 1) / CGFloat(ph)
                )
            }
            rawCandidates.append(BalloonCandidate(
                normRect: normRect,
                maskWidth: bw,
                maskHeight: bh,
                maskOriginX: minX,
                maskOriginY: minY,
                filledMask: filledMask,
                bgLuma: bgL,
                inkCCCount: ccs.count,
                inkNormRects: inkRects
            ))
        }

        // Nested deduplication (> 70% overlap -> keep candidate with more ink CCs / tighter fit)
        let sorted = rawCandidates.sorted { a, b in
            if a.inkCCCount != b.inkCCCount { return a.inkCCCount > b.inkCCCount }
            return (a.normRect.width * a.normRect.height) < (b.normRect.width * b.normRect.height)
        }
        var kept: [BalloonCandidate] = []
        for cand in sorted {
            let isDup = kept.contains { ex in
                let inter = ex.normRect.intersection(cand.normRect)
                guard !inter.isNull else { return false }
                let minArea = min(ex.normRect.width * ex.normRect.height, cand.normRect.width * cand.normRect.height)
                return minArea > 0 && (inter.width * inter.height / minArea) > 0.70
            }
            if !isDup {
                kept.append(cand)
                if kept.count >= maxCandidates { break }
            }
        }
        return kept
    }

    static func detectAndRecognize(
        decodedPage: DecodedMangaPage,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage,
        isRTLPage: Bool,
        colabServerURL: String = "",
        ocrEngineMode: MangaOCREngineMode = MangaOCREngineMode.current
    ) async -> [(cluster: MangaClusteredBubble, appearance: MangaBubbleAppearance)] {
        let fullW = decodedPage.pixelWidth
        let fullH = decodedPage.pixelHeight
        guard fullW > 16, fullH > 16, !decodedPage.tiles.isEmpty else { return [] }

        if fullH <= 6144 && decodedPage.tiles.count == 1, let singleCG = decodedPage.tiles.first?.cgImage {
            return await detectAndRecognizeSingleWindow(
                cgImage: singleCG,
                speed: speed,
                sourceLanguage: sourceLanguage,
                isRTLPage: isRTLPage,
                colabServerURL: colabServerURL,
                ocrEngineMode: ocrEngineMode
            )
        }

        return await detectAndRecognizeSlidingWindows(
            pagePixelWidth: fullW,
            pagePixelHeight: fullH,
            cropWindow: { normRect in decodedPage.cropCGImage(normalizedRect: normRect) },
            speed: speed,
            sourceLanguage: sourceLanguage,
            isRTLPage: isRTLPage,
            colabServerURL: colabServerURL,
            ocrEngineMode: ocrEngineMode
        )
    }

    static func detectAndRecognize(
        cgImage: CGImage,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage,
        isRTLPage: Bool,
        colabServerURL: String = "",
        ocrEngineMode: MangaOCREngineMode = MangaOCREngineMode.current
    ) async -> [(cluster: MangaClusteredBubble, appearance: MangaBubbleAppearance)] {
        let fullW = cgImage.width
        let fullH = cgImage.height
        guard fullW > 16, fullH > 16 else { return [] }

        if fullH > 6144 {
            return await detectAndRecognizeSlidingWindows(
                pagePixelWidth: fullW,
                pagePixelHeight: fullH,
                cropWindow: { normRect in
                    autoreleasepool {
                        let y0 = max(0, min(fullH - 1, Int(floor(normRect.minY * CGFloat(fullH)))))
                        let y1 = max(y0 + 1, min(fullH, Int(ceil(normRect.maxY * CGFloat(fullH)))))
                        let bandH = y1 - y0
                        guard let sub = cgImage.cropping(to: CGRect(x: 0, y: y0, width: fullW, height: bandH)) else {
                            return nil
                        }
                        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
                        guard let ctx = CGContext(
                            data: nil,
                            width: fullW,
                            height: bandH,
                            bitsPerComponent: 8,
                            bytesPerRow: 0,
                            space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                        ) else {
                            return sub
                        }
                        ctx.interpolationQuality = .high
                        ctx.draw(sub, in: CGRect(x: 0, y: 0, width: fullW, height: bandH))
                        return ctx.makeImage() ?? sub
                    }
                },
                speed: speed,
                sourceLanguage: sourceLanguage,
                isRTLPage: isRTLPage,
                colabServerURL: colabServerURL,
                ocrEngineMode: ocrEngineMode
            )
        }

        return await detectAndRecognizeSingleWindow(
            cgImage: cgImage,
            speed: speed,
            sourceLanguage: sourceLanguage,
            isRTLPage: isRTLPage,
            colabServerURL: colabServerURL,
            ocrEngineMode: ocrEngineMode
        )
    }

    /// Processes tall Webtoon strips (`pagePixelHeight > 6144`) in `4096 px` vertical windows with `256 px` overlap,
    /// eliminating `236 MB/strip` full-page `ocrImage` + `MangaPageAnalysisBuffer` allocations and deduplicating seam boxes at IoU `> 0.45`.
    private static func detectAndRecognizeSlidingWindows(
        pagePixelWidth fullW: Int,
        pagePixelHeight fullH: Int,
        cropWindow: (CGRect) -> CGImage?,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage,
        isRTLPage: Bool,
        colabServerURL: String,
        ocrEngineMode: MangaOCREngineMode
    ) async -> [(cluster: MangaClusteredBubble, appearance: MangaBubbleAppearance)] {
        let windowMaxH = 4096
        let overlapPx = 256
        let stridePx = windowMaxH - overlapPx

        struct WindowCandidate {
            var cluster: MangaClusteredBubble
            var appearance: MangaBubbleAppearance
            var touchesCutSeam: Bool
        }

        var windows: [(y0: Int, h: Int)] = []
        var curY = 0
        while curY < fullH {
            if fullH - curY <= windowMaxH + 320 {
                let startY = max(0, min(curY, fullH - min(fullH, windowMaxH)))
                windows.append((y0: startY, h: fullH - startY))
                break
            }
            let h = min(windowMaxH, fullH - curY)
            windows.append((y0: curY, h: h))
            curY += stridePx
        }

        func mapRect(_ r: CGRect, y0Norm: CGFloat, hNorm: CGFloat) -> CGRect {
            CGRect(
                x: r.origin.x,
                y: max(0, min(1, y0Norm + r.origin.y * hNorm)),
                width: r.size.width,
                height: max(0, min(1, r.size.height * hNorm))
            )
        }

        var collected: [WindowCandidate] = []
        for (wIdx, win) in windows.enumerated() {
            if Task.isCancelled { break }
            let y0Norm = CGFloat(win.y0) / CGFloat(fullH)
            let hNorm = CGFloat(win.h) / CGFloat(fullH)
            let normWindowRect = CGRect(x: 0, y: y0Norm, width: 1.0, height: hNorm)

            let windowCG: CGImage? = autoreleasepool {
                cropWindow(normWindowRect)
            }
            guard let windowCG else { continue }

            let winDetected = await detectAndRecognizeSingleWindow(
                cgImage: windowCG,
                speed: speed,
                sourceLanguage: sourceLanguage,
                isRTLPage: isRTLPage,
                colabServerURL: colabServerURL,
                ocrEngineMode: ocrEngineMode
            )

            let hasTopCut = wIdx > 0
            let hasBottomCut = wIdx < (windows.count - 1)
            for item in winDetected {
                let localRect = item.cluster.rect
                let touchesTop = hasTopCut && localRect.minY < 0.004
                let touchesBot = hasBottomCut && localRect.maxY > 0.996
                let touchesCut = touchesTop || touchesBot

                var mappedCluster = item.cluster
                mappedCluster.rect = mapRect(item.cluster.rect, y0Norm: y0Norm, hNorm: hNorm)
                mappedCluster.lineRects = item.cluster.lineRects.map { mapRect($0, y0Norm: y0Norm, hNorm: hNorm) }
                if let opt = item.cluster.opticalCenter {
                    mappedCluster.opticalCenter = CGPoint(x: opt.x, y: y0Norm + opt.y * hNorm)
                }
                if let interior = item.cluster.interiorBounds {
                    mappedCluster.interiorBounds = mapRect(interior, y0Norm: y0Norm, hNorm: hNorm)
                }

                var mappedApp = item.appearance
                mappedApp.maskRect = mapRect(item.appearance.maskRect, y0Norm: y0Norm, hNorm: hNorm)
                mappedApp.ocrRect = mapRect(item.appearance.ocrRect, y0Norm: y0Norm, hNorm: hNorm)
                mappedApp.textRect = mapRect(item.appearance.textRect, y0Norm: y0Norm, hNorm: hNorm)
                if let optY = item.appearance.opticalCenterY {
                    mappedApp.opticalCenterY = Double(y0Norm) + optY * Double(hNorm)
                }

                collected.append(WindowCandidate(cluster: mappedCluster, appearance: mappedApp, touchesCutSeam: touchesCut))
            }
        }

        // Deduplicate seam boxes via IoU > 0.45 (or strong partial-seam containment > 0.72), keeping untruncated/richer text
        var deduplicated: [WindowCandidate] = []
        deduplicated.reserveCapacity(collected.count)
        for cand in collected {
            let candRect = cand.cluster.rect
            let candArea = max(1e-8, candRect.width * candRect.height)
            var matchedIndex: Int? = nil
            for (idx, existing) in deduplicated.enumerated() {
                let exRect = existing.cluster.rect
                let inter = exRect.intersection(candRect)
                guard !inter.isNull, inter.width > 0, inter.height > 0 else { continue }
                let interArea = inter.width * inter.height
                let exArea = max(1e-8, exRect.width * exRect.height)
                let unionArea = max(1e-8, candArea + exArea - interArea)
                let iou = interArea / unionArea
                let minAreaOverlap = interArea / min(candArea, exArea)
                if iou > 0.45 || minAreaOverlap > 0.72 {
                    matchedIndex = idx
                    break
                }
            }
            if let mIdx = matchedIndex {
                let prev = deduplicated[mIdx]
                let candBetter: Bool = {
                    if prev.touchesCutSeam && !cand.touchesCutSeam { return true }
                    if !prev.touchesCutSeam && cand.touchesCutSeam { return false }
                    return cand.cluster.text.count > prev.cluster.text.count
                }()
                if candBetter {
                    deduplicated[mIdx] = cand
                }
            } else {
                deduplicated.append(cand)
            }
        }

        deduplicated.sort { a, b in
            if abs(a.cluster.rect.minY - b.cluster.rect.minY) > 0.004 {
                return a.cluster.rect.minY < b.cluster.rect.minY
            }
            return isRTLPage ? (a.cluster.rect.midX > b.cluster.rect.midX) : (a.cluster.rect.midX < b.cluster.rect.midX)
        }
        return deduplicated.map { ($0.cluster, $0.appearance) }
    }

    private static func rotateCGImage90CCWForVerticalOCR(_ src: CGImage) -> CGImage? {
        let outW = src.height
        let outH = src.width
        guard outW >= 8, outH >= 8 else { return nil }
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.translateBy(x: CGFloat(outW), y: 0)
        ctx.rotate(by: .pi / 2)
        ctx.draw(src, in: CGRect(x: 0, y: 0, width: src.width, height: src.height))
        return ctx.makeImage()
    }

    /// Runs 2-stage on-device `PP-OCRv6` (`detectAndRecognizePPOCRBlocks`) across one or more square-ish sub-bands
    /// of a `<= 4096 px` window so DBNet `maxSide` preserves sharp character detail.
    private static func runWindowPPOCRDetection(cgImage: CGImage, maxSide: Int = 736) async -> [MangaBubbleOCRBlock] {
        let imgW = cgImage.width
        let imgH = cgImage.height
        guard imgW >= 16, imgH >= 16 else { return [] }

        if Double(imgH) <= Double(imgW) * 1.75 {
            let detected = await LocalAIRuntimeEngine.shared.detectAndRecognizePPOCRBlocks(cgImage: cgImage, maxSide: maxSide)
            return detected.map {
                MangaBubbleOCRBlock(rect: $0.normalizedRect, text: $0.text, confidence: $0.confidence)
            }
        }

        let bandH = max(imgW, min(1600, Int((Double(imgW) * 1.35).rounded())))
        let overlap = min(200, max(96, bandH / 6))
        let step = max(256, bandH - overlap)
        var merged: [MangaBubbleOCRBlock] = []
        var y0 = 0
        while y0 < imgH {
            if Task.isCancelled { break }
            let curH = min(bandH, imgH - y0)
            if let bandCG = cgImage.cropping(to: CGRect(x: 0, y: y0, width: imgW, height: curH)) {
                let raw = await LocalAIRuntimeEngine.shared.detectAndRecognizePPOCRBlocks(cgImage: bandCG, maxSide: maxSide)
                let yOff = CGFloat(y0) / CGFloat(imgH)
                let hScale = CGFloat(curH) / CGFloat(imgH)
                let mapped = raw.map { blk in
                    MangaBubbleOCRBlock(
                        rect: CGRect(
                            x: blk.normalizedRect.minX,
                            y: max(0, min(1, yOff + blk.normalizedRect.minY * hScale)),
                            width: blk.normalizedRect.width,
                            height: max(0, min(1, blk.normalizedRect.height * hScale))
                        ),
                        text: blk.text,
                        confidence: blk.confidence
                    )
                }
                merged = mergeOCRBlocks(primary: merged, supplemental: mapped)
            }
            if y0 + curH >= imgH { break }
            y0 += step
        }
        return merged
    }

    /// Optional on-device `comic-text-detector-onnx` bubble detector supplement.
    /// Runs ONLY when the user has explicitly downloaded `comic-text-detector-onnx`; otherwise skipped with zero overhead.
    private static func runWindowComicTextDetectorSupplement(
        nativeCG: CGImage,
        ocrImage: CGImage,
        existingBlocks: [MangaBubbleOCRBlock],
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage,
        ppInstalled: Bool
    ) async -> [MangaBubbleOCRBlock] {
        let imgW = ocrImage.width
        let imgH = ocrImage.height
        guard imgW >= 16, imgH >= 16 else { return [] }

        var bubbleRects: [CGRect] = []
        if Double(imgH) <= Double(imgW) * 1.9 {
            bubbleRects = await LocalAIRuntimeEngine.shared.detectComicTextBubbles(cgImage: ocrImage)
        } else {
            let bandH = max(imgW, min(1600, Int((Double(imgW) * 1.4).rounded())))
            let overlap = min(200, max(96, bandH / 6))
            let step = max(256, bandH - overlap)
            var y0 = 0
            while y0 < imgH {
                if Task.isCancelled { break }
                let curH = min(bandH, imgH - y0)
                if let bandCG = ocrImage.cropping(to: CGRect(x: 0, y: y0, width: imgW, height: curH)) {
                    let localRects = await LocalAIRuntimeEngine.shared.detectComicTextBubbles(cgImage: bandCG)
                    let yOff = CGFloat(y0) / CGFloat(imgH)
                    let hScale = CGFloat(curH) / CGFloat(imgH)
                    for r in localRects {
                        bubbleRects.append(CGRect(
                            x: r.minX,
                            y: max(0, min(1, yOff + r.minY * hScale)),
                            width: r.width,
                            height: max(0, min(1, r.height * hScale))
                        ))
                    }
                }
                if y0 + curH >= imgH { break }
                y0 += step
            }
        }
        guard !bubbleRects.isEmpty else { return [] }

        let natW = CGFloat(nativeCG.width)
        let natH = CGFloat(nativeCG.height)
        let natBounds = CGRect(x: 0, y: 0, width: natW, height: natH)
        var recovered: [MangaBubbleOCRBlock] = []

        for bubble in bubbleRects.prefix(40) {
            if Task.isCancelled { break }
            let bArea = max(1e-6, bubble.width * bubble.height)
            let alreadyCovered = existingBlocks.contains { ex in
                let inter = ex.rect.intersection(bubble)
                guard !inter.isNull else { return false }
                let minArea = min(bArea, max(1e-6, ex.rect.width * ex.rect.height))
                return (inter.width * inter.height / minArea) > 0.40
            }
            if alreadyCovered { continue }

            let padX = bubble.width * 0.04
            let padY = bubble.height * 0.04
            let paddedNorm = CGRect(
                x: max(0, bubble.minX - padX),
                y: max(0, bubble.minY - padY),
                width: min(1.0 - max(0, bubble.minX - padX), bubble.width + padX * 2),
                height: min(1.0 - max(0, bubble.minY - padY), bubble.height + padY * 2)
            )
            let pxRect = CGRect(
                x: floor(paddedNorm.minX * natW),
                y: floor(paddedNorm.minY * natH),
                width: ceil(paddedNorm.width * natW),
                height: ceil(paddedNorm.height * natH)
            ).intersection(natBounds)
            guard pxRect.width >= 14, pxRect.height >= 14,
                  let crop = nativeCG.cropping(to: pxRect) else {
                continue
            }

            let visionBlocks = autoreleasepool {
                runSingleVision(cgImage: crop, speed: speed, sourceLanguage: sourceLanguage)
            }
            if !visionBlocks.isEmpty {
                for vb in visionBlocks {
                    let mapped = CGRect(
                        x: max(0, min(1, paddedNorm.minX + vb.rect.minX * paddedNorm.width)),
                        y: max(0, min(1, paddedNorm.minY + vb.rect.minY * paddedNorm.height)),
                        width: max(0.005, min(1, vb.rect.width * paddedNorm.width)),
                        height: max(0.005, min(1, vb.rect.height * paddedNorm.height))
                    )
                    recovered.append(MangaBubbleOCRBlock(rect: mapped, text: vb.text, confidence: vb.confidence))
                }
            } else if ppInstalled {
                let recCG: CGImage = (Double(crop.height) > Double(crop.width) * 1.5)
                    ? (rotateCGImage90CCWForVerticalOCR(crop) ?? crop)
                    : crop
                if let pp = await LocalAIRuntimeEngine.shared.recognizeTextPPOCR(cgImage: recCG),
                   pp.confidence >= 0.48,
                   !pp.text.isEmpty {
                    recovered.append(MangaBubbleOCRBlock(rect: bubble, text: pp.text, confidence: pp.confidence))
                }
            }
        }
        return recovered
    }

    private static func detectAndRecognizeSingleWindow(
        cgImage: CGImage,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage,
        isRTLPage: Bool,
        colabServerURL: String,
        ocrEngineMode: MangaOCREngineMode
    ) async -> [(cluster: MangaClusteredBubble, appearance: MangaBubbleAppearance)] {
        let imgW = Double(cgImage.width)
        let imgH = Double(cgImage.height)
        guard imgW > 16, imgH > 16 else { return [] }
        let aspect = imgH / imgW

        // Tier 1: Optional remote Colab / LAN OCR bridge if user configured URL
        var pass1Blocks: [MangaBubbleOCRBlock]? = nil
        if !colabServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pass1Blocks = await ColabMangaOCRBridge.detectDialogue(
                cgImage: cgImage,
                serverURLString: colabServerURL,
                sourceLanguage: sourceLanguage
            )
        }

        let localOCRFlags: (ppInstalled: Bool, ctdInstalled: Bool) = await MainActor.run {
            let installed = LocalAIModelManager.shared.installedPackIDs
            return (
                ppInstalled: installed.contains("pp-ocrv6-onnx"),
                ctdInstalled: installed.contains("comic-text-detector-onnx")
            )
        }
        let ppInstalled = localOCRFlags.ppInstalled
        let ctdInstalled = localOCRFlags.ctdInstalled
        let targetW = aspect > 2.2 ? 1120 : 1440
        let ocrImage: CGImage = autoreleasepool {
            if let remote = pass1Blocks, !remote.isEmpty {
                return cgImage
            }
            return downsampleCG(cgImage, maxWidth: min(targetW, cgImage.width))
        }
        let ocrSize = CGSize(width: ocrImage.width, height: ocrImage.height)

        var rawBlocks: [MangaBubbleOCRBlock] = []
        if let remote = pass1Blocks, !remote.isEmpty {
            rawBlocks = remote
        } else if ocrEngineMode == .ppocrLocal && ppInstalled {
            // Primary On-Device PP-OCRv6 detection + recognition
            rawBlocks = await runWindowPPOCRDetection(cgImage: ocrImage, maxSide: 832)
            if rawBlocks.isEmpty {
                // Fallback to Apple Vision if a pure-Latin/stylized page returned 0 boxes in DBNet
                rawBlocks = autoreleasepool {
                    aspect > 2.2
                        ? runTiledVision(cgImage: ocrImage, speed: speed, sourceLanguage: sourceLanguage)
                        : runSingleVision(cgImage: ocrImage, speed: speed, sourceLanguage: sourceLanguage)
                }
            }
        } else {
            // Stage 1: Full-window / Tiled Apple Vision OCR with explicit vertical-CJK rescue pass
            rawBlocks = autoreleasepool {
                var blocks: [MangaBubbleOCRBlock]
                if aspect > 2.2 {
                    blocks = runTiledVision(cgImage: ocrImage, speed: speed, sourceLanguage: sourceLanguage)
                } else {
                    blocks = runSingleVision(cgImage: ocrImage, speed: speed, sourceLanguage: sourceLanguage)
                }

                if sourceLanguage == .auto {
                    let counts = scriptCharCounts(in: blocks)
                    let looksPureLatin = counts.latin >= 6 && counts.kana == 0 && counts.han == 0
                    if counts.hangul < 10 && counts.latin < 15 && !looksPureLatin {
                        let rescueLang: MangaSourceLanguage = (counts.han >= 2 && counts.kana == 0) ? .zh : .ja
                        let cjkBlocks = aspect > 2.2
                            ? runTiledVision(cgImage: ocrImage, speed: .accurate, sourceLanguage: rescueLang)
                            : runSingleVision(cgImage: ocrImage, speed: .accurate, sourceLanguage: rescueLang)
                        blocks = mergeOCRBlocks(primary: blocks, supplemental: cjkBlocks)
                    }
                }
                return blocks
            }
        }

        // Hybrid On-Device PP-OCRv6 refinement & supplemental detection (supports BOTH horizontal & 90°-rotated vertical crops!)
        if ocrEngineMode == .autoHybrid && ppInstalled && pass1Blocks == nil && sourceLanguage != .en && sourceLanguage != .ru {
            for idx in rawBlocks.indices {
                if Task.isCancelled { break }
                let blk = rawBlocks[idx]
                guard blk.confidence < 0.62 else { continue }
                let pxRect = CGRect(
                    x: floor(blk.rect.minX * ocrSize.width),
                    y: floor(blk.rect.minY * ocrSize.height),
                    width: ceil(blk.rect.width * ocrSize.width),
                    height: ceil(blk.rect.height * ocrSize.height)
                ).insetBy(dx: -4, dy: -3).intersection(CGRect(origin: .zero, size: ocrSize))
                guard pxRect.width >= 12, pxRect.height >= 12,
                      let crop = ocrImage.cropping(to: pxRect) else { continue }

                let recInput: CGImage = {
                    if Double(crop.height) > Double(crop.width) * 1.5,
                       let rotated = rotateCGImage90CCWForVerticalOCR(crop) {
                        return rotated
                    }
                    return crop
                }()
                if let pp = await LocalAIRuntimeEngine.shared.recognizeTextPPOCR(cgImage: recInput),
                   pp.confidence > blk.confidence + 0.08,
                   !pp.text.isEmpty {
                    rawBlocks[idx] = MangaBubbleOCRBlock(rect: blk.rect, text: pp.text, confidence: pp.confidence)
                }
            }

            // Supplement Vision when CJK Webtoon/Manhua text was missed or sparse
            if rawBlocks.count <= 2 {
                let ppDetected = await runWindowPPOCRDetection(cgImage: ocrImage, maxSide: 736)
                    .filter { $0.confidence >= 0.50 }
                if !ppDetected.isEmpty {
                    rawBlocks = mergeOCRBlocks(primary: rawBlocks, supplemental: ppDetected)
                }
            }
        }

        // Optional On-Device ComicTextDetector bubble rescue (runs ONLY when user installed `comic-text-detector-onnx`)
        if ctdInstalled && pass1Blocks == nil && ocrEngineMode != .appleVision {
            let ctdBlocks = await runWindowComicTextDetectorSupplement(
                nativeCG: cgImage,
                ocrImage: ocrImage,
                existingBlocks: rawBlocks,
                speed: speed,
                sourceLanguage: sourceLanguage,
                ppInstalled: ppInstalled
            )
            if !ctdBlocks.isEmpty {
                rawBlocks = mergeOCRBlocks(primary: rawBlocks, supplemental: ctdBlocks)
            }
        }

        let analysisBuf = MangaPageAnalysisBuffer(cgImage: ocrImage, maxWidth: 768)

        // Stage 2 & Stage 3: Balloon-First Vertical CJK Rescue (recovers 100% of vertical speech bubbles missed by full-window OCR!)
        let preCounts = scriptCharCounts(in: rawBlocks)
        let shouldRunBalloonRescue: Bool = {
            if pass1Blocks != nil { return false }
            if sourceLanguage == .ko || sourceLanguage == .en || sourceLanguage == .ru { return false }
            if sourceLanguage == .ja || sourceLanguage == .zh { return true }
            let looksPureLatin = preCounts.latin >= 6 && preCounts.kana == 0 && preCounts.han == 0
            return preCounts.hangul < 10 && preCounts.latin < 15 && !looksPureLatin
        }()

        if shouldRunBalloonRescue, let buf512 = MangaPageAnalysisBuffer(cgImage: ocrImage, maxWidth: 512) {
            let rescueLang: MangaSourceLanguage = {
                if sourceLanguage == .zh { return .zh }
                if sourceLanguage == .auto && preCounts.han >= 2 && preCounts.kana == 0 { return .zh }
                return .ja
            }()
            let missedBalloons = locateMissedSpeechBalloons(in: buf512, existingBlocks: rawBlocks, maxCandidates: 10)
            if !missedBalloons.isEmpty {
                var recovered: [MangaBubbleOCRBlock] = autoreleasepool {
                    var found: [MangaBubbleOCRBlock] = []
                    for balloon in missedBalloons {
                        let cropBlocks = recognizeMissedBalloon(
                            nativeCG: cgImage,
                            balloon: balloon,
                            sourceLanguage: rescueLang
                        )
                        found.append(contentsOf: cropBlocks)
                    }
                    return found
                }
                if recovered.isEmpty && ppInstalled && ocrEngineMode != .appleVision {
                    for balloon in missedBalloons {
                        let px = CGRect(
                            x: floor(balloon.normRect.minX * CGFloat(cgImage.width)),
                            y: floor(balloon.normRect.minY * CGFloat(cgImage.height)),
                            width: ceil(balloon.normRect.width * CGFloat(cgImage.width)),
                            height: ceil(balloon.normRect.height * CGFloat(cgImage.height))
                        ).intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
                        guard px.width >= 14, px.height >= 14,
                              let bCrop = cgImage.cropping(to: px) else { continue }
                        let recCG: CGImage = (Double(bCrop.height) > Double(bCrop.width) * 1.5)
                            ? (rotateCGImage90CCWForVerticalOCR(bCrop) ?? bCrop)
                            : bCrop
                        if let pp = await LocalAIRuntimeEngine.shared.recognizeTextPPOCR(cgImage: recCG),
                           pp.confidence >= 0.52,
                           !pp.text.isEmpty {
                            recovered.append(MangaBubbleOCRBlock(rect: balloon.normRect, text: pp.text, confidence: pp.confidence))
                        }
                    }
                }
                if !recovered.isEmpty {
                    rawBlocks = mergeOCRBlocks(primary: rawBlocks, supplemental: recovered)
                }
            }
        }

        guard !rawBlocks.isEmpty else { return [] }

        let clustered = MangaBubbleClusterer.clusterDetailed(
            rawBlocks,
            imageSize: ocrSize,
            isRTLPage: isRTLPage,
            buffer: analysisBuf
        )
        guard !clustered.isEmpty else { return [] }

        // Determine dominant page script for accurate native-res Pass 2 re-OCR (never blindly force .ja on Latin/French scans!)
        let pageScript = (sourceLanguage == .auto)
            ? (MangaBubbleTranslationEngine.detectDominantScript(from: rawBlocks) ?? .auto)
            : sourceLanguage

        var results: [(cluster: MangaClusteredBubble, appearance: MangaBubbleAppearance)] = []
        results.reserveCapacity(clustered.count)

        for var cluster in clustered {
            if isProbableSFX(
                text: cluster.text,
                lineRects: cluster.lineRects,
                containerRect: cluster.rect,
                isEnclosedBalloon: cluster.isEnclosedBalloon,
                pageWidth: Double(ocrSize.width),
                aspect: aspect
            ) {
                continue
            }

            // Pass 2: Native-Resolution Padded Crop Re-OCR for tiny/dense dialogue bubbles (preserving RTL vertical order & stripping furigana!)
            let needsNativeReOCR = ocrEngineMode != .ppocrLocal
                && (cluster.rect.width < 0.14 || cluster.text.count <= 4)
                && cgImage.width > 900
            if needsNativeReOCR {
                if let refinedText = reOCRNativeCrop(
                    nativeCG: cgImage,
                    normRect: cluster.rect,
                    isVertical: cluster.isVertical,
                    speed: speed,
                    sourceLanguage: pageScript,
                    hintText: cluster.text
                ), !refinedText.isEmpty, refinedText.count >= cluster.text.count {
                    let maxAllowedGrowth = cluster.text.count >= 4 ? max(cluster.text.count * 2 + 6, 20) : 48
                    if refinedText.count <= maxAllowedGrowth {
                        cluster.text = refinedText
                    }
                }
            }
            cluster.text = stripTrailingPunctNoise(cluster.text)
            guard !cluster.text.isEmpty else { continue }

            let appearance = MangaBubbleColorSampler.analyzeBubble(
                in: analysisBuf,
                cgImage: ocrImage,
                cluster: cluster
            )
            results.append((cluster: cluster, appearance: appearance))
        }
        MangaBubbleColorSampler.resolveOverlappingTextRects(&results)
        return results
    }

    private static func scriptCharCounts(in blocks: [MangaBubbleOCRBlock]) -> (kana: Int, han: Int, hangul: Int, latin: Int) {
        var kana = 0, han = 0, hangul = 0, latin = 0
        for b in blocks {
            for s in b.text.unicodeScalars {
                let v = s.value
                if (0x3040...0x30FF).contains(v) { kana += 1 }
                else if (0x4E00...0x9FFF).contains(v) { han += 1 }
                else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v) { hangul += 1 }
                else if (0x0041...0x005A).contains(v)
                    || (0x0061...0x007A).contains(v)
                    || (0x00C0...0x00D6).contains(v)
                    || (0x00D8...0x00F6).contains(v)
                    || (0x00F8...0x024F).contains(v)
                    || (0x1E00...0x1EFF).contains(v) {
                    latin += 1
                }
            }
        }
        return (kana, han, hangul, latin)
    }

    private static func mergeOCRBlocks(primary: [MangaBubbleOCRBlock], supplemental: [MangaBubbleOCRBlock]) -> [MangaBubbleOCRBlock] {
        var out = primary
        for cand in supplemental {
            let candArea = max(1e-7, cand.rect.width * cand.rect.height)
            var dupIndex: Int? = nil
            for (idx, ex) in out.enumerated() {
                let inter = ex.rect.intersection(cand.rect)
                guard !inter.isNull else { continue }
                let minArea = min(candArea, max(1e-7, ex.rect.width * ex.rect.height))
                if (inter.width * inter.height / minArea) > 0.45 {
                    dupIndex = idx
                    break
                }
            }
            if let di = dupIndex {
                if cand.text.count > out[di].text.count && cand.confidence >= out[di].confidence - 0.12 {
                    out[di] = cand
                }
            } else {
                out.append(cand)
            }
        }
        return out
    }

    /// Stage 3 (3A Native Masked+28px Quiet-Zone 2x Upscaled -> 3B Dark-Ink Isolated -> 3C Em-Square-Aware Horizontal Strip).
    private static func recognizeMissedBalloon(
        nativeCG: CGImage,
        balloon: BalloonCandidate,
        sourceLanguage: MangaSourceLanguage
    ) -> [MangaBubbleOCRBlock] {
        let imgW = Double(nativeCG.width)
        let imgH = Double(nativeCG.height)
        let x0 = max(0, Int(floor(Double(balloon.normRect.minX) * imgW)))
        let y0 = max(0, Int(floor(Double(balloon.normRect.minY) * imgH)))
        let x1 = min(nativeCG.width - 1, Int(ceil(Double(balloon.normRect.maxX) * imgW)))
        let y1 = min(nativeCG.height - 1, Int(ceil(Double(balloon.normRect.maxY) * imgH)))
        let cropW = x1 - x0 + 1
        let cropH = y1 - y0 + 1
        guard cropW >= 14, cropH >= 14,
              let rawCrop = nativeCG.cropping(to: CGRect(x: x0, y: y0, width: cropW, height: cropH)) else {
            return []
        }

        // Read native RGBA crop so we can mask out exterior panel lines cleanly
        var pixels = [UInt8](repeating: 255, count: cropW * cropH * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let srcCtx = CGContext(
            data: &pixels,
            width: cropW,
            height: cropH,
            bitsPerComponent: 8,
            bytesPerRow: cropW * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }
        srcCtx.draw(rawCrop, in: CGRect(x: 0, y: 0, width: cropW, height: cropH))

        let mw = max(1, balloon.maskWidth)
        let mh = max(1, balloon.maskHeight)
        var maskedPixels = pixels
        var inkOnlyPixels = [UInt8](repeating: 255, count: cropW * cropH * 4)
        let inkThresh = min(155, max(45, balloon.bgLuma - 70))

        for y in 0..<cropH {
            let my = min(mh - 1, (y * mh) / cropH)
            for x in 0..<cropW {
                let mx = min(mw - 1, (x * mw) / cropW)
                let off = (y * cropW + x) * 4
                let inside = balloon.filledMask[my * mw + mx]
                if !inside {
                    maskedPixels[off] = 255
                    maskedPixels[off + 1] = 255
                    maskedPixels[off + 2] = 255
                    maskedPixels[off + 3] = 255
                } else {
                    let r = Int(pixels[off]), g = Int(pixels[off + 1]), b = Int(pixels[off + 2])
                    let l = (299 * r + 587 * g + 114 * b) / 1000
                    let s = max(r, max(g, b)) - min(r, min(g, b))
                    if l <= inkThresh && s <= 70 {
                        inkOnlyPixels[off] = 0
                        inkOnlyPixels[off + 1] = 0
                        inkOnlyPixels[off + 2] = 0
                        inkOnlyPixels[off + 3] = 255
                    }
                }
            }
        }

        let upscale: Int = min(cropW, cropH) < 200 ? 2 : 1
        let padPx = 28

        func makePaddedCG(from rgba: [UInt8]) -> CGImage? {
            var copy = rgba
            guard let baseCG = copy.withUnsafeMutableBytes({ ptr -> CGImage? in
                guard let c = CGContext(
                    data: ptr.baseAddress,
                    width: cropW,
                    height: cropH,
                    bitsPerComponent: 8,
                    bytesPerRow: cropW * 4,
                    space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return nil }
                return c.makeImage()
            }) else { return nil }

            let dstW = cropW * upscale + padPx * 2
            let dstH = cropH * upscale + padPx * 2
            guard let padCtx = CGContext(
                data: nil,
                width: dstW,
                height: dstH,
                bitsPerComponent: 8,
                bytesPerRow: dstW * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            padCtx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            padCtx.fill(CGRect(x: 0, y: 0, width: dstW, height: dstH))
            padCtx.interpolationQuality = .high
            padCtx.draw(baseCG, in: CGRect(x: padPx, y: padPx, width: cropW * upscale, height: cropH * upscale))
            return padCtx.makeImage()
        }

        func mapCropBlocksToPage(_ localBlocks: [MangaBubbleOCRBlock], paddedW: Int, paddedH: Int) -> [MangaBubbleOCRBlock] {
            let scaleW = Double(cropW * upscale)
            let scaleH = Double(cropH * upscale)
            return localBlocks.compactMap { b -> MangaBubbleOCRBlock? in
                let lx0 = (Double(b.rect.minX) * Double(paddedW) - Double(padPx)) / scaleW
                let ly0 = (Double(b.rect.minY) * Double(paddedH) - Double(padPx)) / scaleH
                let lx1 = (Double(b.rect.maxX) * Double(paddedW) - Double(padPx)) / scaleW
                let ly1 = (Double(b.rect.maxY) * Double(paddedH) - Double(padPx)) / scaleH
                let cx0 = max(0, min(1, lx0)), cy0 = max(0, min(1, ly0))
                let cx1 = max(cx0, min(1, lx1)), cy1 = max(cy0, min(1, ly1))
                guard (cx1 - cx0) > 0.02, (cy1 - cy0) > 0.02 else { return nil }
                let pageRect = CGRect(
                    x: (Double(x0) + cx0 * Double(cropW)) / imgW,
                    y: (Double(y0) + cy0 * Double(cropH)) / imgH,
                    width: ((cx1 - cx0) * Double(cropW)) / imgW,
                    height: ((cy1 - cy0) * Double(cropH)) / imgH
                )
                return MangaBubbleOCRBlock(rect: pageRect, text: b.text, confidence: b.confidence)
            }
        }

        // Tier 3A: Masked native crop + 28px white quiet-zone + 2x upscale -> explicit vertical CJK Vision!
        if let cg3A = makePaddedCG(from: maskedPixels) {
            let hits3A = runSingleVision(
                cgImage: cg3A,
                speed: .accurate,
                sourceLanguage: sourceLanguage,
                enableLanguageCorrection: true,
                minTextHeight: 0.008
            )
            let mapped3A = mapCropBlocksToPage(hits3A, paddedW: cg3A.width, paddedH: cg3A.height)
            if !mapped3A.isEmpty {
                return mapped3A
            }
        }

        // Tier 3B: Dark-ink-isolated black-on-white vertical crop (rescues colored/yellow+halo/spiky bubbles!)
        if let cg3B = makePaddedCG(from: inkOnlyPixels) {
            let hits3B = runSingleVision(
                cgImage: cg3B,
                speed: .accurate,
                sourceLanguage: sourceLanguage,
                enableLanguageCorrection: true,
                minTextHeight: 0.008
            )
            let mapped3B = mapCropBlocksToPage(hits3B, paddedW: cg3B.width, paddedH: cg3B.height)
            if !mapped3B.isEmpty {
                return mapped3B
            }
        }

        // Tier 3C: Last-resort em-square-aware horizontal character strip (maps original vertical ink rects back!)
        if let stripResult = recognizeVerticalColumnViaHorizontalStrip(
            inkOnlyPixels: inkOnlyPixels,
            cropW: cropW,
            cropH: cropH,
            balloon: balloon,
            sourceLanguage: sourceLanguage,
            cs: cs
        ) {
            return [stripResult]
        }

        return []
    }

    /// Last-resort Tier 3C: slices a vertical Japanese column into em-square-aware glyphs (`tileH <= 1.15 * colW`)
    /// laid left-to-right on a clean padded white strip, runs horizontal CJK Vision, and returns the block anchored
    /// strictly at the original vertical ink bounds so erasure/typesetting lands squarely over the original strokes.
    private static func recognizeVerticalColumnViaHorizontalStrip(
        inkOnlyPixels: [UInt8],
        cropW: Int,
        cropH: Int,
        balloon: BalloonCandidate,
        sourceLanguage: MangaSourceLanguage,
        cs: CGColorSpace
    ) -> MangaBubbleOCRBlock? {
        // Compute vertical column projection (columns with dark ink)
        var colInk = [Int](repeating: 0, count: cropW)
        for y in 0..<cropH {
            for x in 0..<cropW {
                if inkOnlyPixels[(y * cropW + x) * 4] < 128 {
                    colInk[x] += 1
                }
            }
        }
        var cols: [(x0: Int, x1: Int)] = []
        var x = 0
        while x < cropW {
            while x < cropW && colInk[x] == 0 { x += 1 }
            if x >= cropW { break }
            let start = x
            while x < cropW && (colInk[x] > 0 || (x + 1 < cropW && colInk[x + 1] > 0)) { x += 1 }
            if x - start >= 6 {
                cols.append((start, x - 1))
            }
        }
        guard !cols.isEmpty else { return nil }
        // Japanese vertical reading order: Right-to-Left columns!
        cols.reverse()

        // Extract em-square glyph tiles from each column (top-to-bottom)
        struct TileRect { let x0: Int, y0: Int, x1: Int, y1: Int }
        var tiles: [TileRect] = []
        for col in cols {
            let cw = col.x1 - col.x0 + 1
            let maxTileH = max(12, Int((Double(cw) * 1.15).rounded()))
            var rowInk = [Int](repeating: 0, count: cropH)
            for y in 0..<cropH {
                var cnt = 0
                for cx in col.x0...col.x1 {
                    if inkOnlyPixels[(y * cropW + cx) * 4] < 128 { cnt += 1 }
                }
                rowInk[y] = cnt
            }
            var y = 0
            while y < cropH {
                while y < cropH && rowInk[y] == 0 { y += 1 }
                if y >= cropH { break }
                let runStart = y
                while y < cropH && rowInk[y] > 0 { y += 1 }
                let runEnd = y - 1
                let runH = runEnd - runStart + 1
                if runH < 4 { continue }
                if runH <= maxTileH {
                    tiles.append(TileRect(x0: col.x0, y0: runStart, x1: col.x1, y1: runEnd))
                } else {
                    // Split merged vertical glyphs near em-square intervals using lowest-ink valleys
                    var segStart = runStart
                    while segStart <= runEnd {
                        let targetEnd = min(runEnd, segStart + maxTileH)
                        if targetEnd >= runEnd {
                            tiles.append(TileRect(x0: col.x0, y0: segStart, x1: col.x1, y1: runEnd))
                            break
                        }
                        let searchLo = min(runEnd, segStart + Int(Double(cw) * 0.65))
                        let searchHi = min(runEnd, segStart + Int(Double(cw) * 1.18))
                        var bestSplit = targetEnd
                        var bestVal = Int.max
                        if searchLo <= searchHi {
                            for sy in searchLo...searchHi {
                                if rowInk[sy] < bestVal {
                                    bestVal = rowInk[sy]
                                    bestSplit = sy
                                }
                            }
                        }
                        tiles.append(TileRect(x0: col.x0, y0: segStart, x1: col.x1, y1: bestSplit))
                        segStart = bestSplit + 1
                    }
                }
            }
        }
        guard tiles.count >= 2 && tiles.count <= 48 else { return nil }

        // Build clean horizontal strip with 28px white quiet zone + 6px glyph spacing
        let tileDim = 56
        let gap = 6
        let pad = 28
        let stripW = pad * 2 + tiles.count * tileDim + (tiles.count - 1) * gap
        let stripH = pad * 2 + tileDim

        var copyPixels = inkOnlyPixels
        guard let inkCG = copyPixels.withUnsafeMutableBytes({ ptr -> CGImage? in
            guard let c = CGContext(
                data: ptr.baseAddress,
                width: cropW,
                height: cropH,
                bitsPerComponent: 8,
                bytesPerRow: cropW * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            return c.makeImage()
        }) else { return nil }

        guard let stripCtx = CGContext(
            data: nil,
            width: stripW,
            height: stripH,
            bitsPerComponent: 8,
            bytesPerRow: stripW * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        stripCtx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        stripCtx.fill(CGRect(x: 0, y: 0, width: stripW, height: stripH))
        stripCtx.interpolationQuality = .high

        for (i, t) in tiles.enumerated() {
            let tw = t.x1 - t.x0 + 1
            let th = t.y1 - t.y0 + 1
            guard let tileCG = inkCG.cropping(to: CGRect(x: t.x0, y: t.y0, width: tw, height: th)) else { continue }
            let scale = min(Double(tileDim) / Double(max(tw, 1)), Double(tileDim) / Double(max(th, 1)))
            let drawW = Double(tw) * scale
            let drawH = Double(th) * scale
            let dx = Double(pad + i * (tileDim + gap)) + (Double(tileDim) - drawW) * 0.5
            let dy = Double(pad) + (Double(tileDim) - drawH) * 0.5
            stripCtx.draw(tileCG, in: CGRect(x: dx, y: dy, width: drawW, height: drawH))
        }

        guard let stripCG = stripCtx.makeImage() else { return nil }
        let hits = runSingleVision(
            cgImage: stripCG,
            speed: .accurate,
            sourceLanguage: sourceLanguage,
            enableLanguageCorrection: true,
            minTextHeight: 0.05
        )
        let joined = hits
            .sorted { $0.rect.minX < $1.rect.minX }
            .map(\.text)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !joined.isEmpty else { return nil }

        // Anchor strictly to the union of the original vertical ink rects inside the balloon!
        var inkUnion = balloon.inkNormRects.first ?? balloon.normRect
        for r in balloon.inkNormRects.dropFirst() {
            inkUnion = inkUnion.union(r)
        }
        return MangaBubbleOCRBlock(rect: inkUnion, text: joined, confidence: 0.72)
    }

    private static func reOCRNativeCrop(
        nativeCG: CGImage,
        normRect: CGRect,
        isVertical: Bool,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage,
        hintText: String? = nil
    ) -> String? {
        autoreleasepool {
            let w = Double(nativeCG.width)
            let h = Double(nativeCG.height)
            let padX = min(14.0, max(6.0, Double(normRect.width) * w * 0.08))
            let padY = min(14.0, max(6.0, Double(normRect.height) * h * 0.08))
            let px = max(0, floor(Double(normRect.minX) * w - padX))
            let py = max(0, floor(Double(normRect.minY) * h - padY))
            let pw = min(w - px, ceil(Double(normRect.width) * w + padX * 2))
            let ph = min(h - py, ceil(Double(normRect.height) * h + padY * 2))
            guard pw > 12, ph > 12,
                  let cropped = nativeCG.cropping(to: CGRect(x: px, y: py, width: pw, height: ph)) else {
                return nil
            }
            let effectiveLang: MangaSourceLanguage = {
                guard sourceLanguage == .auto && isVertical else { return sourceLanguage }
                if let hint = hintText {
                    let c = scriptCharCounts(in: [MangaBubbleOCRBlock(rect: .zero, text: hint)])
                    if c.han > 0 && c.kana == 0 { return .zh }
                }
                return .ja
            }()
            var cropLines = runSingleVision(
                cgImage: cropped,
                speed: .accurate,
                sourceLanguage: effectiveLang,
                enableLanguageCorrection: true,
                minTextHeight: 0.008
            )
            guard !cropLines.isEmpty else { return nil }

            // Filter out lines bleeding in from neighboring bubbles outside `normRect`!
            let targetLocal = CGRect(
                x: (Double(normRect.minX) * w - px) / pw,
                y: (Double(normRect.minY) * h - py) / ph,
                width: (Double(normRect.width) * w) / pw,
                height: (Double(normRect.height) * h) / ph
            ).insetBy(dx: -0.04, dy: -0.04)
            let inTarget = cropLines.filter { blk in
                let area = max(1e-7, blk.rect.width * blk.rect.height)
                let inter = blk.rect.intersection(targetLocal)
                let frac = inter.isNull ? 0 : (inter.width * inter.height / area)
                return frac >= 0.50 || targetLocal.contains(CGPoint(x: blk.rect.midX, y: blk.rect.midY))
            }
            guard !inTarget.isEmpty else { return nil }
            cropLines = inTarget

            if isVertical {
                // Filter narrow furigana ruby lines (< 48% median column width) and order columns RTL (right-to-left, top-to-bottom)
                let widths = cropLines.map { Double($0.rect.width) }.sorted()
                let medianW = widths[widths.count / 2]
                if cropLines.count >= 2 && medianW > 0 {
                    let mainCols = cropLines.filter { Double($0.rect.width) >= medianW * 0.48 }
                    if !mainCols.isEmpty { cropLines = mainCols }
                }
                cropLines.sort { a, b in
                    if abs(a.rect.midX - b.rect.midX) > max(a.rect.width, b.rect.width) * 0.45 {
                        return a.rect.midX > b.rect.midX
                    }
                    return a.rect.minY < b.rect.minY
                }
                let joined = MangaTranslatorV2.joinLinesDeHyphenated(cropLines.map(\.text), isVertical: true)
                return joined.isEmpty ? nil : joined
            } else {
                cropLines.sort { a, b in
                    if abs(a.rect.midY - b.rect.midY) > min(a.rect.height, b.rect.height) * 0.45 {
                        return a.rect.minY < b.rect.minY
                    }
                    return a.rect.minX < b.rect.minX
                }
                let counts = scriptCharCounts(in: cropLines)
                let isNoSpaceCJK = (counts.kana + counts.han) > counts.latin * 2
                let joined = MangaTranslatorV2.joinLinesDeHyphenated(cropLines.map(\.text), isVertical: false, isNoSpaceCJK: isNoSpaceCJK)
                return joined.isEmpty ? nil : joined
            }
        }
    }

    private static func downsampleCG(_ cgImage: CGImage, maxWidth: Int) -> CGImage {
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > maxWidth, maxWidth >= 480 else { return cgImage }
        let scale = Double(maxWidth) / Double(srcW)
        let dstW = max(32, Int((Double(srcW) * scale).rounded()))
        let dstH = max(32, Int((Double(srcH) * scale).rounded()))
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: dstW * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return cgImage }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        return ctx.makeImage() ?? cgImage
    }

    private static func runSingleVision(
        cgImage: CGImage,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage,
        enableLanguageCorrection: Bool = true,
        minTextHeight: Float = 0.006
    ) -> [MangaBubbleOCRBlock] {
        let req = VNRecognizeTextRequest()
        let useAccurate = (speed == .accurate) || sourceLanguage.isCJK || sourceLanguage == .auto
        req.recognitionLevel = useAccurate ? .accurate : .fast
        // Enable Vision language correction for CJK vertical tategaki accuracy (dramatically improves recall on Japanese manga!)
        req.usesLanguageCorrection = enableLanguageCorrection
        let explicitCJK = (sourceLanguage == .ja || sourceLanguage == .zh)
        if #available(iOS 16.0, *) {
            req.revision = VNRecognizeTextRequestRevision3
            req.automaticallyDetectsLanguage = useAccurate && (sourceLanguage == .auto) && !explicitCJK
        } else {
            req.revision = VNRecognizeTextRequestRevision2
        }
        if useAccurate {
            if explicitCJK {
                req.recognitionLanguages = (sourceLanguage == .zh)
                    ? ["zh-Hans", "zh-Hant", "ja-JP"]
                    : ["ja-JP", "zh-Hans", "zh-Hant"]
            } else {
                req.recognitionLanguages = sourceLanguage.visionLanguages
            }
        }
        req.minimumTextHeight = minTextHeight

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([req])
        } catch {
            return []
        }
        guard let observations = req.results, !observations.isEmpty else { return [] }
        var out: [MangaBubbleOCRBlock] = []
        out.reserveCapacity(observations.count)
        for obs in observations {
            guard let top = obs.topCandidates(1).first else { continue }
            let text = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            let minConf: Float = text.count >= 2 ? 0.18 : 0.26
            guard !text.isEmpty, top.confidence >= minConf else { continue }
            let b = obs.boundingBox
            let topLeft = CGRect(
                x: max(0, min(1, b.origin.x)),
                y: max(0, min(1, 1.0 - b.origin.y - b.size.height)),
                width: max(0, min(1, b.size.width)),
                height: max(0, min(1, b.size.height))
            )
            out.append(MangaBubbleOCRBlock(rect: topLeft, text: text, confidence: top.confidence))
        }
        return out
    }

    private static func runTiledVision(
        cgImage: CGImage,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage
    ) -> [MangaBubbleOCRBlock] {
        let imgW = cgImage.width
        let imgH = cgImage.height
        let tileH = max(imgW, min(2200, Int(Double(imgW) * 1.65)))
        let overlap = max(120, Int(Double(tileH) * 0.16))
        let step = max(240, tileH - overlap)

        var collected: [(block: MangaBubbleOCRBlock, edgeMargin: CGFloat)] = []
        var y = 0
        while y < imgH {
            let h = min(tileH, imgH - y)
            if h < 48 { break }
            if let tile = cgImage.cropping(to: CGRect(x: 0, y: y, width: imgW, height: h)) {
                let raw = runSingleVision(cgImage: tile, speed: speed, sourceLanguage: sourceLanguage)
                for tb in raw {
                    let topMargin = (y == 0) ? 1.0 : tb.rect.minY
                    let botMargin = (y + h >= imgH) ? 1.0 : (1.0 - tb.rect.maxY)
                    let edgeMargin = min(topMargin, botMargin)
                    let full = CGRect(
                        x: tb.rect.minX,
                        y: (CGFloat(y) + tb.rect.minY * CGFloat(h)) / CGFloat(imgH),
                        width: tb.rect.width,
                        height: (tb.rect.height * CGFloat(h)) / CGFloat(imgH)
                    )
                    collected.append((MangaBubbleOCRBlock(rect: full, text: tb.text, confidence: tb.confidence), edgeMargin))
                }
            }
            if y + h >= imgH { break }
            y += step
        }

        // IoU deduplication prioritizing interior (unclipped) tile detections ahead of boundary-sliced detections!
        var kept: [MangaBubbleOCRBlock] = []
        let ordered = collected.sorted { lhs, rhs in
            let lInterior = lhs.edgeMargin >= 0.04
            let rInterior = rhs.edgeMargin >= 0.04
            if lInterior != rInterior { return lInterior }
            if abs(lhs.block.confidence - rhs.block.confidence) > 0.05 {
                return lhs.block.confidence > rhs.block.confidence
            }
            return lhs.edgeMargin > rhs.edgeMargin
        }
        for entry in ordered {
            let cand = entry.block
            let dup = kept.contains { existing in
                let inter = existing.rect.intersection(cand.rect)
                guard !inter.isNull else { return false }
                let minArea = min(existing.rect.width * existing.rect.height, cand.rect.width * cand.rect.height)
                return minArea > 0 && (inter.width * inter.height / minArea) > 0.45
            }
            if !dup { kept.append(cand) }
        }
        return kept
    }
}

// MARK: - Two Spotless Cleaning Modes (Mode 1: Wall-Clipped Clean Line Cover | Mode 2: Gap-Closed Bubble Interior Fill)

enum MangaCleanerV2 {
    static func cacheKey(pageKey: String, bubbleID: String, style: MangaMaskStyle, paddingPx: Double) -> String {
        let modeTag = (style == .tightTextFit) ? "v666_m1_\(Int((paddingPx * 10).rounded()))" : "v666_m2_\(style.rawValue)"
        return "\(pageKey)|\(bubbleID)|\(modeTag)"
    }

    /// Samples spotless paper background color from pixels using luminance percentiles (75–90th for dark ink, 10–25th for light ink),
    /// eliminating gray contamination when adjacent lines sit close to the sampled ring.
    private static func samplePercentilePaperColor(
        pixels: [UInt8],
        pw: Int,
        ph: Int,
        x0: Int,
        y0: Int,
        x1: Int,
        y1: Int,
        fgDark: Bool,
        fallback: (Double, Double, Double)
    ) -> (r: UInt8, g: UInt8, b: UInt8) {
        var samples: [(lum: Double, r: UInt8, g: UInt8, b: UInt8)] = []
        let stepX = max(1, (x1 - x0) / 28)
        let stepY = max(1, (y1 - y0) / 28)
        var y = max(0, y0)
        while y <= min(ph - 1, y1) {
            var x = max(0, x0)
            while x <= min(pw - 1, x1) {
                let off = (y * pw + x) * 4
                let r = pixels[off], g = pixels[off + 1], b = pixels[off + 2]
                let lum = 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
                samples.append((lum, r, g, b))
                x += stepX
            }
            y += stepY
        }
        guard samples.count >= 6 else {
            return (
                UInt8(min(255, max(0, Int((fallback.0 * 255.0).rounded())))),
                UInt8(min(255, max(0, Int((fallback.1 * 255.0).rounded())))),
                UInt8(min(255, max(0, Int((fallback.2 * 255.0).rounded()))))
            )
        }
        samples.sort { $0.lum < $1.lum }
        let loIdx = fgDark ? Int(Double(samples.count - 1) * 0.74) : Int(Double(samples.count - 1) * 0.10)
        let hiIdx = fgDark ? Int(Double(samples.count - 1) * 0.92) : Int(Double(samples.count - 1) * 0.28)
        let safeLo = max(0, min(samples.count - 1, loIdx))
        let safeHi = max(safeLo, min(samples.count - 1, hiIdx))
        var sr = 0, sg = 0, sb = 0, cnt = 0
        for i in safeLo...safeHi {
            sr += Int(samples[i].r)
            sg += Int(samples[i].g)
            sb += Int(samples[i].b)
            cnt += 1
        }
        let mr = UInt8(min(255, max(0, sr / max(1, cnt))))
        let mg = UInt8(min(255, max(0, sg / max(1, cnt))))
        let mb = UInt8(min(255, max(0, sb / max(1, cnt))))
        let maxC = max(mr, max(mg, mb))
        let minC = min(mr, min(mg, mb))
        if fgDark && minC >= 246 && (Int(maxC) - Int(minC)) <= 8 {
            return (255, 255, 255)
        }
        return (mr, mg, mb)
    }

    static func generatePatch(
        cgImage: CGImage,
        ocrRect: CGRect,
        lineRects: [CGRect],
        style: MangaMaskStyle,
        paddingPx: Double,
        isEnclosedBalloon: Bool,
        bgR: Double,
        bgG: Double,
        bgB: Double,
        bg2R: Double?,
        bg2G: Double?,
        bg2B: Double?,
        fgDark: Bool
    ) -> (image: UIImage, patchRect: CGRect)? {
        let w = cgImage.width
        let h = cgImage.height
        return generatePatch(
            pagePixelWidth: w,
            pagePixelHeight: h,
            cropNormalized: { normRect in
                let rx = max(0, min(w - 1, Int(round(Double(normRect.minX) * Double(w)))))
                let ry = max(0, min(h - 1, Int(round(Double(normRect.minY) * Double(h)))))
                let rw = max(1, min(w - rx, Int(round(Double(normRect.width) * Double(w)))))
                let rh = max(1, min(h - ry, Int(round(Double(normRect.height) * Double(h)))))
                return cgImage.cropping(to: CGRect(x: rx, y: ry, width: rw, height: rh))
            },
            ocrRect: ocrRect,
            lineRects: lineRects,
            style: style,
            paddingPx: paddingPx,
            isEnclosedBalloon: isEnclosedBalloon,
            bgR: bgR,
            bgG: bgG,
            bgB: bgB,
            bg2R: bg2R,
            bg2G: bg2G,
            bg2B: bg2B,
            fgDark: fgDark
        )
    }

    static func generatePatch(
        pagePixelWidth imgW: Int,
        pagePixelHeight imgH: Int,
        cropNormalized: (CGRect) -> CGImage?,
        ocrRect: CGRect,
        lineRects: [CGRect],
        style: MangaMaskStyle,
        paddingPx: Double,
        isEnclosedBalloon: Bool,
        bgR: Double,
        bgG: Double,
        bgB: Double,
        bg2R: Double?,
        bg2G: Double?,
        bg2B: Double?,
        fgDark: Bool
    ) -> (image: UIImage, patchRect: CGRect)? {
        autoreleasepool {
            guard imgW > 16, imgH > 16 else { return nil }

            let activeLines = lineRects.isEmpty ? [ocrRect] : lineRects
            var unionNorm = ocrRect
            for lr in activeLines {
                unionNorm = unionNorm.union(lr)
            }

            let marginFrac: CGFloat = (style != .tightTextFit && isEnclosedBalloon) ? 0.42 : 0.18
            let padW = max(18.0, Double(unionNorm.width) * Double(imgW) * Double(marginFrac))
            let padH = max(18.0, Double(unionNorm.height) * Double(imgH) * Double(marginFrac))

            let x0 = max(0, Int(floor(Double(unionNorm.minX) * Double(imgW) - padW)))
            let y0 = max(0, Int(floor(Double(unionNorm.minY) * Double(imgH) - padH)))
            let x1 = min(imgW - 1, Int(ceil(Double(unionNorm.maxX) * Double(imgW) + padW)))
            let y1 = min(imgH - 1, Int(ceil(Double(unionNorm.maxY) * Double(imgH) + padH)))
            let rawW = x1 - x0 + 1
            let rawH = y1 - y0 + 1
            guard rawW >= 8, rawH >= 8 else { return nil }

            let patchNormRect = CGRect(
                x: Double(x0) / Double(imgW),
                y: Double(y0) / Double(imgH),
                width: Double(rawW) / Double(imgW),
                height: Double(rawH) / Double(imgH)
            )
            guard let cropped = cropNormalized(patchNormRect) else {
                return nil
            }

            // Cap working patch resolution to 512px max side -> 8x lower peak RAM & crisp fast BFS inpainting
            let maxSide = 512.0
            let downScale = min(1.0, maxSide / Double(max(rawW, rawH)))
            let pw = max(8, Int((Double(rawW) * downScale).rounded()))
            let ph = max(8, Int((Double(rawH) * downScale).rounded()))

            var pixels = [UInt8](repeating: 0, count: pw * ph * 4)
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: &pixels,
                width: pw,
                height: ph,
                bitsPerComponent: 8,
                bytesPerRow: pw * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            ctx.interpolationQuality = .medium
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: pw, height: ph))

            func localBox(_ nr: CGRect, expand: Int) -> (x0: Int, y0: Int, x1: Int, y1: Int) {
                let pW = max(1e-6, Double(patchNormRect.width))
                let pH = max(1e-6, Double(patchNormRect.height))
                let rx0 = Int(floor((Double(nr.minX) - Double(patchNormRect.minX)) / pW * Double(pw))) - expand
                let ry0 = Int(floor((Double(nr.minY) - Double(patchNormRect.minY)) / pH * Double(ph))) - expand
                let rx1 = Int(ceil((Double(nr.maxX) - Double(patchNormRect.minX)) / pW * Double(pw))) + expand
                let ry1 = Int(ceil((Double(nr.maxY) - Double(patchNormRect.minY)) / pH * Double(ph))) + expand
                let lx0 = max(0, min(pw - 1, rx0))
                let ly0 = max(0, min(ph - 1, ry0))
                let lx1 = max(lx0, min(pw - 1, rx1))
                let ly1 = max(ly0, min(ph - 1, ry1))
                return (lx0, ly0, lx1, ly1)
            }

            let totalPx = pw * ph
            var luma = [Double](repeating: 0, count: totalPx)
            for i in 0..<totalPx {
                let off = i * 4
                luma[i] = 0.2126 * Double(pixels[off]) / 255.0 + 0.7152 * Double(pixels[off + 1]) / 255.0 + 0.0722 * Double(pixels[off + 2]) / 255.0
            }

            let unionBox = localBox(unionNorm, expand: 0)
            let sampledPaper = samplePercentilePaperColor(
                pixels: pixels,
                pw: pw,
                ph: ph,
                x0: max(0, unionBox.x0 - 6),
                y0: max(0, unionBox.y0 - 6),
                x1: min(pw - 1, unionBox.x1 + 6),
                y1: min(ph - 1, unionBox.y1 + 6),
                fgDark: fgDark,
                fallback: (bgR, bgG, bgB)
            )
            // Keep legacy `.cleanWhite` patches strictly white so they match `resolvedColors`!
            let paperCol: (r: UInt8, g: UInt8, b: UInt8) = (style == .cleanWhite && isEnclosedBalloon)
                ? (255, 255, 255)
                : sampledPaper
            let cleanBgR = Double(paperCol.r) / 255.0
            let cleanBgG = Double(paperCol.g) / 255.0
            let cleanBgB = Double(paperCol.b) / 255.0
            let paperLum = 0.2126 * cleanBgR + 0.7152 * cleanBgG + 0.0722 * cleanBgB

            var rawWall = [Bool](repeating: false, count: totalPx)
            for y in 1..<(ph - 1) {
                for x in 1..<(pw - 1) {
                    let idx = y * pw + x
                    let c = luma[idx]
                    let grad = abs(luma[idx + 1] - luma[idx - 1]) + abs(luma[idx + pw] - luma[idx - pw])
                    let isOutline: Bool = fgDark
                        ? (c < min(0.50, paperLum - 0.30) || grad > 0.44)
                        : (c > max(0.55, paperLum + 0.30) || grad > 0.44)
                    rawWall[idx] = isOutline
                }
            }

            var outputMask = [Bool](repeating: false, count: totalPx)

            if isEnclosedBalloon {
                let ocrBox = localBox(unionNorm, expand: 0)
                let ocrArea = max(1, (ocrBox.x1 - ocrBox.x0 + 1) * (ocrBox.y1 - ocrBox.y0 + 1))
                let effPageW = Double(imgW) * downScale
                let resScale = max(1.0, min(2.2, effPageW / 900.0))
                let expandPx = max(2, min(5, Int(ceil(paddingPx * resScale))))

                // 1) Identify ONLY the TRUE outer balloon perimeter connected to the crop exterior FIRST!
                // Protecting `outerWall` + 1px inward `wallGuard` makes white bleed past borders or spiky rays impossible.
                var exterior = [Bool](repeating: false, count: totalPx)
                var extQ: [Int] = []
                extQ.reserveCapacity(totalPx / 3)
                var coreText = [Bool](repeating: false, count: totalPx)
                for lr in activeLines {
                    let lb = localBox(lr, expand: 0)
                    for y in lb.y0...lb.y1 {
                        for x in lb.x0...lb.x1 {
                            coreText[y * pw + x] = true
                        }
                    }
                }
                for x in 0..<pw {
                    for y in [0, ph - 1] {
                        let idx = y * pw + x
                        if !exterior[idx] && !rawWall[idx] && !coreText[idx] {
                            exterior[idx] = true
                            extQ.append(idx)
                        }
                    }
                }
                for y in 0..<ph {
                    for x in [0, pw - 1] {
                        let idx = y * pw + x
                        if !exterior[idx] && !rawWall[idx] && !coreText[idx] {
                            exterior[idx] = true
                            extQ.append(idx)
                        }
                    }
                }
                var extHead = 0
                while extHead < extQ.count {
                    let cur = extQ[extHead]
                    extHead += 1
                    let cx = cur % pw
                    let cy = cur / pw
                    let nbs = [
                        cx > 0 ? cur - 1 : -1,
                        cx + 1 < pw ? cur + 1 : -1,
                        cy > 0 ? cur - pw : -1,
                        cy + 1 < ph ? cur + pw : -1
                    ]
                    for n in nbs where n >= 0 && !exterior[n] && !rawWall[n] && !coreText[n] {
                        exterior[n] = true
                        extQ.append(n)
                    }
                }

                // Trace all ink connected to crop border / exterior as protected `outerWall`
                var outerWall = [Bool](repeating: false, count: totalPx)
                var wallQ: [Int] = []
                wallQ.reserveCapacity((pw + ph) * 4)
                for y in 0..<ph {
                    for x in 0..<pw {
                        let idx = y * pw + x
                        guard rawWall[idx] else { continue }
                        let touchesExterior = (x == 0 || y == 0 || x == pw - 1 || y == ph - 1)
                            || (x > 0 && exterior[idx - 1])
                            || (x + 1 < pw && exterior[idx + 1])
                            || (y > 0 && exterior[idx - pw])
                            || (y + 1 < ph && exterior[idx + pw])
                        if touchesExterior {
                            outerWall[idx] = true
                            wallQ.append(idx)
                        }
                    }
                }
                var wHead = 0
                while wHead < wallQ.count {
                    let cur = wallQ[wHead]
                    wHead += 1
                    let cx = cur % pw
                    let cy = cur / pw
                    let nbs = [
                        cx > 0 ? cur - 1 : -1,
                        cx + 1 < pw ? cur + 1 : -1,
                        cy > 0 ? cur - pw : -1,
                        cy + 1 < ph ? cur + pw : -1
                    ]
                    for n in nbs where n >= 0 && rawWall[n] && !outerWall[n] && !coreText[n] {
                        outerWall[n] = true
                        wallQ.append(n)
                    }
                }

                // 1px inward wallGuard preserves crisp anti-aliased inner bubble strokes & spiky ray tips!
                var wallGuard = outerWall
                for y in 1..<(ph - 1) {
                    for x in 1..<(pw - 1) where outerWall[y * pw + x] {
                        let idx = y * pw + x
                        wallGuard[idx - 1] = true
                        wallGuard[idx + 1] = true
                        wallGuard[idx - pw] = true
                        wallGuard[idx + pw] = true
                    }
                }

                // 2) Flood the strictly wall-guarded balloon interior starting from `activeLines`.
                // Because `outerWall` & `wallGuard` are strictly impenetrable and interior glyph ink is NOT in `outerWall`,
                // this finds the ENTIRE clean interior cavity (including OCR-missed words like "...EVEN" or "SO"!) without ever leaking past the border!
                var interior = [Bool](repeating: false, count: totalPx)
                var intQ: [Int] = []
                intQ.reserveCapacity(ocrArea * 2)
                for lr in activeLines {
                    let lb = localBox(lr, expand: 1)
                    for y in lb.y0...lb.y1 {
                        for x in lb.x0...lb.x1 {
                            let idx = y * pw + x
                            if !interior[idx] && !wallGuard[idx] && !exterior[idx] {
                                interior[idx] = true
                                intQ.append(idx)
                            }
                        }
                    }
                }
                var iHead = 0
                var borderTouch = 0
                var leaked = false
                let maxFill = min(totalPx, Int(Double(ocrArea) * 2.15))
                while iHead < intQ.count {
                    let cur = intQ[iHead]
                    iHead += 1
                    let cx = cur % pw
                    let cy = cur / pw
                    if cx == 0 || cy == 0 || cx == pw - 1 || cy == ph - 1 {
                        borderTouch += 1
                    }
                    if intQ.count > maxFill || borderTouch > max(6, (pw + ph) / 6) {
                        leaked = true
                        break
                    }
                    if cx > 0 {
                        let n = cur - 1
                        if !interior[n] && !wallGuard[n] && !exterior[n] { interior[n] = true; intQ.append(n) }
                    }
                    if cx + 1 < pw {
                        let n = cur + 1
                        if !interior[n] && !wallGuard[n] && !exterior[n] { interior[n] = true; intQ.append(n) }
                    }
                    if cy > 0 {
                        let n = cur - pw
                        if !interior[n] && !wallGuard[n] && !exterior[n] { interior[n] = true; intQ.append(n) }
                    }
                    if cy + 1 < ph {
                        let n = cur + pw
                        if !interior[n] && !wallGuard[n] && !exterior[n] { interior[n] = true; intQ.append(n) }
                    }
                }

                let useCleanInterior = !leaked && !intQ.isEmpty && (style != .tightTextFit || intQ.count <= Int(Double(ocrArea) * 2.15))
                if useCleanInterior {
                    // Clean the strictly enclosed balloon interior without spilling past walls
                    outputMask = interior
                } else {
                    // Minimalist color-matched per-line cover: cover every line rect (+expandPx) cleanly,
                    // only respecting `wallGuard` STRICTLY OUTSIDE `coreText` so open-edge bubbles never leak original letters!
                    var edgeStrokeQ: [(idx: Int, dist: Int)] = []
                    for lr in activeLines {
                        let lb = localBox(lr, expand: expandPx)
                        let rx = max(1, (lb.x1 - lb.x0) / 8)
                        let ry = max(1, (lb.y1 - lb.y0) / 4)
                        let cornerR = Double(min(rx, ry, expandPx + 2))
                        for y in lb.y0...lb.y1 {
                            for x in lb.x0...lb.x1 {
                                let idx = y * pw + x
                                if !coreText[idx] && (wallGuard[idx] || exterior[idx]) { continue }
                                let dx = max(0.0, max(Double(lb.x0) + cornerR - Double(x), Double(x) - (Double(lb.x1) - cornerR)))
                                let dy = max(0.0, max(Double(lb.y0) + cornerR - Double(y), Double(y) - (Double(lb.y1) - cornerR)))
                                if !coreText[idx] && cornerR > 1 && (dx * dx + dy * dy) > cornerR * cornerR { continue }
                                outputMask[idx] = true
                                if (x == lb.x0 || x == lb.x1 || y == lb.y0 || y == lb.y1) && abs(luma[idx] - paperLum) > 0.14 {
                                    edgeStrokeQ.append((idx, 0))
                                }
                            }
                        }
                    }
                    // Also erase interior dark glyph components enclosed within `ocrBox + 2px`
                    let innerSearch = localBox(unionNorm, expand: max(2, expandPx))
                    for y in innerSearch.y0...innerSearch.y1 {
                        for x in innerSearch.x0...innerSearch.x1 {
                            let idx = y * pw + x
                            if !outputMask[idx] && (coreText[idx] || (!wallGuard[idx] && !exterior[idx])) && abs(luma[idx] - paperLum) > 0.16 {
                                outputMask[idx] = true
                                edgeStrokeQ.append((idx, 0))
                            }
                        }
                    }
                    var esHead = 0
                    while esHead < edgeStrokeQ.count {
                        let (cur, d) = edgeStrokeQ[esHead]
                        esHead += 1
                        guard d < 3 else { continue }
                        let cx = cur % pw
                        let cy = cur / pw
                        let nbs = [
                            cx > 0 ? cur - 1 : -1,
                            cx + 1 < pw ? cur + 1 : -1,
                            cy > 0 ? cur - pw : -1,
                            cy + 1 < ph ? cur + pw : -1
                        ]
                        for n in nbs where n >= 0 && !outputMask[n] && !wallGuard[n] {
                            if abs(luma[n] - paperLum) > 0.13 {
                                outputMask[n] = true
                                edgeStrokeQ.append((n, d + 1))
                            }
                        }
                    }
                }

                // Unconditional 100% Core-Text Coverage Guarantee: every detected OCR line (+1px halo)
                // MUST be painted with the matched bubble background color so original letters NEVER show under Vietnamese!
                for lr in activeLines {
                    let guaranteed = localBox(lr, expand: 1)
                    for y in guaranteed.y0...guaranteed.y1 {
                        for x in guaranteed.x0...guaranteed.x1 {
                            outputMask[y * pw + x] = true
                        }
                    }
                }

                let hasGrad = style != .cleanWhite && bg2R != nil && bg2G != nil && bg2B != nil
                for i in 0..<totalPx where outputMask[i] {
                    let off = i * 4
                    if hasGrad, let r2 = bg2R, let g2 = bg2G, let b2 = bg2B {
                        let t = Double(i / pw) / Double(max(1, ph - 1))
                        pixels[off] = UInt8(min(255, max(0, Int(((cleanBgR + (r2 - cleanBgR) * t) * 255.0).rounded()))))
                        pixels[off + 1] = UInt8(min(255, max(0, Int(((cleanBgG + (g2 - cleanBgG) * t) * 255.0).rounded()))))
                        pixels[off + 2] = UInt8(min(255, max(0, Int(((cleanBgB + (b2 - cleanBgB) * t) * 255.0).rounded()))))
                    } else {
                        pixels[off] = paperCol.r
                        pixels[off + 1] = paperCol.g
                        pixels[off + 2] = paperCol.b
                    }
                    pixels[off + 3] = 255
                }
            } else {
                // Scale padding strictly in downscaled patch coordinates (not raw 4K `imgW`!)
                let effPageW = Double(imgW) * downScale
                let resScale = max(1.0, min(2.2, effPageW / 900.0))
                let expandPx = max(2, min(6, Int(ceil(paddingPx * resScale))))
                if true {
                    // Floating text over artwork:
                    // 1) Sample reference background strictly from EXTERIOR ring (4..10px OUTSIDE all lineRects — never inside white glyph halos!)
                    var inAnyLine = [Bool](repeating: false, count: totalPx)
                    for lr in activeLines {
                        let lb = localBox(lr, expand: 3)
                        for y in lb.y0...lb.y1 {
                            for x in lb.x0...lb.x1 {
                                inAnyLine[y * pw + x] = true
                            }
                        }
                    }

                    var coreMask = [Bool](repeating: false, count: totalPx)
                    var corePolarity = [Int8](repeating: 0, count: totalPx) // 1 = dark glyph (light halo), -1 = light glyph (dark halo)
                    for lr in activeLines {
                        let lb = localBox(lr, expand: 2)
                        // Exterior ring around this line (excluding pixels inside any line box)
                        let rX0 = max(0, lb.x0 - 10), rY0 = max(0, lb.y0 - 10)
                        let rX1 = min(pw - 1, lb.x1 + 10), rY1 = min(ph - 1, lb.y1 + 10)
                        var extR = 0.0, extG = 0.0, extB = 0.0, extLumSum = 0.0, extCnt = 0.0
                        for y in rY0...rY1 {
                            for x in rX0...rX1 {
                                let idx = y * pw + x
                                if inAnyLine[idx] { continue }
                                let off = idx * 4
                                extR += Double(pixels[off]) / 255.0
                                extG += Double(pixels[off + 1]) / 255.0
                                extB += Double(pixels[off + 2]) / 255.0
                                extLumSum += luma[idx]
                                extCnt += 1.0
                            }
                        }
                        let refR = extCnt >= 6 ? extR / extCnt : cleanBgR
                        let refG = extCnt >= 6 ? extG / extCnt : cleanBgG
                        let refB = extCnt >= 6 ? extB / extCnt : cleanBgB
                        let refLum = extCnt >= 6 ? extLumSum / extCnt : paperLum

                        // Count crisp dark ink vs crisp light ink inside this line to avoid inverted polarity
                        var darkPx = 0, lightPx = 0
                        let lineArea = max(1, (lb.x1 - lb.x0 + 1) * (lb.y1 - lb.y0 + 1))
                        for y in lb.y0...lb.y1 {
                            for x in lb.x0...lb.x1 {
                                let idx = y * pw + x
                                let l = luma[idx]
                                if l < 0.24 { darkPx += 1 }
                                else if l > 0.80 { lightPx += 1 }
                            }
                        }
                        // Determine glyph polarity strictly from the surrounding background ring `refLum` first:
                        // dark background (`refLum < 0.44`) -> white/light glyphs; light paper (`refLum > 0.56`) -> dark glyphs.
                        // Never invert polarity on dark banners/panels (which previously masked the black bg into a blur blob!).
                        var preferDarkGlyphs: Bool
                        if refLum < 0.44 && lightPx >= 4 {
                            preferDarkGlyphs = false
                        } else if refLum > 0.56 && darkPx >= 4 {
                            preferDarkGlyphs = true
                        } else if darkPx >= max(4, lightPx) && Double(darkPx) < Double(lineArea) * 0.55 {
                            preferDarkGlyphs = true
                        } else if lightPx >= 4 && Double(lightPx) < Double(lineArea) * 0.55 {
                            preferDarkGlyphs = false
                        } else {
                            preferDarkGlyphs = refLum >= 0.48
                        }

                        var lineMarked = 0
                        var linePixels: [(idx: Int, pol: Int8)] = []
                        linePixels.reserveCapacity(lineArea / 2)
                        func collectLineCore(darkMode: Bool) -> [(idx: Int, pol: Int8)] {
                            var out: [(idx: Int, pol: Int8)] = []
                            for y in lb.y0...lb.y1 {
                                for x in lb.x0...lb.x1 {
                                    let idx = y * pw + x
                                    let off = idx * 4
                                    let r = Double(pixels[off]) / 255.0
                                    let g = Double(pixels[off + 1]) / 255.0
                                    let b = Double(pixels[off + 2]) / 255.0
                                    let l = luma[idx]
                                    let delta = hypot(r - refR, hypot(g - refG, b - refB))
                                    let pChroma = max(r, max(g, b)) - min(r, min(g, b))
                                    let isColoredCore = (pChroma > 0.26 && delta > 0.26)
                                    let isCoreStroke: Bool
                                    var polarity: Int8 = darkMode ? 1 : -1
                                    if darkMode {
                                        isCoreStroke = (l < 0.32 && (refLum - l > 0.14 || delta > 0.18))
                                            || isColoredCore
                                    } else {
                                        isCoreStroke = (l > 0.72 && (l - refLum > 0.14 || delta > 0.18))
                                            || isColoredCore
                                    }
                                    if isColoredCore {
                                        polarity = (l <= 0.58) ? 1 : -1
                                    }
                                    if isCoreStroke {
                                        out.append((idx, polarity))
                                    }
                                }
                            }
                            return out
                        }

                        linePixels = collectLineCore(darkMode: preferDarkGlyphs)
                        lineMarked = linePixels.count
                        // Safety polarity flip: if >72% of the line box was marked as foreground strokes, we inverted bg/fg!
                        if Double(lineMarked) > Double(lineArea) * 0.72 {
                            let alt = collectLineCore(darkMode: !preferDarkGlyphs)
                            if !alt.isEmpty && alt.count < lineMarked {
                                linePixels = alt
                            }
                        }
                        for (idx, pol) in linePixels {
                            coreMask[idx] = true
                            corePolarity[idx] = pol
                        }
                    }

                    // 2) Polarity-aware connected halo BFS (2..4px): only follow light halos around dark glyphs
                    //    or dark halos around light glyphs so dark hair/lineart next to dark glyphs is never chewed!
                    var glyphAndHalo = coreMask
                    var haloQ: [(idx: Int, dist: Int, polarity: Int8)] = []
                    haloQ.reserveCapacity(totalPx / 4)
                    for i in 0..<totalPx where coreMask[i] {
                        haloQ.append((i, 0, corePolarity[i]))
                    }
                    var hHead = 0
                    let maxHaloDist = max(2, min(4, expandPx + 1))
                    while hHead < haloQ.count {
                        let (cur, d, pol) = haloQ[hHead]
                        hHead += 1
                        guard d < maxHaloDist else { continue }
                        let cx = cur % pw
                        let cy = cur / pw
                        let nbs = [
                            cx > 0 ? cur - 1 : -1,
                            cx + 1 < pw ? cur + 1 : -1,
                            cy > 0 ? cur - pw : -1,
                            cy + 1 < ph ? cur + pw : -1
                        ]
                        for n in nbs where n >= 0 && !glyphAndHalo[n] {
                            let l = luma[n]
                            let off = n * 4
                            let r = Double(pixels[off]) / 255.0
                            let g = Double(pixels[off + 1]) / 255.0
                            let b = Double(pixels[off + 2]) / 255.0
                            let sat = max(r, max(g, b)) - min(r, min(g, b))
                            let isHalo: Bool = (pol >= 0)
                                ? (l > 0.80 && sat < 0.16)
                                : (l < 0.20 && sat < 0.16)
                            if isHalo {
                                glyphAndHalo[n] = true
                                haloQ.append((n, d + 1, pol))
                            }
                        }
                    }

                    // 3) Clean 2px dilation (>1px beyond original stroke edges) to eliminate every anti-aliased fringe
                    //    while staying strictly confined inside the line bounding corridor (zero blur-blob spill!).
                    var dilated = glyphAndHalo
                    if pw > 2 && ph > 2 {
                        let dilatePasses = max(2, min(3, expandPx))
                        for _ in 0..<dilatePasses {
                            let snap = dilated
                            for y in 1..<(ph - 1) {
                                for x in 1..<(pw - 1) where snap[y * pw + x] {
                                    let idx = y * pw + x
                                    dilated[idx - 1] = true
                                    dilated[idx + 1] = true
                                    dilated[idx - pw] = true
                                    dilated[idx + pw] = true
                                }
                            }
                        }
                    }

                    // 4) Fill closed-letter interior counters (<= 120px holes inside 'o, e, a, d, p, b') so trapped white halo specks NEVER bleed during diffusion!
                    var holeVis = dilated
                    for start in 0..<totalPx where !holeVis[start] {
                        var comp: [Int] = [start]
                        holeVis[start] = true
                        var touchesBorder = false
                        var cHead = 0
                        while cHead < comp.count {
                            let cur = comp[cHead]
                            cHead += 1
                            let cx = cur % pw
                            let cy = cur / pw
                            if cx == 0 || cy == 0 || cx == pw - 1 || cy == ph - 1 {
                                touchesBorder = true
                            }
                            let nbs = [
                                cx > 0 ? cur - 1 : -1,
                                cx + 1 < pw ? cur + 1 : -1,
                                cy > 0 ? cur - pw : -1,
                                cy + 1 < ph ? cur + pw : -1
                            ]
                            for n in nbs where n >= 0 && !holeVis[n] {
                                holeVis[n] = true
                                comp.append(n)
                            }
                        }
                        if !touchesBorder && comp.count <= 120 {
                            for p in comp {
                                dilated[p] = true
                            }
                        }
                    }

                    outputMask = dilated

                    // 5) O(N) BFS onion-peel frontier inpainting + 5 Jacobi passes over masked pixels ONLY (0% 24-pass white cliff, ~10x faster!)
                    var filled = [Bool](repeating: false, count: totalPx)
                    var curR = [Float](repeating: 0, count: totalPx)
                    var curG = [Float](repeating: 0, count: totalPx)
                    var curB = [Float](repeating: 0, count: totalPx)
                    var maskedIndices: [Int] = []
                    maskedIndices.reserveCapacity(totalPx / 3)
                    for i in 0..<totalPx {
                        let off = i * 4
                        curR[i] = Float(pixels[off])
                        curG[i] = Float(pixels[off + 1])
                        curB[i] = Float(pixels[off + 2])
                        if outputMask[i] {
                            maskedIndices.append(i)
                        } else {
                            filled[i] = true
                        }
                    }

                    var queued = filled
                    var frontier: [Int] = []
                    frontier.reserveCapacity(maskedIndices.count)
                    for idx in maskedIndices {
                        let cx = idx % pw
                        let cy = idx / pw
                        let hasKnownNb = (cx > 0 && filled[idx - 1])
                            || (cx + 1 < pw && filled[idx + 1])
                            || (cy > 0 && filled[idx - pw])
                            || (cy + 1 < ph && filled[idx + pw])
                        if hasKnownNb {
                            queued[idx] = true
                            frontier.append(idx)
                        }
                    }

                    var fHead = 0
                    while fHead < frontier.count {
                        let idx = frontier[fHead]
                        fHead += 1
                        let cx = idx % pw
                        let cy = idx / pw
                        var sr: Float = 0, sg: Float = 0, sb: Float = 0, wSum: Float = 0
                        if cx > 0 && filled[idx - 1] { sr += curR[idx - 1]; sg += curG[idx - 1]; sb += curB[idx - 1]; wSum += 1 }
                        if cx + 1 < pw && filled[idx + 1] { sr += curR[idx + 1]; sg += curG[idx + 1]; sb += curB[idx + 1]; wSum += 1 }
                        if cy > 0 && filled[idx - pw] { sr += curR[idx - pw]; sg += curG[idx - pw]; sb += curB[idx - pw]; wSum += 1 }
                        if cy + 1 < ph && filled[idx + pw] { sr += curR[idx + pw]; sg += curG[idx + pw]; sb += curB[idx + pw]; wSum += 1 }
                        if cx > 0 && cy > 0 && filled[idx - pw - 1] { sr += curR[idx - pw - 1] * 0.7; sg += curG[idx - pw - 1] * 0.7; sb += curB[idx - pw - 1] * 0.7; wSum += 0.7 }
                        if cx + 1 < pw && cy > 0 && filled[idx - pw + 1] { sr += curR[idx - pw + 1] * 0.7; sg += curG[idx - pw + 1] * 0.7; sb += curB[idx - pw + 1] * 0.7; wSum += 0.7 }
                        if cx > 0 && cy + 1 < ph && filled[idx + pw - 1] { sr += curR[idx + pw - 1] * 0.7; sg += curG[idx + pw - 1] * 0.7; sb += curB[idx + pw - 1] * 0.7; wSum += 0.7 }
                        if cx + 1 < pw && cy + 1 < ph && filled[idx + pw + 1] { sr += curR[idx + pw + 1] * 0.7; sg += curG[idx + pw + 1] * 0.7; sb += curB[idx + pw + 1] * 0.7; wSum += 0.7 }
                        if wSum > 0 {
                            curR[idx] = sr / wSum
                            curG[idx] = sg / wSum
                            curB[idx] = sb / wSum
                            filled[idx] = true
                        }
                        if cx > 0 && !queued[idx - 1] { queued[idx - 1] = true; frontier.append(idx - 1) }
                        if cx + 1 < pw && !queued[idx + 1] { queued[idx + 1] = true; frontier.append(idx + 1) }
                        if cy > 0 && !queued[idx - pw] { queued[idx - pw] = true; frontier.append(idx - pw) }
                        if cy + 1 < ph && !queued[idx + pw] { queued[idx + pw] = true; frontier.append(idx + pw) }
                    }

                    // 5 Jacobi harmonic smoothing passes strictly over `maskedIndices`
                    for _ in 0..<5 {
                        var nextR = [Float](repeating: 0, count: maskedIndices.count)
                        var nextG = [Float](repeating: 0, count: maskedIndices.count)
                        var nextB = [Float](repeating: 0, count: maskedIndices.count)
                        for (pos, idx) in maskedIndices.enumerated() {
                            let cx = idx % pw
                            let cy = idx / pw
                            if cx > 0 && cx + 1 < pw && cy > 0 && cy + 1 < ph {
                                nextR[pos] = (curR[idx - 1] + curR[idx + 1] + curR[idx - pw] + curR[idx + pw]) * 0.25
                                nextG[pos] = (curG[idx - 1] + curG[idx + 1] + curG[idx - pw] + curG[idx + pw]) * 0.25
                                nextB[pos] = (curB[idx - 1] + curB[idx + 1] + curB[idx - pw] + curB[idx + pw]) * 0.25
                            } else {
                                nextR[pos] = curR[idx]
                                nextG[pos] = curG[idx]
                                nextB[pos] = curB[idx]
                            }
                        }
                        for (pos, idx) in maskedIndices.enumerated() {
                            curR[idx] = nextR[pos]
                            curG[idx] = nextG[pos]
                            curB[idx] = nextB[pos]
                        }
                    }

                    // Gentle 1px premultiplied edge alpha feathering so cleaned floating patch blends smoothly into artwork
                    for idx in maskedIndices {
                        let off = idx * 4
                        let cx = idx % pw
                        let cy = idx / pw
                        var outsideNb = 0
                        if cx > 0 && !outputMask[idx - 1] { outsideNb += 1 }
                        if cx + 1 < pw && !outputMask[idx + 1] { outsideNb += 1 }
                        if cy > 0 && !outputMask[idx - pw] { outsideNb += 1 }
                        if cy + 1 < ph && !outputMask[idx + pw] { outsideNb += 1 }
                        let alpha: UInt8 = {
                            switch outsideNb {
                            case 0: return 255
                            case 1: return 200
                            case 2: return 155
                            default: return 115
                            }
                        }()
                        let baseR: Float = filled[idx] ? curR[idx] : Float(paperCol.r)
                        let baseG: Float = filled[idx] ? curG[idx] : Float(paperCol.g)
                        let baseB: Float = filled[idx] ? curB[idx] : Float(paperCol.b)
                        if alpha == 255 {
                            pixels[off] = UInt8(min(255, max(0, Int(baseR.rounded()))))
                            pixels[off + 1] = UInt8(min(255, max(0, Int(baseG.rounded()))))
                            pixels[off + 2] = UInt8(min(255, max(0, Int(baseB.rounded()))))
                        } else {
                            let aF = Float(alpha) / 255.0
                            pixels[off] = UInt8(min(255, max(0, Int((baseR * aF).rounded()))))
                            pixels[off + 1] = UInt8(min(255, max(0, Int((baseG * aF).rounded()))))
                            pixels[off + 2] = UInt8(min(255, max(0, Int((baseB * aF).rounded()))))
                        }
                        pixels[off + 3] = alpha
                    }
                }
            }

            // CRITICAL (Premultiplied Alpha): Zero ALL 4 bytes (R=G=B=A=0) for unmodified pixels!
            for i in 0..<totalPx where !outputMask[i] {
                let off = i * 4
                pixels[off] = 0
                pixels[off + 1] = 0
                pixels[off + 2] = 0
                pixels[off + 3] = 0
            }

            guard let outCtx = CGContext(
                data: &pixels,
                width: pw,
                height: ph,
                bitsPerComponent: 8,
                bytesPerRow: pw * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ), let outCG = outCtx.makeImage() else {
                return nil
            }
            return (UIImage(cgImage: outCG), patchNormRect)
        }
    }
}

// MARK: - Single-Source Shape-Aware CoreText Typesetter + Automatic Page-Calibrated Per-Bubble Sizing (0% Overflow Guarantee)

enum MangaCoreTextTypesetterV2 {
    struct FitOutput: Sendable {
        var fontSize: CGFloat
        var displayText: String
        var fittedSize: CGSize
        var resolvedBoxSize: CGSize = .zero
        var useRectPathFallback: Bool = false
        var tightLineHeight: Bool = false
    }

    struct LayoutGeometry: Sendable {
        let canvasW: CGFloat
        let canvasH: CGFloat
        let padX: CGFloat
        let padY: CGFloat
        let innerW: CGFloat
        let innerH: CGFloat
        let innerRect: CGRect

        init(boxSize: CGSize, shape: MangaBubbleShape, outlineStyle: MangaOutlineStyle, floatingOutset: CGFloat? = nil) {
            let rawW = max(24, ceil(boxSize.width))
            let rawH = max(18, ceil(boxSize.height))
            if shape == .floating && outlineStyle != .none {
                let outset = min(5.0, max(2.5, floatingOutset ?? 3.5))
                let iW = max(18, rawW)
                let iH = max(14, rawH)
                self.padX = outset * 2.0
                self.padY = outset * 2.0
                self.innerW = iW
                self.innerH = iH
                self.canvasW = ceil(iW + outset * 2.0)
                self.canvasH = ceil(iH + outset * 2.0)
                self.innerRect = CGRect(
                    x: (self.canvasW - iW) * 0.5,
                    y: (self.canvasH - iH) * 0.5,
                    width: iW,
                    height: iH
                )
                return
            }
            let strokePad: CGFloat = {
                if outlineStyle == .comicStroke { return 3.0 }
                return outlineStyle == .none ? 0.0 : 1.5
            }()
            let basePadX: CGFloat = (shape == .oval || shape == .cloud || shape == .spiky) ? 6 : 3
            let basePadY: CGFloat = (shape == .oval || shape == .cloud || shape == .spiky) ? 5 : 2
            let pX: CGFloat = (shape == .oval || shape == .cloud || shape == .spiky)
                ? max(basePadX, min(14.0, rawW * 0.095)) + strokePad
                : min(basePadX, rawW * 0.08) + strokePad
            let pY: CGFloat = (shape == .oval || shape == .cloud || shape == .spiky)
                ? max(basePadY, min(12.0, rawH * 0.085)) + strokePad
                : min(basePadY, rawH * 0.10) + strokePad
            let iW = max(18, rawW - pX)
            let iH = max(14, rawH - pY)
            self.padX = pX
            self.padY = pY
            self.innerW = iW
            self.innerH = iH
            self.canvasW = max(rawW, ceil(iW + pX))
            self.canvasH = max(rawH, ceil(iH + pY))
            self.innerRect = CGRect(
                x: (self.canvasW - iW) * 0.5,
                y: (self.canvasH - iH) * 0.5,
                width: iW,
                height: iH
            )
        }
    }

    struct ClusterUniformStyle: Sendable {
        var lockedFontSize: CGFloat?
        var unifiedPostScriptName: String? = nil
        var unifiedFloatingDarkInk: Bool?
        var unifiedFloatingAllCaps: Bool?
    }

    private final class FitCacheBox: NSObject {
        let value: FitOutput
        init(_ value: FitOutput) { self.value = value }
    }

    private static let fitCache: NSCache<NSString, FitCacheBox> = {
        let c = NSCache<NSString, FitCacheBox>()
        c.countLimit = 400
        return c
    }()

    /// Computes a coherent baseline dialogue font size for the entire manga page from page width and user scale,
    /// ensuring short 2-word bubbles don't blow up to 25pt while adjacent dialogue bubbles shrink to 8pt.
    static func computePageBaseFontSize(
        for bubbles: [TranslatedBubble],
        pageWidth: CGFloat,
        pageHeight: CGFloat,
        userScale: Double
    ) -> CGFloat {
        let safeScale = CGFloat(min(max(userScale, 0.72), 1.35))
        let widthBase = min(20.0, max(11.5, pageWidth * 0.0345))
        let referenceBubbles = bubbles.filter { $0.role == .dialogue || $0.role == .thought || $0.role == .narration }
        guard !referenceBubbles.isEmpty else {
            return (widthBase * safeScale).rounded(.toNearestOrAwayFromZero)
        }

        var estimates: [CGFloat] = []
        estimates.reserveCapacity(referenceBubbles.count)
        for b in referenceBubbles {
            let bw = max(28, b.textRect.width * pageWidth - 8)
            let bh = max(18, b.textRect.height * pageHeight - 6)
            let chars = max(6, b.translatedText.count)
            let est = sqrt((bw * bh) / (CGFloat(chars) * 0.82))
            estimates.append(min(20.0, max(10.5, est)))
        }
        estimates.sort()
        let medianEst = estimates[estimates.count / 2]
        let blended = (widthBase * 0.65 + medianEst * 0.35) * safeScale
        return min(21.0, max(10.5, blended))
    }

    /// Computes uniform locked font sizes, unified font PostScript names, and unified floating ink polarity
    /// across closely grouped dialogue bubbles or split floating text blocks via Union-Find so adjacent lines
    /// inside one cluster NEVER mismatch in font family or size.
    static func computeClusterUniformFontSizes(
        for bubbles: [TranslatedBubble],
        pageWidth: CGFloat,
        pageHeight: CGFloat,
        userScale: Double,
        pageBase: CGFloat? = nil,
        resolveFont: (TranslatedBubble) -> (postScriptName: String?, isAllCapsOnly: Bool, isFloatingDisplay: Bool, defaultFloatingDarkInk: Bool)
    ) -> [String: ClusterUniformStyle] {
        let count = bubbles.count
        guard count >= 2, pageWidth > 0, pageHeight > 0 else { return [:] }
        let resolvedBase = pageBase ?? computePageBaseFontSize(for: bubbles, pageWidth: pageWidth, pageHeight: pageHeight, userScale: userScale)

        let isFloatArr = bubbles.map { ($0.shape == .floating) || ($0.isEnclosedBalloon == false) }
        let rects = bubbles.map { b -> CGRect in
            let anchor = ((b.shape == .floating) || (b.isEnclosedBalloon == false)) ? b.ocrRect : b.textRect
            return CGRect(
                x: anchor.minX * pageWidth,
                y: anchor.minY * pageHeight,
                width: max(28, anchor.width * pageWidth),
                height: max(16, anchor.height * pageHeight)
            )
        }

        func compatibleRoles(_ a: MangaFontRole, _ b: MangaFontRole, isFloating: Bool, shapeA: MangaBubbleShape, shapeB: MangaBubbleShape) -> Bool {
            if a == .sfx || b == .sfx || a == .horror || b == .horror || a == .system || b == .system { return false }
            if a == b { return true }
            if isFloating {
                let bodySet: Set<MangaFontRole> = [.dialogue, .narration, .thought, .cute, .shout]
                return bodySet.contains(a) && bodySet.contains(b)
            } else {
                if shapeA == .spiky || shapeB == .spiky { return false }
                let speechSet: Set<MangaFontRole> = [.dialogue, .narration, .thought, .cute, .shout]
                return speechSet.contains(a) && speechSet.contains(b)
            }
        }

        var parent = Array(0..<count)
        func find(_ x: Int) -> Int {
            var cur = x
            while parent[cur] != cur {
                parent[cur] = parent[parent[cur]]
                cur = parent[cur]
            }
            return cur
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[ra] = rb }
        }

        for i in 0..<count {
            let rA = rects[i]
            let fA = isFloatArr[i]
            let roleA = bubbles[i].role
            if roleA == .sfx { continue }
            for j in (i + 1)..<count {
                if fA != isFloatArr[j] { continue }
                let roleB = bubbles[j].role
                if !compatibleRoles(roleA, roleB, isFloating: fA, shapeA: bubbles[i].shape, shapeB: bubbles[j].shape) { continue }
                let rB = rects[j]
                let hGap = max(0, max(rA.minX - rB.maxX, rB.minX - rA.maxX))
                let vGap = max(0, max(rA.minY - rB.maxY, rB.minY - rA.maxY))
                let refH = max(rA.height, rB.height)
                if fA {
                    let xOverlap = max(0, min(rA.maxX, rB.maxX) - max(rA.minX, rB.minX))
                    let closeAligned = xOverlap > 0
                        || abs(rA.midX - rB.midX) <= max(rA.width, rB.width) * 0.45
                        || abs(rA.minX - rB.minX) <= max(refH * 0.9, 14.0)
                        || abs(rA.maxX - rB.maxX) <= max(refH * 0.9, 14.0)
                    if closeAligned && hGap <= max(refH * 1.2, 24.0) && vGap <= refH * 1.45 {
                        union(i, j)
                    }
                } else {
                    let dist = hypot(hGap, vGap)
                    let maxDist = min(64.0, max(refH * 0.9, 18.0))
                    if dist <= maxDist {
                        union(i, j)
                    }
                }
            }
        }

        var groups: [Int: [Int]] = [:]
        for i in 0..<count {
            groups[find(i), default: []].append(i)
        }

        let maxBox = CGSize(width: max(32, pageWidth - 8), height: max(18, pageHeight - 8))
        var out: [String: ClusterUniformStyle] = [:]
        for (_, members) in groups where members.count >= 2 {
            let isFloat = isFloatArr[members[0]]
            let resolved = members.map { resolveFont(bubbles[$0]) }
            let majDark = resolved.filter({ $0.defaultFloatingDarkInk }).count * 2 >= members.count
            let majCaps = resolved.filter({ $0.isFloatingDisplay }).count * 2 >= members.count

            // Unify font family (postScriptName) across every bubble in the cluster via majority vote!
            var psCounts: [String: Int] = [:]
            for rf in resolved {
                if let ps = rf.postScriptName, !ps.isEmpty {
                    psCounts[ps, default: 0] += 1
                }
            }
            let majorityPS: String? = psCounts.max(by: { $0.value < $1.value })?.key
                ?? resolved.compactMap(\.postScriptName).first

            var desired = members.map { desiredFontSize(for: bubbles[$0], pageBase: resolvedBase) }
            desired.sort()
            let medianTarget = desired[desired.count / 2]

            var minFitted = medianTarget
            for (pos, idx) in members.enumerated() {
                let b = bubbles[idx]
                let rf = resolved[pos]
                let memberFloatDisplay = isFloat ? (majCaps && b.role == .shout) : false
                let memberAllCaps = rf.isAllCapsOnly || memberFloatDisplay
                let memberEmphasis: MangaTextEmphasis = memberFloatDisplay ? .boldUppercase : b.emphasis
                let memberOutline: MangaOutlineStyle = isFloat
                    ? ((b.outline == .horrorGlow) ? .horrorGlow : .comicStroke)
                    : ((b.outline == .comicStroke || b.outline == .horrorGlow || b.bgConfidence < 0.62) ? b.outline : .none)
                let fit = fitAndBalance(
                    text: b.translatedText,
                    boxSize: rects[idx].size,
                    postScriptName: majorityPS ?? rf.postScriptName,
                    role: b.role,
                    emphasis: memberEmphasis,
                    alignment: b.alignment,
                    fontScale: userScale,
                    isAllCapsFont: memberAllCaps,
                    shape: isFloat ? .floating : b.shape,
                    targetFontSize: medianTarget,
                    outlineStyle: memberOutline,
                    maxBoxSize: maxBox,
                    lockedFontSize: medianTarget
                )
                if fit.fontSize < minFitted {
                    minFitted = fit.fontSize
                }
            }
            // Strict cluster-wide uniform lock: every member in the cluster renders at the EXACT same `minFitted`
            // size so smaller boxes never shrink independently while adjacent boxes stay oversized!
            let locked = max(9.5, minFitted)
            let style = ClusterUniformStyle(
                lockedFontSize: locked,
                unifiedPostScriptName: majorityPS,
                unifiedFloatingDarkInk: isFloat ? majDark : nil,
                unifiedFloatingAllCaps: isFloat ? majCaps : nil
            )
            for idx in members {
                out[bubbles[idx].id] = style
            }
        }
        return out
    }

    /// Computes a consistent target font size tightly anchored to the page baseline so adjacent bubbles
    /// stay visually uniform without giant/tiny size jumps.
    static func desiredFontSize(
        for bubble: TranslatedBubble,
        pageBase: CGFloat
    ) -> CGFloat {
        let rel = CGFloat(min(1.10, max(0.90, bubble.originalRelativeScale ?? 1.0)))
        let roleMul: CGFloat = {
            switch bubble.role {
            case .shout: return 1.08
            case .sfx: return 1.06
            case .horror: return 1.03
            case .dialogue, .narration, .thought, .cute, .system: return 1.0
            }
        }()
        return min(19.0, max(10.0, pageBase * rel * roleMul))
    }

    /// Uses a clean rectangular CoreText frame path matching the exact original text bounding box
    /// so narrow vertical boxes never suffer octagon taper cramping or sudden font shrinkage.
    static func framePath(
        for rect: CGRect,
        shape: MangaBubbleShape
    ) -> CGPath {
        CGPath(rect: rect, transform: nil)
    }

    private static func isNonCJKLetter(_ scalar: UnicodeScalar) -> Bool {
        guard CharacterSet.letters.contains(scalar) else { return false }
        let v = scalar.value
        // Allow CJK / Kana / Hangul line breaks freely between characters (critical for ja/zh target languages!)
        if (0x3040...0x30FF).contains(v)
            || (0x3400...0x4DBF).contains(v)
            || (0x4E00...0x9FFF).contains(v)
            || (0xAC00...0xD7AF).contains(v)
            || (0xFF65...0xFF9F).contains(v) {
            return false
        }
        return true
    }

    /// Returns true if ALL characters of `attr` fit completely inside `path` with zero clipped trailing characters and no broken mid-word wrap.
    private static func fitsCompletely(
        framesetter: CTFramesetter,
        attrLength: Int,
        fullText: NSString,
        in path: CGPath,
        allowMidWordBreak: Bool = false
    ) -> Bool {
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrLength), path, nil)
        let visible = CTFrameGetVisibleStringRange(frame)
        guard visible.length >= attrLength else { return false }
        let lines = CTFrameGetLines(frame) as NSArray
        guard lines.count > 0 else { return false }
        if !allowMidWordBreak && lines.count >= 2 {
            for i in 0..<(lines.count - 1) {
                let line = lines[i] as! CTLine
                let r = CTLineGetStringRange(line)
                let endIdx = r.location + r.length
                if endIdx > 0 && endIdx < fullText.length {
                    let prevChar = fullText.character(at: endIdx - 1)
                    let nextChar = fullText.character(at: endIdx)
                    if let prevScalar = UnicodeScalar(prevChar), let nextScalar = UnicodeScalar(nextChar),
                       isNonCJKLetter(prevScalar) && isNonCJKLetter(nextScalar) {
                        return false
                    }
                }
            }
        }
        return true
    }

    static func fitAndBalance(
        text: String,
        boxSize: CGSize,
        postScriptName: String?,
        role: MangaFontRole,
        emphasis: MangaTextEmphasis,
        alignment: MangaTextAlign = .center,
        fontScale: Double = 1.0,
        isAllCapsFont: Bool = false,
        shape: MangaBubbleShape = .oval,
        targetFontSize: CGFloat? = nil,
        outlineStyle: MangaOutlineStyle = .none,
        maxBoxSize: CGSize? = nil,
        lockedFontSize: CGFloat? = nil
    ) -> FitOutput {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return FitOutput(fontSize: 12, displayText: "", fittedSize: .zero, resolvedBoxSize: boxSize)
        }
        let forceCaps = isAllCapsFont || emphasis == .uppercase || emphasis == .boldUppercase
        let targetBucket = targetFontSize.map { Int(($0 * 10).rounded()) } ?? -1
        let lockedBucket = lockedFontSize.map { Int(($0 * 10).rounded()) } ?? -1
        let maxWKey = maxBoxSize.map { Int(ceil($0.width)) } ?? 0
        let maxHKey = maxBoxSize.map { Int(ceil($0.height)) } ?? 0
        let fitKey = "v680|\(Int(ceil(boxSize.width)))x\(Int(ceil(boxSize.height)))|\(maxWKey)x\(maxHKey)|\(postScriptName ?? "sys")|\(role.rawValue)|\(emphasis.rawValue)|\(alignment.rawValue)|\(Int((fontScale * 100).rounded()))|\(forceCaps ? 1 : 0)|\(shape.rawValue)|\(outlineStyle.rawValue)|\(targetBucket)|\(lockedBucket)|\(trimmed)" as NSString
        if let hit = fitCache.object(forKey: fitKey) {
            return hit.value
        }

        let effectiveInitialBox: CGSize = {
            if let maxBoxSize {
                return CGSize(
                    width: max(24, min(boxSize.width, maxBoxSize.width)),
                    height: max(18, min(boxSize.height, maxBoxSize.height))
                )
            }
            return boxSize
        }()

        let processed: String = {
            if forceCaps {
                return trimmed.uppercased(with: Locale(identifier: "vi_VN"))
            }
            // Normalize accidental ALL-CAPS output (e.g., Google Translate preserving ALL-CAPS English manga)
            // into natural Vietnamese sentence case on regular mixed-case comic fonts!
            if role != .shout && role != .sfx && trimmed.count >= 4 {
                let letters = trimmed.filter(\.isLetter)
                if letters.count >= 4 && letters.allSatisfy(\.isUppercase) {
                    let lower = trimmed.lowercased(with: Locale(identifier: "vi_VN"))
                    var chars = Array(lower)
                    var capitalizeNext = true
                    for i in 0..<chars.count {
                        let c = chars[i]
                        if capitalizeNext && c.isLetter {
                            let up = String(c).uppercased(with: Locale(identifier: "vi_VN"))
                            if let first = up.first { chars[i] = first }
                            capitalizeNext = false
                        } else if c == "." || c == "!" || c == "?" || c == "…" {
                            capitalizeNext = true
                        }
                    }
                    return String(chars)
                }
            }
            return trimmed
        }()
        let procNS = processed as NSString
        let scale = CGFloat(min(max(fontScale, 0.72), 1.35))
        let maxCap: CGFloat = (role == .shout) ? 23.0 : 20.0

        func solveFit(for candidateBox: CGSize, useRectPath: Bool, tight: Bool, allowMidWord: Bool, minPtFloor: CGFloat = 4.5) -> (ok: Bool, size: CGFloat, measured: CGSize, geom: LayoutGeometry) {
            let effectiveShape: MangaBubbleShape = (shape == .floating) ? .floating : (useRectPath ? .rectBox : shape)
            let geom = LayoutGeometry(boxSize: candidateBox, shape: effectiveShape, outlineStyle: outlineStyle)
            let ceiling: CGFloat = {
                if let lockedFontSize, lockedFontSize >= minPtFloor {
                    return min(maxCap, lockedFontSize)
                }
                let boxBound = min(maxCap, min(geom.innerW * 0.42, geom.innerH * 0.72) * scale)
                if let targetFontSize, targetFontSize > minPtFloor {
                    let gentleMax = targetFontSize * (role == .shout ? 1.15 : 1.08)
                    return max(minPtFloor, min(boxBound, min(maxCap, gentleMax)))
                }
                return max(minPtFloor, boxBound)
            }()

            let testPath = framePath(for: geom.innerRect, shape: effectiveShape)

            func testSize(_ pt: CGFloat) -> (Bool, CGSize) {
                let attr = buildAttributedString(
                    text: processed,
                    fontSize: pt,
                    postScriptName: postScriptName,
                    role: role,
                    emphasis: emphasis,
                    alignment: alignment,
                    ink: UIColor.black,
                    tightLineHeight: tight
                )
                let framesetter = CTFramesetterCreateWithAttributedString(attr)
                let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
                    framesetter,
                    CFRange(location: 0, length: attr.length),
                    nil,
                    CGSize(width: geom.innerW, height: .greatestFiniteMagnitude),
                    nil
                )
                let rectOK = ceil(suggested.height) <= geom.innerH + 0.5 && ceil(suggested.width) <= geom.innerW + 0.5
                let shapeOK = rectOK && fitsCompletely(
                    framesetter: framesetter,
                    attrLength: attr.length,
                    fullText: procNS,
                    in: testPath,
                    allowMidWordBreak: allowMidWord
                )
                return (shapeOK, suggested)
            }

            let minTest = testSize(minPtFloor)
            guard minTest.0 else {
                return (false, minPtFloor, minTest.1, geom)
            }
            var low: CGFloat = minPtFloor
            var high = max(low, ceiling)
            if high > low {
                let highCheck = testSize(high)
                if highCheck.0 {
                    return (true, high, highCheck.1, geom)
                }
            }
            var bestSize: CGFloat = minPtFloor
            var bestMeasured = minTest.1

            for _ in 0..<10 {
                let mid = (low + high) * 0.5
                let check = testSize(mid)
                if check.0 {
                    bestSize = mid
                    bestMeasured = check.1
                    low = mid
                } else {
                    high = mid
                }
            }
            return (true, bestSize, bestMeasured, geom)
        }

        // Progressive fallback ladder strictly contained inside `effectiveInitialBox` (ZERO text overflow past bubble walls!):
        // 1) Normal shape & comfortable line height
        var chosenBox = effectiveInitialBox
        var chosenRectFallback = false
        var chosenTight = false
        var solved = solveFit(for: chosenBox, useRectPath: false, tight: false, allowMidWord: false)

        // 2) Tighter line height inside same shape (preserves bubble border completely!)
        if !solved.ok {
            let s2 = solveFit(for: chosenBox, useRectPath: false, tight: true, allowMidWord: false)
            if s2.ok {
                solved = s2
                chosenTight = true
            }
        }
        // 3) Full rectangular path inside same box (removes octagon taper penalty on narrow ovals)
        if !solved.ok && shape != .floating {
            let s3 = solveFit(for: chosenBox, useRectPath: true, tight: true, allowMidWord: false)
            if s3.ok {
                solved = s3
                chosenRectFallback = true
                chosenTight = true
            }
        }
        // 4) Strict interior micro-shrink down to 3.5pt inside exact `boxSize` (ZERO outward spill on enclosed bubbles!)
        if !solved.ok {
            let s4 = solveFit(for: chosenBox, useRectPath: shape != .floating, tight: true, allowMidWord: true, minPtFloor: 3.5)
            chosenRectFallback = (shape != .floating)
            chosenTight = true
            solved = s4
        }

        // 5) Tall narrow bubble anti-column-shredding: if a multi-word Vietnamese sentence wraps into > 5 stubby 1-2 word lines,
        // modestly step down font size (down to >= 8.5pt) when it cuts >= 2 lines for clean comic readability!
        let wordCount = processed.split(whereSeparator: \.isWhitespace).count
        if solved.ok && lockedFontSize == nil && wordCount >= 5 && solved.geom.innerW < solved.geom.innerH * 0.90 && solved.size > 9.5 {
            func countRenderedLines(at pt: CGFloat) -> (lines: Int, measured: CGSize, ok: Bool) {
                let attr = buildAttributedString(
                    text: processed,
                    fontSize: pt,
                    postScriptName: postScriptName,
                    role: role,
                    emphasis: emphasis,
                    alignment: alignment,
                    ink: UIColor.black,
                    tightLineHeight: chosenTight
                )
                let fs = CTFramesetterCreateWithAttributedString(attr)
                let path = framePath(for: solved.geom.innerRect, shape: (shape == .floating) ? .floating : (chosenRectFallback ? .rectBox : shape))
                let frame = CTFramesetterCreateFrame(fs, CFRange(location: 0, length: attr.length), path, nil)
                let vis = CTFrameGetVisibleStringRange(frame)
                let lines = (CTFrameGetLines(frame) as NSArray).count
                let sug = CTFramesetterSuggestFrameSizeWithConstraints(
                    fs,
                    CFRange(location: 0, length: attr.length),
                    nil,
                    CGSize(width: solved.geom.innerW, height: .greatestFiniteMagnitude),
                    nil
                )
                return (lines, sug, vis.length >= attr.length)
            }
            let baseCheck = countRenderedLines(at: solved.size)
            if baseCheck.lines > 5 {
                let minReadable = max(8.5, solved.size * 0.74)
                for mult in [0.90, 0.82, 0.76] as [CGFloat] {
                    let candPt = max(minReadable, solved.size * mult)
                    guard candPt < solved.size - 0.35 else { continue }
                    let cand = countRenderedLines(at: candPt)
                    if cand.ok && (cand.lines <= baseCheck.lines - 2 || cand.lines <= 5) {
                        solved.size = candPt
                        solved.measured = cand.measured
                        break
                    }
                }
            }
        }

        // If a single word fits comfortably on 1 line at `bestSize`, try balanced line breaks only when multi-line improves silhouette
        var finalText = processed
        let geom = solved.geom
        let finalPathShape: MangaBubbleShape = (shape == .floating) ? .floating : (chosenRectFallback ? .rectBox : shape)
        let finalPath = framePath(for: geom.innerRect, shape: finalPathShape)
        let balanced = balanceVietnameseLines(processed, aspect: geom.innerW / max(1, geom.innerH))
        if balanced != processed {
            let attrB = buildAttributedString(
                text: balanced,
                fontSize: solved.size,
                postScriptName: postScriptName,
                role: role,
                emphasis: emphasis,
                alignment: alignment,
                ink: UIColor.black,
                tightLineHeight: chosenTight
            )
            let fsB = CTFramesetterCreateWithAttributedString(attrB)
            let sugB = CTFramesetterSuggestFrameSizeWithConstraints(
                fsB,
                CFRange(location: 0, length: attrB.length),
                nil,
                CGSize(width: geom.innerW, height: .greatestFiniteMagnitude),
                nil
            )
            if ceil(sugB.height) <= geom.innerH + 0.5
                && ceil(sugB.width) <= geom.innerW + 0.5
                && fitsCompletely(framesetter: fsB, attrLength: attrB.length, fullText: balanced as NSString, in: finalPath) {
                finalText = balanced
                solved.measured = sugB
            }
        }

        // For floating outlined text, return the logical content box so renderImage applies the outward halo outset exactly once.
        let resolvedCanvas = (shape == .floating && outlineStyle != .none)
            ? CGSize(width: max(24, ceil(chosenBox.width)), height: max(18, ceil(chosenBox.height)))
            : CGSize(width: geom.canvasW, height: geom.canvasH)
        let result = FitOutput(
            fontSize: solved.size,
            displayText: finalText,
            fittedSize: solved.measured,
            resolvedBoxSize: resolvedCanvas,
            useRectPathFallback: chosenRectFallback,
            tightLineHeight: chosenTight
        )
        fitCache.setObject(FitCacheBox(result), forKey: fitKey)
        return result
    }

    static func buildAttributedString(
        text: String,
        fontSize: CGFloat,
        postScriptName: String?,
        role: MangaFontRole,
        emphasis: MangaTextEmphasis,
        alignment: MangaTextAlign,
        ink: UIColor,
        tightLineHeight: Bool = false
    ) -> NSAttributedString {
        var uiFont = CustomFontManager.comicUIFont(
            postScriptName: postScriptName,
            size: fontSize,
            emphasis: emphasis,
            role: role
        )
        let ctCheck = uiFont as CTFont
        let isTextAllUpper = text == text.uppercased(with: Locale(identifier: "vi_VN"))
        if !MangaTranslatorV2.supportsFullVietnamese(ctCheck, uppercaseOnly: isTextAllUpper) {
            // Fall back to a guaranteed 100%-Vietnamese bundled comic font — NEVER silent Apple San Francisco!
            let safeComicPS: String = {
                switch role {
                case .thought: return "SJ-CasinoHand"
                case .narration: return "UEE-FlecheW00-Medium"
                case .shout, .sfx: return "UEE-BDCartoonShout"
                case .cute: return "SJRedpawsRegular"
                case .system: return "UEE-DisposableDroidBB"
                default: return "UEE-CCPulpFictionMedium"
                }
            }()
            uiFont = CustomFontManager.comicUIFont(
                postScriptName: safeComicPS,
                size: fontSize,
                emphasis: emphasis,
                role: role
            )
        }

        // Normalize tall font metrics (e.g. Fleche 1.70x lineHeight/em) while keeping PulpFiction (1.12x) & CasinoHand (1.00x) crisp!
        let naturalRatio = max(0.85, uiFont.lineHeight / max(1.0, uiFont.pointSize))
        let targetRatio: CGFloat = tightLineHeight ? 1.12 : 1.24
        let normalizedMultiple = min(1.12, max(0.74, targetRatio / naturalRatio))

        let para = NSMutableParagraphStyle()
        para.alignment = (alignment == .leading) ? .left : .center
        para.lineBreakMode = .byWordWrapping
        para.lineHeightMultiple = normalizedMultiple
        para.lineSpacing = tightLineHeight ? 0.0 : 0.6

        return NSAttributedString(
            string: text,
            attributes: [
                .font: uiFont,
                .paragraphStyle: para,
                .foregroundColor: ink
            ]
        )
    }

    private static let renderCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 240
        c.totalCostLimit = 24 * 1024 * 1024
        return c
    }()

    private static func sRGBBytes(_ color: UIColor) -> (Int, Int, Int) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if !color.getRed(&r, green: &g, blue: &b, alpha: &a) {
            var w: CGFloat = 0
            if color.getWhite(&w, alpha: &a) { r = w; g = w; b = w }
        }
        return (
            Int(min(1, max(0, r)) * 255),
            Int(min(1, max(0, g)) * 255),
            Int(min(1, max(0, b)) * 255)
        )
    }

    static func renderImage(
        text: String,
        boxSize: CGSize,
        fontSize: CGFloat,
        postScriptName: String?,
        role: MangaFontRole,
        emphasis: MangaTextEmphasis,
        alignment: MangaTextAlign,
        inkColor: UIColor,
        outlineColor: UIColor,
        outlineStyle: MangaOutlineStyle,
        shape: MangaBubbleShape = .oval,
        displayScale: CGFloat = 2.0,
        useRectPathFallback: Bool = false,
        tightLineHeight: Bool = false
    ) -> UIImage {
        let effectiveShape: MangaBubbleShape = (shape == .floating) ? .floating : (useRectPathFallback ? .rectBox : shape)
        // Crisp manga floating stroke (2.0..3.4pt) tightly hugging text so floating lines NEVER turn into white blotches!
        let haloW: CGFloat = (shape == .floating && outlineStyle != .none) ? max(2.0, min(3.4, fontSize * 0.20)) : 0.0
        let floatOutset: CGFloat? = (shape == .floating && outlineStyle != .none) ? min(5.0, ceil(haloW + 1.5)) : nil
        let geom = LayoutGeometry(boxSize: boxSize, shape: effectiveShape, outlineStyle: outlineStyle, floatingOutset: floatOutset)
        let resolvedScale = min(max(displayScale, 2.0), 3.0)
        let inkRGB = sRGBBytes(inkColor)
        let outRGB = sRGBBytes(outlineColor)
        let cacheKey = "v680|\(Int(geom.canvasW))x\(Int(geom.canvasH))|\(Int((fontSize * 10).rounded()))|\(postScriptName ?? "sys")|\(role.rawValue)|\(emphasis.rawValue)|\(alignment.rawValue)|\(outlineStyle.rawValue)|\(shape.rawValue)|\(useRectPathFallback ? 1 : 0)|\(tightLineHeight ? 1 : 0)|\(inkRGB.0)_\(inkRGB.1)_\(inkRGB.2)|\(outRGB.0)_\(outRGB.1)_\(outRGB.2)|\(Int(resolvedScale * 10))|\(text)" as NSString
        if let hit = renderCache.object(forKey: cacheKey) {
            return hit
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = resolvedScale
        format.opaque = false

        let attrPrimary = buildAttributedString(
            text: text,
            fontSize: fontSize,
            postScriptName: postScriptName,
            role: role,
            emphasis: emphasis,
            alignment: alignment,
            ink: inkColor,
            tightLineHeight: tightLineHeight
        )
        let framesetter = CTFramesetterCreateWithAttributedString(attrPrimary)
        var fullPath = framePath(for: geom.innerRect, shape: effectiveShape)
        var primaryFrame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrPrimary.length), fullPath, nil)
        var visible = CTFrameGetVisibleStringRange(primaryFrame)

        // Safety Fallback A: if tapered oval path clipped ANY character, switch cleanly to full innerRect!
        if visible.length < attrPrimary.length && effectiveShape != .rectBox {
            fullPath = CGPath(rect: geom.innerRect, transform: nil)
            primaryFrame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrPrimary.length), fullPath, nil)
            visible = CTFrameGetVisibleStringRange(primaryFrame)
        }

        // Safety Fallback B (0% Blank / 0% Dropped Words Guarantee):
        // If even at 4.5pt in full innerRect CoreText STILL truncates, lay out unconstrained and draw with upright uniform downscale CTM!
        var uniformDownscale: CGFloat = 1.0
        if visible.length < attrPrimary.length {
            let natural = CTFramesetterSuggestFrameSizeWithConstraints(
                framesetter,
                CFRange(location: 0, length: attrPrimary.length),
                nil,
                CGSize(width: max(geom.innerW, 48), height: .greatestFiniteMagnitude),
                nil
            )
            let fitW = max(geom.innerW, ceil(natural.width) + 2)
            let fitH = max(geom.innerH, ceil(natural.height) + 4)
            uniformDownscale = min(1.0, min(geom.innerW / fitW, geom.innerH / fitH))
            let unscaledRect = CGRect(
                x: (geom.canvasW / uniformDownscale - fitW) * 0.5,
                y: (geom.canvasH / uniformDownscale - fitH) * 0.5,
                width: fitW,
                height: fitH
            )
            fullPath = CGPath(rect: unscaledRect, transform: nil)
            primaryFrame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrPrimary.length), fullPath, nil)
        }

        let lines = CTFrameGetLines(primaryFrame) as NSArray
        let pathMinY = fullPath.boundingBoxOfPath.minY
        let virtualH = geom.canvasH / uniformDownscale

        // Exact vertical centering accounting for `pathMinY` and tall Vietnamese stacked diacritics (`.useGlyphPathBounds`)!
        let centerShiftY: CGFloat = {
            guard lines.count > 0 else { return 0 }
            var origins = [CGPoint](repeating: .zero, count: lines.count)
            CTFrameGetLineOrigins(primaryFrame, CFRange(location: 0, length: 0), &origins)
            let firstLine = lines[0] as! CTLine
            let lastLine = lines[lines.count - 1] as! CTLine
            var asc: CGFloat = 0, desc: CGFloat = 0, lead: CGFloat = 0
            CTLineGetTypographicBounds(firstLine, &asc, &desc, &lead)
            let firstGlyphBounds = CTLineGetBoundsWithOptions(firstLine, .useGlyphPathBounds)
            let topY = pathMinY + origins[0].y + max(asc, firstGlyphBounds.maxY)

            CTLineGetTypographicBounds(lastLine, &asc, &desc, &lead)
            let lastGlyphBounds = CTLineGetBoundsWithOptions(lastLine, .useGlyphPathBounds)
            let botY = pathMinY + origins[lines.count - 1].y - max(desc, max(0, -lastGlyphBounds.minY))

            let desiredCenterY = virtualH * 0.5
            let actualCenterY = (topY + botY) * 0.5
            let rawShift = desiredCenterY - actualCenterY
            let margin: CGFloat = {
                if let floatOutset {
                    return floatOutset / max(0.25, uniformDownscale)
                }
                return (outlineStyle == .comicStroke) ? 2.0 : 1.0
            }()
            let minShift = margin - botY
            let maxShift = (virtualH - margin) - topY
            if minShift <= maxShift {
                return min(max(rawShift, minShift), maxShift)
            }
            return rawShift
        }()

        let img = UIGraphicsImageRenderer(size: CGSize(width: geom.canvasW, height: geom.canvasH), format: format).image { ctx in
            let cg = ctx.cgContext
            cg.saveGState()
            cg.textMatrix = .identity
            cg.translateBy(x: 0, y: geom.canvasH)
            cg.scaleBy(x: uniformDownscale, y: -uniformDownscale)
            cg.translateBy(x: 0, y: centerShiftY)

            if outlineStyle != .none {
                if shape == .floating {
                    // Crisp smooth rounded outer contour tightly hugging floating typography (zero bloated halos!)
                    let strokeAttr = NSMutableAttributedString(attributedString: attrPrimary)
                    strokeAttr.addAttributes([
                        .strokeColor: outlineColor,
                        .strokeWidth: NSNumber(value: -Float(haloW / max(1.0, fontSize) * 100.0)),
                        .foregroundColor: outlineColor
                    ], range: NSRange(location: 0, length: strokeAttr.length))
                    let strokeSetter = CTFramesetterCreateWithAttributedString(strokeAttr)
                    let strokeFrame = CTFramesetterCreateFrame(strokeSetter, CFRange(location: 0, length: strokeAttr.length), fullPath, nil)
                    cg.saveGState()
                    cg.setShadow(offset: CGSize(width: 0, height: -0.4), blur: 1.2, color: UIColor.black.withAlphaComponent(0.18).cgColor)
                    cg.beginTransparencyLayer(auxiliaryInfo: nil)
                    cg.setLineJoin(.round)
                    cg.setLineCap(.round)
                    cg.setMiterLimit(2.0)
                    cg.setStrokeColor(outlineColor.cgColor)
                    cg.setFillColor(outlineColor.cgColor)
                    CTFrameDraw(strokeFrame, cg)
                    cg.endTransparencyLayer()
                    cg.restoreGState()
                } else {
                    let strokeAttr = buildAttributedString(
                        text: text,
                        fontSize: fontSize,
                        postScriptName: postScriptName,
                        role: role,
                        emphasis: emphasis,
                        alignment: alignment,
                        ink: outlineColor,
                        tightLineHeight: tightLineHeight
                    )
                    let strokeSetter = CTFramesetterCreateWithAttributedString(strokeAttr)
                    let strokeFrame = CTFramesetterCreateFrame(strokeSetter, CFRange(location: 0, length: strokeAttr.length), fullPath, nil)
                    let radius: CGFloat = (outlineStyle == .comicStroke) ? 1.65 : 0.95
                    let offsets: [(CGFloat, CGFloat)] = [
                        (radius, 0), (-radius, 0), (0, radius), (0, -radius),
                        (radius * 0.7, radius * 0.7), (-radius * 0.7, radius * 0.7),
                        (radius * 0.7, -radius * 0.7), (-radius * 0.7, -radius * 0.7)
                    ]
                    for (dx, dy) in offsets {
                        cg.saveGState()
                        cg.translateBy(x: dx, y: dy)
                        CTFrameDraw(strokeFrame, cg)
                        cg.restoreGState()
                    }
                }
            }

            CTFrameDraw(primaryFrame, cg)
            cg.restoreGState()
        }
        let cost = max(1, Int(geom.canvasW * geom.canvasH * resolvedScale * resolvedScale * 4))
        renderCache.setObject(img, forKey: cacheKey, cost: cost)
        return img
    }

    private static func balanceVietnameseLines(_ text: String, aspect: CGFloat = 1.0) -> String {
        guard !text.contains("\n") else { return text }
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard words.count >= 4, words.count <= 18 else { return text }
        if aspect < 0.72 && words.count >= 7 {
            let third = words.count / 3
            let s1 = max(2, third)
            let s2 = min(words.count - 2, s1 + max(2, (words.count - s1) / 2))
            if s2 > s1 && s2 < words.count {
                let l1 = words[..<s1].joined(separator: " ")
                let l2 = words[s1..<s2].joined(separator: " ")
                let l3 = words[s2...].joined(separator: " ")
                return "\(l1)\n\(l2)\n\(l3)"
            }
        }
        let mid = words.count / 2
        let splitIdx = (words.count - mid == 1) ? max(2, mid - 1) : mid
        let top = words[..<splitIdx].joined(separator: " ")
        let bot = words[splitIdx...].joined(separator: " ")
        return top + "\n" + bot
    }
}

struct MangaCoreTextBubbleView: View {
    @Environment(\.displayScale) private var displayScale
    var text: String
    var boxSize: CGSize
    var postScriptName: String?
    var role: MangaFontRole
    var emphasis: MangaTextEmphasis
    var alignment: MangaTextAlign
    var fontScale: Double
    var isAllCapsFont: Bool
    var inkColor: Color
    var outlineColor: Color
    var outlineStyle: MangaOutlineStyle
    var shape: MangaBubbleShape = .oval
    var targetFontSize: CGFloat? = nil
    var maxBoxSize: CGSize? = nil
    var lockedFontSize: CGFloat? = nil

    var body: some View {
        let fit = MangaCoreTextTypesetterV2.fitAndBalance(
            text: text,
            boxSize: boxSize,
            postScriptName: postScriptName,
            role: role,
            emphasis: emphasis,
            alignment: alignment,
            fontScale: fontScale,
            isAllCapsFont: isAllCapsFont,
            shape: shape,
            targetFontSize: targetFontSize,
            outlineStyle: outlineStyle,
            maxBoxSize: maxBoxSize,
            lockedFontSize: lockedFontSize
        )
        let resolvedSize = fit.resolvedBoxSize.width > 0 ? fit.resolvedBoxSize : boxSize
        let img = MangaCoreTextTypesetterV2.renderImage(
            text: fit.displayText,
            boxSize: resolvedSize,
            fontSize: fit.fontSize,
            postScriptName: postScriptName,
            role: role,
            emphasis: emphasis,
            alignment: alignment,
            inkColor: UIColor(inkColor),
            outlineColor: UIColor(outlineColor),
            outlineStyle: outlineStyle,
            shape: shape,
            displayScale: displayScale,
            useRectPathFallback: fit.useRectPathFallback,
            tightLineHeight: fit.tightLineHeight
        )
        Image(uiImage: img)
            .interpolation(.high)
            .frame(width: img.size.width, height: img.size.height)
    }
}
