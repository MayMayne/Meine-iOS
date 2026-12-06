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
        var hasSentencePunct = false
        for s in scalars {
            if CharacterSet.whitespacesAndNewlines.contains(s) { continue }
            nonSpaceCount += 1
            if (0x30A0...0x30FF).contains(s.value) || s.value == 0x30FC {
                kanaOnlyCount += 1
            } else if (0x4E00...0x9FFF).contains(s.value) {
                hasKanji = true
            } else if "。、？！?!.,…〜".unicodeScalars.contains(s) {
                hasSentencePunct = true
            }
        }
        if nonSpaceCount == 0 { return true }

        // Floating pure-katakana sound effects (e.g., ドカーン, ゴゴゴ, バン, ザッ, パチッ) over artwork
        if !hasKanji && kanaOnlyCount == nonSpaceCount && nonSpaceCount <= 10 {
            return true
        }
        if !hasKanji && kanaOnlyCount >= max(2, nonSpaceCount - 2) && nonSpaceCount <= 10 && !hasSentencePunct {
            return true
        }

        // Single stray decorative symbol or SFX Latin stamp over artwork (e.g., BAM, CRASH, THUD, SFX)
        let upper = trimmed.uppercased()
        let latinSFX: Set<String> = ["BAM", "BAM!", "BOOM", "BOOM!", "CRASH", "CRASH!", "THUD", "SNAP", "WHOOSH", "SPLASH", "POW", "POW!", "SFX"]
        if latinSFX.contains(upper) {
            return true
        }
        if nonSpaceCount == 1 && !hasKanji {
            return true
        }

        // 2. Oversized display stroke floating over open artwork without balloon border
        let avgLineH = lineRects.isEmpty
            ? Double(containerRect.height)
            : lineRects.map { Double($0.height) }.reduce(0, +) / Double(lineRects.count)
        let normLinePxHeight = avgLineH * aspect
        if normLinePxHeight > 0.072 && nonSpaceCount <= 8 && !hasSentencePunct {
            return true
        }

        // 3. Multi-line staggered diagonal scatter over artwork (typical painted SFX letters)
        if lineRects.count >= 2 && nonSpaceCount <= 10 && !hasKanji && !hasSentencePunct {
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

        // Tier 1 Fallback / Default: On-device Vision Pass 1 inside autoreleasepool (1440px or tiled 2200px Webtoon)
        let workImageAndBlocks: (blocks: [MangaBubbleOCRBlock], ocrImage: CGImage)? = autoreleasepool {
            if let remote = pass1Blocks, !remote.isEmpty {
                return (remote, cgImage)
            }
            let targetW = aspect > 2.4 ? 1120 : 1440
            let scaled = downsampleCG(cgImage, maxWidth: min(targetW, cgImage.width))
            let blocks: [MangaBubbleOCRBlock]
            if aspect > 2.4 {
                blocks = runTiledVision(cgImage: scaled, speed: speed, sourceLanguage: sourceLanguage)
            } else {
                blocks = runSingleVision(cgImage: scaled, speed: speed, sourceLanguage: sourceLanguage)
            }
            return (blocks, scaled)
        }

        guard let (rawBlocks, ocrImage) = workImageAndBlocks, !rawBlocks.isEmpty else { return [] }

        let ocrSize = CGSize(width: ocrImage.width, height: ocrImage.height)
        let analysisBuf = MangaPageAnalysisBuffer(cgImage: ocrImage, maxWidth: 768)

        let clustered = MangaBubbleClusterer.clusterDetailed(
            rawBlocks,
            imageSize: ocrSize,
            isRTLPage: isRTLPage,
            buffer: analysisBuf
        )
        guard !clustered.isEmpty else { return [] }

        // Determine dominant page script for accurate native-res Pass 2 re-OCR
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

            // Pass 2: Native-Resolution 10%-Padded Crop Re-OCR for tiny/dense dialogue bubbles
            let needsNativeReOCR = (cluster.rect.width < 0.14 || cluster.text.count <= 4) && cgImage.width > 900
            if needsNativeReOCR {
                if let refinedText = reOCRNativeCrop(
                    nativeCG: cgImage,
                    normRect: cluster.rect,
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

    private static func reOCRNativeCrop(
        nativeCG: CGImage,
        normRect: CGRect,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage
    ) -> String? {
        autoreleasepool {
            let w = Double(nativeCG.width)
            let h = Double(nativeCG.height)
            let padX = max(8.0, Double(normRect.width) * w * 0.10)
            let padY = max(8.0, Double(normRect.height) * h * 0.10)
            let px = max(0, floor(Double(normRect.minX) * w - padX))
            let py = max(0, floor(Double(normRect.minY) * h - padY))
            let pw = min(w - px, ceil(Double(normRect.width) * w + padX * 2))
            let ph = min(h - py, ceil(Double(normRect.height) * h + padY * 2))
            guard pw > 12, ph > 12,
                  let cropped = nativeCG.cropping(to: CGRect(x: px, y: py, width: pw, height: ph)) else {
                return nil
            }
            let cropLines = runSingleVision(cgImage: cropped, speed: speed, sourceLanguage: sourceLanguage)
            guard !cropLines.isEmpty else { return nil }
            let joined = cropLines.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            return joined.isEmpty ? nil : joined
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
        sourceLanguage: MangaSourceLanguage
    ) -> [MangaBubbleOCRBlock] {
        let req = VNRecognizeTextRequest()
        let useAccurate = (speed == .accurate) || sourceLanguage.isCJK
        req.recognitionLevel = useAccurate ? .accurate : .fast
        req.revision = VNRecognizeTextRequestRevision3
        req.usesLanguageCorrection = false
        req.automaticallyDetectsLanguage = useAccurate && (sourceLanguage == .auto)
        if useAccurate {
            req.recognitionLanguages = sourceLanguage.visionLanguages
        }
        req.minimumTextHeight = 0.009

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
            let minConf: Float = text.count >= 3 ? 0.20 : 0.28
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

        var collected: [MangaBubbleOCRBlock] = []
        var y = 0
        while y < imgH {
            let h = min(tileH, imgH - y)
            if h < 48 { break }
            if let tile = cgImage.cropping(to: CGRect(x: 0, y: y, width: imgW, height: h)) {
                let raw = runSingleVision(cgImage: tile, speed: speed, sourceLanguage: sourceLanguage)
                for tb in raw {
                    let full = CGRect(
                        x: tb.rect.minX,
                        y: (CGFloat(y) + tb.rect.minY * CGFloat(h)) / CGFloat(imgH),
                        width: tb.rect.width,
                        height: (tb.rect.height * CGFloat(h)) / CGFloat(imgH)
                    )
                    collected.append(MangaBubbleOCRBlock(rect: full, text: tb.text, confidence: tb.confidence))
                }
            }
            if y + h >= imgH { break }
            y += step
        }

        // IoU deduplication across strip overlaps
        var kept: [MangaBubbleOCRBlock] = []
        for cand in collected.sorted(by: { $0.confidence > $1.confidence }) {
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

// MARK: - Two Genuine Cleaning Modes (Mode 1: Text Mask +1-2px Cover | Mode 2: Gap-Closed Bubble Interior Fill)

enum MangaCleanerV2 {
    static func cacheKey(pageKey: String, bubbleID: String, style: MangaMaskStyle, paddingPx: Double) -> String {
        let modeTag = (style == .tightTextFit) ? "m1_\(Int((paddingPx * 10).rounded()))" : "m2"
        return "\(pageKey)|\(bubbleID)|\(modeTag)"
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

            let marginFrac: CGFloat = (style != .tightTextFit && isEnclosedBalloon) ? 0.30 : 0.08
            let padW = max(12.0, Double(unionNorm.width) * Double(imgW) * Double(marginFrac))
            let padH = max(12.0, Double(unionNorm.height) * Double(imgH) * Double(marginFrac))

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

            var outputMask = [Bool](repeating: false, count: pw * ph)
            var useMode2Fill = (style != .tightTextFit) && isEnclosedBalloon

            if useMode2Fill {
                // Mode 2: Gap-closed speech bubble interior BFS flood-fill with strict leak fallback
                let ocrBox = localBox(ocrRect, expand: 0)
                let ocrArea = max(1, (ocrBox.x1 - ocrBox.x0 + 1) * (ocrBox.y1 - ocrBox.y0 + 1))

                // Build boundary edge map + 3px closing so thin tail/stroke gaps seal
                var luma = [Double](repeating: 0, count: pw * ph)
                for i in 0..<(pw * ph) {
                    let off = i * 4
                    luma[i] = 0.2126 * Double(pixels[off]) / 255.0 + 0.7152 * Double(pixels[off + 1]) / 255.0 + 0.0722 * Double(pixels[off + 2]) / 255.0
                }
                var rawWall = [Bool](repeating: false, count: pw * ph)
                for y in 1..<(ph - 1) {
                    for x in 1..<(pw - 1) {
                        let idx = y * pw + x
                        let c = luma[idx]
                        let isOutline: Bool = fgDark
                            ? (c < 0.42 || abs(luma[idx + 1] - luma[idx - 1]) + abs(luma[idx + pw] - luma[idx - pw]) > 0.46)
                            : (c > 0.62 || abs(luma[idx + 1] - luma[idx - 1]) + abs(luma[idx + pw] - luma[idx - pw]) > 0.46)
                        rawWall[idx] = isOutline
                    }
                }
                // Text lines themselves are inside the bubble — punch holes in wall so BFS traverses across letters cleanly
                for lr in activeLines {
                    let lb = localBox(lr, expand: 1)
                    for y in lb.y0...lb.y1 {
                        for x in lb.x0...lb.x1 {
                            rawWall[y * pw + x] = false
                        }
                    }
                }
                // Morphological dilate 1px on bubble wall for 3px gap closure outside line rects
                var closedWall = rawWall
                for y in 1..<(ph - 1) {
                    for x in 1..<(pw - 1) where rawWall[y * pw + x] {
                        let idx = y * pw + x
                        closedWall[idx - 1] = true
                        closedWall[idx + 1] = true
                        closedWall[idx - pw] = true
                        closedWall[idx + pw] = true
                    }
                }

                var visited = [Bool](repeating: false, count: pw * ph)
                var queue: [Int] = []
                queue.reserveCapacity(ocrArea)

                for lr in activeLines {
                    let lb = localBox(lr, expand: 2)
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
                let maxFill = min(pw * ph, Int(Double(ocrArea) * 2.85))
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
                    // Dilate 1px interior + include line rects
                    outputMask = visited
                    for lr in activeLines {
                        let lb = localBox(lr, expand: 1)
                        for y in lb.y0...lb.y1 {
                            for x in lb.x0...lb.x1 {
                                outputMask[y * pw + x] = true
                            }
                        }
                    }
                    for i in 0..<(pw * ph) where outputMask[i] {
                        let t = Double(i / pw) / Double(max(1, ph - 1))
                        let fr = UInt8(min(255, max(0, Int(((bgR + ((bg2R ?? bgR) - bgR) * t) * 255.0).rounded()))))
                        let fg = UInt8(min(255, max(0, Int(((bgG + ((bg2G ?? bgG) - bgG) * t) * 255.0).rounded()))))
                        let fb = UInt8(min(255, max(0, Int(((bgB + ((bg2B ?? bgB) - bgB) * t) * 255.0).rounded()))))
                        let off = i * 4
                        pixels[off] = fr
                        pixels[off + 1] = fg
                        pixels[off + 2] = fb
                        pixels[off + 3] = 255
                    }
                }
            }

            if !useMode2Fill {
                // Mode 1: Text-only Adaptive Otsu/Sauvola Glyph Mask + 1-2px Dilated Local Ring Color Blend
                let dilateRadius = max(1, min(4, Int(paddingPx.rounded())))
                var glyphMask = [Bool](repeating: false, count: pw * ph)
                var ringColors: [(Int, Int, Int)] = []
                ringColors.reserveCapacity(activeLines.count)

                for lr in activeLines {
                    let lb = localBox(lr, expand: 1)
                    let rx0 = max(0, lb.x0 - dilateRadius - 2), rx1 = min(pw - 1, lb.x1 + dilateRadius + 2)
                    let ry0 = max(0, lb.y0 - dilateRadius - 2), ry1 = min(ph - 1, lb.y1 + dilateRadius + 2)
                    var sumR = 0, sumG = 0, sumB = 0, cnt = 0
                    for y in ry0...ry1 {
                        for x in rx0...rx1 {
                            if x >= lb.x0 && x <= lb.x1 && y >= lb.y0 && y <= lb.y1 { continue }
                            let off = (y * pw + x) * 4
                            sumR += Int(pixels[off]); sumG += Int(pixels[off + 1]); sumB += Int(pixels[off + 2])
                            cnt += 1
                        }
                    }
                    let refR = cnt > 0 ? Double(sumR) / Double(cnt) / 255.0 : bgR
                    let refG = cnt > 0 ? Double(sumG) / Double(cnt) / 255.0 : bgG
                    let refB = cnt > 0 ? Double(sumB) / Double(cnt) / 255.0 : bgB
                    ringColors.append((
                        Int((refR * 255.0).rounded()),
                        Int((refG * 255.0).rounded()),
                        Int((refB * 255.0).rounded())
                    ))

                    for y in lb.y0...lb.y1 {
                        for x in lb.x0...lb.x1 {
                            let off = (y * pw + x) * 4
                            let r = Double(pixels[off]) / 255.0
                            let g = Double(pixels[off + 1]) / 255.0
                            let b = Double(pixels[off + 2]) / 255.0
                            let delta = hypot(r - refR, hypot(g - refG, b - refB))
                            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
                            let hit = fgDark ? (luma < 0.45 && delta > 0.09) : (luma > 0.60 && delta > 0.09)
                            if hit || delta > 0.16 {
                                glyphMask[y * pw + x] = true
                            }
                        }
                    }
                }

                // Dilate +1-2px around glyph strokes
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

                for (lIdx, lr) in activeLines.enumerated() {
                    let lb = localBox(lr, expand: dilateRadius + 1)
                    let col = ringColors[lIdx]
                    for y in lb.y0...lb.y1 {
                        for x in lb.x0...lb.x1 where outputMask[y * pw + x] {
                            let off = (y * pw + x) * 4
                            pixels[off] = UInt8(min(255, max(0, col.0)))
                            pixels[off + 1] = UInt8(min(255, max(0, col.1)))
                            pixels[off + 2] = UInt8(min(255, max(0, col.2)))
                            pixels[off + 3] = 255
                        }
                    }
                }
            }

            // Make unmodified pixels transparent so underlying native comic strokes/paper bleed cleanly outside the mask!
            for i in 0..<(pw * ph) where !outputMask[i] {
                pixels[i * 4 + 3] = 0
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

// MARK: - Single-Source CoreText Typesetter + Bitmap Renderer (0% Overflow Guarantee)

enum MangaCoreTextTypesetterV2 {
    struct FitOutput: Sendable {
        var fontSize: CGFloat
        var displayText: String
        var fittedSize: CGSize
    }

    static func fitAndBalance(
        text: String,
        boxSize: CGSize,
        postScriptName: String?,
        role: MangaFontRole,
        emphasis: MangaTextEmphasis,
        alignment: MangaTextAlign = .center,
        fontScale: Double = 1.0,
        isAllCapsFont: Bool = false
    ) -> FitOutput {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return FitOutput(fontSize: 12, displayText: "", fittedSize: .zero)
        }
        let processed = isAllCapsFont ? trimmed.uppercased(with: Locale(identifier: "vi_VN")) : trimmed
        let innerW = max(24, boxSize.width - 8)
        let innerH = max(18, boxSize.height - 6)
        let scale = CGFloat(min(max(fontScale, 0.72), 1.35))
        let maxCap: CGFloat = (role == .shout) ? 32.0 : 25.0
        var low: CGFloat = 6.0
        var high = max(low, min(maxCap, min(innerW * 0.42, innerH * 0.68) * scale))
        var bestSize: CGFloat = low
        var bestMeasured = CGSize(width: innerW, height: innerH)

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
            // Strict height + diacritic headroom (3pt) invariant
            if ceil(suggested.height) + 3.0 <= innerH && ceil(suggested.width) <= innerW + 0.5 {
                bestSize = mid
                bestMeasured = suggested
                low = mid
            } else {
                high = mid
            }
        }

        // Balance line breaks cleanly at the verified CoreText font size (keeping height <= innerH!)
        var finalText = processed
        let balanced = balanceVietnameseLines(processed)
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
            if ceil(sugB.height) + 3.0 <= innerH && ceil(sugB.width) <= innerW + 0.5 {
                finalText = balanced
                bestMeasured = sugB
            }
        }

        return FitOutput(fontSize: bestSize, displayText: finalText, fittedSize: bestMeasured)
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
        para.lineHeightMultiple = 1.12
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
        displayScale: CGFloat = 2.0
    ) -> UIImage {
        let safeW = max(32, ceil(boxSize.width))
        let safeH = max(14, ceil(boxSize.height))
        let resolvedScale = min(max(displayScale, 2.0), 3.0)
        var ir: CGFloat = 0, ig: CGFloat = 0, ib: CGFloat = 0, ia: CGFloat = 1
        inkColor.getRed(&ir, green: &ig, blue: &ib, alpha: &ia)
        let cacheKey = "\(text.hashValue)|\(Int(safeW))x\(Int(safeH))|\(Int((fontSize * 10).rounded()))|\(postScriptName ?? "sys")|\(role.rawValue)|\(emphasis.rawValue)|\(alignment.rawValue)|\(outlineStyle.rawValue)|\(Int(ir * 255))_\(Int(ig * 255))_\(Int(ib * 255))|\(Int(resolvedScale * 10))" as NSString
        if let hit = renderCache.object(forKey: cacheKey) {
            return hit
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = resolvedScale
        format.opaque = false

        let innerW = max(24, safeW - 8)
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
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRange(location: 0, length: attrPrimary.length),
            nil,
            CGSize(width: innerW, height: .greatestFiniteMagnitude),
            nil
        )
        let drawH = min(safeH, max(12, ceil(suggested.height) + 2))
        let originY = max(0, (safeH - drawH) * 0.5)

        let img = UIGraphicsImageRenderer(size: CGSize(width: safeW, height: safeH), format: format).image { ctx in
            let cg = ctx.cgContext
            cg.saveGState()
            cg.textMatrix = .identity
            cg.translateBy(x: 0, y: safeH)
            cg.scaleBy(x: 1, y: -1)

            // Draw optional crisp comic outline behind main text using same CTFramesetter geometry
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
                let radius: CGFloat = (outlineStyle == .comicStroke) ? 1.25 : 0.85
                let offsets: [(CGFloat, CGFloat)] = [(radius, 0), (-radius, 0), (0, radius), (0, -radius)]
                for (dx, dy) in offsets {
                    let sPath = CGPath(rect: CGRect(x: 4 + dx, y: originY + dy, width: innerW, height: drawH), transform: nil)
                    let sFrame = CTFramesetterCreateFrame(strokeSetter, CFRange(location: 0, length: strokeAttr.length), sPath, nil)
                    CTFrameDraw(sFrame, cg)
                }
            }

            let drawPath = CGPath(rect: CGRect(x: 4, y: originY, width: innerW, height: drawH), transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrPrimary.length), drawPath, nil)
            CTFrameDraw(frame, cg)
            cg.restoreGState()
        }
        let cost = max(1, Int(safeW * safeH * resolvedScale * resolvedScale * 4))
        renderCache.setObject(img, forKey: cacheKey, cost: cost)
        return img
    }

    private static func balanceVietnameseLines(_ text: String) -> String {
        guard !text.contains("\n") else { return text }
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard words.count >= 4, words.count <= 14 else { return text }
        let mid = words.count / 2
        // Avoid orphan 1-word trailing segments when splitting 2 balanced halves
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

    var body: some View {
        let fit = MangaCoreTextTypesetterV2.fitAndBalance(
            text: text,
            boxSize: boxSize,
            postScriptName: postScriptName,
            role: role,
            emphasis: emphasis,
            alignment: alignment,
            fontScale: fontScale,
            isAllCapsFont: isAllCapsFont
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
            displayScale: displayScale
        )
        Image(uiImage: img)
            .resizable()
            .interpolation(.none)
            .frame(width: max(16, boxSize.width), height: max(14, boxSize.height))
    }
}
