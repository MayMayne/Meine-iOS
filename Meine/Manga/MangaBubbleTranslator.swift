import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import UIKit
import Vision

// MARK: - Next-Gen On-Device Tiled Vision OCR + Adaptive Bubble Mask + AI Comic Font Selector

enum MangaTranslateBackend: String, CaseIterable, Identifiable, Codable, Sendable {
    case aiGateway
    case googleFree

    var id: String { rawValue }

    var label: String {
        switch self {
        case .aiGateway: return "AI thông minh (Tự chọn font & văn phong)"
        case .googleFree: return "Google Dịch miễn phí (0 token)"
        }
    }

    var shortLabel: String {
        switch self {
        case .aiGateway: return "AI"
        case .googleFree: return "Google"
        }
    }
}

enum MangaOCRSpeed: String, CaseIterable, Identifiable, Codable, Sendable {
    case fast
    case accurate

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fast: return "Nhanh (Tiếng Anh / Latinh)"
        case .accurate: return "Chính xác (Nhật / Hàn / Trung / Webtoon)"
        }
    }
}

struct MangaTargetLanguage: Identifiable, Hashable, Sendable {
    let code: String
    let aiName: String
    let label: String
    var id: String { code }

    static let presets: [MangaTargetLanguage] = [
        MangaTargetLanguage(code: "vi", aiName: "tiếng Việt", label: "Tiếng Việt"),
        MangaTargetLanguage(code: "en", aiName: "English", label: "English"),
        MangaTargetLanguage(code: "zh-CN", aiName: "tiếng Trung Giản thể", label: "中文"),
        MangaTargetLanguage(code: "ja", aiName: "tiếng Nhật", label: "日本語"),
        MangaTargetLanguage(code: "ko", aiName: "tiếng Hàn", label: "한국어")
    ]

    static func forCode(_ code: String) -> MangaTargetLanguage {
        presets.first(where: { $0.code == code }) ?? presets[0]
    }
}

struct TranslatedBubble: Codable, Identifiable, Equatable, Sendable {
    var id: String
    /// Outer normalized `(0...1)` erasure/mask rect in top-left SwiftUI coordinate space.
    var rect: CGRect
    /// Exact normalized `(0...1)` bounding box of original OCR glyphs erased in Pass 1.
    var ocrRect: CGRect
    /// Safe inner normalized `(0...1)` rect for typesetting translated text in Pass 2.
    var textRect: CGRect
    /// Individual OCR line rects for tight glyph-only erasure on floating SFX over artwork.
    var lineRects: [CGRect]
    var originalText: String
    var translatedText: String
    var shape: MangaBubbleShape
    var bgR: Double
    var bgG: Double
    var bgB: Double
    var bg2R: Double?
    var bg2G: Double?
    var bg2B: Double?
    var bgConfidence: Double
    var fgDark: Bool
    var isVerticalSource: Bool
    var role: MangaFontRole
    var customFontID: String?
    var emphasis: MangaTextEmphasis
    var alignment: MangaTextAlign
    var outline: MangaOutlineStyle
    var originalFontProfile: FontVisualProfile?
    var lineBgHexes: [String]?

    init(
        id: String,
        rect: CGRect,
        ocrRect: CGRect? = nil,
        textRect: CGRect? = nil,
        lineRects: [CGRect] = [],
        originalText: String,
        translatedText: String,
        shape: MangaBubbleShape = .oval,
        bgR: Double,
        bgG: Double,
        bgB: Double,
        bg2R: Double? = nil,
        bg2G: Double? = nil,
        bg2B: Double? = nil,
        bgConfidence: Double = 0.9,
        fgDark: Bool,
        isVerticalSource: Bool,
        role: MangaFontRole = .dialogue,
        customFontID: String? = nil,
        emphasis: MangaTextEmphasis = .normal,
        alignment: MangaTextAlign = .center,
        outline: MangaOutlineStyle = .none,
        originalFontProfile: FontVisualProfile? = nil,
        lineBgHexes: [String]? = nil
    ) {
        self.id = id
        self.rect = rect
        self.ocrRect = ocrRect ?? rect
        self.textRect = textRect ?? rect
        self.lineRects = lineRects
        self.originalText = originalText
        self.translatedText = translatedText
        self.shape = shape
        self.bgR = bgR
        self.bgG = bgG
        self.bgB = bgB
        self.bg2R = bg2R
        self.bg2G = bg2G
        self.bg2B = bg2B
        self.bgConfidence = bgConfidence
        self.fgDark = fgDark
        self.isVerticalSource = isVerticalSource
        self.role = role
        self.customFontID = customFontID
        self.emphasis = emphasis
        self.alignment = alignment
        self.outline = outline
        self.originalFontProfile = originalFontProfile
        self.lineBgHexes = lineBgHexes
    }

    enum CodingKeys: String, CodingKey {
        case id, rect, ocrRect, textRect, lineRects, originalText, translatedText, shape
        case bgR, bgG, bgB, bg2R, bg2G, bg2B, bgConfidence, fgDark, isVerticalSource
        case role, customFontID, emphasis, alignment, outline, originalFontProfile, lineBgHexes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        rect = try c.decode(CGRect.self, forKey: .rect)
        ocrRect = try c.decodeIfPresent(CGRect.self, forKey: .ocrRect) ?? rect
        textRect = try c.decodeIfPresent(CGRect.self, forKey: .textRect) ?? rect
        lineRects = try c.decodeIfPresent([CGRect].self, forKey: .lineRects) ?? []
        originalText = try c.decode(String.self, forKey: .originalText)
        translatedText = try c.decode(String.self, forKey: .translatedText)
        shape = try c.decodeIfPresent(MangaBubbleShape.self, forKey: .shape) ?? .oval
        bgR = try c.decode(Double.self, forKey: .bgR)
        bgG = try c.decode(Double.self, forKey: .bgG)
        bgB = try c.decode(Double.self, forKey: .bgB)
        bg2R = try c.decodeIfPresent(Double.self, forKey: .bg2R)
        bg2G = try c.decodeIfPresent(Double.self, forKey: .bg2G)
        bg2B = try c.decodeIfPresent(Double.self, forKey: .bg2B)
        bgConfidence = try c.decodeIfPresent(Double.self, forKey: .bgConfidence) ?? 0.9
        fgDark = try c.decode(Bool.self, forKey: .fgDark)
        isVerticalSource = try c.decodeIfPresent(Bool.self, forKey: .isVerticalSource) ?? false
        role = try c.decodeIfPresent(MangaFontRole.self, forKey: .role) ?? .dialogue
        customFontID = try c.decodeIfPresent(String.self, forKey: .customFontID)
        emphasis = try c.decodeIfPresent(MangaTextEmphasis.self, forKey: .emphasis) ?? .normal
        alignment = try c.decodeIfPresent(MangaTextAlign.self, forKey: .alignment) ?? .center
        outline = try c.decodeIfPresent(MangaOutlineStyle.self, forKey: .outline) ?? .none
        originalFontProfile = try c.decodeIfPresent(FontVisualProfile.self, forKey: .originalFontProfile)
        lineBgHexes = try c.decodeIfPresent([String].self, forKey: .lineBgHexes)
    }
}

struct MangaBubbleOCRBlock: Equatable, Sendable {
    /// Normalized `(0...1)` rect in top-left SwiftUI coordinate space.
    var rect: CGRect
    var text: String
    var confidence: Float

    init(rect: CGRect, text: String, confidence: Float = 0.85) {
        self.rect = rect
        self.text = text
        self.confidence = confidence
    }
}

/// Fast downsampled sRGB page buffer (~512px wide) shared across barrier-aware clustering and bubble segmentation.
struct MangaPageAnalysisBuffer: Sendable {
    let width: Int
    let height: Int
    let rgba: [UInt8]

    init?(cgImage: CGImage, maxWidth: Int = 512) {
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > 16, srcH > 16 else { return nil }
        let scale = min(Double(maxWidth) / Double(srcW), 1.0)
        let w = max(32, Int((Double(srcW) * scale).rounded()))
        let h = max(32, min(2800, Int((Double(srcH) * scale).rounded())))
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        self.width = w
        self.height = h
        self.rgba = pixels
    }

    init(width: Int, height: Int, rgba: [UInt8]) {
        self.width = max(1, width)
        self.height = max(1, height)
        self.rgba = rgba
    }

    @inline(__always)
    func rgbAt(x: Int, y: Int) -> (r: Double, g: Double, b: Double) {
        let cx = min(max(x, 0), width - 1)
        let cy = min(max(y, 0), height - 1)
        let off = (cy * width + cx) * 4
        return (Double(rgba[off]) / 255.0, Double(rgba[off + 1]) / 255.0, Double(rgba[off + 2]) / 255.0)
    }

    @inline(__always)
    func lumaAt(x: Int, y: Int) -> Double {
        let c = rgbAt(x: x, y: y)
        return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
    }

    /// Returns `true` if a strong separating barrier (dark outline on light bubbles, bright gutter on dark bubbles) separates two pixel-space rects.
    func hasDarkBarrier(between a: CGRect, and b: CGRect, pageSize: CGSize) -> Bool {
        guard pageSize.width > 0, pageSize.height > 0 else { return false }
        let sx = Double(width) / Double(pageSize.width)
        let sy = Double(height) / Double(pageSize.height)

        let ax = Double(min(max(b.midX, a.minX), a.maxX)) * sx
        let ay = Double(min(max(b.midY, a.minY), a.maxY)) * sy
        let bx = Double(min(max(a.midX, b.minX), b.maxX)) * sx
        let by = Double(min(max(a.midY, b.minY), b.maxY)) * sy
        let dx = bx - ax
        let dy = by - ay
        let dist = hypot(dx, dy)
        guard dist >= 3.0 else { return false }

        let steps = min(48, max(8, Int(dist)))
        let nx = -dy / dist
        let ny = dx / dist

        var endpointSamples: [Double] = []
        endpointSamples.reserveCapacity(4)
        for t in [0.08, 0.92] {
            for offset in [-2.0, 2.0] {
                let x = Int((ax + dx * t + nx * offset).rounded())
                let y = Int((ay + dy * t + ny * offset).rounded())
                endpointSamples.append(lumaAt(x: x, y: y))
            }
        }
        endpointSamples.sort()
        let bgLuma = endpointSamples[endpointSamples.count / 2]
        let isDarkBubble = bgLuma < 0.42

        let startStep = Int((Double(steps) * 0.12).rounded())
        let endStep = max(startStep, Int((Double(steps) * 0.88).rounded()))
        var barrierHits = 0
        for offset in [-2.0, 0.0, 2.0] {
            var minLuma = 1.0
            var maxLuma = 0.0
            var barrierRun = 0
            var maxBarrierRun = 0
            for s in startStep...endStep {
                let t = Double(s) / Double(steps)
                let x = Int((ax + dx * t + nx * offset).rounded())
                let y = Int((ay + dy * t + ny * offset).rounded())
                let l = lumaAt(x: x, y: y)
                minLuma = min(minLuma, l)
                maxLuma = max(maxLuma, l)
                let isBarrierPixel = isDarkBubble ? (l > 0.72) : (l < 0.26)
                if isBarrierPixel {
                    barrierRun += 1
                    maxBarrierRun = max(maxBarrierRun, barrierRun)
                } else {
                    barrierRun = 0
                }
            }
            if maxBarrierRun >= 2 && (maxLuma - minLuma) > 0.36 {
                barrierHits += 1
            }
        }
        return barrierHits >= 2
    }
}

struct MangaClusteredBubble: Sendable {
    var rect: CGRect
    var lineRects: [CGRect]
    var text: String
    var isVertical: Bool
    var relativeScale: Double
}

enum MangaBubbleClusterer {
    /// Backward-compatible wrapper (assumes standard 1000×1420 manga aspect).
    static func cluster(_ blocks: [MangaBubbleOCRBlock]) -> [(rect: CGRect, text: String, isVertical: Bool)] {
        clusterDetailed(blocks, imageSize: CGSize(width: 1000, height: 1420), isRTLPage: false, buffer: nil)
            .map { ($0.rect, $0.text, $0.isVertical) }
    }

    /// Pixel-space, barrier-aware, furigana-safe speech bubble clusterer.
    /// Operates strictly in uniform pixel coordinates so tall 1:8 Webtoon strips never distort aspect ratios or merge across panels.
    static func clusterDetailed(
        _ blocks: [MangaBubbleOCRBlock],
        imageSize: CGSize,
        isRTLPage: Bool,
        buffer: MangaPageAnalysisBuffer?
    ) -> [MangaClusteredBubble] {
        let imgW = max(imageSize.width, 100)
        let imgH = max(imageSize.height, 100)

        struct PxBlock {
            let norm: CGRect
            let px: CGRect
            let text: String
            let isVertical: Bool
            var isFurigana: Bool
        }

        let pxBlocks: [PxBlock] = blocks.compactMap { b in
            let trimmed = b.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let px = CGRect(
                x: b.rect.minX * imgW,
                y: b.rect.minY * imgH,
                width: b.rect.width * imgW,
                height: b.rect.height * imgH
            )
            // Reject tiny noise speckles and extreme-edge page numbers
            if px.width < imgW * 0.009 && px.height < imgW * 0.009 { return nil }
            if trimmed.count <= 2 && trimmed.allSatisfy({ $0.isNumber }) {
                if b.rect.maxY > 0.94 || b.rect.minY < 0.04 { return nil }
            }
            if isScreentoneNoise(trimmed, pxRect: px) { return nil }
            let vertical = (px.height > px.width * 1.42) && (trimmed.count >= 2 || containsCJK(trimmed))
            return PxBlock(norm: b.rect, px: px, text: trimmed, isVertical: vertical, isFurigana: false)
        }
        guard !pxBlocks.isEmpty else { return [] }

        // Mark narrow Japanese kana furigana columns hugging the right side of a taller kanji column:
        // exclude their text from OCR string while keeping their rect in the erasure mask!
        var marked = pxBlocks
        for i in 0..<marked.count where marked[i].isVertical && isPureKana(marked[i].text) {
            let fi = marked[i].px
            for j in 0..<marked.count where i != j && marked[j].isVertical {
                let mj = marked[j].px
                let yOverlap = max(0, min(fi.maxY, mj.maxY) - max(fi.minY, mj.minY))
                let rightGap = fi.minX - mj.maxX
                if fi.width <= mj.width * 0.62,
                   rightGap >= -mj.width * 0.25 && rightGap <= mj.width * 0.55,
                   yOverlap >= fi.height * 0.45 {
                    marked[i].isFurigana = true
                    break
                }
            }
        }

        var parent = Array(0..<marked.count)
        var clusterBounds = marked.map(\.px)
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
            if ra != rb {
                parent[ra] = rb
                clusterBounds[rb] = clusterBounds[ra].union(clusterBounds[rb])
            }
        }

        for i in 0..<marked.count {
            let a = marked[i].px
            let aVert = marked[i].isVertical
            let aOrphan = !aVert && marked[i].text.count <= 2
            for j in (i + 1)..<marked.count {
                let b = marked[j].px
                let bVert = marked[j].isVertical
                let bOrphan = !bVert && marked[j].text.count <= 2

                let hGap = max(0, max(a.minX - b.maxX, b.minX - a.maxX))
                let vGap = max(0, max(a.minY - b.maxY, b.minY - a.maxY))
                let xOverlap = max(0, min(a.maxX, b.maxX) - max(a.minX, b.minX))
                let yOverlap = max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY))

                let lineH = max(min(a.height, b.height), imgW * 0.015)
                let colW = max(min(a.width, b.width), imgW * 0.016)

                // Horizontal lines stacked inside a speech bubble (in pixel coordinates!)
                let stackMatch = (!aVert && !bVert)
                    && ((xOverlap > 0 && vGap <= lineH * 1.65)
                        || (vGap <= lineH * 1.25 && hGap <= min(a.width, b.width) * 0.35))
                    && abs(a.midX - b.midX) <= max(a.width, b.width) * 0.78

                // Side-by-side fragments on the same horizontal line
                let sameLineMatch = (!aVert && !bVert)
                    && hGap <= lineH * 1.35
                    && yOverlap >= min(a.height, b.height) * 0.48

                // Vertical Japanese/Chinese columns side-by-side inside one tall speech bubble
                let verticalColumnMatch = (aVert && bVert)
                    && hGap <= colW * 1.35
                    && (yOverlap > 0 || vGap <= colW * 1.1)
                    && abs(a.midY - b.midY) <= max(a.height, b.height) * 0.65

                // Vertical column split into upper/lower fragments (e.g. punctuation break or Vision gap)
                let verticalContinuationMatch = (aVert && bVert)
                    && vGap <= colW * 1.35
                    && xOverlap >= min(a.width, b.width) * 0.45

                // Short 1-2 char CJK/punctuation orphans adjacent to a vertical column
                let orphanBridgeMatch = ((aOrphan && bVert) || (bOrphan && aVert))
                    && ((vGap <= colW * 1.25 && xOverlap >= min(a.width, b.width) * 0.30)
                        || (hGap <= colW * 1.15 && yOverlap >= min(a.height, b.height) * 0.30))

                // Furigana attached to its host vertical column
                let furiganaLink = (marked[i].isFurigana || marked[j].isFurigana)
                    && hGap <= colW * 0.9
                    && yOverlap >= min(a.height, b.height) * 0.40

                if stackMatch || sameLineMatch || verticalColumnMatch || verticalContinuationMatch || orphanBridgeMatch || furiganaLink {
                    // Prevent merging across black panel gutters or separating outlines
                    if !furiganaLink, let buf = buffer, buf.hasDarkBarrier(between: a, and: b, pageSize: imageSize) {
                        continue
                    }
                    // Guard against runaway transitive cluster spanning > 72% of page width
                    let merged = clusterBounds[find(i)].union(clusterBounds[find(j)])
                    if merged.width > imgW * 0.72 || merged.height > imgW * 0.95 {
                        continue
                    }
                    union(i, j)
                }
            }
        }

        var groups: [Int: [PxBlock]] = [:]
        for i in 0..<marked.count {
            groups[find(i), default: []].append(marked[i])
        }

        // Estimate median glyph size across page to compute relative emphasis scale
        let charSizes = marked.filter { !$0.isFurigana }.map { blk -> Double in
            blk.isVertical ? Double(blk.px.width) : Double(blk.px.height)
        }.sorted()
        let medianCharPx = max(12.0, charSizes.isEmpty ? 24.0 : charSizes[charSizes.count / 2])

        var result: [MangaClusteredBubble] = []
        result.reserveCapacity(groups.count)
        for (_, items) in groups {
            var pxBox = items[0].px
            for item in items.dropFirst() {
                pxBox = pxBox.union(item.px)
            }
            let contentItems = items.filter { !$0.isFurigana }
            guard !contentItems.isEmpty else { continue }

            let verticalCount = contentItems.filter(\.isVertical).count
            let isVertical = verticalCount > 0 && verticalCount * 2 >= contentItems.count

            let ordered: [PxBlock]
            if isVertical {
                // Japanese/Chinese vertical manga reads right-to-left, top-to-bottom
                ordered = contentItems.sorted { lhs, rhs in
                    if abs(lhs.px.midX - rhs.px.midX) > max(min(lhs.px.width, rhs.px.width) * 0.55, 8) {
                        return lhs.px.midX > rhs.px.midX
                    }
                    return lhs.px.minY < rhs.px.minY
                }
            } else {
                ordered = contentItems.sorted { lhs, rhs in
                    if abs(lhs.px.midY - rhs.px.midY) > min(lhs.px.height, rhs.px.height) * 0.52 {
                        return lhs.px.minY < rhs.px.minY
                    }
                    return lhs.px.minX < rhs.px.minX
                }
            }

            let joined = ordered
                .map(\.text)
                .filter { !$0.isEmpty }
                .joined(separator: isVertical ? "" : " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !joined.isEmpty else { continue }

            let avgCharPx = contentItems.reduce(0.0) { acc, item in
                acc + (item.isVertical ? Double(item.px.width) : Double(item.px.height))
            } / Double(contentItems.count)
            let relScale = avgCharPx / medianCharPx

            // Gentle uniform pixel padding (never inflated by tall webtoon aspect ratio!)
            let padX = min(imgW * 0.018, max(imgW * 0.007, pxBox.width * 0.08))
            let padY = min(imgW * 0.018, max(imgW * 0.007, pxBox.height * 0.10))
            let paddedPx = CGRect(
                x: max(0, pxBox.minX - padX),
                y: max(0, pxBox.minY - padY),
                width: min(imgW - max(0, pxBox.minX - padX), pxBox.width + padX * 2),
                height: min(imgH - max(0, pxBox.minY - padY), pxBox.height + padY * 2)
            )
            let normRect = CGRect(
                x: paddedPx.minX / imgW,
                y: paddedPx.minY / imgH,
                width: paddedPx.width / imgW,
                height: paddedPx.height / imgH
            )
            result.append(MangaClusteredBubble(
                rect: normRect,
                lineRects: items.map(\.norm),
                text: joined,
                isVertical: isVertical,
                relativeScale: relScale
            ))
        }

        // Deterministic panel-tier reading order in pixel Y bands: RTL for Japanese vertical manga, LTR for Korean/English/Webtoon
        let verticalBubbles = result.filter(\.isVertical).count
        let useRTL = isRTLPage || (verticalBubbles > result.count / 2)
        let rowTolerance = (imgW * 0.10) / imgH
        let byTop = result.sorted { $0.rect.minY < $1.rect.minY }
        var orderedOut: [MangaClusteredBubble] = []
        orderedOut.reserveCapacity(byTop.count)
        var tier: [MangaClusteredBubble] = []
        var tierAnchorY: CGFloat = 0
        for bubble in byTop {
            if tier.isEmpty {
                tier = [bubble]
                tierAnchorY = bubble.rect.minY
            } else if (bubble.rect.minY - tierAnchorY) <= rowTolerance {
                tier.append(bubble)
            } else {
                orderedOut.append(contentsOf: tier.sorted {
                    useRTL ? ($0.rect.midX > $1.rect.midX) : ($0.rect.midX < $1.rect.midX)
                })
                tier = [bubble]
                tierAnchorY = bubble.rect.minY
            }
        }
        if !tier.isEmpty {
            orderedOut.append(contentsOf: tier.sorted {
                useRTL ? ($0.rect.midX > $1.rect.midX) : ($0.rect.midX < $1.rect.midX)
            })
        }
        return orderedOut
    }

    private static func isScreentoneNoise(_ text: String, pxRect: CGRect) -> Bool {
        let validShortPunct: Set<String> = ["...", "…", "!", "?", "?!", "!?", "!!", "??", "…!"]
        if validShortPunct.contains(text) { return false }
        let stripped = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if stripped.allSatisfy({ "|/\\-_~.=:*+^`'\"".contains($0) }) { return true }
        let aspect = max(pxRect.width / max(pxRect.height, 1), pxRect.height / max(pxRect.width, 1))
        if aspect > 14.0 && stripped.count <= 2 { return true }
        return false
    }

    private static func containsCJK(_ s: String) -> Bool {
        for scalar in s.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x30FF).contains(v) || (0x4E00...0x9FFF).contains(v) || (0xAC00...0xD7AF).contains(v) {
                return true
            }
        }
        return false
    }

    private static func isPureKana(_ s: String) -> Bool {
        var sawKana = false
        for scalar in s.unicodeScalars {
            let v = scalar.value
            if (0x3041...0x309F).contains(v) || (0x30A1...0x30FF).contains(v) || v == 0x30FC {
                sawKana = true
            } else if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                continue
            } else {
                return false
            }
        }
        return sawKana
    }
}

struct MangaBubbleAppearance: Sendable {
    var maskRect: CGRect
    var ocrRect: CGRect
    var textRect: CGRect
    var shape: MangaBubbleShape
    var bgR: Double
    var bgG: Double
    var bgB: Double
    var bg2R: Double?
    var bg2G: Double?
    var bg2B: Double?
    var confidence: Double
    var fgDark: Bool
    var originalFontProfile: FontVisualProfile? = nil
    var lineBgHexes: [String]? = nil
}

/// Zero-allocation CPU pixel analyzer (<0.4ms) that extracts stroke weight, slant, outline, true original ink color,
/// and stroke style from the original speech bubble in the 480px sRGB buffer.
enum OriginalFontStyleAnalyzer {
    static func promptTag(for profile: FontVisualProfile) -> String {
        var parts = [profile.strokeStyle.rawValue, profile.weight.rawValue]
        if profile.isItalic { parts.append("italic") }
        if profile.hasOutline { parts.append("outline") }
        return parts.joined(separator: "-")
    }

    static func analyze(
        in buffer: MangaPageAnalysisBuffer?,
        rect: CGRect,
        bgR: Double,
        bgG: Double,
        bgB: Double,
        fgDark: Bool,
        shape: MangaBubbleShape,
        relativeScale: Double
    ) -> FontVisualProfile {
        let fallbackWeight: FontWeightClass = relativeScale >= 1.35 ? .heavy : (relativeScale <= 0.82 ? .light : .regular)
        let fallbackStyle: FontStrokeStyle = {
            if shape == .floating || shape == .spiky || relativeScale >= 1.35 { return .brush }
            if shape == .rectBox { return .serif }
            if !fgDark { return .horror }
            return .handwritten
        }()

        guard let buffer, buffer.width > 8, buffer.height > 8 else {
            return FontVisualProfile(
                strokeStyle: fallbackStyle,
                weight: fallbackWeight,
                isItalic: false,
                isCondensed: false,
                isAllCaps: shape == .floating || relativeScale >= 1.25,
                inkColorHex: fgDark ? "#111318" : "#F7F8FA",
                hasOutline: shape == .floating
            )
        }

        let bw = buffer.width
        let bh = buffer.height
        let x0 = max(1, Int(floor(rect.minX * CGFloat(bw))))
        let y0 = max(1, Int(floor(rect.minY * CGFloat(bh))))
        let x1 = min(bw - 2, Int(ceil(rect.maxX * CGFloat(bw))))
        let y1 = min(bh - 2, Int(ceil(rect.maxY * CGFloat(bh))))
        guard x1 - x0 >= 3, y1 - y0 >= 3 else {
            return FontVisualProfile(
                strokeStyle: fallbackStyle,
                weight: fallbackWeight,
                isItalic: false,
                isCondensed: false,
                isAllCaps: shape == .floating || relativeScale >= 1.25,
                inkColorHex: fgDark ? "#111318" : "#F7F8FA",
                hasOutline: shape == .floating
            )
        }

        let bgLum = RelativeLuminance.value(r: bgR, g: bgG, b: bgB)
        var inkCount = 0
        var minIX = x1, maxIX = x0, minIY = y1, maxIY = y0
        var topSumX = 0.0, topCount = 0
        var botSumX = 0.0, botCount = 0
        var outlineHits = 0
        var roughTransitions = 0
        let midY = (y0 + y1) / 2

        // Collect all non-background glyph pixels regardless of luminance polarity so vivid colored ink (red/blue/gold) is preserved!
        var candidates: [(r: UInt8, g: UInt8, b: UInt8, dist: Double)] = []
        candidates.reserveCapacity(min(2048, (x1 - x0 + 1) * (y1 - y0 + 1) / 3))

        for y in y0...y1 {
            var prevInk = false
            for x in x0...x1 {
                let off = (y * bw + x) * 4
                let r8 = buffer.rgba[off]
                let g8 = buffer.rgba[off + 1]
                let b8 = buffer.rgba[off + 2]
                let r = Double(r8) / 255.0
                let g = Double(g8) / 255.0
                let b = Double(b8) / 255.0
                // Weighted perceptual sRGB distance from background
                let dr = r - bgR
                let dg = g - bgG
                let db = b - bgB
                let dist = sqrt(0.30 * dr * dr + 0.59 * dg * dg + 0.11 * db * db)
                let euclid = hypot(dr, hypot(dg, db))
                let isInk = euclid > 0.24 || dist > 0.18

                if isInk {
                    inkCount += 1
                    candidates.append((r8, g8, b8, euclid))
                    if x < minIX { minIX = x }
                    if x > maxIX { maxIX = x }
                    if y < minIY { minIY = y }
                    if y > maxIY { maxIY = y }
                    if y < midY {
                        topSumX += Double(x); topCount += 1
                    } else {
                        botSumX += Double(x); botCount += 1
                    }
                    if !prevInk { roughTransitions += 1 }
                    // Check immediate left neighbor for opposing high-contrast stroke halo
                    if outlineHits < 24 {
                        let loff = (y * bw + (x - 1)) * 4
                        let lr = Double(buffer.rgba[loff]) / 255.0
                        let lg = Double(buffer.rgba[loff + 1]) / 255.0
                        let lb = Double(buffer.rgba[loff + 2]) / 255.0
                        let nLum = RelativeLuminance.value(r: lr, g: lg, b: lb)
                        if (fgDark && nLum > 0.88 && abs(nLum - bgLum) > 0.18)
                            || (!fgDark && nLum < 0.14 && abs(nLum - bgLum) > 0.18) {
                            outlineHits += 1
                        }
                    }
                }
                prevInk = isInk
            }
        }

        guard inkCount > 4 else {
            return FontVisualProfile(
                strokeStyle: fallbackStyle,
                weight: fallbackWeight,
                isItalic: false,
                isCondensed: false,
                isAllCaps: shape == .floating || relativeScale >= 1.25,
                inkColorHex: fgDark ? "#111318" : "#F7F8FA",
                hasOutline: outlineHits >= 4
            )
        }

        let boxW = max(1, maxIX - minIX + 1)
        let boxH = max(1, maxIY - minIY + 1)
        let density = Double(inkCount) / Double(boxW * boxH)

        let weight: FontWeightClass = {
            if relativeScale >= 1.38 || density >= 0.34 { return .heavy }
            if density >= 0.22 { return .bold }
            if density < 0.11 { return .light }
            return .regular
        }()

        let slantShear: Double = {
            guard topCount > 2, botCount > 2 else { return 0 }
            let meanTop = topSumX / Double(topCount)
            let meanBot = botSumX / Double(botCount)
            return (meanTop - meanBot) / Double(max(4, boxH))
        }()
        let isItalic = slantShear > 0.14
        let roughness = Double(roughTransitions) / Double(max(1, inkCount))
        let hasOutline = shape == .floating ? (outlineHits >= 3) : (outlineHits >= 6)

        let style: FontStrokeStyle = {
            if shape == .floating || shape == .spiky || (relativeScale >= 1.40 && weight == .heavy) {
                return .brush
            }
            if !fgDark && (weight == .heavy || roughness > 0.34) {
                return .horror
            }
            if shape == .rectBox && (weight == .regular || weight == .light) && !isItalic {
                return .serif
            }
            if roughness < 0.24 && weight == .regular && !isItalic && shape != .oval {
                return .sans
            }
            return .handwritten
        }()

        // Keep top-35% farthest core ink pixels from bg so anti-aliased gray edges never dilute true ink color
        candidates.sort { $0.dist > $1.dist }
        let coreCount = max(4, Int(ceil(Double(candidates.count) * 0.35)))
        let core = candidates.prefix(coreCount)

        // 5-bit correlated RGB histogram mode prioritizing vivid chromatic ink clusters (>= 12% of core ink)
        struct Bucket {
            var count: Int = 0
            var sumR: Int = 0
            var sumG: Int = 0
            var sumB: Int = 0
        }
        var buckets: [Int: Bucket] = [:]
        buckets.reserveCapacity(32)
        for p in core {
            let key = ((Int(p.r) >> 3) << 10) | ((Int(p.g) >> 3) << 5) | (Int(p.b) >> 3)
            var b = buckets[key] ?? Bucket()
            b.count += 1
            b.sumR += Int(p.r)
            b.sumG += Int(p.g)
            b.sumB += Int(p.b)
            buckets[key] = b
        }

        var bestOverall: Bucket?
        var bestChromatic: Bucket?
        let minChromaticCount = max(3, Int(Double(coreCount) * 0.12))
        for b in buckets.values {
            if bestOverall == nil || b.count > bestOverall!.count {
                bestOverall = b
            }
            if b.count >= minChromaticCount {
                let mr = Double(b.sumR) / Double(b.count) / 255.0
                let mg = Double(b.sumG) / Double(b.count) / 255.0
                let mb = Double(b.sumB) / Double(b.count) / 255.0
                let maxC = max(mr, max(mg, mb))
                let minC = min(mr, min(mg, mb))
                let chroma = maxC - minC
                let sat = maxC > 0.05 ? (chroma / maxC) : 0
                if sat > 0.24 && chroma > 0.14 {
                    if bestChromatic == nil || b.count > bestChromatic!.count {
                        bestChromatic = b
                    }
                }
            }
        }

        let chosen = bestChromatic ?? bestOverall
        let hex: String = {
            guard let chosen, chosen.count > 0 else {
                return fgDark ? "#111318" : "#F7F8FA"
            }
            let r = Double(chosen.sumR) / Double(chosen.count) / 255.0
            let g = Double(chosen.sumG) / Double(chosen.count) / 255.0
            let b = Double(chosen.sumB) / Double(chosen.count) / 255.0
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let sat = maxC > 0.05 ? ((maxC - minC) / maxC) : 0
            let lum = RelativeLuminance.value(r: r, g: g, b: b)
            // Snap clean near-achromatic ink to crisp black or crisp white (avoids muddy gray anti-aliasing)
            if sat < 0.14 && (maxC - minC) < 0.10 {
                if lum < 0.28 { return "#111318" }
                if lum > 0.78 { return "#F7F8FA" }
            }
            let r8 = Int((min(1, max(0, r)) * 255.0).rounded())
            let g8 = Int((min(1, max(0, g)) * 255.0).rounded())
            let b8 = Int((min(1, max(0, b)) * 255.0).rounded())
            return String(format: "#%02X%02X%02X", r8, g8, b8)
        }()

        return FontVisualProfile(
            strokeStyle: style,
            weight: weight,
            isItalic: isItalic,
            isCondensed: Double(boxW) < Double(boxH) * 0.55 && shape == .oval,
            isAllCaps: shape == .floating || shape == .spiky || relativeScale >= 1.25,
            inkColorHex: hex,
            hasOutline: hasOutline
        )
    }
}

enum MangaBubbleColorSampler {
    /// Backward-compatible dominant-color background sampler using quantized 5-bit RGB histogram mode
    /// (never mixes independent R/G/B medians!) in sRGB space.
    static func sampleBackgroundColor(in cgImage: CGImage, normalizedRect: CGRect) -> (r: Double, g: Double, b: Double, fgDark: Bool) {
        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)
        guard imgW > 8, imgH > 8 else { return (0.98, 0.98, 0.98, true) }

        let cropRect = CGRect(
            x: max(0, floor(normalizedRect.minX * imgW)),
            y: max(0, floor(normalizedRect.minY * imgH)),
            width: max(4, ceil(normalizedRect.width * imgW)),
            height: max(4, ceil(normalizedRect.height * imgH))
        ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        guard cropRect.width >= 4, cropRect.height >= 4,
              let patch = cgImage.cropping(to: cropRect) else {
            return (0.98, 0.98, 0.98, true)
        }

        let side = 28
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (0.98, 0.98, 0.98, true)
        }
        ctx.interpolationQuality = .medium
        ctx.draw(patch, in: CGRect(x: 0, y: 0, width: side, height: side))

        // Sample the 2px perimeter ring into quantized 5-bit RGB buckets (correlated RGB mode!)
        var samples: [(r: UInt8, g: UInt8, b: UInt8)] = []
        samples.reserveCapacity(side * 8)
        for y in 0..<side {
            for x in 0..<side {
                guard x <= 1 || x >= side - 2 || y <= 1 || y >= side - 2 else { continue }
                let off = (y * side + x) * 4
                samples.append((pixels[off], pixels[off + 1], pixels[off + 2]))
            }
        }
        let dominant = dominantCorrelatedRGB(from: samples)
        let lum = RelativeLuminance.value(r: dominant.r, g: dominant.g, b: dominant.b)
        return (dominant.r, dominant.g, dominant.b, lum > 0.36)
    }

    /// Bounded flood-fill bubble segmenter + gradient/solid background modeler on the shared 512px analysis buffer.
    static func analyzeBubble(
        in buffer: MangaPageAnalysisBuffer?,
        cgImage: CGImage,
        cluster: MangaClusteredBubble
    ) -> MangaBubbleAppearance {
        guard let buffer else {
            let baseColor = sampleBackgroundColor(in: cgImage, normalizedRect: cluster.rect)
            return MangaBubbleAppearance(
                maskRect: cluster.rect,
                ocrRect: cluster.rect,
                textRect: cluster.rect,
                shape: .oval,
                bgR: baseColor.r,
                bgG: baseColor.g,
                bgB: baseColor.b,
                bg2R: nil,
                bg2G: nil,
                bg2B: nil,
                confidence: 0.85,
                fgDark: baseColor.fgDark
            )
        }

        let bw = buffer.width
        let bh = buffer.height
        let r = cluster.rect
        let x0 = max(0, Int(floor(r.minX * CGFloat(bw))))
        let y0 = max(0, Int(floor(r.minY * CGFloat(bh))))
        let x1 = min(bw - 1, Int(ceil(r.maxX * CGFloat(bw))))
        let y1 = min(bh - 1, Int(ceil(r.maxY * CGFloat(bh))))
        let rw = max(1, x1 - x0 + 1)
        let rh = max(1, y1 - y0 + 1)

        // Collect perimeter ring + top/bottom bands to detect solid vs gradient vs complex artwork
        var topSamples: [(UInt8, UInt8, UInt8)] = []
        var botSamples: [(UInt8, UInt8, UInt8)] = []
        var ringSamples: [(UInt8, UInt8, UInt8)] = []
        let padRing = max(1, min(3, min(rw, rh) / 6))
        for y in max(0, y0 - padRing)...min(bh - 1, y1 + padRing) {
            for x in max(0, x0 - padRing)...min(bw - 1, x1 + padRing) {
                let insideInner = (x > x0 + padRing && x < x1 - padRing && y > y0 + padRing && y < y1 - padRing)
                if insideInner { continue }
                let off = (y * bw + x) * 4
                let tup = (buffer.rgba[off], buffer.rgba[off + 1], buffer.rgba[off + 2])
                ringSamples.append(tup)
                if y <= y0 + max(2, rh / 4) { topSamples.append(tup) }
                if y >= y1 - max(2, rh / 4) { botSamples.append(tup) }
            }
        }

        let dom = dominantCorrelatedRGB(from: ringSamples.isEmpty ? [(250, 250, 250)] : ringSamples)
        let topDom = dominantCorrelatedRGB(from: topSamples.isEmpty ? ringSamples : topSamples)
        let botDom = dominantCorrelatedRGB(from: botSamples.isEmpty ? ringSamples : botSamples)

        // Compute color consistency (confidence) around the bubble perimeter
        var matchCount = 0
        for s in ringSamples {
            let dr = Double(s.0) / 255.0 - dom.r
            let dg = Double(s.1) / 255.0 - dom.g
            let db = Double(s.2) / 255.0 - dom.b
            if (dr * dr + dg * dg + db * db) < 0.025 {
                matchCount += 1
            }
        }
        let confidence = ringSamples.isEmpty ? 0.5 : Double(matchCount) / Double(ringSamples.count)

        // Bounded flood-fill expansion inside the speech bubble to classify shape & discover safe interior width
        let padXpx = cluster.isVertical
            ? max(Int(Double(rw) * 0.85), Int(Double(rh) * 0.45))
            : Int(Double(rw) * 0.55)
        let padYpx = max(Int(Double(rh) * 0.45), Int(Double(rw) * 0.35))
        let expX0 = max(0, x0 - padXpx)
        let expX1 = min(bw - 1, x1 + padXpx)
        let expY0 = max(0, y0 - padYpx)
        let expY1 = min(bh - 1, y1 + padYpx)
        let roiW = max(1, expX1 - expX0 + 1)
        let roiH = max(1, expY1 - expY0 + 1)

        var visited = [Bool](repeating: false, count: roiW * roiH)
        var queue: [(Int, Int)] = []
        queue.reserveCapacity(roiW * roiH / 2)

        func matchesBg(_ gx: Int, _ gy: Int) -> Bool {
            let c = buffer.rgbAt(x: gx, y: gy)
            let d2 = (c.r - dom.r) * (c.r - dom.r) + (c.g - dom.g) * (c.g - dom.g) + (c.b - dom.b) * (c.b - dom.b)
            return d2 < 0.032
        }

        // Seed from matching pixels along the OCR box border
        for y in y0...y1 {
            for x in [x0, x1] {
                if matchesBg(x, y) {
                    let idx = (y - expY0) * roiW + (x - expX0)
                    if !visited[idx] { visited[idx] = true; queue.append((x, y)) }
                }
            }
        }
        for x in x0...x1 {
            for y in [y0, y1] {
                if matchesBg(x, y) {
                    let idx = (y - expY0) * roiW + (x - expX0)
                    if !visited[idx] { visited[idx] = true; queue.append((x, y)) }
                }
            }
        }

        var head = 0
        var touchedROIEdge = 0
        var minFX = x0, maxFX = x1, minFY = y0, maxFY = y1
        while head < queue.count {
            let (cx, cy) = queue[head]
            head += 1
            if cx < minFX { minFX = cx }
            if cx > maxFX { maxFX = cx }
            if cy < minFY { minFY = cy }
            if cy > maxFY { maxFY = cy }
            if cx == expX0 || cx == expX1 || cy == expY0 || cy == expY1 {
                touchedROIEdge += 1
            }
            if cx > expX0 {
                let nx = cx - 1
                let idx = (cy - expY0) * roiW + (nx - expX0)
                if !visited[idx] && matchesBg(nx, cy) {
                    visited[idx] = true
                    queue.append((nx, cy))
                }
            }
            if cx < expX1 {
                let nx = cx + 1
                let idx = (cy - expY0) * roiW + (nx - expX0)
                if !visited[idx] && matchesBg(nx, cy) {
                    visited[idx] = true
                    queue.append((nx, cy))
                }
            }
            if cy > expY0 {
                let ny = cy - 1
                let idx = (ny - expY0) * roiW + (cx - expX0)
                if !visited[idx] && matchesBg(cx, ny) {
                    visited[idx] = true
                    queue.append((cx, ny))
                }
            }
            if cy < expY1 {
                let ny = cy + 1
                let idx = (ny - expY0) * roiW + (cx - expX0)
                if !visited[idx] && matchesBg(cx, ny) {
                    visited[idx] = true
                    queue.append((cx, ny))
                }
            }
        }

        let fillCount = queue.count
        let bboxArea = max(1, (maxFX - minFX + 1) * (maxFY - minFY + 1))
        let fillRatio = Double(fillCount) / Double(bboxArea)
        let leakedRatio = Double(touchedROIEdge) / Double(max(1, 2 * (roiW + roiH)))

        // Classify bubble geometry cleanly
        let shape: MangaBubbleShape
        if confidence < 0.42 || (leakedRatio > 0.34 && confidence < 0.68) {
            shape = .floating
        } else if fillRatio > 0.84 && leakedRatio < 0.14 && !cluster.isVertical && (r.width > r.height * 1.1) {
            shape = .rectBox
        } else if cluster.relativeScale >= 1.40 && leakedRatio < 0.25 && fillRatio < 0.66 {
            shape = .spiky
        } else {
            shape = .oval
        }

        // Discover safe inscribed interior text rect inside speech balloons, rejecting tail protrusions & center drift
        var textRect = r
        var maskRect = r
        if (shape == .oval || shape == .rectBox) && leakedRatio < 0.12 && fillCount > (rw * rh / 4) {
            let segRect = CGRect(
                x: CGFloat(minFX) / CGFloat(bw),
                y: CGFloat(minFY) / CGFloat(bh),
                width: CGFloat(maxFX - minFX + 1) / CGFloat(bw),
                height: CGFloat(maxFY - minFY + 1) / CGFloat(bh)
            )
            var expanded: CGRect
            if shape == .oval {
                // Anchor vertical scan around OCR vertical center so a speech-bubble tail never drags the text box off-center
                let spanY = max(1, maxFY - minFY)
                let midY0 = max(minFY, min(y0, minFY + Int(Double(spanY) * 0.22)))
                let midY1 = min(maxFY, max(y1, maxFY - Int(Double(spanY) * 0.22)))
                var rowSpans: [(y: Int, left: Int, right: Int)] = []
                var maxRowW = 0
                if midY1 >= midY0 && maxFX > minFX {
                    rowSpans.reserveCapacity(midY1 - midY0 + 1)
                    for y in midY0...midY1 {
                        let rowBase = (y - expY0) * roiW
                        var rowLeft: Int? = nil
                        var rowRight: Int? = nil
                        for x in minFX...maxFX {
                            if visited[rowBase + (x - expX0)] {
                                rowLeft = x
                                break
                            }
                        }
                        for x in stride(from: maxFX, through: minFX, by: -1) {
                            if visited[rowBase + (x - expX0)] {
                                rowRight = x
                                break
                            }
                        }
                        if let rl = rowLeft, let rr = rowRight, rr > rl {
                            let wRow = rr - rl
                            if wRow > maxRowW { maxRowW = wRow }
                            rowSpans.append((y, rl, rr))
                        }
                    }
                }
                // Filter out narrow bubble-tail rows (< 35% of max chord width)
                let minValidChord = max(4, Int(Double(maxRowW) * 0.35))
                let bodyRows = rowSpans.filter { ($0.right - $0.left) >= minValidChord }
                if bodyRows.count >= 2 {
                    let bodyMinY = bodyRows.first!.y
                    let bodyMaxY = bodyRows.last!.y
                    // Use the middle 55% of valid body rows for horizontal inscribed chord
                    let trim = bodyRows.count / 5
                    let coreRows = bodyRows[trim..<(bodyRows.count - trim)]
                    var inscribedLeft = minFX
                    var inscribedRight = maxFX
                    for row in coreRows {
                        inscribedLeft = max(inscribedLeft, row.left)
                        inscribedRight = min(inscribedRight, row.right)
                    }
                    if inscribedRight > inscribedLeft && (inscribedRight - inscribedLeft) >= max(4, maxRowW / 3) {
                        let rawOval = CGRect(
                            x: CGFloat(inscribedLeft) / CGFloat(bw),
                            y: CGFloat(bodyMinY) / CGFloat(bh),
                            width: CGFloat(inscribedRight - inscribedLeft + 1) / CGFloat(bw),
                            height: CGFloat(max(1, bodyMaxY - bodyMinY + 1)) / CGFloat(bh)
                        )
                        expanded = rawOval.insetBy(dx: rawOval.width * 0.05, dy: rawOval.height * 0.06)
                    } else {
                        expanded = segRect.insetBy(dx: segRect.width * 0.14, dy: segRect.height * 0.12)
                    }
                } else {
                    expanded = segRect.insetBy(dx: segRect.width * 0.14, dy: segRect.height * 0.12)
                }
            } else {
                expanded = segRect.insetBy(dx: segRect.width * 0.07, dy: segRect.height * 0.06)
            }

            // Clamp center drift to <= 10% of original OCR rect so translated text stays tightly anchored over the balloon center
            let maxDriftX = max(r.width * 0.10, 0.008)
            let maxDriftY = max(r.height * 0.10, 0.008)
            let dx = expanded.midX - r.midX
            let dy = expanded.midY - r.midY
            if abs(dx) > maxDriftX || abs(dy) > maxDriftY {
                let clampedMidX = r.midX + max(-maxDriftX, min(maxDriftX, dx))
                let clampedMidY = r.midY + max(-maxDriftY, min(maxDriftY, dy))
                let shifted = CGRect(
                    x: clampedMidX - expanded.width * 0.5,
                    y: clampedMidY - expanded.height * 0.5,
                    width: expanded.width,
                    height: expanded.height
                )
                expanded = shifted.intersection(segRect)
            }

            if expanded.width >= r.width * 0.90 && expanded.width <= r.width * 2.8 && expanded.height >= r.height * 0.80 {
                textRect = (shape == .oval) ? expanded : expanded.union(r)
                // Always keep erasure maskRect strictly anchored to original OCR footprint `r` so surrounding balloon art/borders are never clipped
                maskRect = r
            }
        }

        // Snap near-white manga paper to clean white tint
        var finalR = dom.r, finalG = dom.g, finalB = dom.b
        let maxC = max(finalR, max(finalG, finalB))
        let minC = min(finalR, min(finalG, finalB))
        let sat = maxC > 0.01 ? (maxC - minC) / maxC : 0
        let lum = RelativeLuminance.value(r: finalR, g: finalG, b: finalB)
        if lum > 0.90 && sat < 0.08 {
            finalR = 0.99; finalG = 0.99; finalB = 0.985
        }

        // Detect clean vertical gradient bubbles (common in Manhwa/Webtoons)
        let gradDiff = hypot(topDom.r - botDom.r, hypot(topDom.g - botDom.g, topDom.b - botDom.b))
        let useGrad = (shape != .floating && confidence >= 0.55 && gradDiff >= 0.08 && gradDiff <= 0.65)
        let effectiveLum = useGrad
            ? (RelativeLuminance.value(r: topDom.r, g: topDom.g, b: topDom.b) + RelativeLuminance.value(r: botDom.r, g: botDom.g, b: botDom.b)) * 0.5
            : RelativeLuminance.value(r: finalR, g: finalG, b: finalB)
        let fgDark = effectiveLum > 0.36
        let origFont = OriginalFontStyleAnalyzer.analyze(
            in: buffer,
            rect: r,
            bgR: useGrad ? topDom.r : finalR,
            bgG: useGrad ? topDom.g : finalG,
            bgB: useGrad ? topDom.b : finalB,
            fgDark: fgDark,
            shape: shape,
            relativeScale: cluster.relativeScale
        )

        // For out-of-bubble floating text over art, sample tight local background hex per OCR line for clean +1–2px opaque redraw
        let lineBgHexes: [String]? = (shape == .floating && !cluster.lineRects.isEmpty)
            ? samplePerLineBackgroundHexes(in: buffer, lineRects: cluster.lineRects)
            : nil

        return MangaBubbleAppearance(
            maskRect: maskRect,
            ocrRect: r,
            textRect: textRect,
            shape: shape,
            bgR: useGrad ? topDom.r : finalR,
            bgG: useGrad ? topDom.g : finalG,
            bgB: useGrad ? topDom.b : finalB,
            bg2R: useGrad ? botDom.r : nil,
            bg2G: useGrad ? botDom.g : nil,
            bg2B: useGrad ? botDom.b : nil,
            confidence: confidence,
            fgDark: fgDark,
            originalFontProfile: origFont,
            lineBgHexes: lineBgHexes
        )
    }

    /// Samples the dominant correlated RGB background along a 2px outer halo around each floating OCR line rect.
    private static func samplePerLineBackgroundHexes(in buffer: MangaPageAnalysisBuffer, lineRects: [CGRect]) -> [String] {
        let bw = buffer.width
        let bh = buffer.height
        return lineRects.map { lr in
            let lx0 = max(0, Int(floor(lr.minX * CGFloat(bw))))
            let ly0 = max(0, Int(floor(lr.minY * CGFloat(bh))))
            let lx1 = min(bw - 1, Int(ceil(lr.maxX * CGFloat(bw))))
            let ly1 = min(bh - 1, Int(ceil(lr.maxY * CGFloat(bh))))
            let pad = 2
            var ring: [(UInt8, UInt8, UInt8)] = []
            ring.reserveCapacity(max(16, (lx1 - lx0 + ly1 - ly0 + 8) * 4))
            for y in max(0, ly0 - pad)...min(bh - 1, ly1 + pad) {
                for x in max(0, lx0 - pad)...min(bw - 1, lx1 + pad) {
                    if x >= lx0 && x <= lx1 && y >= ly0 && y <= ly1 { continue }
                    let off = (y * bw + x) * 4
                    ring.append((buffer.rgba[off], buffer.rgba[off + 1], buffer.rgba[off + 2]))
                }
            }
            let dom = dominantCorrelatedRGB(from: ring.isEmpty ? [(252, 252, 252)] : ring)
            let r8 = Int((min(1, max(0, dom.r)) * 255.0).rounded())
            let g8 = Int((min(1, max(0, dom.g)) * 255.0).rounded())
            let b8 = Int((min(1, max(0, dom.b)) * 255.0).rounded())
            return String(format: "#%02X%02X%02X", r8, g8, b8)
        }
    }

    /// 5-bit quantized correlated RGB histogram mode (eliminates muddy mixed-channel medians).
    private static func dominantCorrelatedRGB(from samples: [(UInt8, UInt8, UInt8)]) -> (r: Double, g: Double, b: Double) {
        guard !samples.isEmpty else { return (0.98, 0.98, 0.98) }
        var counts: [Int: (count: Int, sumR: Int, sumG: Int, sumB: Int)] = [:]
        for (r, g, b) in samples {
            let key = ((Int(r) >> 3) << 10) | ((Int(g) >> 3) << 5) | (Int(b) >> 3)
            var cur = counts[key] ?? (0, 0, 0, 0)
            cur.count += 1
            cur.sumR += Int(r)
            cur.sumG += Int(g)
            cur.sumB += Int(b)
            counts[key] = cur
        }
        guard let best = counts.values.max(by: { $0.count < $1.count }), best.count > 0 else {
            return (0.98, 0.98, 0.98)
        }
        let n = Double(best.count) * 255.0
        return (Double(best.sumR) / n, Double(best.sumG) / n, Double(best.sumB) / n)
    }
}

/// Deterministic local comic-role & typography classifier (powers Google Free backend & AI fallback).
enum MangaBubbleStyleClassifier {
    struct ClassifiedStyle: Equatable, Sendable {
        var role: MangaFontRole
        var emphasis: MangaTextEmphasis
        var alignment: MangaTextAlign
        var outline: MangaOutlineStyle
        var skipOverlay: Bool
    }

    static func classify(
        originalText: String,
        translatedText: String,
        shape: MangaBubbleShape,
        bgLuminance: Double,
        bgConfidence: Double,
        relativeScale: Double
    ) -> ClassifiedStyle {
        let orig = originalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trans = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerOrig = orig.lowercased()

        // Skip scanlation watermarks / URLs / isolated noise
        if lowerOrig.contains("http://") || lowerOrig.contains("https://") || lowerOrig.contains(".com")
            || lowerOrig.contains(".net") || lowerOrig.contains("discord.gg") || lowerOrig.contains("truyenvn") {
            return ClassifiedStyle(role: .dialogue, emphasis: .normal, alignment: .center, outline: .none, skipOverlay: true)
        }

        // System / RPG / Game status box
        let isBracketed = (orig.hasPrefix("[") && orig.hasSuffix("]"))
            || (orig.hasPrefix("【") && orig.hasSuffix("】"))
            || (orig.hasPrefix("<") && orig.hasSuffix(">"))
        let systemTokens = ["lv.", "lvl", "hp:", "mp:", "exp", "atk", "skill", "status", "hệ thống", "thông báo", "nhiệm vụ", "cấp độ", "kỹ năng"]
        if isBracketed || systemTokens.contains(where: { lowerOrig.contains($0) || trans.lowercased().contains($0) }) {
            return ClassifiedStyle(
                role: .system,
                emphasis: .bold,
                alignment: trans.count > 36 ? .leading : .center,
                outline: shape == .floating ? .comicStroke : .none,
                skipOverlay: false
            )
        }

        // Floating SFX / Onomatopoeia
        let isKatakanaSFX = !orig.isEmpty && orig.count <= 10 && orig.unicodeScalars.allSatisfy { s in
            (0x30A0...0x30FF).contains(s.value) || "ーっッ!！?？・ ".unicodeScalars.contains(s)
        }
        if (shape == .floating && trans.count <= 16) || isKatakanaSFX {
            return ClassifiedStyle(
                role: .sfx,
                emphasis: .boldUppercase,
                alignment: .center,
                outline: .comicStroke,
                skipOverlay: false
            )
        }

        // Shout / Combat scream (avoid over-triggering on casual short sentences ending with a single "!")
        if shape == .spiky
            || relativeScale >= 1.32
            || trans.contains("!!")
            || trans.contains("?!")
            || trans.contains("!?")
            || (trans.count <= 14 && trans.hasSuffix("!") && relativeScale >= 1.15) {
            return ClassifiedStyle(
                role: .shout,
                emphasis: .boldUppercase,
                alignment: .center,
                outline: shape == .floating ? .comicStroke : .none,
                skipOverlay: false
            )
        }

        // Horror / Dark sinister bubble (require menacing/eerie cues or dramatic scale; do not force every dark flashback to horror)
        let lowerTrans = trans.lowercased()
        let horrorTokens = [
            "chết", "giết", "máu", "nguyền", "ác quỷ", "ma quái", "kinh hoàng", "hủy diệt", "địa ngục",
            "die", "kill", "blood", "curse", "demon", "hell", "死", "殺", "血", "呪", "죽", "피"
        ]
        let hasHorrorCue = horrorTokens.contains { lowerTrans.contains($0) || lowerOrig.contains($0) }
        if bgLuminance < 0.14 && shape != .rectBox && (hasHorrorCue || relativeScale >= 1.24) {
            return ClassifiedStyle(
                role: .horror,
                emphasis: .normal,
                alignment: .center,
                outline: .horrorGlow,
                skipOverlay: false
            )
        }

        // Thought / Whisper
        if (orig.hasPrefix("(") && orig.hasSuffix(")")) || (orig.hasPrefix("（") && orig.hasSuffix("）"))
            || trans.hasPrefix("...") || trans.hasPrefix("…") || relativeScale <= 0.80 {
            return ClassifiedStyle(
                role: .thought,
                emphasis: .italic,
                alignment: .center,
                outline: shape == .floating ? .subtleHalo : .none,
                skipOverlay: false
            )
        }

        // Narration / Editorial square box
        if shape == .rectBox || (trans.count > 75 && !trans.contains("!") && !trans.contains("?")) {
            return ClassifiedStyle(
                role: .narration,
                emphasis: .normal,
                alignment: trans.count > 44 ? .leading : .center,
                outline: shape == .floating ? .subtleHalo : .none,
                skipOverlay: false
            )
        }

        // Cute / Chibi / Playful
        let cuteTokens = ["♡", "♥", "♪", "♫", "~", "〜", "hihi", "hehe", "huhu", "nha~", "nè~"]
        if cuteTokens.contains(where: { lowerTrans.contains($0) || orig.contains($0) }) {
            return ClassifiedStyle(
                role: .cute,
                emphasis: .normal,
                alignment: .center,
                outline: shape == .floating ? .comicStroke : .none,
                skipOverlay: false
            )
        }

        // Default Dialogue (auto-add subtle halo on complex/low-confidence background)
        let outline: MangaOutlineStyle = (shape == .floating) ? .comicStroke : (bgConfidence < 0.62 ? .subtleHalo : .none)
        return ClassifiedStyle(
            role: .dialogue,
            emphasis: .normal,
            alignment: .center,
            outline: outline,
            skipOverlay: false
        )
    }

    /// Guardrails an AI-chosen comic role against unmistakable visual/textual signals so smaller LLMs never lazily
    /// label RPG system windows, floating katakana SFX, spiky screams, square narration boxes, or dark horror bubbles as plain `.dialogue`.
    static func reconcileAIRole(
        aiRole: MangaFontRole,
        aiEmphasis: MangaTextEmphasis,
        aiOutline: MangaOutlineStyle,
        aiAlignment: MangaTextAlign,
        originalText: String,
        translatedText: String,
        shape: MangaBubbleShape,
        bgLuminance: Double,
        bgConfidence: Double,
        relativeScale: Double
    ) -> ClassifiedStyle {
        let local = classify(
            originalText: originalText,
            translatedText: translatedText,
            shape: shape,
            bgLuminance: bgLuminance,
            bgConfidence: bgConfidence,
            relativeScale: relativeScale
        )
        if aiRole != .dialogue {
            let outline: MangaOutlineStyle = (shape == .floating && aiOutline == .none) ? .comicStroke : aiOutline
            return ClassifiedStyle(
                role: aiRole,
                emphasis: aiEmphasis,
                alignment: aiAlignment,
                outline: outline,
                skipOverlay: false
            )
        }

        // Only override a default `.dialogue` pick when deterministic signals are strong
        switch local.role {
        case .system, .sfx:
            return local
        case .shout where shape == .spiky || relativeScale >= 1.32 || translatedText.contains("!!") || translatedText.contains("?!") || translatedText.contains("!?"):
            return local
        case .horror where bgLuminance < 0.14 && shape != .rectBox:
            return local
        case .narration where shape == .rectBox:
            return local
        case .thought where (originalText.hasPrefix("(") && originalText.hasSuffix(")")) || (originalText.hasPrefix("（") && originalText.hasSuffix("）")) || relativeScale <= 0.78:
            return local
        case .cute where local.role == .cute:
            return local
        default:
            let outline: MangaOutlineStyle = (shape == .floating && aiOutline == .none) ? .comicStroke : aiOutline
            return ClassifiedStyle(
                role: aiRole,
                emphasis: aiEmphasis,
                alignment: aiAlignment,
                outline: outline,
                skipOverlay: false
            )
        }
    }

    /// Deterministically enforces character-fix replacement rules (`Sai => Đúng`, `Sai -> Đúng`, `Sai = Đúng`)
    /// from `StoryAIContext.negative` on translated manga bubbles (works for both AI Gateway and Google Free!).
    static func applyCharacterFixRules(_ text: String, context: StoryAIContext?) -> String {
        guard let ctx = context, !ctx.negative.isEmpty, !text.isEmpty else { return text }
        var out = text
        let separators = ["=>", "->", "→", "="]
        for rawRule in ctx.negative {
            let trimmed = rawRule.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            for sep in separators {
                if let range = trimmed.range(of: sep) {
                    let wrong = trimmed[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                    let right = trimmed[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !wrong.isEmpty, !right.isEmpty, wrong != right {
                        out = out.replacingOccurrences(of: wrong, with: right, options: [.caseInsensitive])
                    }
                    break
                }
            }
        }
        return out
    }
}

/// CoreText binary-search speech-bubble typesetter (exact Vietnamese diacritic height, optical line balance, 5.5pt floor, zero mid-word splitting, cached at 120fps).
enum MangaBubbleTypesetter {
    struct FitResult: Equatable, Sendable {
        var fontSize: CGFloat
        var displayText: String
    }

    private final class FitCacheBox: @unchecked Sendable {
        let lock = NSLock()
        var entries: [String: FitResult] = [:]
    }

    private static let fitCache = FitCacheBox()

    static func balanceLines(_ text: String, maxWidth: CGFloat, font: UIFont, lineSpacing: CGFloat = 1.2) -> String {
        guard !text.contains("\n"), maxWidth > 24 else { return text }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count >= 3, words.count <= 18 else { return text }

        let singleAttrs: [NSAttributedString.Key: Any] = [.font: font]
        let fullW = (text as NSString).size(withAttributes: singleAttrs).width

        if fullW > maxWidth * 1.04 && fullW <= maxWidth * 1.92 {
            var bestCandidate: String? = nil
            var bestDiff = CGFloat.greatestFiniteMagnitude
            for splitIdx in 1..<words.count {
                let left = words[0..<splitIdx].joined(separator: " ")
                let right = words[splitIdx..<words.count].joined(separator: " ")
                let lw = (left as NSString).size(withAttributes: singleAttrs).width
                let rw = (right as NSString).size(withAttributes: singleAttrs).width
                guard lw <= maxWidth - 2.0, rw <= maxWidth - 2.0 else { continue }
                let diff = abs(lw - rw)
                if diff < bestDiff {
                    bestDiff = diff
                    bestCandidate = left + "\n" + right
                }
            }
            return bestCandidate ?? text
        }

        if fullW > maxWidth * 1.92 && fullW <= maxWidth * 2.85 && words.count >= 5 {
            var bestCandidate: String? = nil
            var bestSpread = CGFloat.greatestFiniteMagnitude
            for s1 in 1..<(words.count - 1) {
                let l1 = words[0..<s1].joined(separator: " ")
                let w1 = (l1 as NSString).size(withAttributes: singleAttrs).width
                guard w1 <= maxWidth - 2.0 else { break }
                for s2 in (s1 + 1)..<words.count {
                    let l2 = words[s1..<s2].joined(separator: " ")
                    let w2 = (l2 as NSString).size(withAttributes: singleAttrs).width
                    guard w2 <= maxWidth - 2.0 else { break }
                    let l3 = words[s2..<words.count].joined(separator: " ")
                    let w3 = (l3 as NSString).size(withAttributes: singleAttrs).width
                    guard w3 <= maxWidth - 2.0 else { continue }
                    let spread = max(w1, max(w2, w3)) - min(w1, min(w2, w3))
                    if spread < bestSpread {
                        bestSpread = spread
                        bestCandidate = l1 + "\n" + l2 + "\n" + l3
                    }
                }
            }
            return bestCandidate ?? text
        }

        return text
    }

    static func fit(
        bubbleID: String,
        text: String,
        boxSize: CGSize,
        shape: MangaBubbleShape,
        postScriptName: String?,
        role: MangaFontRole,
        emphasis: MangaTextEmphasis,
        fontScale: Double,
        isAllCapsFont: Bool,
        supportsUppercaseVN: Bool
    ) -> FitResult {
        let shouldUpper = (emphasis == .uppercase || emphasis == .boldUppercase || isAllCapsFont) && supportsUppercaseVN
        let rawDisplay = shouldUpper ? text.uppercased(with: Locale(identifier: "vi_VN")) : text

        let qw = Int((boxSize.width / 4.0).rounded()) * 4
        let qh = Int((boxSize.height / 4.0).rounded()) * 4
        let cacheKey = "\(bubbleID)|\(qw)x\(qh)|\(postScriptName ?? role.rawValue)|\(emphasis.rawValue)|\(Int((fontScale * 100).rounded()))|\(shouldUpper ? 1 : 0)|\(rawDisplay.count)"
        fitCache.lock.lock()
        if let hit = fitCache.entries[cacheKey] {
            fitCache.lock.unlock()
            return hit
        }
        fitCache.lock.unlock()

        // Oval balloons narrow horizontally near top/bottom — CoreText uses slightly tighter inset than SwiftUI overlay
        // so rendered SwiftUI text ALWAYS has >= room than measured!
        let insetXFactor: CGFloat = (shape == .oval) ? 0.07 : 0.05
        let insetYFactor: CGFloat = (shape == .oval) ? 0.06 : 0.05
        let innerW = max(16, boxSize.width * (1.0 - insetXFactor * 2))
        let innerH = max(12, boxSize.height * (1.0 - insetYFactor * 2))

        let words = rawDisplay.split(whereSeparator: \.isWhitespace).map(String.init)
        let longestWord = words.max(by: { $0.count < $1.count }) ?? rawDisplay

        let scaleFactor = CGFloat(max(0.72, min(1.35, fontScale)))
        let maxCap: CGFloat = (role == .sfx || role == .shout) ? 42.0 : 28.0
        let baseHigh = min(maxCap, max(10.0, min(innerW * 0.45, innerH * 0.72)))
        var high = min(maxCap, max(6.0, baseHigh * scaleFactor))
        var low: CGFloat = 5.5
        if high < low { high = low }
        var best: CGFloat = low

        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byWordWrapping
        para.lineHeightMultiple = 1.16
        para.lineSpacing = 1.2

        for _ in 0..<9 {
            let mid = (low + high) * 0.5
            let uiFont = CustomFontManager.comicUIFont(postScriptName: postScriptName, size: mid, emphasis: emphasis, role: role)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: uiFont,
                .paragraphStyle: para
            ]

            let wordSize = (longestWord as NSString).size(withAttributes: attrs)
            let wordFits = wordSize.width <= innerW + 1.0 || mid <= 6.0

            let rect = (rawDisplay as NSString).boundingRect(
                with: CGSize(width: innerW, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs,
                context: nil
            )
            if wordFits && ceil(rect.height) + 4.0 <= innerH && ceil(rect.width) <= innerW + 1.0 {
                best = mid
                low = mid
            } else {
                high = mid
            }
        }

        // Verify strict fit invariant (never multiply best by fontScale after search!)
        var verifiedSize = max(5.5, min(maxCap, best))
        for _ in 0..<4 {
            let uiFont = CustomFontManager.comicUIFont(postScriptName: postScriptName, size: verifiedSize, emphasis: emphasis, role: role)
            let attrs: [NSAttributedString.Key: Any] = [.font: uiFont, .paragraphStyle: para]
            let rect = (rawDisplay as NSString).boundingRect(
                with: CGSize(width: innerW, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs,
                context: nil
            )
            if (ceil(rect.height) + 4.0 <= innerH && ceil(rect.width) <= innerW + 1.0) || verifiedSize <= 5.5 {
                break
            }
            verifiedSize = max(5.5, verifiedSize - 0.5)
        }

        // Optical 2-line / 3-line balance (re-checked strictly against innerW / innerH so it can never cause overflow)
        let fittedFont = CustomFontManager.comicUIFont(postScriptName: postScriptName, size: verifiedSize, emphasis: emphasis, role: role)
        var finalText = rawDisplay
        let candidateBalanced = balanceLines(rawDisplay, maxWidth: innerW, font: fittedFont)
        if candidateBalanced != rawDisplay {
            let attrs: [NSAttributedString.Key: Any] = [.font: fittedFont, .paragraphStyle: para]
            let bRect = (candidateBalanced as NSString).boundingRect(
                with: CGSize(width: innerW, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs,
                context: nil
            )
            if ceil(bRect.height) + 4.0 <= innerH && ceil(bRect.width) <= innerW + 1.0 {
                finalText = candidateBalanced
            }
        }

        let res = FitResult(fontSize: verifiedSize, displayText: finalText)

        fitCache.lock.lock()
        if fitCache.entries.count > 600 {
            fitCache.entries.removeAll(keepingCapacity: true)
        }
        fitCache.entries[cacheKey] = res
        fitCache.lock.unlock()
        return res
    }
}

struct MangaTurboBatchProgress: Equatable, Sendable {
    var completedPages: Int
    var totalPages: Int
    var cacheHits: Int
    var elapsedSeconds: Double
    var isDone: Bool
}

/// Persistent cross-page & cross-chapter normalized phrase memory cache (cap 10,000 entries)
/// so repeated SFX, catchphrases, and short lines resolve in microseconds without duplicate AI calls.
actor MangaPhraseMemoryCache {
    struct PhraseEntry: Codable, Equatable, Sendable {
        var translated: String
        var role: MangaFontRole
        var emphasis: MangaTextEmphasis
        var alignment: MangaTextAlign
        var outline: MangaOutlineStyle
    }

    static let shared = MangaPhraseMemoryCache()

    private let maxEntries = 10_000
    private let diskURL: URL
    private var entries: [String: PhraseEntry] = [:]
    private var lruOrder: [String] = []
    private var writesSinceFlush = 0
    private var didLoad = false

    init(storageURL: URL? = nil) {
        if let storageURL {
            self.diskURL = storageURL
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let dir = caches.appendingPathComponent("MeineMangaTrans", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.diskURL = dir.appendingPathComponent("phrase-memory-v1.json")
        }
    }

    static func normalize(_ raw: String) -> String {
        let components = raw.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return components.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        guard let data = try? Data(contentsOf: diskURL, options: .mappedIfSafe),
              let saved = try? JSONDecoder().decode([String: PhraseEntry].self, from: data) else {
            return
        }
        entries = saved
        lruOrder = Array(saved.keys)
    }

    private func key(text: String, targetLang: String) -> String? {
        let norm = Self.normalize(text)
        guard !norm.isEmpty, norm.count <= 180 else { return nil }
        return "\(targetLang)|\(norm)"
    }

    func lookup(text: String, targetLang: String) -> PhraseEntry? {
        loadIfNeeded()
        guard let k = key(text: text, targetLang: targetLang), let hit = entries[k] else { return nil }
        return hit
    }

    func lookupMany(texts: [String], targetLang: String) -> [String: PhraseEntry] {
        loadIfNeeded()
        var out: [String: PhraseEntry] = [:]
        out.reserveCapacity(texts.count)
        for text in texts {
            let norm = Self.normalize(text)
            guard !norm.isEmpty, norm.count <= 180 else { continue }
            if let hit = entries["\(targetLang)|\(norm)"] {
                out[norm] = hit
            }
        }
        return out
    }

    func store(text: String, targetLang: String, entry: PhraseEntry) {
        loadIfNeeded()
        guard let k = key(text: text, targetLang: targetLang) else { return }
        if entries[k] == nil {
            lruOrder.append(k)
        }
        entries[k] = entry
        while lruOrder.count > maxEntries {
            let oldest = lruOrder.removeFirst()
            entries.removeValue(forKey: oldest)
        }
        writesSinceFlush &+= 1
        if writesSinceFlush >= 64 {
            flushToDisk()
        }
    }

    func storeMany(_ pairs: [(String, PhraseEntry)], targetLang: String) {
        guard !pairs.isEmpty else { return }
        loadIfNeeded()
        for (text, entry) in pairs {
            guard let k = key(text: text, targetLang: targetLang) else { continue }
            if entries[k] == nil {
                lruOrder.append(k)
            }
            entries[k] = entry
            writesSinceFlush &+= 1
        }
        while lruOrder.count > maxEntries {
            let oldest = lruOrder.removeFirst()
            entries.removeValue(forKey: oldest)
        }
        if writesSinceFlush >= 96 {
            flushToDisk()
        }
    }

    func flushToDisk() {
        loadIfNeeded()
        writesSinceFlush = 0
        let snapshot = entries
        let url = diskURL
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    func clear() {
        didLoad = true
        entries.removeAll()
        lruOrder.removeAll()
        try? FileManager.default.removeItem(at: diskURL)
    }
}

/// Actor-isolated, bounded-concurrency, RAM+disk cached on-device Tiled Vision OCR + AI Comic Font Manga Translator.
actor MangaBubbleTranslationEngine {
    static let shared = MangaBubbleTranslationEngine()

    private let cacheRoot: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("MeineMangaTrans", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private var memoryCache: [String: [TranslatedBubble]] = [:]
    private var lruOrder: [String] = []
    private var inFlight: [String: Task<[TranslatedBubble], Error>] = [:]
    private var recentSeriesPairs: [String: [(original: String, translated: String)]] = [:]
    private var detectedSeriesScript: [String: MangaSourceLanguage] = [:]
    private var diskWriteCount: Int = 0

    // Decoupled concurrency pools: ANE-friendly 2...3 concurrent OCR jobs + HTTP/2 concurrent AI waves
    private let maxOCRJobs = max(2, min(3, ProcessInfo.processInfo.activeProcessorCount))
    private var activeOCRJobs = 0
    private var ocrWaiters: [CheckedContinuation<Void, Never>] = []

    private let maxAIJobs = 10
    private var activeAIJobs = 0
    private var aiWaiters: [CheckedContinuation<Void, Never>] = []

    private func recordSeriesScript(_ script: MangaSourceLanguage, for seriesTitle: String) {
        guard !seriesTitle.isEmpty, detectedSeriesScript[seriesTitle] == nil else { return }
        detectedSeriesScript[seriesTitle] = script
    }

    private static func computeMaxCharBudget(appearance: MangaBubbleAppearance, isVertical: Bool) -> Int {
        let tw = max(0.03, Double(appearance.textRect.width))
        let th = max(0.03, Double(appearance.textRect.height))
        let area = tw * th
        let rawBudget = Int((area * 9500.0).rounded())
        let narrowPenalty = (isVertical && tw < 0.08) ? 0.80 : 1.0
        return min(220, max(12, Int(Double(rawBudget) * narrowPenalty)))
    }

    private func acquireOCRSlot() async {
        if activeOCRJobs < maxOCRJobs {
            activeOCRJobs += 1
            return
        }
        await withCheckedContinuation { cont in
            ocrWaiters.append(cont)
        }
    }

    private func releaseOCRSlot() {
        if !ocrWaiters.isEmpty {
            let next = ocrWaiters.removeLast() // LIFO so visible page wins
            next.resume()
        } else {
            activeOCRJobs = max(0, activeOCRJobs - 1)
        }
    }

    private func acquireAISlot() async {
        if activeAIJobs < maxAIJobs {
            activeAIJobs += 1
            return
        }
        await withCheckedContinuation { cont in
            aiWaiters.append(cont)
        }
    }

    private func releaseAISlot() {
        if !aiWaiters.isEmpty {
            let next = aiWaiters.removeLast()
            next.resume()
        } else {
            activeAIJobs = max(0, activeAIJobs - 1)
        }
    }

    static func contextDigest(for context: StoryAIContext?) -> String {
        guard let ctx = context else { return "none" }
        var parts: [String] = []
        let syn = ctx.storySynopsis.trimmingCharacters(in: .whitespacesAndNewlines)
        let gen = ctx.genrePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let pro = ctx.pronounRules.trimmingCharacters(in: .whitespacesAndNewlines)
        let cus = ctx.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !syn.isEmpty { parts.append("s:\(syn)") }
        if !gen.isEmpty { parts.append("g:\(gen)") }
        if !pro.isEmpty { parts.append("p:\(pro)") }
        if !cus.isEmpty { parts.append("c:\(cus)") }
        for e in ctx.glossaryEntries {
            parts.append("gl:\(e.original)=\(e.translated)|\(e.pronoun)")
        }
        for n in ctx.negative {
            parts.append("neg:\(n)")
        }
        guard !parts.isEmpty else { return "none" }
        return String(StableHash.sha256Hex(of: parts.joined(separator: "\n")).prefix(12))
    }

    func cachedBubbles(
        pageKey: String,
        targetLang: String,
        backend: MangaTranslateBackend,
        ocrSpeed: MangaOCRSpeed = .accurate,
        sourceLanguage: MangaSourceLanguage = .auto,
        autoCrop: Bool = false,
        modelID: String = "",
        storyContext: StoryAIContext? = nil
    ) -> [TranslatedBubble]? {
        let key = Self.cacheKey(
            pageKey: pageKey,
            targetLang: targetLang,
            backend: backend,
            ocrSpeed: ocrSpeed,
            sourceLanguage: sourceLanguage,
            autoCrop: autoCrop,
            modelID: modelID,
            contextDigest: Self.contextDigest(for: storyContext)
        )
        if let hit = memoryCache[key] { return hit }
        let file = cacheRoot.appendingPathComponent("\(key).json")
        if let data = try? Data(contentsOf: file, options: .mappedIfSafe),
           let decoded = try? JSONDecoder().decode([TranslatedBubble].self, from: data) {
            storeMemory(decoded, for: key)
            return decoded
        }
        return nil
    }

    func invalidate(
        pageKey: String,
        targetLang: String,
        backend: MangaTranslateBackend,
        ocrSpeed: MangaOCRSpeed = .accurate,
        sourceLanguage: MangaSourceLanguage = .auto,
        autoCrop: Bool = false,
        modelID: String = "",
        storyContext: StoryAIContext? = nil
    ) {
        let key = Self.cacheKey(
            pageKey: pageKey,
            targetLang: targetLang,
            backend: backend,
            ocrSpeed: ocrSpeed,
            sourceLanguage: sourceLanguage,
            autoCrop: autoCrop,
            modelID: modelID,
            contextDigest: Self.contextDigest(for: storyContext)
        )
        memoryCache.removeValue(forKey: key)
        lruOrder.removeAll { $0 == key }
        inFlight[key]?.cancel()
        inFlight.removeValue(forKey: key)
        try? FileManager.default.removeItem(at: cacheRoot.appendingPathComponent("\(key).json"))
    }

    func clearSeriesHistory(seriesKey: String) {
        recentSeriesPairs.removeValue(forKey: seriesKey)
    }

    func clearAllCache() {
        memoryCache.removeAll()
        lruOrder.removeAll()
        recentSeriesPairs.removeAll()
        for t in inFlight.values { t.cancel() }
        inFlight.removeAll()
        guard let files = try? FileManager.default.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: nil) else { return }
        for f in files { try? FileManager.default.removeItem(at: f) }
    }

    func usageBytes() -> Int {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheRoot,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        var total = 0
        for u in files {
            total += (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }

    func translatePage(
        image: UIImage,
        pageKey: String,
        seriesTitle: String,
        targetLanguage: MangaTargetLanguage,
        backend: MangaTranslateBackend,
        ocrSpeed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage = .auto,
        autoCrop: Bool = false,
        isRTLPage: Bool = false,
        storyContext: StoryAIContext? = nil,
        customFontHints: [(id: String, role: String, name: String)] = [],
        aiConfig: AIGatewayConfig?
    ) async throws -> [TranslatedBubble] {
        let modelID = (backend == .aiGateway) ? (aiConfig?.model ?? "") : ""
        let ctxDigest = Self.contextDigest(for: storyContext)
        let key = Self.cacheKey(
            pageKey: pageKey,
            targetLang: targetLanguage.code,
            backend: backend,
            ocrSpeed: ocrSpeed,
            sourceLanguage: sourceLanguage,
            autoCrop: autoCrop,
            modelID: modelID,
            contextDigest: ctxDigest
        )
        if let hit = cachedBubbles(
            pageKey: pageKey,
            targetLang: targetLanguage.code,
            backend: backend,
            ocrSpeed: ocrSpeed,
            sourceLanguage: sourceLanguage,
            autoCrop: autoCrop,
            modelID: modelID,
            storyContext: storyContext
        ) {
            return hit
        }
        if let existing = inFlight[key] {
            return try await existing.value
        }

        let seriesKey = storyContext?.storyID ?? seriesTitle
        let prevPairs = recentSeriesPairs[seriesKey] ?? []
        let effectiveLang = (sourceLanguage == .auto) ? (detectedSeriesScript[seriesTitle] ?? .auto) : sourceLanguage
        let task = Task<([TranslatedBubble], MangaSourceLanguage?), Error> {
            // Stage 1: On-device Vision OCR + Bubble Segmentation (bounded by OCR pool, released BEFORE network!)
            await self.acquireOCRSlot()
            let ocrResult: (detected: [(cluster: MangaClusteredBubble, appearance: MangaBubbleAppearance)], detectedScript: MangaSourceLanguage?)
            do {
                try Task.checkCancellation()
                ocrResult = try await Task.detached(priority: .userInitiated) {
                    guard let cgImage = Self.uprightCGImage(from: image) else { return ([], nil) }
                    let ocrOut = try Self.runTiledVisionOCRWithImage(
                        cgImage: cgImage,
                        speed: ocrSpeed,
                        sourceLanguage: effectiveLang
                    )
                    guard !ocrOut.blocks.isEmpty else { return ([], nil) }
                    let script = (sourceLanguage == .auto) ? Self.detectDominantScript(from: ocrOut.blocks) : nil
                    let ocrImg = ocrOut.ocrImage
                    let pageSize = CGSize(width: ocrImg.width, height: ocrImg.height)
                    let analysisBuf = MangaPageAnalysisBuffer(cgImage: ocrImg, maxWidth: 480)
                    let clusters = MangaBubbleClusterer.clusterDetailed(
                        ocrOut.blocks,
                        imageSize: pageSize,
                        isRTLPage: isRTLPage,
                        buffer: analysisBuf
                    )
                    let mapped = clusters.map { cluster in
                        let appearance = MangaBubbleColorSampler.analyzeBubble(in: analysisBuf, cgImage: ocrImg, cluster: cluster)
                        return (cluster, appearance)
                    }
                    return (mapped, script)
                }.value
            } catch {
                await self.releaseOCRSlot()
                throw error
            }
            await self.releaseOCRSlot()

            let detected = ocrResult.detected
            guard !detected.isEmpty else { return ([], ocrResult.detectedScript) }
            try Task.checkCancellation()

            // Stage 2: Translation batch (bounded by AI pool so OCR can already process the next page!)
            await self.acquireAISlot()
            defer { Task { await self.releaseAISlot() } }
            try Task.checkCancellation()

            var bubbles: [TranslatedBubble] = []
            bubbles.reserveCapacity(detected.count)

            switch backend {
            case .aiGateway:
                let phraseHits = await MangaPhraseMemoryCache.shared.lookupMany(
                    texts: detected.map(\.cluster.text),
                    targetLang: targetLanguage.code
                )
                var cachedByIdx: [Int: MangaPhraseMemoryCache.PhraseEntry] = [:]
                var uncachedIndices: [Int] = []
                uncachedIndices.reserveCapacity(detected.count)
                for (idx, item) in detected.enumerated() {
                    let normKey = MangaPhraseMemoryCache.normalize(item.cluster.text)
                    if let hit = phraseHits[normKey] {
                        cachedByIdx[idx] = hit
                    } else {
                        uncachedIndices.append(idx)
                    }
                }

                let inputs: [MangaBubblePromptInput] = uncachedIndices.map { idx in
                    let item = detected[idx]
                    let midY = item.cluster.rect.midY
                    let posBand = midY < 0.30 ? "top" : (midY > 0.70 ? "bot" : "mid")
                    let bgKind = (item.appearance.shape == .floating) ? "art" : (item.appearance.fgDark ? "light" : "dark")
                    let fontTag = item.appearance.originalFontProfile.map(OriginalFontStyleAnalyzer.promptTag) ?? ""
                    let maxChars = Self.computeMaxCharBudget(appearance: item.appearance, isVertical: item.cluster.isVertical)
                    return MangaBubblePromptInput(
                        index: idx,
                        text: item.cluster.text,
                        shape: item.appearance.shape,
                        isDarkBg: !item.appearance.fgDark,
                        isVertical: item.cluster.isVertical,
                        relativeScale: item.cluster.relativeScale,
                        bgKind: bgKind,
                        posBand: posBand,
                        charCount: item.cluster.text.count,
                        originalFontTag: fontTag,
                        maxCharBudget: maxChars
                    )
                }

                var byIdx: [Int: MangaBubbleStructuredTranslation] = [:]
                if !inputs.isEmpty {
                    let structured = try await AIGatewayClient.shared.translateMangaBubblesStructured(
                        bubbles: inputs,
                        seriesTitle: seriesTitle,
                        targetLanguage: targetLanguage.aiName,
                        storyContext: storyContext,
                        previousPairs: prevPairs,
                        customFontHints: customFontHints,
                        using: aiConfig
                    )
                    byIdx = Dictionary(
                        structured.map { ($0.index, $0) },
                        uniquingKeysWith: { _, latest in latest }
                    )
                }

                let missingIndices = uncachedIndices.filter { idx in
                    guard let hit = byIdx[idx] else { return true }
                    return !hit.skipOverlay && hit.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
                var googleFallbackByIdx: [Int: String] = [:]
                if !missingIndices.isEmpty {
                    let missingTexts = missingIndices.map { detected[$0].cluster.text }
                    if let gTranslations = try? await NonAITranslator.translateGoogleWeb(
                        missingTexts,
                        targetLang: targetLanguage.code
                    ) {
                        for (pos, idx) in missingIndices.enumerated() where pos < gTranslations.count {
                            let trimmed = gTranslations[pos].trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                googleFallbackByIdx[idx] = trimmed
                            }
                        }
                    }
                }

                var newPhrasesToStore: [(String, MangaPhraseMemoryCache.PhraseEntry)] = []
                newPhrasesToStore.reserveCapacity(uncachedIndices.count)
                for (idx, item) in detected.enumerated() {
                    let bgLum = RelativeLuminance.value(r: item.appearance.bgR, g: item.appearance.bgG, b: item.appearance.bgB)
                    if let cached = cachedByIdx[idx] {
                        let fixedCached = MangaBubbleStyleClassifier.applyCharacterFixRules(
                            cached.translated,
                            context: storyContext
                        )
                        // Re-classify against THIS bubble's actual geometry so cached phrases never leak wrong font roles
                        let styled = MangaBubbleStyleClassifier.classify(
                            originalText: item.cluster.text,
                            translatedText: fixedCached,
                            shape: item.appearance.shape,
                            bgLuminance: bgLum,
                            bgConfidence: item.appearance.confidence,
                            relativeScale: item.cluster.relativeScale
                        )
                        bubbles.append(TranslatedBubble(
                            id: "\(key)-\(idx)",
                            rect: item.appearance.maskRect,
                            ocrRect: item.appearance.ocrRect,
                            textRect: item.appearance.textRect,
                            lineRects: item.cluster.lineRects,
                            originalText: item.cluster.text,
                            translatedText: fixedCached,
                            shape: item.appearance.shape,
                            bgR: item.appearance.bgR,
                            bgG: item.appearance.bgG,
                            bgB: item.appearance.bgB,
                            bg2R: item.appearance.bg2R,
                            bg2G: item.appearance.bg2G,
                            bg2B: item.appearance.bg2B,
                            bgConfidence: item.appearance.confidence,
                            fgDark: item.appearance.fgDark,
                            isVerticalSource: item.cluster.isVertical,
                            role: styled.role,
                            customFontID: nil,
                            emphasis: styled.emphasis,
                            alignment: styled.alignment,
                            outline: styled.outline,
                            originalFontProfile: item.appearance.originalFontProfile,
                            lineBgHexes: item.appearance.lineBgHexes
                        ))
                    } else if let aiItem = byIdx[idx],
                              aiItem.skipOverlay || !aiItem.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if aiItem.skipOverlay { continue }
                        let rawTrans = aiItem.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let fixedTrans = MangaBubbleStyleClassifier.applyCharacterFixRules(
                            rawTrans,
                            context: storyContext
                        )
                        let reconciled = MangaBubbleStyleClassifier.reconcileAIRole(
                            aiRole: aiItem.role,
                            aiEmphasis: aiItem.emphasis,
                            aiOutline: aiItem.outline,
                            aiAlignment: aiItem.alignment,
                            originalText: item.cluster.text,
                            translatedText: fixedTrans,
                            shape: item.appearance.shape,
                            bgLuminance: bgLum,
                            bgConfidence: item.appearance.confidence,
                            relativeScale: item.cluster.relativeScale
                        )
                        if item.cluster.text.count <= 80 {
                            newPhrasesToStore.append((
                                item.cluster.text,
                                MangaPhraseMemoryCache.PhraseEntry(
                                    translated: fixedTrans,
                                    role: reconciled.role,
                                    emphasis: reconciled.emphasis,
                                    alignment: reconciled.alignment,
                                    outline: reconciled.outline
                                )
                            ))
                        }
                        bubbles.append(TranslatedBubble(
                            id: "\(key)-\(idx)",
                            rect: item.appearance.maskRect,
                            ocrRect: item.appearance.ocrRect,
                            textRect: item.appearance.textRect,
                            lineRects: item.cluster.lineRects,
                            originalText: item.cluster.text,
                            translatedText: fixedTrans,
                            shape: item.appearance.shape,
                            bgR: item.appearance.bgR,
                            bgG: item.appearance.bgG,
                            bgB: item.appearance.bgB,
                            bg2R: item.appearance.bg2R,
                            bg2G: item.appearance.bg2G,
                            bg2B: item.appearance.bg2B,
                            bgConfidence: item.appearance.confidence,
                            fgDark: item.appearance.fgDark,
                            isVerticalSource: item.cluster.isVertical,
                            role: reconciled.role,
                            customFontID: aiItem.fontID,
                            emphasis: reconciled.emphasis,
                            alignment: reconciled.alignment,
                            outline: reconciled.outline,
                            originalFontProfile: item.appearance.originalFontProfile,
                            lineBgHexes: item.appearance.lineBgHexes
                        ))
                    } else {
                        let fallbackRaw = googleFallbackByIdx[idx] ?? item.cluster.text
                        let fixedFallback = MangaBubbleStyleClassifier.applyCharacterFixRules(fallbackRaw, context: storyContext)
                        let fallback = MangaBubbleStyleClassifier.classify(
                            originalText: item.cluster.text,
                            translatedText: fixedFallback,
                            shape: item.appearance.shape,
                            bgLuminance: bgLum,
                            bgConfidence: item.appearance.confidence,
                            relativeScale: item.cluster.relativeScale
                        )
                        if fallback.skipOverlay { continue }
                        bubbles.append(TranslatedBubble(
                            id: "\(key)-\(idx)",
                            rect: item.appearance.maskRect,
                            ocrRect: item.appearance.ocrRect,
                            textRect: item.appearance.textRect,
                            lineRects: item.cluster.lineRects,
                            originalText: item.cluster.text,
                            translatedText: fixedFallback,
                            shape: item.appearance.shape,
                            bgR: item.appearance.bgR,
                            bgG: item.appearance.bgG,
                            bgB: item.appearance.bgB,
                            bg2R: item.appearance.bg2R,
                            bg2G: item.appearance.bg2G,
                            bg2B: item.appearance.bg2B,
                            bgConfidence: item.appearance.confidence,
                            fgDark: item.appearance.fgDark,
                            isVerticalSource: item.cluster.isVertical,
                            role: fallback.role,
                            emphasis: fallback.emphasis,
                            alignment: fallback.alignment,
                            outline: fallback.outline,
                            originalFontProfile: item.appearance.originalFontProfile,
                            lineBgHexes: item.appearance.lineBgHexes
                        ))
                    }
                }
                if !newPhrasesToStore.isEmpty {
                    await MangaPhraseMemoryCache.shared.storeMany(newPhrasesToStore, targetLang: targetLanguage.code)
                }

            case .googleFree:
                let sourceTexts = detected.map(\.cluster.text)
                let translatedTexts = try await NonAITranslator.translateGoogleWeb(
                    sourceTexts,
                    targetLang: targetLanguage.code
                )
                for (idx, item) in detected.enumerated() {
                    let rawTrans = idx < translatedTexts.count
                        ? translatedTexts[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                        : item.cluster.text
                    let finalTrans = MangaBubbleStyleClassifier.applyCharacterFixRules(
                        rawTrans.isEmpty ? item.cluster.text : rawTrans,
                        context: storyContext
                    )
                    let bgLum = RelativeLuminance.value(r: item.appearance.bgR, g: item.appearance.bgG, b: item.appearance.bgB)
                    let styled = MangaBubbleStyleClassifier.classify(
                        originalText: item.cluster.text,
                        translatedText: finalTrans,
                        shape: item.appearance.shape,
                        bgLuminance: bgLum,
                        bgConfidence: item.appearance.confidence,
                        relativeScale: item.cluster.relativeScale
                    )
                    if styled.skipOverlay { continue }
                    bubbles.append(TranslatedBubble(
                        id: "\(key)-\(idx)",
                        rect: item.appearance.maskRect,
                        ocrRect: item.appearance.ocrRect,
                        textRect: item.appearance.textRect,
                        lineRects: item.cluster.lineRects,
                        originalText: item.cluster.text,
                        translatedText: finalTrans,
                        shape: item.appearance.shape,
                        bgR: item.appearance.bgR,
                        bgG: item.appearance.bgG,
                        bgB: item.appearance.bgB,
                        bg2R: item.appearance.bg2R,
                        bg2G: item.appearance.bg2G,
                        bg2B: item.appearance.bg2B,
                        bgConfidence: item.appearance.confidence,
                        fgDark: item.appearance.fgDark,
                        isVerticalSource: item.cluster.isVertical,
                        role: styled.role,
                        emphasis: styled.emphasis,
                        alignment: styled.alignment,
                        outline: styled.outline,
                        originalFontProfile: item.appearance.originalFontProfile,
                        lineBgHexes: item.appearance.lineBgHexes
                    ))
                }
            }

            return (bubbles, ocrResult.detectedScript)
        }

        let bubblesTask = Task<[TranslatedBubble], Error> {
            let (result, script) = try await task.value
            if let script {
                await self.recordSeriesScript(script, for: seriesTitle)
            }
            return result
        }

        inFlight[key] = bubblesTask
        do {
            let result = try await bubblesTask.value
            inFlight.removeValue(forKey: key)
            storeMemory(result, for: key)
            let newPairs = result.filter { $0.role != .sfx }.map { ($0.originalText, $0.translatedText) }
            if !newPairs.isEmpty {
                var history = recentSeriesPairs[seriesKey] ?? []
                history.append(contentsOf: newPairs)
                if history.count > 8 {
                    history.removeFirst(history.count - 8)
                }
                recentSeriesPairs[seriesKey] = history
            }
            diskWriteCount &+= 1
            let shouldTrim = (diskWriteCount % 16 == 0)
            let file = cacheRoot.appendingPathComponent("\(key).json")
            let rootCopy = cacheRoot
            Task.detached(priority: .utility) {
                if let encoded = try? JSONEncoder().encode(result) {
                    try? encoded.write(to: file, options: .atomic)
                }
                if shouldTrim {
                    Self.trimDiskCacheOffActor(at: rootCopy, maxBytes: 40 * 1024 * 1024)
                }
            }
            return result
        } catch {
            inFlight.removeValue(forKey: key)
            throw error
        }
    }

    private struct TurboDetectedBubble: Sendable {
        let cluster: MangaClusteredBubble
        let appearance: MangaBubbleAppearance
    }

    private struct TurboPendingPage: Sendable {
        let index: Int
        let pageKey: String
        let cacheKey: String
        let detected: [TurboDetectedBubble]
    }

    private struct TurboResolvedBubble: Sendable {
        var translatedText: String
        var role: MangaFontRole
        var customFontID: String?
        var emphasis: MangaTextEmphasis
        var alignment: MangaTextAlign
        var outline: MangaOutlineStyle
        var skipOverlay: Bool = false
    }

    private struct TurboWorkBubble: Sendable {
        let pageArrayIdx: Int
        let bubbleIdx: Int
        let cluster: MangaClusteredBubble
        let appearance: MangaBubbleAppearance
    }

    private struct TurboWaveItemResult: Sendable {
        let pageArrayIdx: Int
        let bubbleIdx: Int
        let resolved: TurboResolvedBubble
    }

    private nonisolated static func runTurboMegaWave(
        _ slice: [TurboWorkBubble],
        backend: MangaTranslateBackend,
        seriesTitle: String,
        targetLangCode: String,
        targetLangName: String,
        storyContext: StoryAIContext?,
        customFontHints: [(id: String, role: String, name: String)],
        aiConfig: AIGatewayConfig?
    ) async -> [TurboWaveItemResult] {
        var waveOut: [TurboWaveItemResult] = []
        waveOut.reserveCapacity(slice.count)

        switch backend {
        case .aiGateway:
            let inputs = slice.enumerated().map { idx, wb -> MangaBubblePromptInput in
                let midY = wb.cluster.rect.midY
                let posBand = midY < 0.30 ? "top" : (midY > 0.70 ? "bot" : "mid")
                let bgKind = (wb.appearance.shape == .floating) ? "art" : (wb.appearance.fgDark ? "light" : "dark")
                let fontTag = wb.appearance.originalFontProfile.map(OriginalFontStyleAnalyzer.promptTag) ?? ""
                let maxChars = Self.computeMaxCharBudget(appearance: wb.appearance, isVertical: wb.cluster.isVertical)
                return MangaBubblePromptInput(
                    index: idx,
                    text: wb.cluster.text,
                    shape: wb.appearance.shape,
                    isDarkBg: !wb.appearance.fgDark,
                    isVertical: wb.cluster.isVertical,
                    relativeScale: wb.cluster.relativeScale,
                    bgKind: bgKind,
                    posBand: posBand,
                    charCount: wb.cluster.text.count,
                    originalFontTag: fontTag,
                    maxCharBudget: maxChars
                )
            }
            let structured = (try? await AIGatewayClient.shared.translateMangaBubblesStructured(
                bubbles: inputs,
                seriesTitle: seriesTitle,
                targetLanguage: targetLangName,
                storyContext: storyContext,
                previousPairs: [],
                customFontHints: customFontHints,
                using: aiConfig
            )) ?? []
            let byIdx = Dictionary(structured.map { ($0.index, $0) }, uniquingKeysWith: { _, latest in latest })
            var phrasesToStore: [(String, MangaPhraseMemoryCache.PhraseEntry)] = []
            phrasesToStore.reserveCapacity(slice.count)

            for (idx, wb) in slice.enumerated() {
                let bgLum = RelativeLuminance.value(r: wb.appearance.bgR, g: wb.appearance.bgG, b: wb.appearance.bgB)
                if let aiItem = byIdx[idx] {
                    let rawTrans = aiItem.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
                    let fixedTrans = MangaBubbleStyleClassifier.applyCharacterFixRules(
                        rawTrans.isEmpty ? wb.cluster.text : rawTrans,
                        context: storyContext
                    )
                    let reconciled = MangaBubbleStyleClassifier.reconcileAIRole(
                        aiRole: aiItem.role,
                        aiEmphasis: aiItem.emphasis,
                        aiOutline: aiItem.outline,
                        aiAlignment: aiItem.alignment,
                        originalText: wb.cluster.text,
                        translatedText: fixedTrans,
                        shape: wb.appearance.shape,
                        bgLuminance: bgLum,
                        bgConfidence: wb.appearance.confidence,
                        relativeScale: wb.cluster.relativeScale
                    )
                    if !aiItem.skipOverlay && !rawTrans.isEmpty && wb.cluster.text.count <= 80 {
                        phrasesToStore.append((
                            wb.cluster.text,
                            MangaPhraseMemoryCache.PhraseEntry(
                                translated: rawTrans,
                                role: reconciled.role,
                                emphasis: reconciled.emphasis,
                                alignment: reconciled.alignment,
                                outline: reconciled.outline
                            )
                        ))
                    }
                    waveOut.append(TurboWaveItemResult(
                        pageArrayIdx: wb.pageArrayIdx,
                        bubbleIdx: wb.bubbleIdx,
                        resolved: TurboResolvedBubble(
                            translatedText: fixedTrans,
                            role: reconciled.role,
                            customFontID: aiItem.fontID,
                            emphasis: reconciled.emphasis,
                            alignment: reconciled.alignment,
                            outline: reconciled.outline,
                            skipOverlay: aiItem.skipOverlay
                        )
                    ))
                }
            }
            if !phrasesToStore.isEmpty {
                await MangaPhraseMemoryCache.shared.storeMany(phrasesToStore, targetLang: targetLangCode)
            }

        case .googleFree:
            let texts = slice.map(\.cluster.text)
            let translatedTexts = (try? await NonAITranslator.translateGoogleWeb(texts, targetLang: targetLangCode)) ?? []
            var phrasesToStore: [(String, MangaPhraseMemoryCache.PhraseEntry)] = []
            phrasesToStore.reserveCapacity(slice.count)
            for (idx, wb) in slice.enumerated() {
                let rawTrans = idx < translatedTexts.count
                    ? translatedTexts[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                    : wb.cluster.text
                let finalTrans = MangaBubbleStyleClassifier.applyCharacterFixRules(
                    rawTrans.isEmpty ? wb.cluster.text : rawTrans,
                    context: storyContext
                )
                let bgLum = RelativeLuminance.value(r: wb.appearance.bgR, g: wb.appearance.bgG, b: wb.appearance.bgB)
                let styled = MangaBubbleStyleClassifier.classify(
                    originalText: wb.cluster.text,
                    translatedText: finalTrans,
                    shape: wb.appearance.shape,
                    bgLuminance: bgLum,
                    bgConfidence: wb.appearance.confidence,
                    relativeScale: wb.cluster.relativeScale
                )
                if !styled.skipOverlay && !rawTrans.isEmpty && wb.cluster.text.count <= 80 {
                    phrasesToStore.append((
                        wb.cluster.text,
                        MangaPhraseMemoryCache.PhraseEntry(
                            translated: rawTrans,
                            role: styled.role,
                            emphasis: styled.emphasis,
                            alignment: styled.alignment,
                            outline: styled.outline
                        )
                    ))
                }
                waveOut.append(TurboWaveItemResult(
                    pageArrayIdx: wb.pageArrayIdx,
                    bubbleIdx: wb.bubbleIdx,
                    resolved: TurboResolvedBubble(
                        translatedText: finalTrans,
                        role: styled.role,
                        customFontID: nil,
                        emphasis: styled.emphasis,
                        alignment: styled.alignment,
                        outline: styled.outline,
                        skipOverlay: styled.skipOverlay
                    )
                ))
            }
            if !phrasesToStore.isEmpty {
                await MangaPhraseMemoryCache.shared.storeMany(phrasesToStore, targetLang: targetLangCode)
            }
        }
        return waveOut
    }

    func translatePagesTurboBatch(
        pages: [(index: Int, pageKey: String, image: UIImage)],
        startIndex: Int,
        seriesTitle: String,
        targetLanguage: MangaTargetLanguage,
        backend: MangaTranslateBackend,
        ocrSpeed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage = .auto,
        autoCrop: Bool = false,
        isRTLPage: Bool = false,
        storyContext: StoryAIContext? = nil,
        customFontHints: [(id: String, role: String, name: String)] = [],
        aiConfig: AIGatewayConfig?,
        onProgress: @escaping @Sendable (MangaTurboBatchProgress) -> Void
    ) async -> MangaTurboBatchProgress {
        let startTime = Date()
        let totalPages = pages.count
        guard totalPages > 0 else {
            let empty = MangaTurboBatchProgress(completedPages: 0, totalPages: 0, cacheHits: 0, elapsedSeconds: 0, isDone: true)
            onProgress(empty)
            return empty
        }

        let ordered = pages.sorted { lhs, rhs in
            abs(lhs.index - startIndex) < abs(rhs.index - startIndex)
        }
        let modelID = (backend == .aiGateway) ? (aiConfig?.model ?? "") : ""
        let ctxDigest = Self.contextDigest(for: storyContext)
        let targetLangCode = targetLanguage.code
        let targetLangName = targetLanguage.aiName

        var completedPages = 0
        var cacheHits = 0

        struct UncachedOCRInput: Sendable {
            let pageIndex: Int
            let pageKey: String
            let cacheKey: String
            let cgImage: CGImage
        }
        var ocrQueue: [UncachedOCRInput] = []
        ocrQueue.reserveCapacity(ordered.count)

        // Phase 1: Instant per-page RAM + Disk cache sweep
        for item in ordered {
            if Task.isCancelled { break }
            let key = Self.cacheKey(
                pageKey: item.pageKey,
                targetLang: targetLangCode,
                backend: backend,
                ocrSpeed: ocrSpeed,
                sourceLanguage: sourceLanguage,
                autoCrop: autoCrop,
                modelID: modelID,
                contextDigest: ctxDigest
            )
            if cachedBubbles(
                pageKey: item.pageKey,
                targetLang: targetLangCode,
                backend: backend,
                ocrSpeed: ocrSpeed,
                sourceLanguage: sourceLanguage,
                autoCrop: autoCrop,
                modelID: modelID,
                storyContext: storyContext
            ) != nil {
                completedPages += 1
                cacheHits += 1
            } else if let cg = Self.uprightCGImage(from: item.image) {
                ocrQueue.append(UncachedOCRInput(pageIndex: item.index, pageKey: item.pageKey, cacheKey: key, cgImage: cg))
            } else {
                completedPages += 1
            }
        }

        onProgress(MangaTurboBatchProgress(
            completedPages: completedPages,
            totalPages: totalPages,
            cacheHits: cacheHits,
            elapsedSeconds: Date().timeIntervalSince(startTime),
            isDone: completedPages >= totalPages
        ))

        if ocrQueue.isEmpty || Task.isCancelled {
            let finalProg = MangaTurboBatchProgress(
                completedPages: completedPages,
                totalPages: totalPages,
                cacheHits: cacheHits,
                elapsedSeconds: Date().timeIntervalSince(startTime),
                isDone: true
            )
            onProgress(finalProg)
            return finalProg
        }

        // Phase 2: Bounded ANE-friendly concurrent OCR (maxOCRJobs = 2...3, reusing downscaled 960px bitmap for color buffer!)
        var pendingPages: [TurboPendingPage] = []
        pendingPages.reserveCapacity(ocrQueue.count)
        let effectiveOCRSlots = max(2, min(3, maxOCRJobs))
        var nextOCRIdx = 0
        let effectiveLang = (sourceLanguage == .auto) ? (detectedSeriesScript[seriesTitle] ?? .auto) : sourceLanguage

        await withTaskGroup(of: (Int, String, String, [TurboDetectedBubble], MangaSourceLanguage?)?.self) { group in
            func enqueueOCR(_ job: UncachedOCRInput) {
                group.addTask {
                    guard !Task.isCancelled else { return nil }
                    let ocrOut = (try? Self.runTiledVisionOCRWithImage(
                        cgImage: job.cgImage,
                        speed: ocrSpeed,
                        sourceLanguage: effectiveLang,
                        turboMaxWidth: 960
                    ))
                    let rawBlocks = ocrOut?.blocks ?? []
                    guard !rawBlocks.isEmpty, let ocrImage = ocrOut?.ocrImage else {
                        return (job.pageIndex, job.pageKey, job.cacheKey, [], nil)
                    }
                    let detectedScript = (sourceLanguage == .auto) ? Self.detectDominantScript(from: rawBlocks) : nil
                    let pageSize = CGSize(width: ocrImage.width, height: ocrImage.height)
                    let analysisBuf = MangaPageAnalysisBuffer(cgImage: ocrImage, maxWidth: 480)
                    let clusters = MangaBubbleClusterer.clusterDetailed(
                        rawBlocks,
                        imageSize: pageSize,
                        isRTLPage: isRTLPage,
                        buffer: analysisBuf
                    )
                    let mapped = clusters.map { cluster in
                        let app = MangaBubbleColorSampler.analyzeBubble(in: analysisBuf, cgImage: ocrImage, cluster: cluster)
                        return TurboDetectedBubble(cluster: cluster, appearance: app)
                    }
                    return (job.pageIndex, job.pageKey, job.cacheKey, mapped, detectedScript)
                }
            }

            while nextOCRIdx < min(effectiveOCRSlots, ocrQueue.count) {
                enqueueOCR(ocrQueue[nextOCRIdx])
                nextOCRIdx += 1
            }

            while let done = await group.next() {
                if let res = done {
                    if let script = res.4, detectedSeriesScript[seriesTitle] == nil {
                        detectedSeriesScript[seriesTitle] = script
                    }
                    if res.3.isEmpty {
                        storeMemory([], for: res.2)
                        completedPages += 1
                    } else {
                        pendingPages.append(TurboPendingPage(index: res.0, pageKey: res.1, cacheKey: res.2, detected: res.3))
                    }
                }
                if nextOCRIdx < ocrQueue.count && !Task.isCancelled {
                    enqueueOCR(ocrQueue[nextOCRIdx])
                    nextOCRIdx += 1
                }
            }
        }

        pendingPages.sort { abs($0.index - startIndex) < abs($1.index - startIndex) }

        // Phase 3: Cross-page Phrase Memory batch lookup (single actor hop) + build fast 24-bubble batches
        var resolvedPerPage: [[TurboResolvedBubble?]] = pendingPages.map {
            Array(repeating: nil, count: $0.detected.count)
        }
        var unresolvedWork: [TurboWorkBubble] = []
        let allTexts = pendingPages.flatMap { $0.detected.map(\.cluster.text) }
        let phraseHits = await MangaPhraseMemoryCache.shared.lookupMany(texts: allTexts, targetLang: targetLangCode)

        for pIdx in pendingPages.indices {
            let page = pendingPages[pIdx]
            for bIdx in page.detected.indices {
                let b = page.detected[bIdx]
                let normKey = MangaPhraseMemoryCache.normalize(b.cluster.text)
                if let phraseHit = phraseHits[normKey] {
                    let fixed = MangaBubbleStyleClassifier.applyCharacterFixRules(phraseHit.translated, context: storyContext)
                    let bgLum = RelativeLuminance.value(r: b.appearance.bgR, g: b.appearance.bgG, b: b.appearance.bgB)
                    // Re-classify style against THIS bubble's actual geometry so cached phrases never leak shout/horror roles!
                    let styled = MangaBubbleStyleClassifier.classify(
                        originalText: b.cluster.text,
                        translatedText: fixed,
                        shape: b.appearance.shape,
                        bgLuminance: bgLum,
                        bgConfidence: b.appearance.confidence,
                        relativeScale: b.cluster.relativeScale
                    )
                    resolvedPerPage[pIdx][bIdx] = TurboResolvedBubble(
                        translatedText: fixed,
                        role: styled.role,
                        customFontID: nil,
                        emphasis: styled.emphasis,
                        alignment: styled.alignment,
                        outline: styled.outline
                    )
                    cacheHits += 1
                } else {
                    unresolvedWork.append(TurboWorkBubble(pageArrayIdx: pIdx, bubbleIdx: bIdx, cluster: b.cluster, appearance: b.appearance))
                }
            }
        }

        // Phase 4: Dispatch concurrent HTTP/2 fast batches (24 bubbles/request -> 5x lower tail latency!)
        if !unresolvedWork.isEmpty && !Task.isCancelled {
            let batchSize = 24
            var slices: [[TurboWorkBubble]] = []
            for start in stride(from: 0, to: unresolvedWork.count, by: batchSize) {
                let end = min(unresolvedWork.count, start + batchSize)
                slices.append(Array(unresolvedWork[start..<end]))
            }

            let effectiveWaves = max(1, min(maxAIJobs, slices.count))
            var nextSliceIdx = 0

            await withTaskGroup(of: [TurboWaveItemResult].self) { group in
                while nextSliceIdx < effectiveWaves {
                    let waveSlice = slices[nextSliceIdx]
                    nextSliceIdx += 1
                    group.addTask {
                        await Self.runTurboMegaWave(
                            waveSlice,
                            backend: backend,
                            seriesTitle: seriesTitle,
                            targetLangCode: targetLangCode,
                            targetLangName: targetLangName,
                            storyContext: storyContext,
                            customFontHints: customFontHints,
                            aiConfig: aiConfig
                        )
                    }
                }
                while let results = await group.next() {
                    for r in results {
                        if resolvedPerPage.indices.contains(r.pageArrayIdx),
                           resolvedPerPage[r.pageArrayIdx].indices.contains(r.bubbleIdx) {
                            resolvedPerPage[r.pageArrayIdx][r.bubbleIdx] = r.resolved
                        }
                    }
                    if nextSliceIdx < slices.count && !Task.isCancelled {
                        let waveSlice = slices[nextSliceIdx]
                        nextSliceIdx += 1
                        group.addTask {
                            await Self.runTurboMegaWave(
                                waveSlice,
                                backend: backend,
                                seriesTitle: seriesTitle,
                                targetLangCode: targetLangCode,
                                targetLangName: targetLangName,
                                storyContext: storyContext,
                                customFontHints: customFontHints,
                                aiConfig: aiConfig
                            )
                        }
                    }
                }
            }
        }

        // Phase 5: Assemble final per-page TranslatedBubbles, cache in RAM immediately, offload disk writes off-actor
        var pendingDiskSaves: [(URL, [TranslatedBubble])] = []
        pendingDiskSaves.reserveCapacity(pendingPages.count)
        for pIdx in pendingPages.indices {
            if Task.isCancelled { break }
            let pending = pendingPages[pIdx]
            var finalBubbles: [TranslatedBubble] = []
            finalBubbles.reserveCapacity(pending.detected.count)

            for (bIdx, item) in pending.detected.enumerated() {
                if let r = resolvedPerPage[pIdx][bIdx] {
                    if r.skipOverlay { continue }
                    finalBubbles.append(TranslatedBubble(
                        id: "\(pending.cacheKey)-\(bIdx)",
                        rect: item.appearance.maskRect,
                        ocrRect: item.appearance.ocrRect,
                        textRect: item.appearance.textRect,
                        lineRects: item.cluster.lineRects,
                        originalText: item.cluster.text,
                        translatedText: r.translatedText,
                        shape: item.appearance.shape,
                        bgR: item.appearance.bgR,
                        bgG: item.appearance.bgG,
                        bgB: item.appearance.bgB,
                        bg2R: item.appearance.bg2R,
                        bg2G: item.appearance.bg2G,
                        bg2B: item.appearance.bg2B,
                        bgConfidence: item.appearance.confidence,
                        fgDark: item.appearance.fgDark,
                        isVerticalSource: item.cluster.isVertical,
                        role: r.role,
                        customFontID: r.customFontID,
                        emphasis: r.emphasis,
                        alignment: r.alignment,
                        outline: r.outline,
                        originalFontProfile: item.appearance.originalFontProfile,
                        lineBgHexes: item.appearance.lineBgHexes
                    ))
                } else {
                    let bgLum = RelativeLuminance.value(r: item.appearance.bgR, g: item.appearance.bgG, b: item.appearance.bgB)
                    let fixedOrig = MangaBubbleStyleClassifier.applyCharacterFixRules(item.cluster.text, context: storyContext)
                    let fallback = MangaBubbleStyleClassifier.classify(
                        originalText: item.cluster.text,
                        translatedText: fixedOrig,
                        shape: item.appearance.shape,
                        bgLuminance: bgLum,
                        bgConfidence: item.appearance.confidence,
                        relativeScale: item.cluster.relativeScale
                    )
                    if fallback.skipOverlay { continue }
                    finalBubbles.append(TranslatedBubble(
                        id: "\(pending.cacheKey)-\(bIdx)",
                        rect: item.appearance.maskRect,
                        ocrRect: item.appearance.ocrRect,
                        textRect: item.appearance.textRect,
                        lineRects: item.cluster.lineRects,
                        originalText: item.cluster.text,
                        translatedText: fixedOrig,
                        shape: item.appearance.shape,
                        bgR: item.appearance.bgR,
                        bgG: item.appearance.bgG,
                        bgB: item.appearance.bgB,
                        bg2R: item.appearance.bg2R,
                        bg2G: item.appearance.bg2G,
                        bg2B: item.appearance.bg2B,
                        bgConfidence: item.appearance.confidence,
                        fgDark: item.appearance.fgDark,
                        isVerticalSource: item.cluster.isVertical,
                        role: fallback.role,
                        emphasis: fallback.emphasis,
                        alignment: fallback.alignment,
                        outline: fallback.outline,
                        originalFontProfile: item.appearance.originalFontProfile,
                        lineBgHexes: item.appearance.lineBgHexes
                    ))
                }
            }

            storeMemory(finalBubbles, for: pending.cacheKey)
            pendingDiskSaves.append((cacheRoot.appendingPathComponent("\(pending.cacheKey).json"), finalBubbles))
            completedPages += 1
            onProgress(MangaTurboBatchProgress(
                completedPages: completedPages,
                totalPages: totalPages,
                cacheHits: cacheHits,
                elapsedSeconds: Date().timeIntervalSince(startTime),
                isDone: false
            ))
        }

        let savesCopy = pendingDiskSaves
        let rootCopy = cacheRoot
        Task.detached(priority: .utility) {
            let enc = JSONEncoder()
            for (file, list) in savesCopy {
                if let encoded = try? enc.encode(list) {
                    try? encoded.write(to: file, options: .atomic)
                }
            }
            Self.trimDiskCacheOffActor(at: rootCopy, maxBytes: 40 * 1024 * 1024)
        }
        await MangaPhraseMemoryCache.shared.flushToDisk()
        let doneProg = MangaTurboBatchProgress(
            completedPages: completedPages,
            totalPages: totalPages,
            cacheHits: cacheHits,
            elapsedSeconds: Date().timeIntervalSince(startTime),
            isDone: true
        )
        onProgress(doneProg)
        return doneProg
    }

    private func trimDiskCacheIfNeeded(maxBytes: Int) {
        Self.trimDiskCacheOffActor(at: cacheRoot, maxBytes: maxBytes)
    }

    private nonisolated static func trimDiskCacheOffActor(at cacheRoot: URL, maxBytes: Int) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: cacheRoot,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        var entries: [(url: URL, size: Int, modified: Date)] = []
        var total = 0
        for url in urls {
            let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = vals?.fileSize ?? 0
            let mod = vals?.contentModificationDate ?? .distantPast
            total += sz
            entries.append((url, sz, mod))
        }
        guard total > maxBytes else { return }
        entries.sort { $0.modified < $1.modified }
        let target = Int(Double(maxBytes) * 0.75)
        for item in entries {
            guard total > target else { break }
            try? fm.removeItem(at: item.url)
            total -= item.size
        }
    }

    private func storeMemory(_ bubbles: [TranslatedBubble], for key: String) {
        memoryCache[key] = bubbles
        lruOrder.removeAll { $0 == key }
        lruOrder.append(key)
        while lruOrder.count > 48 {
            let oldest = lruOrder.removeFirst()
            memoryCache.removeValue(forKey: oldest)
        }
    }

    private static func cacheKey(
        pageKey: String,
        targetLang: String,
        backend: MangaTranslateBackend,
        ocrSpeed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage,
        autoCrop: Bool,
        modelID: String,
        contextDigest: String = "none"
    ) -> String {
        StableHash.sha256Hex(of: "mb7|\(pageKey)|\(targetLang)|\(backend.rawValue)|\(ocrSpeed.rawValue)|\(sourceLanguage.rawValue)|\(autoCrop ? 1 : 0)|\(modelID)|\(contextDigest)")
    }

    /// Detects the dominant manga script (Japanese/Korean/Chinese/English/Russian) from OCR blocks to lock single-script Vision OCR on subsequent pages.
    nonisolated static func detectDominantScript(from blocks: [MangaBubbleOCRBlock]) -> MangaSourceLanguage? {
        var jpKana = 0
        var koHangul = 0
        var han = 0
        var cyrillic = 0
        var latin = 0
        for b in blocks {
            for s in b.text.unicodeScalars {
                let v = s.value
                if (0x3040...0x30FF).contains(v) { jpKana += 1 }
                else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) { koHangul += 1 }
                else if (0x4E00...0x9FFF).contains(v) { han += 1 }
                else if (0x0400...0x04FF).contains(v) { cyrillic += 1 }
                else if (0x0041...0x007A).contains(v) { latin += 1 }
            }
        }
        if jpKana >= 4 { return .ja }
        if koHangul >= 4 { return .ko }
        if han >= 6 && jpKana == 0 && koHangul == 0 { return .zh }
        if cyrillic >= 6 && jpKana == 0 && koHangul == 0 && han == 0 { return .ru }
        if latin >= 16 && jpKana == 0 && koHangul == 0 && han == 0 && cyrillic == 0 { return .en }
        return nil
    }

    /// Normalizes EXIF-rotated `UIImage` into an upright `CGImage` so Vision rects match SwiftUI display 1:1.
    private nonisolated static func uprightCGImage(from image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let cg = image.cgImage {
            return cg
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let size = CGSize(width: max(1, image.size.width * image.scale), height: max(1, image.size.height * image.scale))
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return rendered.cgImage ?? image.cgImage
    }

    /// Adaptive downscale before Vision OCR (preserves normalized 0...1 coordinates while running 3–4× faster on Neural Engine!).
    private nonisolated static func downsampleForOCR(_ cgImage: CGImage, maxWidth: Int) -> CGImage {
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > maxWidth, maxWidth >= 600 else { return cgImage }
        let scale = Double(maxWidth) / Double(srcW)
        let dstW = max(32, Int((Double(srcW) * scale).rounded()))
        let dstH = max(32, Int((Double(srcH) * scale).rounded()))
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return cgImage }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        return ctx.makeImage() ?? cgImage
    }

    /// Runs Vision OCR with adaptive downscaling + parallel tiling ONLY on true tall Webtoon strips (`imgH > imgW * 2.25`).
    /// Returns both OCR blocks and the downscaled `CGImage` so color analysis never re-decodes the raw 4K source bitmap!
    private nonisolated static func runTiledVisionOCRWithImage(
        cgImage: CGImage,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage,
        turboMaxWidth: Int? = nil
    ) throws -> (blocks: [MangaBubbleOCRBlock], ocrImage: CGImage) {
        let rawW = cgImage.width
        let rawH = cgImage.height
        guard rawW > 16, rawH > 16 else { return ([], cgImage) }

        let isTallWebtoon = Double(rawH) > Double(rawW) * 2.25
        let targetW = turboMaxWidth ?? (isTallWebtoon ? 960 : 1080)
        let ocrImage = downsampleForOCR(cgImage, maxWidth: targetW)
        let imgW = ocrImage.width
        let imgH = ocrImage.height

        // Standard single-page manga: single full-frame pass (3-4× faster than raw 3000px scans)
        if !isTallWebtoon {
            let blocks = try runSingleVisionPass(cgImage: ocrImage, speed: speed, sourceLanguage: sourceLanguage)
            return (blocks, ocrImage)
        }

        // Tall Webtoon strip: build horizontal tile descriptors (~1.55x width tall, 18% overlap) with bounded concurrency
        let tileH = max(imgW, min(1800, Int(Double(imgW) * 1.55)))
        let overlap = max(100, Int(Double(tileH) * 0.16))
        let step = max(220, tileH - overlap)

        var slices: [(y: Int, h: Int)] = []
        var y = 0
        while y < imgH {
            let h = min(tileH, imgH - y)
            if h < 48 { break }
            slices.append((y, h))
            if y + h >= imgH { break }
            y += step
        }

        let tileSlices = slices
        final class TileCollector: @unchecked Sendable {
            let lock = NSLock()
            var blocks: [(block: MangaBubbleOCRBlock, edgeMargin: CGFloat)] = []
            var firstError: Error?
        }
        let collector = TileCollector()
        let tileGate = DispatchSemaphore(value: 3)

        DispatchQueue.concurrentPerform(iterations: tileSlices.count) { idx in
            tileGate.wait()
            defer { tileGate.signal() }
            let slice = tileSlices[idx]
            let cropRect = CGRect(x: 0, y: slice.y, width: imgW, height: slice.h)
            guard let tile = ocrImage.cropping(to: cropRect) else { return }
            do {
                let tileBlocks = try runSingleVisionPass(cgImage: tile, speed: speed, sourceLanguage: sourceLanguage)
                var mapped: [(block: MangaBubbleOCRBlock, edgeMargin: CGFloat)] = []
                mapped.reserveCapacity(tileBlocks.count)
                for tb in tileBlocks {
                    let edgeMargin = min(tb.rect.minY, 1.0 - tb.rect.maxY)
                    let fullRect = CGRect(
                        x: tb.rect.minX,
                        y: (CGFloat(slice.y) + tb.rect.minY * CGFloat(slice.h)) / CGFloat(imgH),
                        width: tb.rect.width,
                        height: (tb.rect.height * CGFloat(slice.h)) / CGFloat(imgH)
                    )
                    mapped.append((MangaBubbleOCRBlock(rect: fullRect, text: tb.text, confidence: tb.confidence), edgeMargin))
                }
                collector.lock.lock()
                collector.blocks.append(contentsOf: mapped)
                collector.lock.unlock()
            } catch {
                collector.lock.lock()
                if collector.firstError == nil { collector.firstError = error }
                collector.lock.unlock()
            }
        }

        if let err = collector.firstError, collector.blocks.isEmpty {
            throw err
        }

        // Deduplicate seam overlaps via IoU NMS (prefer block farthest from tile seam, then higher confidence)
        let sorted = collector.blocks.sorted { lhs, rhs in
            if abs(lhs.edgeMargin - rhs.edgeMargin) > 0.04 {
                return lhs.edgeMargin > rhs.edgeMargin
            }
            return lhs.block.confidence > rhs.block.confidence
        }
        var kept: [MangaBubbleOCRBlock] = []
        kept.reserveCapacity(sorted.count)
        for cand in sorted {
            let dup = kept.contains { existing in
                let inter = existing.rect.intersection(cand.block.rect)
                guard !inter.isNull else { return false }
                let interArea = inter.width * inter.height
                let minArea = min(existing.rect.width * existing.rect.height, cand.block.rect.width * cand.block.rect.height)
                return minArea > 0 && (interArea / minArea) > 0.45
            }
            if !dup {
                kept.append(cand.block)
            }
        }
        return (kept, ocrImage)
    }

    private nonisolated static func runTiledVisionOCR(
        cgImage: CGImage,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage,
        turboMaxWidth: Int? = nil
    ) throws -> [MangaBubbleOCRBlock] {
        try runTiledVisionOCRWithImage(cgImage: cgImage, speed: speed, sourceLanguage: sourceLanguage, turboMaxWidth: turboMaxWidth).blocks
    }

    private nonisolated static func runSingleVisionPass(
        cgImage: CGImage,
        speed: MangaOCRSpeed,
        sourceLanguage: MangaSourceLanguage
    ) throws -> [MangaBubbleOCRBlock] {
        let request = VNRecognizeTextRequest()
        // CRITICAL: Apple Vision `.fast` does NOT support Japanese/Korean/Chinese! Auto-upgrade to `.accurate` for Auto/CJK/Russian.
        let useAccurate = (speed == .accurate) || sourceLanguage.isCJK
        request.recognitionLevel = useAccurate ? .accurate : .fast
        request.revision = VNRecognizeTextRequestRevision3
        // Disabling dictionary language correction runs 30-50% faster AND preserves katakana SFX / proper character names cleanly!
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = useAccurate && (sourceLanguage == .auto)
        if useAccurate {
            request.recognitionLanguages = sourceLanguage.visionLanguages
        }
        request.minimumTextHeight = 0.010

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        try handler.perform([request])

        guard let observations = request.results, !observations.isEmpty else { return [] }
        var blocks: [MangaBubbleOCRBlock] = []
        blocks.reserveCapacity(observations.count)
        for obs in observations {
            guard let top = obs.topCandidates(1).first else { continue }
            let text = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            let minConfidence: Float = text.count >= 3 ? 0.20 : 0.28
            guard !text.isEmpty, top.confidence >= minConfidence else { continue }
            let b = obs.boundingBox
            let topLeftRect = CGRect(
                x: max(0, min(1, b.origin.x)),
                y: max(0, min(1, 1.0 - b.origin.y - b.size.height)),
                width: max(0, min(1, b.size.width)),
                height: max(0, min(1, b.size.height))
            )
            blocks.append(MangaBubbleOCRBlock(rect: topLeftRect, text: text, confidence: top.confidence))
        }
        return blocks
    }
}

/// Renders adaptive color-matched / gradient / glyph-only speech-bubble masks in Pass 1 + CoreText-fitted comic typography in Pass 2.
struct MangaBubbleOverlayView: View {
    let bubbles: [TranslatedBubble]
    var peekOriginal: Bool = false
    var smartInvert: Bool = false
    var settings: MangaTranslationSettings = MangaTranslationSettings()
    var customFonts: [CustomFontRecord] = []

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let visibleBubbles = bubbles.filter { $0.role != .sfx || settings.showSFX }
            ZStack(alignment: .topLeading) {
                // PASS 1: 100% Opaque Original-Text Erasure Masks (strictly over original OCR footprints before any translated text)
                ForEach(visibleBubbles) { bubble in
                    erasureMaskView(bubble, pageWidth: w, pageHeight: h)
                }

                // PASS 2: Comic Lettering Typography Layer (rendered cleanly ABOVE every erasure mask)
                ForEach(visibleBubbles) { bubble in
                    translatedTextView(bubble, pageWidth: w, pageHeight: h)
                }
            }
            .opacity(peekOriginal ? 0.0 : 1.0)
        }
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func erasureMaskView(_ bubble: TranslatedBubble, pageWidth w: CGFloat, pageHeight h: CGFloat) -> some View {
        let colors = resolvedColors(for: bubble)
        let pad = CGFloat(min(max(settings.maskBorderPaddingPx, 1.0), 4.0))

        if bubble.shape == .floating && !bubble.lineRects.isEmpty {
            // Out-of-bubble floating text over artwork: crisp 100% opaque per-line redraw matched to local art color
            ForEach(Array(bubble.lineRects.enumerated()), id: \.offset) { lIdx, lr in
                let lrw = max(10, lr.width * w + pad * 2)
                let lrh = max(10, lr.height * h + pad * 2)
                let lcx = min(max(lrw * 0.5, lr.midX * w), max(lrw * 0.5, w - lrw * 0.5))
                let lcy = min(max(lrh * 0.5, lr.midY * h), max(lrh * 0.5, h - lrh * 0.5))
                let lineFill = resolvedLineFill(for: bubble, lineIndex: lIdx, fallback: colors.fillTop)
                RoundedRectangle(cornerRadius: 2.0, style: .continuous)
                    .fill(lineFill)
                    .frame(width: lrw, height: lrh)
                    .position(x: lcx, y: lcy)
            }
        } else {
            let fillStyle: AnyShapeStyle = {
                if let bot = colors.fillBottom {
                    return AnyShapeStyle(LinearGradient(colors: [colors.fillTop, bot], startPoint: .top, endPoint: .bottom))
                }
                return AnyShapeStyle(colors.fillTop)
            }()
            let ocr = bubble.ocrRect
            let coverPad = max(2.0, pad)
            let ocrW = max(16, ocr.width * w + coverPad * 2)
            let ocrH = max(14, ocr.height * h + coverPad * 2)
            let ocrCX = min(max(ocrW * 0.5, ocr.midX * w), max(ocrW * 0.5, w - ocrW * 0.5))
            let ocrCY = min(max(ocrH * 0.5, ocr.midY * h), max(ocrH * 0.5, h - ocrH * 0.5))
            let corner: CGFloat = (bubble.shape == .rectBox) ? 2.5 : min(min(ocrW, ocrH) * 0.20, 12.0)

            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(fillStyle)
                .frame(width: ocrW, height: ocrH)
                .position(x: ocrCX, y: ocrCY)

            if !bubble.lineRects.isEmpty {
                ForEach(Array(bubble.lineRects.enumerated()), id: \.offset) { _, lr in
                    let lrw = max(8, lr.width * w + coverPad * 2)
                    let lrh = max(8, lr.height * h + coverPad * 2)
                    let lcx = min(max(lrw * 0.5, lr.midX * w), max(lrw * 0.5, w - lrw * 0.5))
                    let lcy = min(max(lrh * 0.5, lr.midY * h), max(lrh * 0.5, h - lrh * 0.5))
                    RoundedRectangle(cornerRadius: 2.0, style: .continuous)
                        .fill(fillStyle)
                        .frame(width: lrw, height: lrh)
                        .position(x: lcx, y: lcy)
                }
            }
        }
    }

    @ViewBuilder
    private func translatedTextView(_ bubble: TranslatedBubble, pageWidth w: CGFloat, pageHeight h: CGFloat) -> some View {
        let resolvedFont = resolveFontRecord(for: bubble)
        let psName = resolvedFont?.postScriptName
        let isAllCaps = resolvedFont?.isAllCapsOnly ?? false
        let supportsUpperVN = (resolvedFont?.uppercaseCoverage ?? 1.0) >= 0.85

        let textW = max(24, bubble.textRect.width * w)
        let textH = max(18, bubble.textRect.height * h)
        let textCenterX = min(max(textW * 0.5, bubble.textRect.midX * w), max(textW * 0.5, w - textW * 0.5))
        let textCenterY = min(max(textH * 0.5, bubble.textRect.midY * h), max(textH * 0.5, h - textH * 0.5))

        let colors = resolvedColors(for: bubble)
        let fit = MangaBubbleTypesetter.fit(
            bubbleID: bubble.id,
            text: bubble.translatedText,
            boxSize: CGSize(width: textW, height: textH),
            shape: bubble.shape,
            postScriptName: psName,
            role: bubble.role,
            emphasis: bubble.emphasis,
            fontScale: settings.fontSizeScale,
            isAllCapsFont: isAllCaps,
            supportsUppercaseVN: supportsUpperVN
        )
        let font = CustomFontManager.fixedComicFont(
            postScriptName: psName,
            size: fit.fontSize,
            emphasis: bubble.emphasis,
            role: bubble.role
        )
        let textAlign: TextAlignment = (bubble.alignment == .leading) ? .leading : .center
        let frameAlign: Alignment = (bubble.alignment == .leading) ? .leading : .center
        let effectiveOutline: MangaOutlineStyle = (bubble.shape == .floating && bubble.outline == .none)
            ? .comicStroke
            : bubble.outline

        comicTextLayer(
            text: fit.displayText,
            font: font,
            ink: colors.ink,
            outlineColor: colors.outline,
            outlineStyle: effectiveOutline,
            alignment: textAlign
        )
        .minimumScaleFactor(0.75)
        .padding(.horizontal, bubble.shape == .oval ? max(1, textW * 0.03) : max(1, textW * 0.02))
        .padding(.vertical, max(1, textH * 0.02))
        .frame(width: textW, height: textH, alignment: frameAlign)
        .clipped()
        .position(x: textCenterX, y: textCenterY)
    }

    @ViewBuilder
    private func comicTextLayer(
        text: String,
        font: Font,
        ink: Color,
        outlineColor: Color,
        outlineStyle: MangaOutlineStyle,
        alignment: TextAlignment
    ) -> some View {
        switch outlineStyle {
        case .none:
            Text(text)
                .font(font)
                .foregroundStyle(ink)
                .multilineTextAlignment(alignment)
                .lineSpacing(1.2)
        case .subtleHalo:
            ZStack {
                Text(text).font(font).foregroundStyle(outlineColor).multilineTextAlignment(alignment).lineSpacing(1.2).offset(x: 0.9, y: 0)
                Text(text).font(font).foregroundStyle(outlineColor).multilineTextAlignment(alignment).lineSpacing(1.2).offset(x: -0.9, y: 0)
                Text(text).font(font).foregroundStyle(outlineColor).multilineTextAlignment(alignment).lineSpacing(1.2).offset(x: 0, y: 0.9)
                Text(text).font(font).foregroundStyle(outlineColor).multilineTextAlignment(alignment).lineSpacing(1.2).offset(x: 0, y: -0.9)
                Text(text).font(font).foregroundStyle(ink).multilineTextAlignment(alignment).lineSpacing(1.2)
            }
        case .comicStroke:
            ZStack {
                ForEach(0..<4, id: \.self) { dir in
                    let dx: CGFloat = (dir == 0 ? 1.4 : dir == 1 ? -1.4 : 0)
                    let dy: CGFloat = (dir == 2 ? 1.4 : dir == 3 ? -1.4 : 0)
                    Text(text)
                        .font(font)
                        .foregroundStyle(outlineColor)
                        .multilineTextAlignment(alignment)
                        .lineSpacing(1.2)
                        .offset(x: dx, y: dy)
                }
                Text(text)
                    .font(font)
                    .foregroundStyle(ink)
                    .multilineTextAlignment(alignment)
                    .lineSpacing(1.2)
            }
        case .horrorGlow:
            ZStack {
                Text(text).font(font).foregroundStyle(Color(red: 0.58, green: 0.06, blue: 0.08)).multilineTextAlignment(alignment).lineSpacing(1.2).offset(x: 1.1, y: 1.1)
                Text(text).font(font).foregroundStyle(Color(red: 0.58, green: 0.06, blue: 0.08)).multilineTextAlignment(alignment).lineSpacing(1.2).offset(x: -1.1, y: -1.1)
                Text(text).font(font).foregroundStyle(ink).multilineTextAlignment(alignment).lineSpacing(1.2)
            }
        }
    }

    private func resolvedLineFill(for bubble: TranslatedBubble, lineIndex: Int, fallback: Color) -> Color {
        guard let hexes = bubble.lineBgHexes, lineIndex < hexes.count,
              var rgb = Self.parseHexRGB(hexes[lineIndex]) else {
            return fallback
        }
        if smartInvert {
            rgb = (
                max(0.06, min(0.95, 1.0 - rgb.r)),
                max(0.06, min(0.95, 1.0 - rgb.g)),
                max(0.07, min(0.96, 1.0 - rgb.b))
            )
        }
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    private func resolveFontRecord(for bubble: TranslatedBubble) -> CustomFontRecord? {
        if !settings.autoSelectRoleFonts {
            if let overridePS = settings.singleOverrideFontPSName, !overridePS.isEmpty {
                return lookupFontRecord(psName: overridePS)
            }
            return CustomFontManager.defaultBundledComicFont(for: .dialogue)
        }
        if let aiFontID = bubble.customFontID, !aiFontID.isEmpty, let matched = lookupFontRecord(psName: aiFontID) {
            return matched
        }
        if let rolePS = settings.assignedFontPSName(for: bubble.role), let matched = lookupFontRecord(psName: rolePS) {
            return matched
        }
        if let origProfile = bubble.originalFontProfile,
           let visuallyMatched = CustomFontManager.matchBestFont(for: origProfile, role: bubble.role, customFonts: customFonts) {
            return visuallyMatched
        }
        return CustomFontManager.defaultBundledComicFont(for: bubble.role)
    }

    private func lookupFontRecord(psName: String) -> CustomFontRecord? {
        if let custom = customFonts.first(where: { $0.postScriptName == psName || $0.displayName.caseInsensitiveCompare(psName) == .orderedSame }) {
            return custom
        }
        return CustomFontManager.bundledRecord(postScriptName: psName)
    }

    private static func parseHexRGB(_ hex: String?) -> (r: Double, g: Double, b: Double)? {
        guard let raw = hex?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let cleaned = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return nil }
        return (
            Double((val >> 16) & 0xFF) / 255.0,
            Double((val >> 8) & 0xFF) / 255.0,
            Double(val & 0xFF) / 255.0
        )
    }

    private static func contrastRatio(_ l1: Double, _ l2: Double) -> Double {
        (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    private static func huePreservingReadableInk(
        inkRGB: (r: Double, g: Double, b: Double),
        bgRGB: (r: Double, g: Double, b: Double),
        preferDark: Bool,
        invertAchromatic: Bool
    ) -> Color {
        let maxC = max(inkRGB.r, max(inkRGB.g, inkRGB.b))
        let minC = min(inkRGB.r, min(inkRGB.g, inkRGB.b))
        let sat = maxC > 0.01 ? (maxC - minC) / maxC : 0
        let bgLum = RelativeLuminance.value(r: bgRGB.r, g: bgRGB.g, b: bgRGB.b)

        // Near-achromatic original ink (black/dark gray/white): snap to crisp high-contrast ink
        if sat < 0.14 {
            let effectiveDark = invertAchromatic ? !preferDark : preferDark
            return effectiveDark
                ? Color(red: 0.06, green: 0.07, blue: 0.09)
                : Color(red: 0.97, green: 0.98, blue: 0.99)
        }

        // Chromatic original ink (red, blue, gold, purple, green, brown…): preserve exact hue while guaranteeing WCAG >= 4.5:1!
        var r = inkRGB.r, g = inkRGB.g, b = inkRGB.b
        let curLum = RelativeLuminance.value(r: r, g: g, b: b)
        if contrastRatio(curLum, bgLum) >= 4.5 {
            return Color(red: r, green: g, blue: b)
        }
        let targetDarker = bgLum > 0.42
        for step in 1...10 {
            let t = Double(step) * 0.09
            let tr = targetDarker ? max(0, r * (1.0 - t)) : min(1, r + (1.0 - r) * t)
            let tg = targetDarker ? max(0, g * (1.0 - t)) : min(1, g + (1.0 - g) * t)
            let tb = targetDarker ? max(0, b * (1.0 - t)) : min(1, b + (1.0 - b) * t)
            if contrastRatio(RelativeLuminance.value(r: tr, g: tg, b: tb), bgLum) >= 4.5 {
                r = tr; g = tg; b = tb
                return Color(red: r, green: g, blue: b)
            }
        }
        return targetDarker
            ? Color(red: r * 0.25, green: g * 0.25, blue: b * 0.25)
            : Color(red: min(1, r * 0.4 + 0.6), green: min(1, g * 0.4 + 0.6), blue: min(1, b * 0.4 + 0.6))
    }

    private func resolvedColors(for bubble: TranslatedBubble) -> (fillTop: Color, fillBottom: Color?, ink: Color, outline: Color) {
        var r1 = bubble.bgR, g1 = bubble.bgG, b1 = bubble.bgB
        var r2 = bubble.bg2R, g2 = bubble.bg2G, b2 = bubble.bg2B
        var darkInk = bubble.fgDark

        if settings.maskStyle == .cleanWhite && bubble.shape != .floating {
            r1 = 0.995; g1 = 0.995; b1 = 0.995
            r2 = nil; g2 = nil; b2 = nil
            darkInk = true
        } else if bubble.shape != .floating {
            let maxC = max(r1, max(g1, b1))
            let minC = min(r1, min(g1, b1))
            let sat = maxC > 0.01 ? (maxC - minC) / maxC : 0
            let lum = RelativeLuminance.value(r: r1, g: g1, b: b1)
            if bubble.fgDark && lum > 0.91 && sat < 0.07 {
                r1 = 0.995; g1 = 0.995; b1 = 0.995
                r2 = nil; g2 = nil; b2 = nil
            }
        }

        // Harmonious SmartInvert night mode: invert achromatic light/dark bubble paper to match OLED shader!
        if smartInvert {
            r1 = max(0.06, min(0.95, 1.0 - r1))
            g1 = max(0.06, min(0.95, 1.0 - g1))
            b1 = max(0.07, min(0.96, 1.0 - b1))
            if let rr2 = r2, let gg2 = g2, let bb2 = b2 {
                r2 = max(0.06, min(0.95, 1.0 - rr2))
                g2 = max(0.06, min(0.95, 1.0 - gg2))
                b2 = max(0.07, min(0.96, 1.0 - bb2))
            }
            darkInk.toggle()
        }

        let fillTop = Color(red: r1, green: g1, blue: b1)
        let fillBot: Color? = (r2 != nil && g2 != nil && b2 != nil)
            ? Color(red: r2!, green: g2!, blue: b2!)
            : nil

        let ink: Color
        if let sampledInk = Self.parseHexRGB(bubble.originalFontProfile?.inkColorHex) {
            ink = Self.huePreservingReadableInk(
                inkRGB: sampledInk,
                bgRGB: (r1, g1, b1),
                preferDark: bubble.fgDark,
                invertAchromatic: smartInvert
            )
        } else {
            ink = darkInk
                ? Color(red: 0.06, green: 0.07, blue: 0.09)
                : Color(red: 0.97, green: 0.98, blue: 0.99)
        }

        let outline = darkInk
            ? Color(red: 0.98, green: 0.985, blue: 1.0)
            : Color(red: 0.04, green: 0.05, blue: 0.07)
        return (fillTop, fillBot, ink, outline)
    }
}
