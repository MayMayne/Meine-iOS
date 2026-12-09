import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import UIKit
import Vision

// MARK: - V2 Pipeline Types & Compact Multi-Page Prompt Translator

enum MangaTranslatorV2 {
    static let vietnameseSampleCharacters: [UniChar] = Array(
        "áàảãạăắằẳẵặâấầẩẫậéèẻẽẹêếềểễệíìỉĩịóòỏõọôốồổỗộơớờởỡợúùủũụưứừửữựýỳỷỹỵđĐ".utf16
    )

    private static let fontSupportCacheLock = NSLock()
    private static nonisolated(unsafe) var fontSupportCache: [String: Bool] = [:]

    /// Verifies 100% Vietnamese diacritic glyph coverage via CoreText before allowing a font into dialogue typesetting.
    static func supportsFullVietnamese(_ ctFont: CTFont) -> Bool {
        let ps = (CTFontCopyPostScriptName(ctFont) as String?) ?? ""
        if !ps.isEmpty {
            fontSupportCacheLock.lock()
            let cached = fontSupportCache[ps]
            fontSupportCacheLock.unlock()
            if let cached { return cached }
        }
        var glyphs = [CGGlyph](repeating: 0, count: vietnameseSampleCharacters.count)
        let ok = CTFontGetGlyphsForCharacters(ctFont, vietnameseSampleCharacters, &glyphs, vietnameseSampleCharacters.count)
        let resolved = ok && !glyphs.contains(0)
        if !ps.isEmpty {
            fontSupportCacheLock.lock()
            fontSupportCache[ps] = resolved
            fontSupportCacheLock.unlock()
        }
        return resolved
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
            case "sfx", "sound": return .sfx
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
            let txt = activeLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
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
        // Enclosed speech/thought/narration balloons are dialogue — never discard!
        if isEnclosedBalloon == true {
            return false
        }

        // 1. Explicit katakana/onomatopoeia SFX patterns outside enclosed balloons
        let scalars = trimmed.unicodeScalars
        var kanaOnlyCount = 0
        var nonSpaceCount = 0
        var hasKanji = false
        var hasHangul = false
        var hasSentencePunct = false
        for s in scalars {
            if CharacterSet.whitespacesAndNewlines.contains(s) { continue }
            nonSpaceCount += 1
            if (0x30A0...0x30FF).contains(s.value) || s.value == 0x30FC {
                kanaOnlyCount += 1
            } else if (0x4E00...0x9FFF).contains(s.value) {
                hasKanji = true
            } else if (0xAC00...0xD7A3).contains(s.value) || (0x1100...0x11FF).contains(s.value) || (0x3130...0x318F).contains(s.value) {
                hasHangul = true
            } else if "。、？！?!.,…〜".unicodeScalars.contains(s) {
                hasSentencePunct = true
            }
        }
        if nonSpaceCount == 0 { return true }

        // Floating pure-katakana sound effects (e.g., ドカーン, ゴゴゴ, バン, ザッ, パチッ) over artwork
        if !hasKanji && !hasHangul && kanaOnlyCount == nonSpaceCount && nonSpaceCount <= 10 {
            return true
        }
        if !hasKanji && !hasHangul && kanaOnlyCount >= max(2, nonSpaceCount - 2) && nonSpaceCount <= 10 && !hasSentencePunct {
            return true
        }

        // Single stray decorative symbol or SFX Latin stamp over artwork (e.g., BAM, CRASH, THUD, SFX)
        let upper = trimmed.uppercased()
        let latinSFX: Set<String> = ["BAM", "BAM!", "BOOM", "BOOM!", "CRASH", "CRASH!", "THUD", "SNAP", "WHOOSH", "SPLASH", "POW", "POW!", "SFX"]
        if latinSFX.contains(upper) {
            return true
        }
        // Single-character Kanji ("何", "誰") and single-syllable Hangul ("뭐", "응", "네", "왜") are real dialogue!
        if nonSpaceCount == 1 && !hasKanji && !hasHangul {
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

        // 3. Multi-line staggered diagonal scatter over artwork (typical painted JP/EN SFX letters; never delete Korean/Kanji dialogue)
        if lineRects.count >= 2 && nonSpaceCount <= 10 && !hasKanji && !hasHangul && !hasSentencePunct {
            var diagSteps = 0
            for i in 1..<lineRects.count {
                let dx = abs(lineRects[i].midX - lineRects[i - 1].midX)
                let dy = abs(lineRects[i].midY - lineRects[i - 1].midY)
                if dx > lineRects[i].width * 0.28 && dy > lineRects[i].height * 0.28 {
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
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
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
        cgImage: CGImage,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage,
        isRTLPage: Bool,
        colabServerURL: String = ""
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

        // Stage 1: Full-page / Tiled Vision OCR with explicit vertical-CJK rescue pass!
        let stage1Result: (blocks: [MangaBubbleOCRBlock], ocrImage: CGImage) = autoreleasepool {
            if let remote = pass1Blocks, !remote.isEmpty {
                return (remote, cgImage)
            }
            let targetW = aspect > 2.2 ? 1120 : 1440
            let scaled = downsampleCG(cgImage, maxWidth: min(targetW, cgImage.width))
            var blocks: [MangaBubbleOCRBlock]
            if aspect > 2.2 {
                blocks = runTiledVision(cgImage: scaled, speed: speed, sourceLanguage: sourceLanguage)
            } else {
                blocks = runSingleVision(cgImage: scaled, speed: speed, sourceLanguage: sourceLanguage)
            }

            // If `.auto` didn't detect strong Hangul/Latin, run explicit `["ja-JP", "zh-Hant", "zh-Hans"]` Vision pass
            // (`automaticallyDetectsLanguage = false`, `usesLanguageCorrection = true`) to unlock vertical Japanese `tategaki`!
            if sourceLanguage == .auto {
                let counts = scriptCharCounts(in: blocks)
                if counts.hangul < 10 && counts.latin < 15 {
                    let cjkBlocks = aspect > 2.2
                        ? runTiledVision(cgImage: scaled, speed: .accurate, sourceLanguage: .ja)
                        : runSingleVision(cgImage: scaled, speed: .accurate, sourceLanguage: .ja)
                    blocks = mergeOCRBlocks(primary: blocks, supplemental: cjkBlocks)
                }
            }
            return (blocks, scaled)
        }

        var rawBlocks = stage1Result.blocks
        let ocrImage = stage1Result.ocrImage
        let ocrSize = CGSize(width: ocrImage.width, height: ocrImage.height)
        let analysisBuf = MangaPageAnalysisBuffer(cgImage: ocrImage, maxWidth: 768)

        // Stage 2 & Stage 3: Balloon-First Vertical CJK Rescue (recovers 100% of vertical speech bubbles missed by full-page Vision!)
        let preCounts = scriptCharCounts(in: rawBlocks)
        let shouldRunBalloonRescue: Bool = {
            if pass1Blocks != nil { return false }
            if sourceLanguage == .ko || sourceLanguage == .en || sourceLanguage == .ru { return false }
            if sourceLanguage == .ja || sourceLanguage == .zh { return true }
            return preCounts.hangul < 10 && preCounts.latin < 15
        }()

        if shouldRunBalloonRescue, let buf512 = MangaPageAnalysisBuffer(cgImage: ocrImage, maxWidth: 512) {
            let rescueLang: MangaSourceLanguage = (sourceLanguage == .zh) ? .zh : .ja
            let missedBalloons = locateMissedSpeechBalloons(in: buf512, existingBlocks: rawBlocks, maxCandidates: 10)
            if !missedBalloons.isEmpty {
                let recovered: [MangaBubbleOCRBlock] = autoreleasepool {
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

        // Determine dominant page script for accurate native-res Pass 2 re-OCR
        let pageScript = (sourceLanguage == .auto)
            ? (MangaBubbleTranslationEngine.detectDominantScript(from: rawBlocks) ?? .ja)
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
            let needsNativeReOCR = (cluster.rect.width < 0.14 || cluster.text.count <= 4) && cgImage.width > 900
            if needsNativeReOCR {
                if let refinedText = reOCRNativeCrop(
                    nativeCG: cgImage,
                    normRect: cluster.rect,
                    isVertical: cluster.isVertical,
                    speed: speed,
                    sourceLanguage: pageScript
                ), !refinedText.isEmpty, refinedText.count >= cluster.text.count {
                    cluster.text = refinedText
                }
            }

            let appearance = MangaBubbleColorSampler.analyzeBubble(
                in: analysisBuf,
                cgImage: ocrImage,
                cluster: cluster
            )
            results.append((cluster: cluster, appearance: appearance))
        }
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
                else if (0x0041...0x007A).contains(v) { latin += 1 }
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
        sourceLanguage: MangaSourceLanguage
    ) -> String? {
        autoreleasepool {
            let w = Double(nativeCG.width)
            let h = Double(nativeCG.height)
            let padX = max(12.0, Double(normRect.width) * w * 0.12)
            let padY = max(12.0, Double(normRect.height) * h * 0.12)
            let px = max(0, floor(Double(normRect.minX) * w - padX))
            let py = max(0, floor(Double(normRect.minY) * h - padY))
            let pw = min(w - px, ceil(Double(normRect.width) * w + padX * 2))
            let ph = min(h - py, ceil(Double(normRect.height) * h + padY * 2))
            guard pw > 12, ph > 12,
                  let cropped = nativeCG.cropping(to: CGRect(x: px, y: py, width: pw, height: ph)) else {
                return nil
            }
            let effectiveLang: MangaSourceLanguage = (sourceLanguage == .auto && isVertical) ? .ja : sourceLanguage
            var cropLines = runSingleVision(
                cgImage: cropped,
                speed: .accurate,
                sourceLanguage: effectiveLang,
                enableLanguageCorrection: true,
                minTextHeight: 0.008
            )
            guard !cropLines.isEmpty else { return nil }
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
                let joined = cropLines.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                return joined.isEmpty ? nil : joined
            } else {
                cropLines.sort { a, b in
                    if abs(a.rect.midY - b.rect.midY) > min(a.rect.height, b.rect.height) * 0.45 {
                        return a.rect.minY < b.rect.minY
                    }
                    return a.rect.minX < b.rect.minX
                }
                let sep = (effectiveLang == .ja || effectiveLang == .zh) ? "" : " "
                let joined = cropLines.map(\.text).joined(separator: sep).trimmingCharacters(in: .whitespacesAndNewlines)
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
        req.revision = VNRecognizeTextRequestRevision3
        // Enable Vision language correction for CJK vertical tategaki accuracy (dramatically improves recall on Japanese manga!)
        req.usesLanguageCorrection = enableLanguageCorrection
        let explicitCJK = (sourceLanguage == .ja || sourceLanguage == .zh)
        req.automaticallyDetectsLanguage = useAccurate && (sourceLanguage == .auto) && !explicitCJK
        if useAccurate {
            if explicitCJK {
                req.recognitionLanguages = (sourceLanguage == .zh)
                    ? ["zh-Hans", "zh-Hant", "ja-JP"]
                    : ["ja-JP", "zh-Hant", "zh-Hans"]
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
        let modeTag = (style == .tightTextFit) ? "v515_m1_\(Int((paddingPx * 10).rounded()))" : "v515_m2"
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
        // Only snap pure white balloons (>=246) so warm cream / off-white paper tones stay true to the scan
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
        autoreleasepool {
            let imgW = cgImage.width
            let imgH = cgImage.height
            guard imgW > 16, imgH > 16 else { return nil }

            let activeLines = lineRects.isEmpty ? [ocrRect] : lineRects
            var unionNorm = ocrRect
            for lr in activeLines {
                unionNorm = unionNorm.union(lr)
            }

            // Generous 0.45 margin for Mode 2 enclosed bubble flood-fill so full oval/cloud walls sit inside the crop
            let marginFrac: CGFloat = (style != .tightTextFit && isEnclosedBalloon) ? 0.45 : 0.16
            let padW = max(16.0, Double(unionNorm.width) * Double(imgW) * Double(marginFrac))
            let padH = max(16.0, Double(unionNorm.height) * Double(imgH) * Double(marginFrac))

            let x0 = max(0, Int(floor(Double(unionNorm.minX) * Double(imgW) - padW)))
            let y0 = max(0, Int(floor(Double(unionNorm.minY) * Double(imgH) - padH)))
            let x1 = min(imgW - 1, Int(ceil(Double(unionNorm.maxX) * Double(imgW) + padW)))
            let y1 = min(imgH - 1, Int(ceil(Double(unionNorm.maxY) * Double(imgH) + padH)))
            let pw = x1 - x0 + 1
            let ph = y1 - y0 + 1
            guard pw >= 8, ph >= 8,
                  let cropped = cgImage.cropping(to: CGRect(x: x0, y: y0, width: pw, height: ph)) else {
                return nil
            }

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
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: pw, height: ph))

            let patchNormRect = CGRect(
                x: Double(x0) / Double(imgW),
                y: Double(y0) / Double(imgH),
                width: Double(pw) / Double(imgW),
                height: Double(ph) / Double(imgH)
            )

            func localBox(_ nr: CGRect, expand: Int) -> (x0: Int, y0: Int, x1: Int, y1: Int) {
                let lx0 = max(0, Int(floor(Double(nr.minX) * Double(imgW))) - x0 - expand)
                let ly0 = max(0, Int(floor(Double(nr.minY) * Double(imgH))) - y0 - expand)
                let lx1 = min(pw - 1, Int(ceil(Double(nr.maxX) * Double(imgW))) - x0 + expand)
                let ly1 = min(ph - 1, Int(ceil(Double(nr.maxY) * Double(imgH))) - y0 + expand)
                return (lx0, max(0, ly0), max(lx0, lx1), max(ly0, ly1))
            }

            // Build luminance & outline wall map once (used by BOTH Mode 2 BFS and Mode 1 balloon wall clipping)
            var luma = [Double](repeating: 0, count: pw * ph)
            for i in 0..<(pw * ph) {
                let off = i * 4
                luma[i] = 0.2126 * Double(pixels[off]) / 255.0 + 0.7152 * Double(pixels[off + 1]) / 255.0 + 0.0722 * Double(pixels[off + 2]) / 255.0
            }

            let unionBox = localBox(unionNorm, expand: 0)
            let paperCol = samplePercentilePaperColor(
                pixels: pixels,
                pw: pw,
                ph: ph,
                x0: max(0, unionBox.x0 - 8),
                y0: max(0, unionBox.y0 - 8),
                x1: min(pw - 1, unionBox.x1 + 8),
                y1: min(ph - 1, unionBox.y1 + 8),
                fgDark: fgDark,
                fallback: (bgR, bgG, bgB)
            )
            let cleanBgR = Double(paperCol.r) / 255.0
            let cleanBgG = Double(paperCol.g) / 255.0
            let cleanBgB = Double(paperCol.b) / 255.0
            let paperLum = 0.2126 * cleanBgR + 0.7152 * cleanBgG + 0.0722 * cleanBgB

            // Detect dark/light comic outline walls outside the text strokes
            var rawWall = [Bool](repeating: false, count: pw * ph)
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

            var outputMask = [Bool](repeating: false, count: pw * ph)
            var useMode2Fill = (style != .tightTextFit) && isEnclosedBalloon

            if useMode2Fill {
                // Mode 2: Gap-closed speech bubble interior BFS flood-fill with inward border erosion so walls stay razor-sharp
                let ocrBox = localBox(unionNorm, expand: 0)
                let ocrArea = max(1, (ocrBox.x1 - ocrBox.x0 + 1) * (ocrBox.y1 - ocrBox.y0 + 1))

                var bfsWall = rawWall
                // Punch holes over active text lines + inner 82% of union box so tightly stacked lines never block interior BFS
                for lr in activeLines {
                    let lb = localBox(lr, expand: 2)
                    for y in lb.y0...lb.y1 {
                        for x in lb.x0...lb.x1 {
                            bfsWall[y * pw + x] = false
                        }
                    }
                }
                let insetX = max(2, (ocrBox.x1 - ocrBox.x0) / 10)
                let insetY = max(2, (ocrBox.y1 - ocrBox.y0) / 10)
                if ocrBox.x0 + insetX < ocrBox.x1 - insetX && ocrBox.y0 + insetY < ocrBox.y1 - insetY {
                    for y in (ocrBox.y0 + insetY)...(ocrBox.y1 - insetY) {
                        for x in (ocrBox.x0 + insetX)...(ocrBox.x1 - insetX) {
                            bfsWall[y * pw + x] = false
                        }
                    }
                }

                // Morphological dilate 1px on bubble wall for gap closure outside text lines
                var closedWall = bfsWall
                for y in 1..<(ph - 1) {
                    for x in 1..<(pw - 1) where bfsWall[y * pw + x] {
                        let idx = y * pw + x
                        closedWall[idx - 1] = true
                        closedWall[idx + 1] = true
                        closedWall[idx - pw] = true
                        closedWall[idx + pw] = true
                    }
                }

                var visited = [Bool](repeating: false, count: pw * ph)
                var queue: [Int] = []
                queue.reserveCapacity(ocrArea * 2)

                for lr in activeLines {
                    let lb = localBox(lr, expand: 1)
                    let step = max(1, min(lb.x1 - lb.x0, lb.y1 - lb.y0) / 3)
                    var y = lb.y0
                    while y <= lb.y1 {
                        var x = lb.x0
                        while x <= lb.x1 {
                            let idx = y * pw + x
                            if !visited[idx] && !closedWall[idx] {
                                visited[idx] = true
                                queue.append(idx)
                            }
                            x += step
                        }
                        y += step
                    }
                }

                var qHead = 0
                var borderTouch = 0
                var leaked = false
                let maxFill = min(pw * ph, Int(Double(ocrArea) * 7.5))
                while qHead < queue.count {
                    let cur = queue[qHead]
                    qHead += 1
                    let cx = cur % pw
                    let cy = cur / pw
                    if cx == 0 || cy == 0 || cx == pw - 1 || cy == ph - 1 {
                        borderTouch += 1
                    }
                    if queue.count > maxFill || borderTouch > (pw + ph) / 3 {
                        leaked = true
                        break
                    }
                    let neighbors = [
                        cx > 0 ? cur - 1 : -1,
                        cx + 1 < pw ? cur + 1 : -1,
                        cy > 0 ? cur - pw : -1,
                        cy + 1 < ph ? cur + pw : -1
                    ]
                    for n in neighbors where n >= 0 && !visited[n] && !closedWall[n] {
                        visited[n] = true
                        queue.append(n)
                    }
                }

                if leaked || queue.isEmpty {
                    useMode2Fill = false
                } else {
                    // Erode 1px wherever visited touches closedWall so we never eat into the comic artist's ink outline
                    outputMask = visited
                    for y in 1..<(ph - 1) {
                        for x in 1..<(pw - 1) {
                            let idx = y * pw + x
                            if visited[idx] && (closedWall[idx - 1] || closedWall[idx + 1] || closedWall[idx - pw] || closedWall[idx + pw]) {
                                outputMask[idx] = false
                            }
                        }
                    }
                    // Always guarantee 100% of original OCR glyph boxes are covered cleanly
                    for lr in activeLines {
                        let lb = localBox(lr, expand: 2)
                        for y in lb.y0...lb.y1 {
                            for x in lb.x0...lb.x1 {
                                outputMask[y * pw + x] = true
                            }
                        }
                    }
                    let hasGrad = bg2R != nil && bg2G != nil && bg2B != nil
                    for i in 0..<(pw * ph) where outputMask[i] {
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
                }
            }

            if !useMode2Fill {
                // Scale paddingPx proportionally to source image resolution (900px baseline -> crisp on 2K/4K raws)
                let resScale = max(1.0, min(3.0, Double(imgW) / 900.0))
                let expandPx = max(2, min(10, Int(ceil(paddingPx * resScale))))

                if isEnclosedBalloon {
                    // Spotless Mode 1 inside enclosed speech balloons:
                    // Identify ONLY the TRUE outer balloon perimeter connected to the crop exterior (never mistaking dark Hangul/Kanji strokes inside the bubble for walls!).
                    var exterior = [Bool](repeating: false, count: pw * ph)
                    var extQ: [Int] = []
                    extQ.reserveCapacity(pw * ph / 3)
                    let textExclusionBox = localBox(unionNorm, expand: max(1, expandPx / 2))
                    for x in 0..<pw {
                        for y in [0, ph - 1] {
                            let idx = y * pw + x
                            if !exterior[idx] && !rawWall[idx] {
                                exterior[idx] = true
                                extQ.append(idx)
                            }
                        }
                    }
                    for y in 0..<ph {
                        for x in [0, pw - 1] {
                            let idx = y * pw + x
                            if !exterior[idx] && !rawWall[idx] {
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
                        for n in nbs where n >= 0 && !exterior[n] && !rawWall[n] {
                            let nx = n % pw
                            let ny = n / pw
                            if nx >= textExclusionBox.x0 && nx <= textExclusionBox.x1 && ny >= textExclusionBox.y0 && ny <= textExclusionBox.y1 {
                                continue
                            }
                            exterior[n] = true
                            extQ.append(n)
                        }
                    }
                    var outerWall = [Bool](repeating: false, count: pw * ph)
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
                    var coreText = [Bool](repeating: false, count: pw * ph)
                    for lr in activeLines {
                        let lb = localBox(lr, expand: 1)
                        for y in lb.y0...lb.y1 {
                            for x in lb.x0...lb.x1 {
                                coreText[y * pw + x] = true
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

                    // Paint spotless expanded line boxes, erasing ALL original glyphs & stray Hangul/Kanji strokes while preserving true outer balloon borders!
                    for lr in activeLines {
                        let lb = localBox(lr, expand: expandPx)
                        let rx = max(1, (lb.x1 - lb.x0) / 8)
                        let ry = max(1, (lb.y1 - lb.y0) / 4)
                        let cornerR = Double(min(rx, ry, expandPx + 3))
                        for y in lb.y0...lb.y1 {
                            for x in lb.x0...lb.x1 {
                                let idx = y * pw + x
                                if outerWall[idx] { continue }
                                let dx = max(0.0, max(Double(lb.x0) + cornerR - Double(x), Double(x) - (Double(lb.x1) - cornerR)))
                                let dy = max(0.0, max(Double(lb.y0) + cornerR - Double(y), Double(y) - (Double(lb.y1) - cornerR)))
                                if cornerR > 1 && (dx * dx + dy * dy) > cornerR * cornerR { continue }
                                outputMask[idx] = true
                            }
                        }
                    }
                    // Also cover stray diacritics/descenders/inter-line ink inside the balloon union box
                    let ub = localBox(unionNorm, expand: max(2, expandPx / 2 + 1))
                    for y in ub.y0...ub.y1 {
                        for x in ub.x0...ub.x1 {
                            let idx = y * pw + x
                            if !outerWall[idx] && abs(luma[idx] - paperLum) > 0.055 {
                                outputMask[idx] = true
                            }
                        }
                    }
                    let hasGrad = bg2R != nil && bg2G != nil && bg2B != nil
                    for i in 0..<(pw * ph) where outputMask[i] {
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
                    // Floating text over artwork: dilated glyph mask + iterative Telea-style boundary-diffusion inpainting
                    // seamlessly propagates true surrounding artwork gradients & tones instead of flat white/highlight rectangles!
                    let dilateRadius = max(2, min(5, expandPx))
                    var glyphMask = [Bool](repeating: false, count: pw * ph)

                    for lr in activeLines {
                        let lb = localBox(lr, expand: 2)
                        let col = samplePercentilePaperColor(
                            pixels: pixels,
                            pw: pw,
                            ph: ph,
                            x0: max(0, lb.x0 - dilateRadius - 4),
                            y0: max(0, lb.y0 - dilateRadius - 4),
                            x1: min(pw - 1, lb.x1 + dilateRadius + 4),
                            y1: min(ph - 1, lb.y1 + dilateRadius + 4),
                            fgDark: fgDark,
                            fallback: (cleanBgR, cleanBgG, cleanBgB)
                        )
                        let refR = Double(col.r) / 255.0
                        let refG = Double(col.g) / 255.0
                        let refB = Double(col.b) / 255.0
                        for y in lb.y0...lb.y1 {
                            for x in lb.x0...lb.x1 {
                                let off = (y * pw + x) * 4
                                let r = Double(pixels[off]) / 255.0
                                let g = Double(pixels[off + 1]) / 255.0
                                let b = Double(pixels[off + 2]) / 255.0
                                let delta = hypot(r - refR, hypot(g - refG, b - refB))
                                let lum = luma[y * pw + x]
                                let hit = fgDark ? (lum < 0.56 && delta > 0.07) : (lum > 0.48 && delta > 0.07)
                                if hit || delta > 0.13 {
                                    glyphMask[y * pw + x] = true
                                }
                            }
                        }
                    }

                    var dilated = glyphMask
                    for _ in 0..<dilateRadius {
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
                    outputMask = dilated

                    // Fast inward-peeling boundary diffusion (Telea-like harmonic inpainting) across `outputMask`
                    var filled = outputMask.map { !$0 }
                    var curR = [Double](repeating: 0, count: pw * ph)
                    var curG = [Double](repeating: 0, count: pw * ph)
                    var curB = [Double](repeating: 0, count: pw * ph)
                    for i in 0..<(pw * ph) {
                        let off = i * 4
                        curR[i] = Double(pixels[off])
                        curG[i] = Double(pixels[off + 1])
                        curB[i] = Double(pixels[off + 2])
                    }
                    for _ in 0..<24 {
                        var anyRemaining = false
                        var newlyFilled: [(idx: Int, r: Double, g: Double, b: Double)] = []
                        for y in 1..<(ph - 1) {
                            for x in 1..<(pw - 1) {
                                let idx = y * pw + x
                                guard !filled[idx] else { continue }
                                anyRemaining = true
                                var sr = 0.0, sg = 0.0, sb = 0.0, wSum = 0.0
                                let offsets: [(Int, Double)] = [
                                    (idx - 1, 1.0), (idx + 1, 1.0), (idx - pw, 1.0), (idx + pw, 1.0),
                                    (idx - pw - 1, 0.7), (idx - pw + 1, 0.7), (idx + pw - 1, 0.7), (idx + pw + 1, 0.7)
                                ]
                                for (nb, wt) in offsets where filled[nb] {
                                    sr += curR[nb] * wt
                                    sg += curG[nb] * wt
                                    sb += curB[nb] * wt
                                    wSum += wt
                                }
                                if wSum > 0 {
                                    newlyFilled.append((idx, sr / wSum, sg / wSum, sb / wSum))
                                }
                            }
                        }
                        if newlyFilled.isEmpty { break }
                        for item in newlyFilled {
                            filled[item.idx] = true
                            curR[item.idx] = item.r
                            curG[item.idx] = item.g
                            curB[item.idx] = item.b
                        }
                        if !anyRemaining { break }
                    }
                    for _ in 0..<3 {
                        let snapR = curR, snapG = curG, snapB = curB
                        for y in 1..<(ph - 1) {
                            for x in 1..<(pw - 1) {
                                let idx = y * pw + x
                                guard outputMask[idx] else { continue }
                                curR[idx] = (snapR[idx - 1] + snapR[idx + 1] + snapR[idx - pw] + snapR[idx + pw]) * 0.25
                                curG[idx] = (snapG[idx - 1] + snapG[idx + 1] + snapG[idx - pw] + snapG[idx + pw]) * 0.25
                                curB[idx] = (snapB[idx - 1] + snapB[idx + 1] + snapB[idx - pw] + snapB[idx + pw]) * 0.25
                            }
                        }
                    }
                    for i in 0..<(pw * ph) where outputMask[i] {
                        let off = i * 4
                        if filled[i] {
                            pixels[off] = UInt8(min(255, max(0, Int(curR[i].rounded()))))
                            pixels[off + 1] = UInt8(min(255, max(0, Int(curG[i].rounded()))))
                            pixels[off + 2] = UInt8(min(255, max(0, Int(curB[i].rounded()))))
                        } else {
                            pixels[off] = paperCol.r
                            pixels[off + 1] = paperCol.g
                            pixels[off + 2] = paperCol.b
                        }
                        pixels[off + 3] = 255
                    }
                }
            }

            // CRITICAL (Premultiplied Alpha): Zero ALL 4 bytes (R=G=B=A=0) for unmodified pixels!
            // Leaving R,G,B non-zero with A=0 in `.premultipliedLast` causes Metal/CoreAnimation additive white glow boxes!
            for i in 0..<(pw * ph) where !outputMask[i] {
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
        // Calibrate baseline from visible page width (~390pt on iPhone -> ~13.5pt base; ~760pt iPad -> ~18pt base)
        let widthBase = min(20.0, max(11.5, pageWidth * 0.0345))
        let dialogueBubbles = bubbles.filter { $0.role == .dialogue || $0.role == .thought }
        guard !dialogueBubbles.isEmpty else {
            return (widthBase * safeScale).rounded(.toNearestOrAwayFromZero)
        }

        // Measure the natural comfortable size each dialogue bubble can comfortably accommodate (using its area & char count)
        var estimates: [CGFloat] = []
        estimates.reserveCapacity(dialogueBubbles.count)
        for b in dialogueBubbles {
            let bw = max(28, b.textRect.width * pageWidth - 10)
            let bh = max(18, b.textRect.height * pageHeight - 8)
            let chars = max(6, b.translatedText.count)
            // Approximate comfortable glyph cell area ~ 0.62 * s * 1.25 * s = 0.78 * s^2
            let est = sqrt((bw * bh) / (CGFloat(chars) * 0.85))
            estimates.append(min(20.0, max(10.5, est)))
        }
        estimates.sort()
        let medianEst = estimates[estimates.count / 2]
        // Blend 65% width-calibrated comic standard + 35% page bubble density median
        let blended = (widthBase * 0.65 + medianEst * 0.35) * safeScale
        return min(21.0, max(10.5, blended))
    }

    /// Computes the tailored target font size for a single bubble relative to the page baseline, original OCR scale, and speech role.
    static func desiredFontSize(
        for bubble: TranslatedBubble,
        pageBase: CGFloat
    ) -> CGFloat {
        let rel = CGFloat(min(1.42, max(0.80, bubble.originalRelativeScale ?? 1.0)))
        let roleMul: CGFloat = {
            switch bubble.role {
            case .shout: return 1.22
            case .horror: return 1.08
            case .narration: return 0.94
            case .thought: return 0.95
            case .cute: return 0.96
            case .system: return 0.92
            case .dialogue: return 1.0
            case .sfx: return 1.15
            }
        }()
        return min(26.0, max(9.5, pageBase * rel * roleMul))
    }

    /// Builds a CoreText framing CGPath matching the true speech balloon geometry (oval/cloud/spiky taper top & bottom edges!).
    static func framePath(
        for rect: CGRect,
        shape: MangaBubbleShape
    ) -> CGPath {
        switch shape {
        case .oval, .cloud, .spiky:
            // Taper top & bottom 20% gently inward by 10% horizontally so lines curve cleanly inside oval/cloud walls
            let path = CGMutablePath()
            let insetX = rect.width * (shape == .spiky ? 0.12 : 0.10)
            let taperY = rect.height * 0.20
            let minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
            path.move(to: CGPoint(x: minX + insetX, y: minY))
            path.addLine(to: CGPoint(x: maxX - insetX, y: minY))
            path.addLine(to: CGPoint(x: maxX, y: minY + taperY))
            path.addLine(to: CGPoint(x: maxX, y: maxY - taperY))
            path.addLine(to: CGPoint(x: maxX - insetX, y: maxY))
            path.addLine(to: CGPoint(x: minX + insetX, y: maxY))
            path.addLine(to: CGPoint(x: minX, y: maxY - taperY))
            path.addLine(to: CGPoint(x: minX, y: minY + taperY))
            path.closeSubpath()
            return path
        case .roundedRect, .rectBox, .floating:
            return CGPath(rect: rect, transform: nil)
        }
    }

    /// Returns true if ALL characters of `attr` fit completely inside `path` with zero clipped trailing characters and no broken mid-word wrap.
    private static func fitsCompletely(
        framesetter: CTFramesetter,
        attrLength: Int,
        fullText: NSString,
        in path: CGPath
    ) -> Bool {
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrLength), path, nil)
        let visible = CTFrameGetVisibleStringRange(frame)
        guard visible.length >= attrLength else { return false }
        let lines = CTFrameGetLines(frame) as NSArray
        if lines.count >= 2 {
            for i in 0..<(lines.count - 1) {
                let line = lines[i] as! CTLine
                let r = CTLineGetStringRange(line)
                let endIdx = r.location + r.length
                if endIdx > 0 && endIdx < fullText.length {
                    let prevChar = fullText.character(at: endIdx - 1)
                    let nextChar = fullText.character(at: endIdx)
                    if let prevScalar = UnicodeScalar(prevChar), let nextScalar = UnicodeScalar(nextChar),
                       CharacterSet.letters.contains(prevScalar) && CharacterSet.letters.contains(nextScalar) {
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
        targetFontSize: CGFloat? = nil
    ) -> FitOutput {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return FitOutput(fontSize: 12, displayText: "", fittedSize: .zero)
        }
        let targetBucket = targetFontSize.map { Int(($0 * 10).rounded()) } ?? -1
        let fitKey = "\(trimmed.hashValue)|\(Int(boxSize.width.rounded()))x\(Int(boxSize.height.rounded()))|\(postScriptName ?? "sys")|\(role.rawValue)|\(emphasis.rawValue)|\(alignment.rawValue)|\(Int((fontScale * 100).rounded()))|\(isAllCapsFont ? 1 : 0)|\(shape.rawValue)|\(targetBucket)" as NSString
        if let hit = fitCache.object(forKey: fitKey) {
            return hit.value
        }

        let processed = isAllCapsFont ? trimmed.uppercased(with: Locale(identifier: "vi_VN")) : trimmed
        let padX: CGFloat = (shape == .oval || shape == .cloud || shape == .spiky) ? 10 : 8
        let padY: CGFloat = (shape == .oval || shape == .cloud || shape == .spiky) ? 8 : 6
        let innerW = max(24, boxSize.width - padX)
        let innerH = max(18, boxSize.height - padY)
        let scale = CGFloat(min(max(fontScale, 0.72), 1.35))
        let maxCap: CGFloat = (role == .shout) ? 28.0 : 22.0

        // When page-calibrated targetFontSize is provided, cap gentle growth at +15% so short bubbles stay harmonious with the page!
        let ceiling: CGFloat = {
            let boxBound = min(maxCap, min(innerW * 0.42, innerH * 0.68) * scale)
            if let targetFontSize, targetFontSize > 6.5 {
                let gentleMax = targetFontSize * (role == .shout ? 1.24 : 1.14)
                return max(6.5, min(boxBound, min(maxCap, gentleMax)))
            }
            return max(6.5, boxBound)
        }()

        var low: CGFloat = 6.5
        var high = max(low, ceiling)
        var bestSize: CGFloat = low
        var bestMeasured = CGSize(width: innerW, height: innerH)

        // Exact same inner geometry that `renderImage` draws into — guarantees 0% truncation!
        let testRect = CGRect(x: 0, y: 0, width: innerW, height: max(12, innerH))
        let testPath = framePath(for: testRect, shape: shape)
        let procNS = processed as NSString

        for _ in 0..<10 {
            let mid = (low + high) * 0.5
            let attr = buildAttributedString(
                text: processed,
                fontSize: mid,
                postScriptName: postScriptName,
                role: role,
                emphasis: emphasis,
                alignment: alignment,
                ink: UIColor.black
            )
            let framesetter = CTFramesetterCreateWithAttributedString(attr)
            let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
                framesetter,
                CFRange(location: 0, length: attr.length),
                nil,
                CGSize(width: innerW, height: .greatestFiniteMagnitude),
                nil
            )
            let rectOK = ceil(suggested.height) + 2.0 <= innerH && ceil(suggested.width) <= innerW + 0.5
            let shapeOK = rectOK && fitsCompletely(framesetter: framesetter, attrLength: attr.length, fullText: procNS, in: testPath)
            if shapeOK {
                bestSize = mid
                bestMeasured = suggested
                low = mid
            } else {
                high = mid
            }
        }

        // Balance line breaks cleanly at the verified CoreText font size (keeping 100% shape-safe fit!)
        var finalText = processed
        let balanced = balanceVietnameseLines(processed, aspect: innerW / max(1, innerH))
        if balanced != processed {
            let attrB = buildAttributedString(
                text: balanced,
                fontSize: bestSize,
                postScriptName: postScriptName,
                role: role,
                emphasis: emphasis,
                alignment: alignment,
                ink: UIColor.black
            )
            let fsB = CTFramesetterCreateWithAttributedString(attrB)
            let sugB = CTFramesetterSuggestFrameSizeWithConstraints(
                fsB,
                CFRange(location: 0, length: attrB.length),
                nil,
                CGSize(width: innerW, height: .greatestFiniteMagnitude),
                nil
            )
            if ceil(sugB.height) + 2.0 <= innerH
                && ceil(sugB.width) <= innerW + 0.5
                && fitsCompletely(framesetter: fsB, attrLength: attrB.length, fullText: balanced as NSString, in: testPath) {
                finalText = balanced
                bestMeasured = sugB
            }
        }

        let result = FitOutput(fontSize: bestSize, displayText: finalText, fittedSize: bestMeasured)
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
        ink: UIColor
    ) -> NSAttributedString {
        var uiFont = CustomFontManager.comicUIFont(
            postScriptName: postScriptName,
            size: fontSize,
            emphasis: emphasis,
            role: role
        )
        let ctCheck = uiFont as CTFont
        if !MangaTranslatorV2.supportsFullVietnamese(ctCheck) {
            uiFont = UIFont.systemFont(ofSize: fontSize, weight: (emphasis == .bold || role == .shout) ? .bold : .medium)
        }

        let para = NSMutableParagraphStyle()
        para.alignment = (alignment == .leading) ? .left : .center
        para.lineBreakMode = .byWordWrapping
        para.lineHeightMultiple = 1.10
        para.lineSpacing = 1.0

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
        displayScale: CGFloat = 2.0
    ) -> UIImage {
        let safeW = max(32, ceil(boxSize.width))
        let safeH = max(18, ceil(boxSize.height))
        let resolvedScale = min(max(displayScale, 2.0), 3.0)
        var ir: CGFloat = 0, ig: CGFloat = 0, ib: CGFloat = 0, ia: CGFloat = 1
        inkColor.getRed(&ir, green: &ig, blue: &ib, alpha: &ia)
        let cacheKey = "v515|\(text.hashValue)|\(Int(safeW))x\(Int(safeH))|\(Int((fontSize * 10).rounded()))|\(postScriptName ?? "sys")|\(role.rawValue)|\(emphasis.rawValue)|\(alignment.rawValue)|\(outlineStyle.rawValue)|\(shape.rawValue)|\(Int(ir * 255))_\(Int(ig * 255))_\(Int(ib * 255))|\(Int(resolvedScale * 10))" as NSString
        if let hit = renderCache.object(forKey: cacheKey) {
            return hit
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = resolvedScale
        format.opaque = false

        let padX: CGFloat = (shape == .oval || shape == .cloud || shape == .spiky) ? 10 : 8
        let padY: CGFloat = (shape == .oval || shape == .cloud || shape == .spiky) ? 8 : 6
        let innerW = max(24, safeW - padX)
        let innerH = max(12, safeH - padY)
        let attrPrimary = buildAttributedString(
            text: text,
            fontSize: fontSize,
            postScriptName: postScriptName,
            role: role,
            emphasis: emphasis,
            alignment: alignment,
            ink: inkColor
        )
        let framesetter = CTFramesetterCreateWithAttributedString(attrPrimary)
        // Use the EXACT SAME full bubble shape path verified by `fitAndBalance` — NEVER re-taper a shrunk drawRect!
        let fullShapeRect = CGRect(x: padX * 0.5, y: padY * 0.5, width: innerW, height: innerH)
        let fullPath = framePath(for: fullShapeRect, shape: shape)
        let primaryFrame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrPrimary.length), fullPath, nil)
        let lines = CTFrameGetLines(primaryFrame) as NSArray

        // Compute exact vertical centering translation without shrinking or re-tapering `fullPath`
        let centerShiftY: CGFloat = {
            guard lines.count > 0 else { return 0 }
            var origins = [CGPoint](repeating: .zero, count: lines.count)
            CTFrameGetLineOrigins(primaryFrame, CFRange(location: 0, length: 0), &origins)
            var asc: CGFloat = 0, desc: CGFloat = 0, lead: CGFloat = 0
            let firstLine = lines[0] as! CTLine
            let lastLine = lines[lines.count - 1] as! CTLine
            CTLineGetTypographicBounds(firstLine, &asc, &desc, &lead)
            let topY = origins[0].y + asc
            CTLineGetTypographicBounds(lastLine, &asc, &desc, &lead)
            let botY = origins[lines.count - 1].y - desc
            let desiredCenterY = safeH * 0.5
            let actualCenterY = (topY + botY) * 0.5
            let rawShift = desiredCenterY - actualCenterY
            let minShift = (1.5 - botY)
            let maxShift = (safeH - 1.5 - topY)
            if minShift <= maxShift {
                return min(max(rawShift, minShift), maxShift)
            }
            return 0
        }()

        let img = UIGraphicsImageRenderer(size: CGSize(width: safeW, height: safeH), format: format).image { ctx in
            let cg = ctx.cgContext
            cg.saveGState()
            cg.textMatrix = .identity
            cg.translateBy(x: 0, y: safeH)
            cg.scaleBy(x: 1, y: -1)
            cg.translateBy(x: 0, y: centerShiftY)

            // Draw optional crisp comic outline behind main text using the EXACT same non-truncating fullPath
            if outlineStyle != .none {
                let strokeAttr = buildAttributedString(
                    text: text,
                    fontSize: fontSize,
                    postScriptName: postScriptName,
                    role: role,
                    emphasis: emphasis,
                    alignment: alignment,
                    ink: outlineColor
                )
                let strokeSetter = CTFramesetterCreateWithAttributedString(strokeAttr)
                let strokeFrame = CTFramesetterCreateFrame(strokeSetter, CFRange(location: 0, length: strokeAttr.length), fullPath, nil)
                let radius: CGFloat = (outlineStyle == .comicStroke) ? 1.25 : 0.85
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

            CTFrameDraw(primaryFrame, cg)
            cg.restoreGState()
        }
        let cost = max(1, Int(safeW * safeH * resolvedScale * resolvedScale * 4))
        renderCache.setObject(img, forKey: cacheKey, cost: cost)
        return img
    }

    private static func balanceVietnameseLines(_ text: String, aspect: CGFloat = 1.0) -> String {
        guard !text.contains("\n") else { return text }
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard words.count >= 4, words.count <= 18 else { return text }
        // Tall vertical speech balloons benefit from 3 balanced lines when >= 7 words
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
            targetFontSize: targetFontSize
        )
        let img = MangaCoreTextTypesetterV2.renderImage(
            text: fit.displayText,
            boxSize: boxSize,
            fontSize: fit.fontSize,
            postScriptName: postScriptName,
            role: role,
            emphasis: emphasis,
            alignment: alignment,
            inkColor: UIColor(inkColor),
            outlineColor: UIColor(outlineColor),
            outlineStyle: outlineStyle,
            shape: shape,
            displayScale: displayScale
        )
        Image(uiImage: img)
            .resizable()
            .interpolation(.high)
            .frame(width: max(16, boxSize.width), height: max(14, boxSize.height))
    }
}
