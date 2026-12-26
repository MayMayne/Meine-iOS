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
        case .aiGateway: return "AI Gateway"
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
    var isEnclosedBalloon: Bool?
    var contourWidths: [Double]?
    var opticalCenterX: Double?
    var opticalCenterY: Double?
    var fgR: Double?
    var fgG: Double?
    var fgB: Double?
    var patchRect: CGRect?
    var originalRelativeScale: Double?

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
        lineBgHexes: [String]? = nil,
        isEnclosedBalloon: Bool? = nil,
        contourWidths: [Double]? = nil,
        opticalCenterX: Double? = nil,
        opticalCenterY: Double? = nil,
        fgR: Double? = nil,
        fgG: Double? = nil,
        fgB: Double? = nil,
        patchRect: CGRect? = nil,
        originalRelativeScale: Double? = nil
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
        self.isEnclosedBalloon = isEnclosedBalloon
        self.contourWidths = contourWidths
        self.opticalCenterX = opticalCenterX
        self.opticalCenterY = opticalCenterY
        self.fgR = fgR
        self.fgG = fgG
        self.fgB = fgB
        self.patchRect = patchRect
        self.originalRelativeScale = originalRelativeScale
    }

    enum CodingKeys: String, CodingKey {
        case id, rect, ocrRect, textRect, lineRects, originalText, translatedText, shape
        case bgR, bgG, bgB, bg2R, bg2G, bg2B, bgConfidence, fgDark, isVerticalSource
        case role, customFontID, emphasis, alignment, outline, originalFontProfile, lineBgHexes
        case isEnclosedBalloon, contourWidths, opticalCenterX, opticalCenterY, fgR, fgG, fgB, patchRect, originalRelativeScale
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
        isEnclosedBalloon = try c.decodeIfPresent(Bool.self, forKey: .isEnclosedBalloon)
        contourWidths = try c.decodeIfPresent([Double].self, forKey: .contourWidths)
        opticalCenterX = try c.decodeIfPresent(Double.self, forKey: .opticalCenterX)
        opticalCenterY = try c.decodeIfPresent(Double.self, forKey: .opticalCenterY)
        fgR = try c.decodeIfPresent(Double.self, forKey: .fgR)
        fgG = try c.decodeIfPresent(Double.self, forKey: .fgG)
        fgB = try c.decodeIfPresent(Double.self, forKey: .fgB)
        patchRect = try c.decodeIfPresent(CGRect.self, forKey: .patchRect)
        originalRelativeScale = try c.decodeIfPresent(Double.self, forKey: .originalRelativeScale)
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

/// Fast downsampled sRGB page buffer (~512-768px wide) shared across barrier-aware clustering and balloon segmentation.
struct MangaPageAnalysisBuffer: Sendable {
    let width: Int
    let height: Int
    let rgba: [UInt8]

    init(width: Int, height: Int, rgba: [UInt8]) {
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    init?(cgImage: CGImage, maxWidth: Int = 512) {
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > 16, srcH > 16 else { return nil }
        let scale = min(Double(maxWidth) / Double(srcW), 1.0)
        let w = max(32, Int((Double(srcW) * scale).rounded()))
        let h = max(32, min(4096, Int((Double(srcH) * scale).rounded())))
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
    func rgb8At(x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        let cx = min(max(x, 0), width - 1)
        let cy = min(max(y, 0), height - 1)
        let off = (cy * width + cx) * 4
        return (rgba[off], rgba[off + 1], rgba[off + 2])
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

    @inline(__always)
    func edgeGradientAt(x: Int, y: Int) -> Double {
        let lx0 = lumaAt(x: x - 1, y: y)
        let lx1 = lumaAt(x: x + 1, y: y)
        let ly0 = lumaAt(x: x, y: y - 1)
        let ly1 = lumaAt(x: x, y: y + 1)
        return abs(lx1 - lx0) + abs(ly1 - ly0)
    }

    /// Returns `true` if a crisp collinear separating border (1–3px dark ink box/bubble wall on light background, or bright gutter on dark background)
    /// separates two pixel-space rects, using 5 wide-spaced parallel rays across the overlap span so real borders pass 100% while protruding descenders/accents never false-trigger.
    func hasDarkBarrier(between a: CGRect, and b: CGRect, pageSize: CGSize) -> Bool {
        guard pageSize.width > 0, pageSize.height > 0 else { return false }
        let sx = Double(width) / Double(pageSize.width)
        let sy = Double(height) / Double(pageSize.height)

        let ax0 = Double(a.minX) * sx, ax1 = Double(a.maxX) * sx
        let ay0 = Double(a.minY) * sy, ay1 = Double(a.maxY) * sy
        let bx0 = Double(b.minX) * sx, bx1 = Double(b.maxX) * sx
        let by0 = Double(b.minY) * sy, by1 = Double(b.maxY) * sy

        let xOv0 = max(ax0, bx0), xOv1 = min(ax1, bx1)
        let yOv0 = max(ay0, by0), yOv1 = min(ay1, by1)
        let vGap = max(0.0, max(ay0 - by1, by0 - ay1))
        let hGap = max(0.0, max(ax0 - bx1, bx0 - ax1))

        // Build 5 parallel rays spanning the shared axis between the two boxes
        var rays: [(x0: Double, y0: Double, x1: Double, y1: Double)] = []
        if vGap >= hGap && vGap >= 1.5 {
            let span0 = (xOv1 > xOv0 + 2.0) ? xOv0 + (xOv1 - xOv0) * 0.12 : Double(min(a.midX, b.midX)) * sx
            let span1 = (xOv1 > xOv0 + 2.0) ? xOv1 - (xOv1 - xOv0) * 0.12 : Double(max(a.midX, b.midX)) * sx
            let topY = min(ay1, by1)
            let botY = max(ay0, by0)
            for k in 0..<5 {
                let frac = Double(k) / 4.0
                let x = span0 + (span1 - span0) * frac
                rays.append((x, topY, x, botY))
            }
        } else if hGap >= 1.5 {
            let span0 = (yOv1 > yOv0 + 2.0) ? yOv0 + (yOv1 - yOv0) * 0.12 : Double(min(a.midY, b.midY)) * sy
            let span1 = (yOv1 > yOv0 + 2.0) ? yOv1 - (yOv1 - yOv0) * 0.12 : Double(max(a.midY, b.midY)) * sy
            let leftX = min(ax1, bx1)
            let rightX = max(ax0, bx0)
            for k in 0..<5 {
                let frac = Double(k) / 4.0
                let y = span0 + (span1 - span0) * frac
                rays.append((leftX, y, rightX, y))
            }
        } else {
            return false
        }

        let gapLen = max(vGap, hGap)
        guard gapLen >= 1.5 else { return false }

        // Estimate local background polarity near endpoints of the middle ray
        let midRay = rays[2]
        let mdx = midRay.x1 - midRay.x0
        let mdy = midRay.y1 - midRay.y0
        var endSamples: [Double] = []
        endSamples.reserveCapacity(10)
        for ray in rays {
            endSamples.append(lumaAt(x: Int(ray.x0.rounded()), y: Int(ray.y0.rounded())))
            endSamples.append(lumaAt(x: Int(ray.x1.rounded()), y: Int(ray.y1.rounded())))
        }
        endSamples.sort()
        let bgLuma = endSamples[endSamples.count / 2]
        let isDarkBg = bgLuma < 0.42

        let steps = min(56, max(6, Int(ceil(hypot(mdx, mdy) * 1.5))))
        let marginFrac = gapLen >= 6.0 ? 0.08 : 0.04
        let startStep = max(1, Int((Double(steps) * marginFrac).rounded()))
        let endStep = min(steps - 1, max(startStep, Int((Double(steps) * (1.0 - marginFrac)).rounded())))

        var hitTs: [Double] = []
        hitTs.reserveCapacity(5)
        for ray in rays {
            let rdx = ray.x1 - ray.x0
            let rdy = ray.y1 - ray.y0
            var minL = 1.0
            var maxL = 0.0
            var strongestT: Double? = nil
            var strongestScore = 0.0
            for s in startStep...endStep {
                let t = Double(s) / Double(max(1, steps))
                let x = Int((ray.x0 + rdx * t).rounded())
                let y = Int((ray.y0 + rdy * t).rounded())
                let l = lumaAt(x: x, y: y)
                minL = min(minL, l)
                maxL = max(maxL, l)
                let isBarrierPx = isDarkBg
                    ? (l > max(0.56, bgLuma + 0.30))
                    : (l < min(0.46, bgLuma - 0.30))
                if isBarrierPx {
                    let score = isDarkBg ? (l - bgLuma) : (bgLuma - l)
                    if score > strongestScore {
                        strongestScore = score
                        strongestT = t
                    }
                }
            }
            if let t = strongestT, (maxL - minL) > 0.32 {
                hitTs.append(t)
            }
        }

        // Straight black/white border walls hit >= 4 of 5 wide-spaced rays at collinear t!
        // Isolated descenders/accents hit at most 1–2 rays or scatter in t.
        guard hitTs.count >= 4 else { return false }
        let minT = hitTs.min() ?? 0
        let maxT = hitTs.max() ?? 1
        return (maxT - minT) <= 0.28
    }

    /// Detects a connected Figure-8 / double-bubble waist pinch between two OCR blocks that share one flood-fill component:
    /// two diagonally offset or pinched speech ovals connected by an open white throat (without a closed black line between centers)
    /// MUST stay separate so each lobe gets its own clean centered text instead of 1 crooked column cutting across borders!
    func hasFigureEightWaistPinch(between a: CGRect, and b: CGRect, pageSize: CGSize) -> Bool {
        guard pageSize.width > 0, pageSize.height > 0, width > 8, height > 8 else { return false }
        let sx = Double(width) / Double(pageSize.width)
        let sy = Double(height) / Double(pageSize.height)

        let aMidX = Double(a.midX) * sx, aMidY = Double(a.midY) * sy
        let bMidX = Double(b.midX) * sx, bMidY = Double(b.midY) * sy
        let dx = abs(aMidX - bMidX)
        let dy = abs(aMidY - bMidY)
        let minW = max(4.0, Double(min(a.width, b.width)) * sx)
        let minH = max(4.0, Double(min(a.height, b.height)) * sy)
        let maxW = max(minW, Double(max(a.width, b.width)) * sx)
        let maxH = max(minH, Double(max(a.height, b.height)) * sy)

        // Must have meaningful separation along primary axis AND diagonal offset along secondary axis
        let verticallyStaggered = dy > minH * 0.60 && dx > minW * 0.45
        let horizontallyStaggered = dx > minW * 0.65 && dy > minH * 0.55
        guard verticallyStaggered || horizontallyStaggered else { return false }

        // Estimate background luma around the corners of both boxes
        let cornerSamples: [Double] = [
            lumaAt(x: Int((Double(a.minX) * sx).rounded()), y: Int((Double(a.minY) * sy).rounded())),
            lumaAt(x: Int((Double(a.maxX) * sx).rounded()), y: Int((Double(a.maxY) * sy).rounded())),
            lumaAt(x: Int((Double(b.minX) * sx).rounded()), y: Int((Double(b.minY) * sy).rounded())),
            lumaAt(x: Int((Double(b.maxX) * sx).rounded()), y: Int((Double(b.maxY) * sy).rounded()))
        ].sorted()
        let bgLuma = (cornerSamples[1] + cornerSamples[2]) * 0.5
        let isLightBg = bgLuma > 0.48

        @inline(__always)
        func isExteriorInk(_ x: Int, _ y: Int) -> Bool {
            let l = lumaAt(x: x, y: y)
            if isLightBg {
                return l < min(0.45, bgLuma - 0.28)
            } else {
                return l > max(0.55, bgLuma + 0.28)
            }
        }

        // Check if the straight union center or the off-diagonal corners of the combined bounding box fall into dark exterior artwork/border!
        let unionMidX = Int(((aMidX + bMidX) * 0.5).rounded())
        let unionMidY = Int(((aMidY + bMidY) * 0.5).rounded())
        let offCorner1Dark = isExteriorInk(Int(aMidX.rounded()), Int(bMidY.rounded()))
        let offCorner2Dark = isExteriorInk(Int(bMidX.rounded()), Int(aMidY.rounded()))
        if offCorner1Dark && offCorner2Dark && (dx > maxW * 0.65 || dy > maxH * 0.65) {
            return true
        }
        if isExteriorInk(unionMidX, unionMidY) {
            // Confirm it's a wall (>= 2 contiguous dark pixels), not a 1px text dot
            let darkNeighbors = (isExteriorInk(unionMidX - 1, unionMidY) ? 1 : 0)
                + (isExteriorInk(unionMidX + 1, unionMidY) ? 1 : 0)
                + (isExteriorInk(unionMidX, unionMidY - 1) ? 1 : 0)
                + (isExteriorInk(unionMidX, unionMidY + 1) ? 1 : 0)
            if darkNeighbors >= 2 {
                return true
            }
        }

        // Measure interior horizontal chord span at lobe A, lobe B, and 5 intermediate rows across the throat
        func horizontalSpan(atY y: Int, seedX: Int, maxWalk: Int) -> Int {
            let cy = max(0, min(height - 1, y))
            let sx0 = max(0, min(width - 1, seedX))
            // Walk outward allowing tiny 2px interior glyph strokes, stopping at >= 3px dark ink wall or strong gradient wall
            var left = sx0
            var darkRun = 0
            while left > max(0, sx0 - maxWalk) {
                left -= 1
                if isExteriorInk(left, cy) {
                    darkRun += 1
                    if darkRun >= 2 { left += darkRun; break }
                } else {
                    darkRun = 0
                }
            }
            var right = sx0
            darkRun = 0
            while right < min(width - 1, sx0 + maxWalk) {
                right += 1
                if isExteriorInk(right, cy) {
                    darkRun += 1
                    if darkRun >= 2 { right -= darkRun; break }
                } else {
                    darkRun = 0
                }
            }
            return max(0, right - left + 1)
        }

        if verticallyStaggered {
            let maxWalk = max(32, Int((maxW * 2.4).rounded()))
            let spanA = horizontalSpan(atY: Int(aMidY.rounded()), seedX: Int(aMidX.rounded()), maxWalk: maxWalk)
            let spanB = horizontalSpan(atY: Int(bMidY.rounded()), seedX: Int(bMidX.rounded()), maxWalk: maxWalk)
            let minLobeSpan = min(spanA, spanB)
            if minLobeSpan >= 10 {
                var minWaist = Int.max
                for k in 1...5 {
                    let t = Double(k) / 6.0
                    let wy = Int((aMidY + (bMidY - aMidY) * t).rounded())
                    let wx = Int((aMidX + (bMidX - aMidX) * t).rounded())
                    let ws = horizontalSpan(atY: wy, seedX: wx, maxWalk: maxWalk)
                    if ws < minWaist { minWaist = ws }
                }
                if Double(minWaist) < Double(minLobeSpan) * 0.72 {
                    return true
                }
            }
            // Diagonal non-overlapping ovals (`a.maxX < b.minX` or `b.maxX < a.minX`) with vertical gap
            let xGap = max(0.0, Double(max(a.minX - b.maxX, b.minX - a.maxX)) * sx)
            let yGap = max(0.0, Double(max(a.minY - b.maxY, b.minY - a.maxY)) * sy)
            if xGap > 0 && yGap > minH * 0.15 && (offCorner1Dark || offCorner2Dark) {
                return true
            }
        }
        return false
    }
}

/// Balloon-first connected-component segmenter modeled on BallonsTranslator / manga-image-translator / koharu.
/// Identifies enclosed speech balloons, detects open-art leaks, links OCR lines inside the same balloon,
/// and computes a 10-slice interior safe width contour + tail-free optical centroid.
enum MangaBalloonSegmenter {
    struct SegmentedBalloonInfo: Sendable {
        var isEnclosedBalloon: Bool
        var componentID: Int?
        var interiorBoundsNorm: CGRect
        var contourWidths: [Double]?
        var opticalCenterNorm: CGPoint?
    }

    static func labelBalloons(
        for pxRects: [CGRect],
        buffer: MangaPageAnalysisBuffer,
        imageSize: CGSize
    ) -> [SegmentedBalloonInfo] {
        guard !pxRects.isEmpty, imageSize.width > 0, imageSize.height > 0 else { return [] }
        let bw = buffer.width
        let bh = buffer.height
        let sx = Double(bw) / Double(imageSize.width)
        let sy = Double(bh) / Double(imageSize.height)

        var ownerComponentGrid = [Int](repeating: -1, count: bw * bh)
        var results: [SegmentedBalloonInfo] = []
        results.reserveCapacity(pxRects.count)
        var infoByComponentID: [Int: SegmentedBalloonInfo] = [:]
        var nextCompID = 0

        func dominantColor(samples: [(UInt8, UInt8, UInt8)]) -> (r: Double, g: Double, b: Double) {
            guard !samples.isEmpty else { return (0.98, 0.98, 0.98) }
            var counts: [Int: (count: Int, sr: Int, sg: Int, sb: Int)] = [:]
            for (r, g, b) in samples {
                let k = ((Int(r) >> 3) << 10) | ((Int(g) >> 3) << 5) | (Int(b) >> 3)
                var cur = counts[k] ?? (0, 0, 0, 0)
                cur.count += 1
                cur.sr += Int(r)
                cur.sg += Int(g)
                cur.sb += Int(b)
                counts[k] = cur
            }
            guard let best = counts.values.max(by: { $0.count < $1.count }), best.count > 0 else {
                return (0.98, 0.98, 0.98)
            }
            let n = Double(best.count) * 255.0
            return (Double(best.sr) / n, Double(best.sg) / n, Double(best.sb) / n)
        }

        for rPx in pxRects {
            let x0 = max(0, min(bw - 1, Int(floor(Double(rPx.minX) * sx))))
            let y0 = max(0, min(bh - 1, Int(floor(Double(rPx.minY) * sy))))
            let x1 = max(x0, min(bw - 1, Int(ceil(Double(rPx.maxX) * sx))))
            let y1 = max(y0, min(bh - 1, Int(ceil(Double(rPx.maxY) * sy))))
            let rw = max(1, x1 - x0 + 1)
            let rh = max(1, y1 - y0 + 1)
            let normFallback = CGRect(
                x: CGFloat(rPx.minX / imageSize.width),
                y: CGFloat(rPx.minY / imageSize.height),
                width: CGFloat(rPx.width / imageSize.width),
                height: CGFloat(rPx.height / imageSize.height)
            )

            // Fast reuse check strictly INSIDE [x0, x1] × [y0, y1] (NO ±2px overshoot across thin 1px box walls!)
            var ownerCounts: [Int: Int] = [:]
            var probeTotal = 0
            let stepX = max(1, rw / 5)
            let stepY = max(1, rh / 4)
            for py in stride(from: y0, through: y1, by: stepY) {
                for px in stride(from: x0, through: x1, by: stepX) {
                    probeTotal += 1
                    let oid = ownerComponentGrid[py * bw + px]
                    if oid >= 0 {
                        ownerCounts[oid, default: 0] += 1
                    }
                }
            }
            if let (existingID, hitCount) = ownerCounts.max(by: { $0.value < $1.value }),
               probeTotal > 0,
               Double(hitCount) / Double(probeTotal) >= 0.55,
               var existingInfo = infoByComponentID[existingID] {
                existingInfo.interiorBoundsNorm = existingInfo.interiorBoundsNorm.union(normFallback)
                results.append(existingInfo)
                continue
            }

            // Estimate background tint from interior + tight 1px ring (prevents tight narration boxes from sampling dark exterior artwork!)
            var ringSamples: [(UInt8, UInt8, UInt8)] = []
            ringSamples.reserveCapacity((rw + rh + 8) * 4)
            for py in max(0, y0 - 1)...min(bh - 1, y1 + 1) {
                for px in max(0, x0 - 1)...min(bw - 1, x1 + 1) {
                    if px > x0 + 1 && px < x1 - 1 && py > y0 + 1 && py < y1 - 1 { continue }
                    ringSamples.append(buffer.rgb8At(x: px, y: py))
                }
            }
            if ringSamples.count < 8 {
                for py in y0...y1 {
                    for px in x0...x1 {
                        ringSamples.append(buffer.rgb8At(x: px, y: py))
                    }
                }
            }
            let dom = dominantColor(samples: ringSamples)
            let bgLuma = 0.2126 * dom.r + 0.7152 * dom.g + 0.0722 * dom.b

            let expandX = max(min(260, Int(Double(rw) * 2.4)), Int(Double(bw) * 0.28))
            let expandY = max(min(260, Int(Double(rh) * 2.4)), Int(Double(bh) * 0.16))
            let expX0 = max(0, x0 - expandX)
            let expX1 = min(bw - 1, x1 + expandX)
            let expY0 = max(0, y0 - expandY)
            let expY1 = min(bh - 1, y1 + expandY)
            let roiW = max(1, expX1 - expX0 + 1)
            let roiH = max(1, expY1 - expY0 + 1)
            let fillFraction = (bw * bh >= 160_000) ? 0.26 : 0.38
            let maxFill = max(4800, Int(Double(bw * bh) * fillFraction))

            @inline(__always)
            func matchesBalloonBg(_ gx: Int, _ gy: Int) -> Bool {
                let c = buffer.rgbAt(x: gx, y: gy)
                let dr = c.r - dom.r
                let dg = c.g - dom.g
                let db = c.b - dom.b
                let d2 = dr * dr + dg * dg + db * db
                if bgLuma > 0.50 {
                    let l = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
                    if l < 0.34 || d2 > 0.052 { return false }
                    if d2 > 0.024 && buffer.edgeGradientAt(x: gx, y: gy) > 0.38 { return false }
                    return true
                } else {
                    if d2 > 0.044 { return false }
                    if d2 > 0.024 && buffer.edgeGradientAt(x: gx, y: gy) > 0.38 { return false }
                    return true
                }
            }

            var visited = [Bool](repeating: false, count: roiW * roiH)
            var queue: [(Int, Int)] = []
            queue.reserveCapacity(min(maxFill, roiW * roiH / 3))

            // Seed strictly INSIDE [x0, x1] × [y0, y1] so thin shared borders between overlapping boxes are NEVER jumped!
            for gy in y0...y1 {
                for gx in x0...x1 {
                    if matchesBalloonBg(gx, gy) {
                        let idx = (gy - expY0) * roiW + (gx - expX0)
                        if !visited[idx] {
                            visited[idx] = true
                            queue.append((gx, gy))
                        }
                    }
                }
            }
            // Fallback to low-gradient ±1px perimeter ONLY if bold tight letters filled 100% of [x0, x1]
            if queue.count < 4 {
                for gy in max(expY0, y0 - 1)...min(expY1, y1 + 1) {
                    for gx in max(expX0, x0 - 1)...min(expX1, x1 + 1) {
                        if matchesBalloonBg(gx, gy) && buffer.edgeGradientAt(x: gx, y: gy) < 0.25 {
                            let idx = (gy - expY0) * roiW + (gx - expX0)
                            if !visited[idx] {
                                visited[idx] = true
                                queue.append((gx, gy))
                            }
                        }
                    }
                }
            }

            var head = 0
            var touchedL = false, touchedR = false, touchedT = false, touchedB = false
            var edgeHits = 0
            var minFX = x0, maxFX = x1, minFY = y0, maxFY = y1
            var perimTotal = 0
            var perimStrong = 0
            var interiorGradSum = 0.0
            var interiorSmoothSamples = 0

            while head < queue.count {
                if queue.count >= maxFill { break }
                let (cx, cy) = queue[head]
                head += 1
                if cx < minFX { minFX = cx }
                if cx > maxFX { maxFX = cx }
                if cy < minFY { minFY = cy }
                if cy > maxFY { maxFY = cy }
                if cx == expX0 { touchedL = true; edgeHits += 1 }
                if cx == expX1 { touchedR = true; edgeHits += 1 }
                if cy == expY0 { touchedT = true; edgeHits += 1 }
                if cy == expY1 { touchedB = true; edgeHits += 1 }

                // Track non-text background smoothness to reject noisy textured artwork patches
                if !(cx >= x0 && cx <= x1 && cy >= y0 && cy <= y1) && (head % 5 == 0) {
                    interiorGradSum += buffer.edgeGradientAt(x: cx, y: cy)
                    interiorSmoothSamples += 1
                }

                var isBoundary = false
                var maxRejectLumaDelta = 0.0
                if cx > expX0 {
                    let nx = cx - 1
                    let idx = (cy - expY0) * roiW + (nx - expX0)
                    if !visited[idx] {
                        if matchesBalloonBg(nx, cy) {
                            visited[idx] = true
                            queue.append((nx, cy))
                        } else {
                            isBoundary = true
                            maxRejectLumaDelta = max(maxRejectLumaDelta, abs(buffer.lumaAt(x: nx, y: cy) - bgLuma))
                        }
                    }
                }
                if cx < expX1 {
                    let nx = cx + 1
                    let idx = (cy - expY0) * roiW + (nx - expX0)
                    if !visited[idx] {
                        if matchesBalloonBg(nx, cy) {
                            visited[idx] = true
                            queue.append((nx, cy))
                        } else {
                            isBoundary = true
                            maxRejectLumaDelta = max(maxRejectLumaDelta, abs(buffer.lumaAt(x: nx, y: cy) - bgLuma))
                        }
                    }
                }
                if cy > expY0 {
                    let ny = cy - 1
                    let idx = (ny - expY0) * roiW + (cx - expX0)
                    if !visited[idx] {
                        if matchesBalloonBg(cx, ny) {
                            visited[idx] = true
                            queue.append((cx, ny))
                        } else {
                            isBoundary = true
                            maxRejectLumaDelta = max(maxRejectLumaDelta, abs(buffer.lumaAt(x: cx, y: ny) - bgLuma))
                        }
                    }
                }
                if cy < expY1 {
                    let ny = cy + 1
                    let idx = (ny - expY0) * roiW + (cx - expX0)
                    if !visited[idx] {
                        if matchesBalloonBg(cx, ny) {
                            visited[idx] = true
                            queue.append((cx, ny))
                        } else {
                            isBoundary = true
                            maxRejectLumaDelta = max(maxRejectLumaDelta, abs(buffer.lumaAt(x: cx, y: ny) - bgLuma))
                        }
                    }
                }

                // Sample polarity-aware outer perimeter contrast (excluding pixels touching interior text strokes)
                if isBoundary && !(cx >= x0 - 1 && cx <= x1 + 1 && cy >= y0 - 1 && cy <= y1 + 1) {
                    perimTotal += 1
                    let g = buffer.edgeGradientAt(x: cx, y: cy)
                    if g > 0.24 || maxRejectLumaDelta > 0.16 {
                        perimStrong += 1
                    }
                }
            }

            let touchedSides = (touchedL ? 1 : 0) + (touchedR ? 1 : 0) + (touchedT ? 1 : 0) + (touchedB ? 1 : 0)
            let leakedRatio = Double(edgeHits) / Double(max(1, 2 * (roiW + roiH)))
            let minValidArea = max(20, (rw * rh) / 4)
            let insufficientEvidence = (perimTotal < 18) || (interiorSmoothSamples <= 8)
            let avgInteriorGrad = interiorSmoothSamples > 8 ? (interiorGradSum / Double(interiorSmoothSamples)) : 1.0
            let perimContrastRatio = perimTotal >= 18 ? (Double(perimStrong) / Double(perimTotal)) : 0.0
            let leaked = (queue.count >= maxFill) || touchedSides >= 3 || leakedRatio > 0.22
                || insufficientEvidence
                || avgInteriorGrad > 0.22
                || perimContrastRatio < 0.36

            if leaked || queue.count < minValidArea || maxFX <= minFX || maxFY <= minFY {
                results.append(SegmentedBalloonInfo(
                    isEnclosedBalloon: false,
                    componentID: nil,
                    interiorBoundsNorm: normFallback,
                    contourWidths: nil,
                    opticalCenterNorm: nil
                ))
                continue
            }

            // Build tail-filtered row chords & check hole-filled solidity (rejects jagged hair/foliage/face patches!)
            var rowSpans: [(y: Int, left: Int, right: Int)] = []
            var maxChordW = 0
            var chordAreaSum = 0
            rowSpans.reserveCapacity(maxFY - minFY + 1)
            for y in minFY...maxFY {
                let rowBase = (y - expY0) * roiW
                var rl: Int? = nil
                var rr: Int? = nil
                for x in minFX...maxFX {
                    if visited[rowBase + (x - expX0)] {
                        rl = x
                        break
                    }
                }
                for x in stride(from: maxFX, through: minFX, by: -1) {
                    if visited[rowBase + (x - expX0)] {
                        rr = x
                        break
                    }
                }
                if let l = rl, let r = rr, r > l {
                    let chord = r - l + 1
                    if chord > maxChordW { maxChordW = chord }
                    chordAreaSum += chord
                    rowSpans.append((y, l, r))
                }
            }

            let bboxArea = max(1, (maxFX - minFX + 1) * (maxFY - minFY + 1))
            let filledSolidity = Double(chordAreaSum) / Double(bboxArea)
            if filledSolidity < 0.42 {
                results.append(SegmentedBalloonInfo(
                    isEnclosedBalloon: false,
                    componentID: nil,
                    interiorBoundsNorm: normFallback,
                    contourWidths: nil,
                    opticalCenterNorm: nil
                ))
                continue
            }

            // Reject thin white/colored halos tightly hugging floating OCR boxes over dark/colored/busy artwork
            let ocrArea = max(1, rw * rh)
            let marginL = x0 - minFX
            let marginR = maxFX - x1
            let marginT = y0 - minFY
            let marginB = maxFY - y1
            let avgMargin = Double(marginL + marginR + marginT + marginB) / 4.0
            let minMargin = min(min(marginL, marginR), min(marginT, marginB))
            let fillToOcr = Double(queue.count) / Double(ocrArea)
            let bboxToOcr = Double(bboxArea) / Double(ocrArea)
            let scaleFactor = max(0.75, min(1.5, Double(bw) / 768.0))
            let domLum = 0.299 * dom.r + 0.587 * dom.g + 0.114 * dom.b
            // Only exempt genuinely roomy white speech balloons (wide margin & generous area ratio),
            // NEVER thin white halos hugging floating text over dark/busy artwork!
            let isCleanLightBalloonInterior = (domLum >= 0.80 && filledSolidity >= 0.62 && fillToOcr >= 1.55 && avgMargin > 8.0 * scaleFactor)
            let hugsOCR = !isCleanLightBalloonInterior
                && ((avgMargin <= 6.5 * scaleFactor)
                    || (fillToOcr < 1.38 && avgMargin <= 8.5 * scaleFactor))
            if hugsOCR {
                let innerRing = max(5, Int((6.0 * scaleFactor).rounded()))
                let outerRing = max(innerRing + 4, Int((12.0 * scaleFactor).rounded()))
                var sumR = 0.0, sumG = 0.0, sumB = 0.0
                var sumR2 = 0.0, sumG2 = 0.0, sumB2 = 0.0
                var contrastHits = 0
                var ringCount = 0
                let rx0 = max(0, x0 - outerRing), rx1 = min(bw - 1, x1 + outerRing)
                let ry0 = max(0, y0 - outerRing), ry1 = min(bh - 1, y1 + outerRing)
                let ix0 = x0 - innerRing, ix1 = x1 + innerRing
                let iy0 = y0 - innerRing, iy1 = y1 + innerRing
                for py in stride(from: ry0, through: ry1, by: 2) {
                    for px in stride(from: rx0, through: rx1, by: 2) {
                        if px >= ix0 && px <= ix1 && py >= iy0 && py <= iy1 { continue }
                        let c = buffer.rgbAt(x: px, y: py)
                        sumR += c.r; sumG += c.g; sumB += c.b
                        sumR2 += c.r * c.r; sumG2 += c.g * c.g; sumB2 += c.b * c.b
                        let dr = c.r - dom.r, dg = c.g - dom.g, db = c.b - dom.b
                        let d2 = dr * dr + dg * dg + db * db
                        let cSat = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b))
                        if d2 > 0.055 || cSat > 0.20 {
                            contrastHits += 1
                        }
                        ringCount += 1
                    }
                }
                if ringCount >= 8 {
                    let n = Double(ringCount)
                    let mr = sumR / n, mg = sumG / n, mb = sumB / n
                    let colorVar = max(0, sumR2 / n - mr * mr) + max(0, sumG2 / n - mg * mg) + max(0, sumB2 / n - mb * mb)
                    let contrastFrac = Double(contrastHits) / n
                    let isCrispRectNarrationBox = (filledSolidity >= 0.90 && bboxToOcr >= 1.45 && minMargin >= Int((3.0 * scaleFactor).rounded()))
                    if (colorVar > 0.022 || contrastFrac >= 0.55) && !isCrispRectNarrationBox {
                        results.append(SegmentedBalloonInfo(
                            isEnclosedBalloon: false,
                            componentID: nil,
                            interiorBoundsNorm: normFallback,
                            contourWidths: nil,
                            opticalCenterNorm: nil
                        ))
                        continue
                    }
                }
            }

            let compID = nextCompID
            nextCompID += 1
            for (fx, fy) in queue {
                ownerComponentGrid[fy * bw + fx] = compID
            }

            let minBodyChord = max(4, Int(Double(maxChordW) * 0.46))
            let bodyRows = rowSpans.filter { ($0.right - $0.left + 1) >= minBodyChord }
            let activeRows = bodyRows.count >= 3 ? bodyRows : rowSpans
            let bodyMinY = activeRows.first?.y ?? minFY
            let bodyMaxY = activeRows.last?.y ?? maxFY
            let bodyMinX = activeRows.map(\.left).min() ?? minFX
            let bodyMaxX = activeRows.map(\.right).max() ?? maxFX
            let fullWidthPx = max(1, bodyMaxX - bodyMinX + 1)

            let safeInsetPx = max(2, min(5, Int(Double(fullWidthPx) * 0.05)))
            var slices: [Double] = []
            slices.reserveCapacity(10)
            if !activeRows.isEmpty {
                for s in 0..<10 {
                    let t = Double(s) / 9.0
                    let rIdx = min(activeRows.count - 1, max(0, Int((t * Double(activeRows.count - 1)).rounded())))
                    let row = activeRows[rIdx]
                    let safeW = max(2, (row.right - row.left + 1) - safeInsetPx * 2)
                    let frac = min(1.0, max(0.32, Double(safeW) / Double(fullWidthPx)))
                    slices.append(frac)
                }
            }

            // Compute tail-free optical centroid strictly from `activeRows` (NEVER skewed by speech bubble tail!)
            var bodyWeightedX = 0.0
            var bodyWeightedY = 0.0
            var bodyWeightSum = 0.0
            for row in activeRows {
                let wRow = Double(row.right - row.left + 1)
                bodyWeightedX += Double(row.left + row.right) * 0.5 * wRow
                bodyWeightedY += Double(row.y) * wRow
                bodyWeightSum += wRow
            }
            let rawCenterX = (bodyWeightSum > 0 ? (bodyWeightedX / bodyWeightSum) : Double(bodyMinX + bodyMaxX) * 0.5) / Double(bw)
            let rawCenterY = (bodyWeightSum > 0 ? (bodyWeightedY / bodyWeightSum) : Double(bodyMinY + bodyMaxY) * 0.5) / Double(bh)

            let trimY = activeRows.count / 12
            let safeStartY = activeRows.isEmpty ? minFY : activeRows[min(trimY, activeRows.count - 1)].y
            let safeEndY = activeRows.isEmpty ? maxFY : activeRows[max(0, activeRows.count - 1 - trimY)].y

            let interiorBounds = CGRect(
                x: CGFloat(min(bodyMinX + safeInsetPx, bodyMaxX)) / CGFloat(bw),
                y: CGFloat(safeStartY) / CGFloat(bh),
                width: CGFloat(max(4, (bodyMaxX - bodyMinX + 1) - safeInsetPx * 2)) / CGFloat(bw),
                height: CGFloat(max(4, safeEndY - safeStartY + 1)) / CGFloat(bh)
            ).union(normFallback)

            let info = SegmentedBalloonInfo(
                isEnclosedBalloon: true,
                componentID: compID,
                interiorBoundsNorm: interiorBounds,
                contourWidths: slices.count == 10 ? slices : nil,
                opticalCenterNorm: CGPoint(x: rawCenterX, y: rawCenterY)
            )
            infoByComponentID[compID] = info
            results.append(info)
        }

        return results
    }
}

struct MangaClusteredBubble: Sendable {
    var rect: CGRect
    var lineRects: [CGRect]
    var text: String
    var isVertical: Bool
    var relativeScale: Double
    var isEnclosedBalloon: Bool? = nil
    var contourWidths: [Double]? = nil
    var opticalCenter: CGPoint? = nil
    var interiorBounds: CGRect? = nil
}

enum MangaBubbleClusterer {
    /// Backward-compatible wrapper (assumes standard 1000×1420 manga aspect).
    static func cluster(_ blocks: [MangaBubbleOCRBlock]) -> [(rect: CGRect, text: String, isVertical: Bool)] {
        clusterDetailed(blocks, imageSize: CGSize(width: 1000, height: 1420), isRTLPage: false, buffer: nil)
            .map { ($0.rect, $0.text, $0.isVertical) }
    }

    /// Balloon-connected-component + pixel-space, barrier-aware, furigana-safe speech bubble clusterer.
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
            let hasCJK = containsCJK(trimmed)
            let vertical = (px.height > px.width * 1.35 && (trimmed.count >= 2 || hasCJK))
                || (hasCJK && trimmed.count <= 2 && px.height >= px.width * 0.92 && px.width < imgW * 0.08)
            return PxBlock(norm: b.rect, px: px, text: trimmed, isVertical: vertical, isFurigana: false)
        }
        guard !pxBlocks.isEmpty else { return [] }

        // Segment enclosed speech balloons in the analysis buffer first when available
        let segLabels: [MangaBalloonSegmenter.SegmentedBalloonInfo] = buffer.map {
            MangaBalloonSegmenter.labelBalloons(for: pxBlocks.map(\.px), buffer: $0, imageSize: imageSize)
        } ?? []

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

        // Helper to estimate local background luma around a pixel rect (used to guard enclosed-vs-nil merges)
        func localCornerBgLum(_ pxRect: CGRect) -> Double? {
            guard let buf = buffer else { return nil }
            let sx = Double(buf.width) / Double(imgW)
            let sy = Double(buf.height) / Double(imgH)
            let x0 = Int((Double(pxRect.minX) * sx).rounded())
            let x1 = Int((Double(pxRect.maxX) * sx).rounded())
            let y0 = Int((Double(pxRect.minY) * sy).rounded())
            let y1 = Int((Double(pxRect.maxY) * sy).rounded())
            var samples = [
                buf.lumaAt(x: x0, y: y0),
                buf.lumaAt(x: x1, y: y0),
                buf.lumaAt(x: x0, y: y1),
                buf.lumaAt(x: x1, y: y1)
            ]
            samples.sort()
            return (samples[1] + samples[2]) * 0.5
        }

        for i in 0..<marked.count {
            let a = marked[i].px
            let aVert = marked[i].isVertical
            let aOrphan = !aVert && marked[i].text.count <= 2
            let aSeg = (i < segLabels.count) ? segLabels[i] : nil
            let aComp = aSeg?.componentID
            for j in (i + 1)..<marked.count {
                let b = marked[j].px
                let bVert = marked[j].isVertical
                let bOrphan = !bVert && marked[j].text.count <= 2
                let bSeg = (j < segLabels.count) ? segLabels[j] : nil
                let bComp = bSeg?.componentID

                // Exact Balloon Component Match: blocks sharing one enclosed speech balloon merge automatically,
                // EXCEPT when a dark ink border OR a Figure-8 double-bubble waist pinch separates two touching ovals!
                if let cA = aComp, let cB = bComp {
                    if cA == cB {
                        let compHGap = max(0, max(a.minX - b.maxX, b.minX - a.maxX))
                        let compVGap = max(0, max(a.minY - b.maxY, b.minY - a.maxY))
                        let compDist = hypot(compHGap, compVGap)
                        let refLinePx = max(min(a.height, b.height), imgW * 0.015)
                        if let buf = buffer {
                            if compDist > refLinePx * 0.70,
                               buf.hasDarkBarrier(between: a, and: b, pageSize: imageSize) {
                                continue
                            }
                            if buf.hasFigureEightWaistPinch(between: a, and: b, pageSize: imageSize) {
                                continue
                            }
                        }
                        let merged = clusterBounds[find(i)].union(clusterBounds[find(j)])
                        if merged.width <= imgW * 0.78 && merged.height <= imgW * 1.15 {
                            union(i, j)
                        }
                        continue
                    } else {
                        // Allow merging when flood-fill split a single balloon into two halves (e.g. thick letter cutting a narrow interior,
                        // or adjacent vertical CJK columns inside one tall oval!) ONLY with matching bg luma and NO dark border or waist pinch.
                        let diffHGap = max(0, max(a.minX - b.maxX, b.minX - a.maxX))
                        let diffVGap = max(0, max(a.minY - b.maxY, b.minY - a.maxY))
                        let diffXOv = max(0, min(a.maxX, b.maxX) - max(a.minX, b.minX))
                        let diffYOv = max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY))
                        let diffRefH = max((a.height + b.height) * 0.5, imgW * 0.015)
                        let diffHRatio = max(a.height, 1.0) / max(b.height, 1.0)
                        let sameBgLum: Bool = {
                            guard let lA = localCornerBgLum(a), let lB = localCornerBgLum(b) else { return false }
                            return abs(lA - lB) < 0.16
                        }()
                        let noBorder = buffer.map {
                            !$0.hasDarkBarrier(between: a, and: b, pageSize: imageSize)
                                && !$0.hasFigureEightWaistPinch(between: a, and: b, pageSize: imageSize)
                        } ?? false
                        let horizontalSplitRecovery = !aVert && !bVert
                            && diffHGap == 0
                            && diffXOv >= min(a.width, b.width) * 0.25
                            && diffVGap <= diffRefH * 1.15
                            && diffHRatio >= 0.62 && diffHRatio <= 1.60
                            && sameBgLum
                            && noBorder
                        let verticalColumnRecovery = ((aVert && bVert) || (aOrphan && bVert) || (bOrphan && aVert))
                            && diffVGap <= max(a.height, b.height) * 0.35
                            && diffYOv >= min(a.height, b.height) * 0.22
                            && diffHGap <= max(max(a.width, b.width) * 1.45, imgW * 0.028)
                            && sameBgLum
                            && noBorder
                        if horizontalSplitRecovery || verticalColumnRecovery {
                            let merged = clusterBounds[find(i)].union(clusterBounds[find(j)])
                            if merged.width <= imgW * 0.78 && merged.height <= imgW * 1.15 {
                                union(i, j)
                            }
                        }
                        continue
                    }
                }

                // Enclosed-vs-unsegmented bridge:
                // If an unsegmented short line (e.g. "What?", "Umm...", "SO", "Really") or vertical CJK column sits strictly INSIDE
                // an enclosed balloon's interior with matching background luma and NO dark border between them,
                // merge it directly into that balloon so a single bubble NEVER splits into two colliding boxes!
                var allowHaloFloatBridge = false
                if (aComp != nil) != (bComp != nil) {
                    let enclosedBounds = (aComp != nil ? aSeg?.interiorBoundsNorm : bSeg?.interiorBoundsNorm)
                    let segNorm = (aComp != nil ? marked[i].norm : marked[j].norm)
                    let otherNorm = (aComp != nil ? marked[j].norm : marked[i].norm)
                    let otherCenter = CGPoint(x: otherNorm.midX, y: otherNorm.midY)
                    let insideInterior = enclosedBounds?.contains(otherCenter) ?? false
                    if insideInterior {
                        if let lumA = localCornerBgLum(a), let lumB = localCornerBgLum(b), abs(lumA - lumB) >= 0.18 {
                            continue
                        }
                        if let buf = buffer,
                           (buf.hasDarkBarrier(between: a, and: b, pageSize: imageSize)
                            || buf.hasFigureEightWaistPinch(between: a, and: b, pageSize: imageSize)) {
                            continue
                        }
                        let merged = clusterBounds[find(i)].union(clusterBounds[find(j)])
                        if merged.width <= imgW * 0.78 && merged.height <= imgW * 1.15 {
                            union(i, j)
                        }
                        continue
                    } else {
                        let looksLikeTinyHalo = enclosedBounds.map { eb in
                            let ebArea = max(1e-7, eb.width * eb.height)
                            let sArea = max(1e-7, segNorm.width * segNorm.height)
                            return (ebArea / sArea) < 2.25
                        } ?? false
                        let hGapPre = max(0, max(a.minX - b.maxX, b.minX - a.maxX))
                        let vGapPre = max(0, max(a.minY - b.maxY, b.minY - a.maxY))
                        let xOvPre = max(0, min(a.maxX, b.maxX) - max(a.minX, b.minX))
                        let yOvPre = max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY))
                        let refHPre = max((a.height + b.height) * 0.5, imgW * 0.015)
                        let hrPre = max(a.height, 1.0) / max(b.height, 1.0)
                        let horizHalo = (!aVert && !bVert)
                            && vGapPre <= refHPre * 1.35
                            && xOvPre > 0
                            && hrPre >= 0.58 && hrPre <= 1.72
                        let vertHalo = ((aVert && bVert) || (aOrphan && bVert) || (bOrphan && aVert))
                            && hGapPre <= max(a.width, b.width) * 1.35
                            && yOvPre > 0
                        if looksLikeTinyHalo && (horizHalo || vertHalo) {
                            allowHaloFloatBridge = true
                        } else {
                            continue
                        }
                    }
                }

                let hGap = max(0, max(a.minX - b.maxX, b.minX - a.maxX))
                let vGap = max(0, max(a.minY - b.maxY, b.minY - a.maxY))
                let xOverlap = max(0, min(a.maxX, b.maxX) - max(a.minX, b.minX))
                let yOverlap = max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY))

                let refLineH = max((a.height + b.height) * 0.5, imgW * 0.015)
                let colW = max(min(a.width, b.width), imgW * 0.016)
                let bothFloating = (buffer != nil && !segLabels.isEmpty && ((aComp == nil && bComp == nil) || allowHaloFloatBridge))
                let hRatio = max(a.height, 1.0) / max(b.height, 1.0)

                // Horizontal lines stacked inside a speech bubble (tight geometry prevents adjacent narration boxes merging)
                let enclosedStackMatch = (!aVert && !bVert)
                    && vGap <= refLineH * 1.25
                    && abs(a.midX - b.midX) <= max(a.width, b.width) * 0.58
                    && (xOverlap >= min(a.width, b.width) * 0.28
                        || (vGap <= refLineH * 0.85 && hGap <= min(a.width, b.width) * 0.25))

                // Floating multi-line dialogue stacked directly over artwork (left-aligned, centered, or right-aligned!)
                let floatingStackMatch = bothFloating
                    && (!aVert && !bVert)
                    && vGap <= refLineH * 1.45
                    && xOverlap > 0
                    && hRatio >= 0.52 && hRatio <= 1.90
                    && (abs(a.midX - b.midX) <= max(a.width, b.width) * 0.72
                        || abs(a.minX - b.minX) <= refLineH * 0.90
                        || abs(a.maxX - b.maxX) <= refLineH * 0.90)

                let stackMatch = enclosedStackMatch || floatingStackMatch

                // Side-by-side fragments on the same horizontal line (strict gap cap prevents cross-face merging)
                let sameLineMatch = (!aVert && !bVert)
                    && hGap <= refLineH * 0.92
                    && yOverlap >= min(a.height, b.height) * 0.52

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
                    // Only bypass dark-barrier check on tightly stacked adjacent lines of the same floating paragraph
                    let skipBarrierForTightFloating = floatingStackMatch
                        && hGap == 0
                        && vGap <= refLineH * 0.48
                        && xOverlap >= min(a.width, b.width) * 0.45
                    if !furiganaLink && !skipBarrierForTightFloating,
                       let buf = buffer,
                       (buf.hasDarkBarrier(between: a, and: b, pageSize: imageSize)
                        || buf.hasFigureEightWaistPinch(between: a, and: b, pageSize: imageSize)) {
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

        var groups: [Int: [Int]] = [:]
        for i in 0..<marked.count {
            groups[find(i), default: []].append(i)
        }

        // Track which flood-fill component IDs were intentionally split across multiple clusters (e.g. Figure-8 double bubbles)
        var compClusterCounts: [Int: Int] = [:]
        for (_, indices) in groups {
            let cids = Set(indices.compactMap { $0 < segLabels.count ? segLabels[$0].componentID : nil })
            for cid in cids {
                compClusterCounts[cid, default: 0] += 1
            }
        }

        // Estimate median glyph size across page to compute relative emphasis scale
        let charSizes = marked.filter { !$0.isFurigana }.map { blk -> Double in
            blk.isVertical ? Double(blk.px.width) : Double(blk.px.height)
        }.sorted()
        let medianCharPx = max(12.0, charSizes.isEmpty ? 24.0 : charSizes[charSizes.count / 2])

        var result: [MangaClusteredBubble] = []
        result.reserveCapacity(groups.count)
        for (_, indices) in groups {
            let items = indices.map { marked[$0] }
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

            let isNoSpaceCJK: Bool = {
                var noSpaceCount = 0
                var spacedCount = 0
                for blk in ordered {
                    for s in blk.text.unicodeScalars {
                        let v = s.value
                        if (0x3040...0x30FF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x4E00...0x9FFF).contains(v) {
                            noSpaceCount += 1
                        } else if (0x0041...0x005A).contains(v)
                            || (0x0061...0x007A).contains(v)
                            || (0x00C0...0x024F).contains(v)
                            || (0x1E00...0x1EFF).contains(v)
                            || (0xAC00...0xD7AF).contains(v) {
                            spacedCount += 1
                        }
                    }
                }
                return noSpaceCount > 0 && noSpaceCount >= spacedCount
            }()
            let joined = MangaTranslatorV2.joinLinesDeHyphenated(
                ordered.map(\.text),
                isVertical: isVertical,
                isNoSpaceCJK: isNoSpaceCJK
            )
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

            let segHits = indices.compactMap { $0 < segLabels.count ? segLabels[$0] : nil }
            let enclosedHits = segHits.filter(\.isEnclosedBalloon)
            let hasSharedBalloonComponent: Bool = {
                guard enclosedHits.count >= 2 else { return false }
                var compCounts: [Int: Int] = [:]
                for hit in enclosedHits {
                    if let cid = hit.componentID {
                        compCounts[cid, default: 0] += 1
                    }
                }
                return (compCounts.values.max() ?? 0) >= 2
            }()
            let isEnclosed: Bool? = {
                guard !segHits.isEmpty else { return nil }
                guard !enclosedHits.isEmpty else { return false }
                guard enclosedHits.count * 2 >= segHits.count else { return false }
                let hasFloatingMembers = enclosedHits.count < segHits.count
                if hasFloatingMembers && !hasSharedBalloonComponent {
                    return false
                }
                return true
            }()
            let enclosedSeg: MangaBalloonSegmenter.SegmentedBalloonInfo? = (isEnclosed == true) ? enclosedHits.first : nil
            let isSplitLobe = enclosedSeg?.componentID.map { (compClusterCounts[$0] ?? 0) > 1 } ?? false

            result.append(MangaClusteredBubble(
                rect: normRect,
                lineRects: items.map(\.norm),
                text: joined,
                isVertical: isVertical,
                relativeScale: relScale,
                isEnclosedBalloon: isEnclosed,
                contourWidths: isSplitLobe ? nil : enclosedSeg?.contourWidths,
                opticalCenter: isSplitLobe ? nil : enclosedSeg?.opticalCenterNorm,
                interiorBounds: isSplitLobe ? nil : enclosedSeg?.interiorBoundsNorm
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
    var isEnclosedBalloon: Bool? = nil
    var contourWidths: [Double]? = nil
    var opticalCenterX: Double? = nil
    var opticalCenterY: Double? = nil
    var fgR: Double? = nil
    var fgG: Double? = nil
    var fgB: Double? = nil
}

/// True pixel-space speech-bubble cleaner and iterative boundary diffusion inpainter (Telea-style).
/// - Inside enclosed speech balloons: flood-fills strictly inside dark ink borders, erasing only glyphs/furigana inside interior bounds with local paper/gradient interpolation (leaving curved black outlines 100% intact!).
/// - Over open artwork (floating text / SFX): extracts only +2px dilated glyph strokes vs local perimeter background and heals pixels inward from adjacent clean artwork.
enum MangaPixelInpainter {
    struct PatchOutput: @unchecked Sendable {
        var image: UIImage
        var patchRect: CGRect
    }

    static func generateCleanedPatch(
        cgImage: CGImage,
        ocrRect: CGRect,
        lineRects: [CGRect],
        isEnclosedBalloon: Bool,
        bgR: Double,
        bgG: Double,
        bgB: Double,
        bg2R: Double? = nil,
        bg2G: Double? = nil,
        bg2B: Double? = nil,
        fgDark: Bool
    ) -> PatchOutput? {
        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)
        guard imgW > 16, imgH > 16 else { return nil }

        let activeLines = lineRects.isEmpty ? [ocrRect] : lineRects
        var unionNorm = ocrRect
        for lr in activeLines {
            unionNorm = unionNorm.union(lr)
        }
        let clampedUnion = CGRect(
            x: max(0, min(1, unionNorm.minX)),
            y: max(0, min(1, unionNorm.minY)),
            width: max(0.005, min(1 - max(0, unionNorm.minX), unionNorm.width)),
            height: max(0.005, min(1 - max(0, unionNorm.minY), unionNorm.height))
        )

        let rawPxW = clampedUnion.width * imgW
        let rawPxH = clampedUnion.height * imgH
        let padPx = CGFloat(max(6, min(28, Int((min(rawPxW, rawPxH) * 0.16).rounded()))))
        let fullBounds = CGRect(x: 0, y: 0, width: imgW, height: imgH)
        let cropPx = CGRect(
            x: floor(clampedUnion.minX * imgW - padPx),
            y: floor(clampedUnion.minY * imgH - padPx),
            width: ceil(rawPxW + padPx * 2),
            height: ceil(rawPxH + padPx * 2)
        ).intersection(fullBounds)

        guard cropPx.width >= 6, cropPx.height >= 6,
              let croppedCG = cgImage.cropping(to: cropPx) else {
            return nil
        }

        let patchRect = CGRect(
            x: cropPx.minX / imgW,
            y: cropPx.minY / imgH,
            width: cropPx.width / imgW,
            height: cropPx.height / imgH
        )

        let maxSide: CGFloat = 560.0
        let scale = min(1.0, maxSide / max(cropPx.width, cropPx.height))
        let pw = max(6, Int((cropPx.width * scale).rounded()))
        let ph = max(6, Int((cropPx.height * scale).rounded()))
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
        ctx.draw(croppedCG, in: CGRect(x: 0, y: 0, width: pw, height: ph))
        let src = pixels

        func toLocal(_ nr: CGRect, expand: Int) -> (x0: Int, y0: Int, x1: Int, y1: Int) {
            let rx0 = Int(floor((nr.minX - patchRect.minX) / max(1e-6, patchRect.width) * CGFloat(pw))) - expand
            let ry0 = Int(floor((nr.minY - patchRect.minY) / max(1e-6, patchRect.height) * CGFloat(ph))) - expand
            let rx1 = Int(ceil((nr.maxX - patchRect.minX) / max(1e-6, patchRect.width) * CGFloat(pw))) + expand
            let ry1 = Int(ceil((nr.maxY - patchRect.minY) / max(1e-6, patchRect.height) * CGFloat(ph))) + expand
            return (max(0, min(pw - 1, rx0)), max(0, min(ph - 1, ry0)), max(0, min(pw - 1, rx1)), max(0, min(ph - 1, ry1)))
        }

        let total = pw * ph
        var outputMask = [Bool](repeating: false, count: total)

        if isEnclosedBalloon {
            // Segment interior background strictly inside curved balloon borders
            let bgLum = 0.2126 * bgR + 0.7152 * bgG + 0.0722 * bgB
            @inline(__always)
            func matchesBalloonBg(x: Int, y: Int) -> Bool {
                let off = (y * pw + x) * 4
                let r = Double(src[off]) / 255.0
                let g = Double(src[off + 1]) / 255.0
                let b = Double(src[off + 2]) / 255.0
                let dr = r - bgR, dg = g - bgG, db = b - bgB
                let d2 = dr * dr + dg * dg + db * db
                if let r2 = bg2R, let g2 = bg2G, let b2 = bg2B {
                    let t = Double(y) / Double(max(1, ph - 1))
                    let mr = bgR + (r2 - bgR) * t
                    let mg = bgG + (g2 - bgG) * t
                    let mb = bgB + (b2 - bgB) * t
                    let gd2 = (r - mr) * (r - mr) + (g - mg) * (g - mg) + (b - mb) * (b - mb)
                    let minD2 = min(d2, gd2)
                    if bgLum > 0.45 {
                        let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
                        return l >= 0.34 && minD2 <= 0.068
                    }
                    return minD2 <= 0.060
                }
                if bgLum > 0.45 {
                    let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    return l >= 0.34 && d2 <= 0.062
                }
                return d2 <= 0.052
            }

            var interiorClean = [Bool](repeating: false, count: total)
            var bfsQ: [Int] = []
            bfsQ.reserveCapacity(total / 2)

            for lr in activeLines {
                let b = toLocal(lr, expand: 2)
                for y in b.y0...b.y1 {
                    for x in b.x0...b.x1 {
                        let idx = y * pw + x
                        if !interiorClean[idx] && matchesBalloonBg(x: x, y: y) {
                            interiorClean[idx] = true
                            bfsQ.append(idx)
                        }
                    }
                }
            }

            var head = 0
            while head < bfsQ.count {
                let idx = bfsQ[head]
                head += 1
                let cx = idx % pw
                let cy = idx / pw
                if cx > 0 {
                    let ni = idx - 1
                    if !interiorClean[ni] && matchesBalloonBg(x: cx - 1, y: cy) { interiorClean[ni] = true; bfsQ.append(ni) }
                }
                if cx + 1 < pw {
                    let ni = idx + 1
                    if !interiorClean[ni] && matchesBalloonBg(x: cx + 1, y: cy) { interiorClean[ni] = true; bfsQ.append(ni) }
                }
                if cy > 0 {
                    let ni = idx - pw
                    if !interiorClean[ni] && matchesBalloonBg(x: cx, y: cy - 1) { interiorClean[ni] = true; bfsQ.append(ni) }
                }
                if cy + 1 < ph {
                    let ni = idx + pw
                    if !interiorClean[ni] && matchesBalloonBg(x: cx, y: cy + 1) { interiorClean[ni] = true; bfsQ.append(ni) }
                }
            }

            // Compute row & column clean interior envelopes so curved dark bubble outlines are 100% preserved
            var rowMinX = [Int](repeating: pw, count: ph)
            var rowMaxX = [Int](repeating: -1, count: ph)
            var colMinY = [Int](repeating: ph, count: pw)
            var colMaxY = [Int](repeating: -1, count: pw)
            for y in 0..<ph {
                for x in 0..<pw where interiorClean[y * pw + x] {
                    if x < rowMinX[y] { rowMinX[y] = x }
                    if x > rowMaxX[y] { rowMaxX[y] = x }
                    if y < colMinY[x] { colMinY[x] = y }
                    if y > colMaxY[x] { colMaxY[x] = y }
                }
            }

            // Mark pixels inside each OCR line (+4..10px resolution-scaled margin, strictly > 1px!) within the balloon interior envelope
            let lineExpandPx = max(4, min(10, Int(ceil(Double(max(pw, ph)) * 0.018))))
            let wallGuard = 2
            for lr in activeLines {
                let b = toLocal(lr, expand: lineExpandPx)
                for y in b.y0...b.y1 {
                    let lxMin = rowMinX[y] + wallGuard
                    let lxMax = rowMaxX[y] - wallGuard
                    guard lxMin <= lxMax else { continue }
                    let sx0 = max(b.x0, lxMin)
                    let sx1 = min(b.x1, lxMax)
                    guard sx0 <= sx1 else { continue }
                    for x in sx0...sx1 {
                        let lyMin = colMinY[x] + wallGuard
                        let lyMax = colMaxY[x] - wallGuard
                        if lyMin <= lyMax && y >= lyMin && y <= lyMax {
                            outputMask[y * pw + x] = true
                        }
                    }
                }
            }

            // Multi-pass (3px, strictly > 1px) 8-connected dilation on non-background glyph pixels strictly inside the wall-guarded interior
            // so zero leftover glyph strokes, descenders, or anti-aliased fringe remain while keeping curved bubble outlines crisp.
            for _ in 0..<3 {
                var nextMask = outputMask
                for y in 1..<(ph - 1) {
                    let lxMin = rowMinX[y] + wallGuard
                    let lxMax = rowMaxX[y] - wallGuard
                    guard lxMin <= lxMax else { continue }
                    for x in max(1, lxMin)...min(pw - 2, lxMax) where !outputMask[y * pw + x] {
                        let lyMin = colMinY[x] + wallGuard
                        let lyMax = colMaxY[x] - wallGuard
                        if lyMin <= lyMax && y >= lyMin && y <= lyMax && !matchesBalloonBg(x: x, y: y) {
                            let touchesMask = outputMask[y * pw + (x - 1)] || outputMask[y * pw + (x + 1)]
                                || outputMask[(y - 1) * pw + x] || outputMask[(y + 1) * pw + x]
                                || outputMask[(y - 1) * pw + (x - 1)] || outputMask[(y - 1) * pw + (x + 1)]
                                || outputMask[(y + 1) * pw + (x - 1)] || outputMask[(y + 1) * pw + (x + 1)]
                            if touchesMask {
                                nextMask[y * pw + x] = true
                            }
                        }
                    }
                }
                outputMask = nextMask
            }

            // Sweep isolated small dark strokes strictly inside the wall-guarded interior near active OCR lines
            // (e.g. thin vertical CJK elongation bar `一` / `|` or stray punctuation missed by Vision) without ever touching balloon borders!
            let proxPx = max(12, min(42, Int(ceil(Double(max(pw, ph)) * 0.14))))
            let maxOrphanArea = max(24, (pw * ph) / 14)
            var orphanVisited = [Bool](repeating: false, count: total)
            let orphanGuard = max(3, wallGuard + 1)
            let lineBoxes = activeLines.map { toLocal($0, expand: proxPx) }
            @inline(__always)
            func insideLineProx(_ x: Int, _ y: Int) -> Bool {
                for b in lineBoxes {
                    if x >= b.x0 && x <= b.x1 && y >= b.y0 && y <= b.y1 { return true }
                }
                return false
            }
            for sy in 1..<(ph - 1) {
                let lxMin = rowMinX[sy] + orphanGuard
                let lxMax = rowMaxX[sy] - orphanGuard
                guard lxMin <= lxMax else { continue }
                for sx in max(1, lxMin)...min(pw - 2, lxMax) {
                    let sIdx = sy * pw + sx
                    if outputMask[sIdx] || orphanVisited[sIdx] || matchesBalloonBg(x: sx, y: sy) { continue }
                    let lyMin = colMinY[sx] + orphanGuard
                    let lyMax = colMaxY[sx] - orphanGuard
                    guard lyMin <= lyMax && sy >= lyMin && sy <= lyMax && insideLineProx(sx, sy) else { continue }
                    var comp: [Int] = [sIdx]
                    orphanVisited[sIdx] = true
                    var touchedWall = false
                    var qHead = 0
                    while qHead < comp.count {
                        let cur = comp[qHead]
                        qHead += 1
                        let cx = cur % pw
                        let cy = cur / pw
                        if cx <= rowMinX[cy] + wallGuard || cx >= rowMaxX[cy] - wallGuard
                            || cy <= colMinY[cx] + wallGuard || cy >= colMaxY[cx] - wallGuard {
                            touchedWall = true
                        }
                        if comp.count > maxOrphanArea {
                            touchedWall = true
                            break
                        }
                        for ny in max(0, cy - 1)...min(ph - 1, cy + 1) {
                            for nx in max(0, cx - 1)...min(pw - 1, cx + 1) {
                                let ni = ny * pw + nx
                                if !orphanVisited[ni] && !outputMask[ni] && !matchesBalloonBg(x: nx, y: ny) {
                                    orphanVisited[ni] = true
                                    comp.append(ni)
                                }
                            }
                        }
                    }
                    if !touchedWall && !comp.isEmpty && comp.count <= maxOrphanArea {
                        for idx in comp {
                            let cx = idx % pw
                            let cy = idx / pw
                            for ny in max(0, cy - 1)...min(ph - 1, cy + 1) {
                                for nx in max(0, cx - 1)...min(pw - 1, cx + 1) {
                                    if nx >= rowMinX[ny] + wallGuard && nx <= rowMaxX[ny] - wallGuard
                                        && ny >= colMinY[nx] + wallGuard && ny <= colMaxY[nx] - wallGuard {
                                        outputMask[ny * pw + nx] = true
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Final 2px uniform feather expansion over interior background so even high-DPI glyph edges are completely covered (> 1px guaranteed)
            for _ in 0..<2 {
                var featherMask = outputMask
                for y in 1..<(ph - 1) {
                    let lxMin = rowMinX[y] + wallGuard
                    let lxMax = rowMaxX[y] - wallGuard
                    guard lxMin <= lxMax else { continue }
                    for x in max(1, lxMin)...min(pw - 2, lxMax) where !outputMask[y * pw + x] {
                        let lyMin = colMinY[x] + wallGuard
                        let lyMax = colMaxY[x] - wallGuard
                        if lyMin <= lyMax && y >= lyMin && y <= lyMax {
                            if outputMask[y * pw + (x - 1)] || outputMask[y * pw + (x + 1)]
                                || outputMask[(y - 1) * pw + x] || outputMask[(y + 1) * pw + x] {
                                featherMask[y * pw + x] = true
                            }
                        }
                    }
                }
                outputMask = featherMask
            }

            // Fill masked interior pixels smoothly from nearest clean interior paper / gradient pixels
            let knownClean = (0..<total).map { interiorClean[$0] && !outputMask[$0] }
            for y in 0..<ph {
                // Pre-scan horizontal clean anchor distances for fast row fill
                for x in 0..<pw {
                    let idx = y * pw + x
                    guard outputMask[idx] else {
                        pixels[idx * 4] = 0
                        pixels[idx * 4 + 1] = 0
                        pixels[idx * 4 + 2] = 0
                        pixels[idx * 4 + 3] = 0
                        continue
                    }
                    var sumR = 0.0, sumG = 0.0, sumB = 0.0, wSum = 0.0
                    // Nearest left/right clean interior pixel on this row
                    for dx in 1..<min(pw, 64) {
                        if x - dx >= 0 && knownClean[y * pw + (x - dx)] {
                            let off = (y * pw + (x - dx)) * 4
                            let w = 1.0 / Double(dx)
                            sumR += Double(src[off]) * w
                            sumG += Double(src[off + 1]) * w
                            sumB += Double(src[off + 2]) * w
                            wSum += w
                            break
                        }
                    }
                    for dx in 1..<min(pw, 64) {
                        if x + dx < pw && knownClean[y * pw + (x + dx)] {
                            let off = (y * pw + (x + dx)) * 4
                            let w = 1.0 / Double(dx)
                            sumR += Double(src[off]) * w
                            sumG += Double(src[off + 1]) * w
                            sumB += Double(src[off + 2]) * w
                            wSum += w
                            break
                        }
                    }
                    // Nearest top/bottom clean interior pixel on this column
                    for dy in 1..<min(ph, 64) {
                        if y - dy >= 0 && knownClean[(y - dy) * pw + x] {
                            let off = ((y - dy) * pw + x) * 4
                            let w = 0.9 / Double(dy)
                            sumR += Double(src[off]) * w
                            sumG += Double(src[off + 1]) * w
                            sumB += Double(src[off + 2]) * w
                            wSum += w
                            break
                        }
                    }
                    for dy in 1..<min(ph, 64) {
                        if y + dy < ph && knownClean[(y + dy) * pw + x] {
                            let off = ((y + dy) * pw + x) * 4
                            let w = 0.9 / Double(dy)
                            sumR += Double(src[off]) * w
                            sumG += Double(src[off + 1]) * w
                            sumB += Double(src[off + 2]) * w
                            wSum += w
                            break
                        }
                    }
                    let fr: UInt8
                    let fg: UInt8
                    let fb: UInt8
                    if wSum > 0 {
                        fr = UInt8(min(255, max(0, Int((sumR / wSum).rounded()))))
                        fg = UInt8(min(255, max(0, Int((sumG / wSum).rounded()))))
                        fb = UInt8(min(255, max(0, Int((sumB / wSum).rounded()))))
                    } else {
                        let t = Double(y) / Double(max(1, ph - 1))
                        let rVal = bgR + ((bg2R ?? bgR) - bgR) * t
                        let gVal = bgG + ((bg2G ?? bgG) - bgG) * t
                        let bVal = bgB + ((bg2B ?? bgB) - bgB) * t
                        fr = UInt8(min(255, max(0, Int((rVal * 255.0).rounded()))))
                        fg = UInt8(min(255, max(0, Int((gVal * 255.0).rounded()))))
                        fb = UInt8(min(255, max(0, Int((bVal * 255.0).rounded()))))
                    }
                    pixels[idx * 4] = fr
                    pixels[idx * 4 + 1] = fg
                    pixels[idx * 4 + 2] = fb
                    pixels[idx * 4 + 3] = 255
                }
            }
        } else {
            // Out-of-bubble floating text / SFX over artwork:
            // Detect only exact glyph stroke pixels (+2px dilated) and run iterative boundary diffusion inpainting
            var strokeMask = [Bool](repeating: false, count: total)
            for lr in activeLines {
                let b = toLocal(lr, expand: 1)
                let ringX0 = max(0, b.x0 - 2), ringX1 = min(pw - 1, b.x1 + 2)
                let ringY0 = max(0, b.y0 - 2), ringY1 = min(ph - 1, b.y1 + 2)
                var counts: [Int: (c: Int, sr: Int, sg: Int, sb: Int)] = [:]
                for y in ringY0...ringY1 {
                    for x in ringX0...ringX1 {
                        if x >= b.x0 && x <= b.x1 && y >= b.y0 && y <= b.y1 { continue }
                        let off = (y * pw + x) * 4
                        let r = src[off], g = src[off + 1], bl = src[off + 2]
                        let k = ((Int(r) >> 3) << 10) | ((Int(g) >> 3) << 5) | (Int(bl) >> 3)
                        var cur = counts[k] ?? (0, 0, 0, 0)
                        cur.c += 1; cur.sr += Int(r); cur.sg += Int(g); cur.sb += Int(bl)
                        counts[k] = cur
                    }
                }
                let dom = counts.values.max(by: { $0.c < $1.c })
                let refR = dom.map { Double($0.sr) / Double($0.c) / 255.0 } ?? bgR
                let refG = dom.map { Double($0.sg) / Double($0.c) / 255.0 } ?? bgG
                let refB = dom.map { Double($0.sb) / Double($0.c) / 255.0 } ?? bgB

                for y in b.y0...b.y1 {
                    for x in b.x0...b.x1 {
                        let off = (y * pw + x) * 4
                        let r = Double(src[off]) / 255.0
                        let g = Double(src[off + 1]) / 255.0
                        let bl = Double(src[off + 2]) / 255.0
                        let dist = hypot(r - refR, hypot(g - refG, bl - refB))
                        let luma = 0.2126 * r + 0.7152 * g + 0.0722 * bl
                        let fgContrast = fgDark ? (luma < 0.34 && dist > 0.11) : (luma > 0.74 && dist > 0.11)
                        if dist > 0.17 || fgContrast {
                            strokeMask[y * pw + x] = true
                        }
                    }
                }
            }

            // Dilate detected stroke mask by 2px within padded patch bounds
            var dilated = strokeMask
            for _ in 0..<2 {
                let prev = dilated
                for y in 1..<(ph - 1) {
                    for x in 1..<(pw - 1) where prev[y * pw + x] {
                        dilated[y * pw + (x - 1)] = true
                        dilated[y * pw + (x + 1)] = true
                        dilated[(y - 1) * pw + x] = true
                        dilated[(y + 1) * pw + x] = true
                    }
                }
            }
            outputMask = dilated

            // Track known artwork pixels outside the dilated glyph mask and diffuse inward layer-by-layer (Telea onion-peel)
            var known = [Bool](repeating: true, count: total)
            var work = src
            var remaining = 0
            for idx in 0..<total where outputMask[idx] {
                known[idx] = false
                remaining += 1
            }

            let dxs = [-1, 0, 1, -1, 1, -1, 0, 1]
            let dys = [-1, -1, -1, 0, 0, 1, 1, 1]
            let dws = [0.707, 1.0, 0.707, 1.0, 1.0, 0.707, 1.0, 0.707]

            var passes = 0
            while remaining > 0 && passes < 16 {
                passes += 1
                var resolvedThisPass: [(idx: Int, r: UInt8, g: UInt8, b: UInt8)] = []
                for y in 0..<ph {
                    for x in 0..<pw {
                        let idx = y * pw + x
                        guard !known[idx] else { continue }
                        var sr = 0.0, sg = 0.0, sb = 0.0, sw = 0.0
                        for k in 0..<8 {
                            let nx = x + dxs[k]
                            let ny = y + dys[k]
                            guard nx >= 0, nx < pw, ny >= 0, ny < ph else { continue }
                            let nIdx = ny * pw + nx
                            guard known[nIdx] else { continue }
                            let nOff = nIdx * 4
                            let w = dws[k]
                            sr += Double(work[nOff]) * w
                            sg += Double(work[nOff + 1]) * w
                            sb += Double(work[nOff + 2]) * w
                            sw += w
                        }
                        if sw > 0 {
                            resolvedThisPass.append((
                                idx,
                                UInt8(min(255, max(0, Int((sr / sw).rounded())))),
                                UInt8(min(255, max(0, Int((sg / sw).rounded())))),
                                UInt8(min(255, max(0, Int((sb / sw).rounded()))))
                            ))
                        }
                    }
                }
                if resolvedThisPass.isEmpty { break }
                for item in resolvedThisPass {
                    known[item.idx] = true
                    let off = item.idx * 4
                    work[off] = item.r
                    work[off + 1] = item.g
                    work[off + 2] = item.b
                    work[off + 3] = 255
                }
                remaining -= resolvedThisPass.count
            }

            let fallR = UInt8(min(255, max(0, Int((bgR * 255.0).rounded()))))
            let fallG = UInt8(min(255, max(0, Int((bgG * 255.0).rounded()))))
            let fallB = UInt8(min(255, max(0, Int((bgB * 255.0).rounded()))))
            for idx in 0..<total {
                let off = idx * 4
                if outputMask[idx] {
                    if known[idx] {
                        pixels[off] = work[off]
                        pixels[off + 1] = work[off + 1]
                        pixels[off + 2] = work[off + 2]
                    } else {
                        pixels[off] = fallR
                        pixels[off + 1] = fallG
                        pixels[off + 2] = fallB
                    }
                    pixels[off + 3] = 255
                } else {
                    pixels[off] = 0
                    pixels[off + 1] = 0
                    pixels[off + 2] = 0
                    pixels[off + 3] = 0
                }
            }
        }

        // Write cleaned pixels cleanly into output CGImage via fresh bitmap context sharing pixels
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
        return PatchOutput(image: UIImage(cgImage: outCG), patchRect: patchRect)
    }
}

struct MangaCleanedPatch: Sendable {
    let image: UIImage
    let patchRect: CGRect
}

/// Thread-safe in-memory RGBA cleaned patch store (`NSCache`, 48MB limit, cleared on memory warnings).
/// Stores BOTH pixel-space cleaned `UIImage` AND its exact normalized `patchRect` so toggling Mode 1 ↔ Mode 2 never squashes/shifts erasure.
final class MangaCleanedPatchStore: @unchecked Sendable {
    static let shared = MangaCleanedPatchStore()

    private final class PatchBox: NSObject {
        let patch: MangaCleanedPatch
        init(_ patch: MangaCleanedPatch) { self.patch = patch }
    }

    private let cache: NSCache<NSString, PatchBox> = {
        let c = NSCache<NSString, PatchBox>()
        c.totalCostLimit = 48 * 1024 * 1024
        c.countLimit = 180
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { _ in
            c.removeAllObjects()
        }
        return c
    }()

    static func cacheKey(
        pageKey: String,
        bubbleID: String,
        style: MangaMaskStyle = .tightTextFit,
        paddingPx: Double = 1.5
    ) -> String {
        MangaCleanerV2.cacheKey(pageKey: pageKey, bubbleID: bubbleID, style: style, paddingPx: paddingPx)
    }

    func cachedPatch(
        pageKey: String,
        bubbleID: String,
        style: MangaMaskStyle = .tightTextFit,
        paddingPx: Double = 1.5
    ) -> MangaCleanedPatch? {
        guard !pageKey.isEmpty else { return nil }
        return cache.object(forKey: Self.cacheKey(pageKey: pageKey, bubbleID: bubbleID, style: style, paddingPx: paddingPx) as NSString)?.patch
    }

    func store(
        _ image: UIImage,
        patchRect: CGRect,
        pageKey: String,
        bubbleID: String,
        style: MangaMaskStyle = .tightTextFit,
        paddingPx: Double = 1.5
    ) {
        guard !pageKey.isEmpty else { return }
        let cost = max(1, Int(image.size.width * image.size.height * image.scale * image.scale * 4))
        let box = PatchBox(MangaCleanedPatch(image: image, patchRect: patchRect))
        cache.setObject(box, forKey: Self.cacheKey(pageKey: pageKey, bubbleID: bubbleID, style: style, paddingPx: paddingPx) as NSString, cost: cost)
    }

    func clearAll() {
        cache.removeAllObjects()
    }

    func ensurePatches(
        for bubbles: [TranslatedBubble],
        pageKey: String,
        image: UIImage?,
        decodedPage: DecodedMangaPage? = nil,
        style: MangaMaskStyle = .tightTextFit,
        paddingPx: Double = 1.5
    ) async -> [String: MangaCleanedPatch] {
        guard !bubbles.isEmpty else { return [:] }
        var result: [String: MangaCleanedPatch] = [:]
        var missing: [TranslatedBubble] = []
        for b in bubbles {
            if let hit = cachedPatch(pageKey: pageKey, bubbleID: b.id, style: style, paddingPx: paddingPx) {
                result[b.id] = hit
            } else {
                missing.append(b)
            }
        }
        guard !missing.isEmpty else { return result }
        guard decodedPage != nil || image != nil else { return result }

        let generated: [(id: String, patch: MangaCleanedPatch)] = await Task.detached(priority: .userInitiated) {
            let resolvedPage: DecodedMangaPage? = {
                if let decodedPage { return decodedPage }
                if let image { return DecodedMangaPage(singleUIImage: image) }
                return nil
            }()
            guard let resolvedPage else { return [] }
            var out: [(String, MangaCleanedPatch)] = []
            out.reserveCapacity(missing.count)
            for b in missing {
                let enclosed = (b.shape == .floating) ? false : (b.isEnclosedBalloon ?? true)
                if let patch = MangaCleanerV2.generatePatch(
                    pagePixelWidth: resolvedPage.pixelWidth,
                    pagePixelHeight: resolvedPage.pixelHeight,
                    cropNormalized: { resolvedPage.cropCGImage(normalizedRect: $0) },
                    ocrRect: b.ocrRect,
                    lineRects: b.lineRects,
                    style: style,
                    paddingPx: paddingPx,
                    isEnclosedBalloon: enclosed,
                    bgR: b.bgR,
                    bgG: b.bgG,
                    bgB: b.bgB,
                    bg2R: b.bg2R,
                    bg2G: b.bg2G,
                    bg2B: b.bg2B,
                    fgDark: b.fgDark
                ) {
                    out.append((b.id, MangaCleanedPatch(image: patch.image, patchRect: patch.patchRect)))
                }
            }
            return out
        }.value

        for item in generated {
            store(item.patch.image, patchRect: item.patch.patchRect, pageKey: pageKey, bubbleID: item.id, style: style, paddingPx: paddingPx)
            result[item.id] = item.patch
        }
        return result
    }

    private static func uprightCGImage(from image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let cg = image.cgImage { return cg }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let size = CGSize(width: max(1, image.size.width * image.scale), height: max(1, image.size.height * image.scale))
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return rendered.cgImage ?? image.cgImage
    }
}

/// Zero-allocation CPU pixel analyzer (<0.4ms) that extracts stroke weight, slant, outline, true original ink color,
/// and stroke style from the original speech bubble in the sRGB analysis buffer.
enum OriginalFontStyleAnalyzer {
    static func promptTag(for profile: FontVisualProfile) -> String {
        var parts = [profile.strokeStyle.rawValue, profile.weight.rawValue]
        if profile.isItalic { parts.append("italic") }
        if profile.hasOutline { parts.append("outline") }
        return parts.joined(separator: "-")
    }

    static func parseHexRGB(_ hex: String?) -> (r: Double, g: Double, b: Double)? {
        guard let raw = hex?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let cleaned = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return nil }
        return (
            Double((val >> 16) & 0xFF) / 255.0,
            Double((val >> 8) & 0xFF) / 255.0,
            Double(val & 0xFF) / 255.0
        )
    }

    static func analyze(
        in buffer: MangaPageAnalysisBuffer?,
        rect: CGRect,
        bgR: Double,
        bgG: Double,
        bgB: Double,
        fgDark: Bool,
        shape: MangaBubbleShape,
        relativeScale: Double,
        isEnclosedBalloon: Bool? = nil
    ) -> FontVisualProfile {
        let isFloating = (shape == .floating) || (isEnclosedBalloon == false)
        let fallbackWeight: FontWeightClass = relativeScale >= 1.38 ? .heavy : (relativeScale <= 0.82 ? .light : .regular)
        let fallbackStyle: FontStrokeStyle = {
            if shape == .spiky || relativeScale >= 1.38 { return .brush }
            if shape == .rectBox { return .serif }
            if !fgDark && !isFloating { return .horror }
            return .handwritten
        }()

        guard let buffer, buffer.width > 8, buffer.height > 8 else {
            return FontVisualProfile(
                strokeStyle: fallbackStyle,
                weight: fallbackWeight,
                isItalic: false,
                isCondensed: false,
                isAllCaps: shape == .spiky || relativeScale >= 1.32,
                inkColorHex: fgDark ? "#111318" : "#F7F8FA",
                hasOutline: isFloating ? fgDark : false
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
                isAllCaps: shape == .spiky || relativeScale >= 1.32,
                inkColorHex: fgDark ? "#111318" : "#F7F8FA",
                hasOutline: isFloating ? fgDark : false
            )
        }

        let bgLum = RelativeLuminance.value(r: bgR, g: bgG, b: bgB)
        var inkCount = 0
        var minIX = x1, maxIX = x0, minIY = y1, maxIY = y0
        var topSumX = 0.0, topCount = 0
        var botSumX = 0.0, botCount = 0
        var outlineHits = 0
        var whiteHaloHits = 0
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

                if isFloating && whiteHaloHits < 32 {
                    let pLum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    if pLum < 0.28 {
                        let loff = (y * bw + (x - 1)) * 4
                        let lr = Double(buffer.rgba[loff]) / 255.0
                        let lg = Double(buffer.rgba[loff + 1]) / 255.0
                        let lb = Double(buffer.rgba[loff + 2]) / 255.0
                        let nLum = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
                        let nSat = max(lr, max(lg, lb)) - min(lr, min(lg, lb))
                        if nLum > 0.84 && nSat < 0.20 && abs(nLum - bgLum) > 0.18 {
                            whiteHaloHits += 1
                        }
                    }
                }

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
                isAllCaps: shape == .spiky || relativeScale >= 1.32,
                inkColorHex: fgDark ? "#111318" : "#F7F8FA",
                hasOutline: isFloating ? (fgDark || whiteHaloHits >= 6) : (outlineHits >= 4)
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
        let hasOutline: Bool = {
            if !isFloating { return outlineHits >= 6 }
            guard whiteHaloHits >= 6 else { return false }
            if bgLum >= 0.22 { return true }
            // On very dark backgrounds, verify a white halo cushion actually wraps the OCR perimeter
            // so plain white text on black artwork (no halo) stays distinct from black text with a white halo.
            let rx0 = max(0, x0 - 2), rx1 = min(bw - 1, x1 + 2)
            let ry0 = max(0, y0 - 2), ry1 = min(bh - 1, y1 + 2)
            var ringWhite = 0, ringTotal = 0
            for py in ry0...ry1 {
                for px in rx0...rx1 {
                    if px >= x0 && px <= x1 && py >= y0 && py <= y1 { continue }
                    let off = (py * bw + px) * 4
                    let rr = Double(buffer.rgba[off]) / 255.0
                    let gg = Double(buffer.rgba[off + 1]) / 255.0
                    let bb = Double(buffer.rgba[off + 2]) / 255.0
                    let rl = 0.2126 * rr + 0.7152 * gg + 0.0722 * bb
                    let rs = max(rr, max(gg, bb)) - min(rr, min(gg, bb))
                    if rl > 0.84 && rs < 0.18 { ringWhite += 1 }
                    ringTotal += 1
                }
            }
            return ringTotal > 0 && Double(ringWhite) / Double(ringTotal) >= 0.22
        }()

        let style: FontStrokeStyle = {
            if shape == .spiky || (relativeScale >= 1.38 && weight == .heavy) {
                return .brush
            }
            if !fgDark && ((!isFloating && (weight == .heavy || roughness > 0.34)) || roughness > 0.48) {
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

        // 5-bit correlated RGB histogram mode — only accept chromatic ink on enclosed balloons where >= 55% of core pixels are chromatic (prevents artwork skin/hair bleeding into floating text ink!)
        struct Bucket {
            var count: Int = 0
            var sumR: Int = 0
            var sumG: Int = 0
            var sumB: Int = 0
        }
        var buckets: [Int: Bucket] = [:]
        buckets.reserveCapacity(32)
        var totalChromatic = 0
        var totalAchromatic = 0
        for p in core {
            let pr = Double(p.r) / 255.0
            let pg = Double(p.g) / 255.0
            let pb = Double(p.b) / 255.0
            let pMax = max(pr, max(pg, pb))
            let pMin = min(pr, min(pg, pb))
            let pChroma = pMax - pMin
            let pSat = pMax > 0.05 ? (pChroma / pMax) : 0
            if pSat > 0.24 && pChroma > 0.14 {
                totalChromatic += 1
            } else {
                totalAchromatic += 1
            }

            let key = ((Int(p.r) >> 3) << 10) | ((Int(p.g) >> 3) << 5) | (Int(p.b) >> 3)
            var b = buckets[key] ?? Bucket()
            b.count += 1
            b.sumR += Int(p.r)
            b.sumG += Int(p.g)
            b.sumB += Int(p.b)
            buckets[key] = b
        }

        let allowChromatic = (isEnclosedBalloon ?? (shape != .floating)) && shape != .floating
        var bestOverall: Bucket?
        var bestChromatic: Bucket?
        let minChromaticCount = max(3, Int(Double(coreCount) * 0.18))
        for b in buckets.values {
            if bestOverall == nil || b.count > bestOverall!.count {
                bestOverall = b
            }
            if allowChromatic && b.count >= minChromaticCount {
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

        let useChromatic = allowChromatic
            && bestChromatic != nil
            && totalChromatic * 100 >= coreCount * 55
            && totalChromatic > totalAchromatic
        let chosen = useChromatic ? bestChromatic : bestOverall
        let hex: String = {
            // Floating text over artwork always uses crisp high-contrast black/white ink + comic outline
            if !allowChromatic {
                return fgDark ? "#111318" : "#F7F8FA"
            }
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
            if !useChromatic || (sat < 0.16 && (maxC - minC) < 0.12) {
                if lum < 0.34 { return "#111318" }
                if lum > 0.72 { return "#F7F8FA" }
                return fgDark ? "#111318" : "#F7F8FA"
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
            isAllCaps: shape == .spiky || relativeScale >= 1.32,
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

    /// Bounded flood-fill bubble segmenter + gradient/solid background modeler + contour propagator on the shared sRGB analysis buffer.
    static func analyzeBubble(
        in buffer: MangaPageAnalysisBuffer?,
        cgImage: CGImage,
        cluster: MangaClusteredBubble
    ) -> MangaBubbleAppearance {
        guard let buffer else {
            let baseColor = sampleBackgroundColor(in: cgImage, normalizedRect: cluster.rect)
            let fallbackShape: MangaBubbleShape = (cluster.isEnclosedBalloon == false) ? .floating : .oval
            let effectiveEnclosed: Bool? = (fallbackShape == .floating) ? false : cluster.isEnclosedBalloon
            return MangaBubbleAppearance(
                maskRect: cluster.rect,
                ocrRect: cluster.rect,
                textRect: cluster.rect,
                shape: fallbackShape,
                bgR: baseColor.r,
                bgG: baseColor.g,
                bgB: baseColor.b,
                bg2R: nil,
                bg2G: nil,
                bg2B: nil,
                confidence: 0.85,
                fgDark: baseColor.fgDark,
                isEnclosedBalloon: effectiveEnclosed,
                contourWidths: cluster.contourWidths,
                opticalCenterX: cluster.opticalCenter.map { Double($0.x) },
                opticalCenterY: cluster.opticalCenter.map { Double($0.y) }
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
        let domLuma = 0.2126 * dom.r + 0.7152 * dom.g + 0.0722 * dom.b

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
            : max(Int(Double(rw) * 0.75), Int(Double(rh) * 0.65))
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
            if domLuma > 0.50 {
                let l = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
                if l < 0.34 || d2 > 0.036 { return false }
                if d2 > 0.018 && buffer.edgeGradientAt(x: gx, y: gy) > 0.36 { return false }
                return true
            } else {
                if d2 > 0.032 { return false }
                if d2 > 0.018 && buffer.edgeGradientAt(x: gx, y: gy) > 0.36 { return false }
                return true
            }
        }

        // Seed from matching pixels along the OCR box interior border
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

        // Classify bubble geometry cleanly (explicitly honoring MangaBalloonSegmenter leak check & true rounded/cloud geometry)
        let segEnclosed = cluster.isEnclosedBalloon
        let shape: MangaBubbleShape
        if segEnclosed == false || confidence < 0.42 || (leakedRatio > 0.34 && confidence < 0.68) {
            shape = .floating
        } else if fillRatio > 0.89 && leakedRatio < 0.12 && !cluster.isVertical {
            shape = .rectBox
        } else if fillRatio > 0.80 && fillRatio <= 0.89 && leakedRatio < 0.14 {
            shape = .roundedRect
        } else if cluster.relativeScale >= 1.40 && leakedRatio < 0.25 && fillRatio < 0.66 {
            shape = .spiky
        } else {
            shape = .oval
        }

        // Discover safe inscribed interior text rect inside speech balloons, rejecting tail protrusions & center drift
        var textRect = r
        var maskRect = r
        if (shape == .oval || shape == .cloud || shape == .roundedRect || shape == .rectBox) && leakedRatio < 0.14 && fillCount > (rw * rh / 4) {
            let segRect = CGRect(
                x: CGFloat(minFX) / CGFloat(bw),
                y: CGFloat(minFY) / CGFloat(bh),
                width: CGFloat(maxFX - minFX + 1) / CGFloat(bw),
                height: CGFloat(maxFY - minFY + 1) / CGFloat(bh)
            )
            var expanded: CGRect
            if shape == .oval || shape == .cloud {
                let spanY = max(1, maxFY - minFY)
                let midY0 = max(minFY, min(y0, minFY + Int(Double(spanY) * 0.20)))
                let midY1 = min(maxFY, max(y1, maxFY - Int(Double(spanY) * 0.20)))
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
                let minValidChord = max(4, Int(Double(maxRowW) * 0.46))
                let bodyRows = rowSpans.filter { ($0.right - $0.left) >= minValidChord }
                if bodyRows.count >= 2 {
                    let bodyMinY = bodyRows.first!.y
                    let bodyMaxY = bodyRows.last!.y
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
                        let insetFracX: CGFloat = (shape == .cloud) ? 0.12 : 0.10
                        let insetFracY: CGFloat = (shape == .cloud) ? 0.10 : 0.085
                        expanded = rawOval.insetBy(dx: rawOval.width * insetFracX, dy: rawOval.height * insetFracY)
                    } else {
                        expanded = segRect.insetBy(dx: segRect.width * 0.14, dy: segRect.height * 0.12)
                    }
                } else {
                    expanded = segRect.insetBy(dx: segRect.width * 0.14, dy: segRect.height * 0.12)
                }
            } else if shape == .roundedRect {
                expanded = segRect.insetBy(dx: segRect.width * 0.09, dy: segRect.height * 0.08)
            } else {
                expanded = segRect.insetBy(dx: segRect.width * 0.06, dy: segRect.height * 0.06)
            }

            // Clamp center drift to <= 12% of original OCR rect so translated text stays anchored cleanly
            let maxDriftX = max(r.width * 0.05, 0.004)
            let maxDriftY = max(r.height * 0.05, 0.004)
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

            // Strictly intersect expanded text box with segmented interior bounds for BOTH vertical and horizontal enclosed balloons!
            var wasWallClipped = false
            if let interior = cluster.interiorBounds {
                let clipped = expanded.intersection(interior)
                if !clipped.isNull && clipped.width > 0.01 && clipped.height > 0.01 {
                    wasWallClipped = (clipped.width < expanded.width * 0.99 || clipped.height < expanded.height * 0.99)
                    expanded = clipped
                }
            }

            // Keep horizontal text tightly anchored to original ocrRect (at most +18% width) while vertical CJK still gets horizontal room
            let cappedW = cluster.isVertical ? min(r.width * 3.2, 0.34) : (r.width * 1.18)
            let cappedH = cluster.isVertical ? (r.height * 1.10) : (r.height * 1.16)
            if expanded.width > cappedW || expanded.height > cappedH {
                let nw = min(expanded.width, cappedW)
                let nh = min(expanded.height, cappedH)
                expanded = CGRect(
                    x: r.midX - nw * 0.5,
                    y: r.midY - nh * 0.5,
                    width: nw,
                    height: nh
                )
                if let interior = cluster.interiorBounds {
                    let reclipped = expanded.intersection(interior)
                    if !reclipped.isNull && reclipped.width >= r.width * 0.72 && reclipped.height >= r.height * 0.72 {
                        expanded = reclipped
                    }
                }
            }

            let minAcceptW: CGFloat = (shape == .oval || shape == .cloud) ? 0.72 : 0.85
            let maxExpandW: CGFloat = cappedW
            let origArea = max(0.00001, r.width * r.height)
            let expArea = expanded.width * expanded.height
            let areaAcceptable = wasWallClipped || (expArea >= origArea * 0.92)
            if areaAcceptable && expanded.width >= r.width * minAcceptW && expanded.width <= max(maxExpandW, r.width) && expanded.height >= r.height * 0.75 {
                textRect = (shape == .oval || shape == .cloud || shape == .roundedRect) ? expanded : expanded.union(r)
                if let interior = cluster.interiorBounds {
                    let finalClip = textRect.intersection(interior)
                    if !finalClip.isNull && finalClip.width >= r.width * 0.65 && finalClip.height >= r.height * 0.65 {
                        textRect = finalClip
                    }
                }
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
        let effectiveEnclosed = (shape == .floating) ? false : (cluster.isEnclosedBalloon ?? true)
        let origFont = OriginalFontStyleAnalyzer.analyze(
            in: buffer,
            rect: r,
            bgR: useGrad ? topDom.r : finalR,
            bgG: useGrad ? topDom.g : finalG,
            bgB: useGrad ? topDom.b : finalB,
            fgDark: fgDark,
            shape: shape,
            relativeScale: cluster.relativeScale,
            isEnclosedBalloon: effectiveEnclosed
        )
        let fgRGB = OriginalFontStyleAnalyzer.parseHexRGB(origFont.inkColorHex)

        let lineBgHexes: [String]? = (shape == .floating && !cluster.lineRects.isEmpty)
            ? samplePerLineBackgroundHexes(in: buffer, lineRects: cluster.lineRects)
            : nil

        // Clamp optical center strictly inside interiorBounds (or textRect) so tail-heavy balloons never pull text outside walls
        let clampedOC: CGPoint? = cluster.opticalCenter.map { oc in
            let bounds = cluster.interiorBounds ?? textRect
            let cx = min(max(oc.x, bounds.minX + bounds.width * 0.15), bounds.maxX - bounds.width * 0.15)
            let cy = min(max(oc.y, bounds.minY + bounds.height * 0.15), bounds.maxY - bounds.height * 0.15)
            return CGPoint(x: cx, y: cy)
        }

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
            lineBgHexes: lineBgHexes,
            isEnclosedBalloon: effectiveEnclosed,
            contourWidths: cluster.contourWidths,
            opticalCenterX: clampedOC.map { Double($0.x) },
            opticalCenterY: clampedOC.map { Double($0.y) },
            fgR: fgRGB?.r,
            fgG: fgRGB?.g,
            fgB: fgRGB?.b
        )
    }

    /// Post-analysis geometric collision resolver: trims any overlapping `textRect` edges cleanly back to the midpoint
    /// between their original `ocrRect` anchors (+0.4% breathing gap) so two translated bubbles can NEVER draw on top of each other!
    static func resolveOverlappingTextRects(
        _ items: inout [(cluster: MangaClusteredBubble, appearance: MangaBubbleAppearance)]
    ) {
        let count = items.count
        guard count >= 2 else { return }
        let pad: CGFloat = 0.004
        let minDim: CGFloat = 0.024

        for i in 0..<count {
            for j in (i + 1)..<count {
                var rA = items[i].appearance.textRect
                var rB = items[j].appearance.textRect
                let inter = rA.intersection(rB)
                guard !inter.isNull, inter.width > 0.002, inter.height > 0.002 else { continue }

                let ocrA = items[i].appearance.ocrRect
                let ocrB = items[j].appearance.ocrRect
                let dx = abs(ocrA.midX - ocrB.midX)
                let dy = abs(ocrA.midY - ocrB.midY)
                let avgW = max(0.01, (ocrA.width + ocrB.width) * 0.5)
                let avgH = max(0.01, (ocrA.height + ocrB.height) * 0.5)

                if (dx / avgW) >= (dy / avgH) {
                    // Horizontally adjacent bubbles: split cleanly at midpoint between original OCR anchors
                    let leftIsA = ocrA.midX <= ocrB.midX
                    let leftOCR = leftIsA ? ocrA : ocrB
                    let rightOCR = leftIsA ? ocrB : ocrA
                    let rawMid = (leftOCR.maxX <= rightOCR.minX)
                        ? (leftOCR.maxX + rightOCR.minX) * 0.5
                        : (leftOCR.midX + rightOCR.midX) * 0.5
                    let splitL = rawMid - pad
                    let splitR = rawMid + pad

                    if leftIsA {
                        if rA.maxX > splitL {
                            let newW = max(minDim, splitL - rA.minX)
                            rA.size.width = min(rA.width, newW)
                        }
                        if rB.minX < splitR {
                            let newMaxX = max(splitR + minDim, rB.maxX)
                            rB = CGRect(x: min(splitR, newMaxX - minDim), y: rB.minY, width: max(minDim, newMaxX - min(splitR, newMaxX - minDim)), height: rB.height)
                        }
                    } else {
                        if rB.maxX > splitL {
                            let newW = max(minDim, splitL - rB.minX)
                            rB.size.width = min(rB.width, newW)
                        }
                        if rA.minX < splitR {
                            let newMaxX = max(splitR + minDim, rA.maxX)
                            rA = CGRect(x: min(splitR, newMaxX - minDim), y: rA.minY, width: max(minDim, newMaxX - min(splitR, newMaxX - minDim)), height: rA.height)
                        }
                    }
                } else {
                    // Vertically adjacent bubbles: split cleanly at midpoint between original OCR anchors
                    let topIsA = ocrA.midY <= ocrB.midY
                    let topOCR = topIsA ? ocrA : ocrB
                    let botOCR = topIsA ? ocrB : ocrA
                    let rawMid = (topOCR.maxY <= botOCR.minY)
                        ? (topOCR.maxY + botOCR.minY) * 0.5
                        : (topOCR.midY + botOCR.midY) * 0.5
                    let splitT = rawMid - pad
                    let splitB = rawMid + pad

                    if topIsA {
                        if rA.maxY > splitT {
                            let newH = max(minDim, splitT - rA.minY)
                            rA.size.height = min(rA.height, newH)
                        }
                        if rB.minY < splitB {
                            let newMaxY = max(splitB + minDim, rB.maxY)
                            rB = CGRect(x: rB.minX, y: min(splitB, newMaxY - minDim), width: rB.width, height: max(minDim, newMaxY - min(splitB, newMaxY - minDim)))
                        }
                    } else {
                        if rB.maxY > splitT {
                            let newH = max(minDim, splitT - rB.minY)
                            rB.size.height = min(rB.height, newH)
                        }
                        if rA.minY < splitB {
                            let newMaxY = max(splitB + minDim, rA.maxY)
                            rA = CGRect(x: rA.minX, y: min(splitB, newMaxY - minDim), width: rA.width, height: max(minDim, newMaxY - min(splitB, newMaxY - minDim)))
                        }
                    }
                }
                items[i].appearance.textRect = rA
                items[j].appearance.textRect = rB
            }
        }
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

        // Skip scanlation watermarks / URLs / isolated noise / meaningless floating interjections (mm, uog, hmm, aaaa, agh, ahh...) / AI SKIP
        let skipInterjection = (shape == .floating || orig.count <= 4)
            && MangaDialogueDetectorV2.isMeaninglessVocalizationOrInterjection(orig)
        if lowerOrig.contains("http://") || lowerOrig.contains("https://") || lowerOrig.contains(".com")
            || lowerOrig.contains(".net") || lowerOrig.contains("discord.gg") || lowerOrig.contains("truyenvn")
            || trans.uppercased() == "SKIP" || trans == "[SKIP]" || trans.isEmpty
            || skipInterjection {
            return ClassifiedStyle(role: .sfx, emphasis: .normal, alignment: .center, outline: .none, skipOverlay: true)
        }

        // System / RPG / Game status box (strict word-boundary tokens ONLY — never substring-match "exp" inside "expected" or casual "thông báo"!)
        let isBracketed = (orig.hasPrefix("[") && orig.hasSuffix("]"))
            || (orig.hasPrefix("【") && orig.hasSuffix("】"))
            || (orig.hasPrefix("<") && orig.hasSuffix(">"))
        let isRPGStatPattern = lowerOrig.range(
            of: #"(?:^|[\s\[\(【<])(?:lv\.?\s*\d|lvl\.?\s*\d|hp\s*[:/]|mp\s*[:/]|exp\s*[:/+]|atk\s*[:/+]|def\s*[:/+]|str\s*[:/+]|agi\s*[:/+]|int\s*[:/+]|skill\s*:|status\s*:|quest\s*:)"#,
            options: .regularExpression
        ) != nil
        let lowerTrans = trans.lowercased()
        let isVNSystemHeader = lowerTrans.hasPrefix("[hệ thống") || lowerTrans.hasPrefix("[thông báo") || lowerTrans.hasPrefix("[nhiệm vụ")
            || lowerTrans.range(of: #"(?:^|[\s\[\(])(?:hp\s*[:/]|mp\s*[:/]|exp\s*[:/+]|cấp\s*độ\s*[:\d]|lực\s*chiến\s*:)"#, options: .regularExpression) != nil
        if isBracketed || isRPGStatPattern || isVNSystemHeader {
            return ClassifiedStyle(
                role: .system,
                emphasis: .bold,
                alignment: trans.count > 36 ? .leading : .center,
                outline: shape == .floating ? .comicStroke : .none,
                skipOverlay: false
            )
        }

        // Pure SFX / Onomatopoeia: leave original SFX untouched on artwork (skipOverlay: true!)
        let isKatakanaSFX = !orig.isEmpty && orig.count <= 12 && orig.unicodeScalars.allSatisfy { s in
            (0x30A0...0x30FF).contains(s.value) || "ーっッ!！?？・ ".unicodeScalars.contains(s)
        }
        let latinSFX: Set<String> = [
            "BAM", "BAM!", "BOOM", "BOOM!", "CRASH", "CRASH!", "THUD", "SNAP", "WHOOSH", "SPLASH",
            "POW", "POW!", "SFX", "WHAM", "SMASH", "CRACK", "CLANG", "ZAP", "FWSH", "SWISH", "SLASH", "VDA"
        ]
        if isKatakanaSFX || (shape == .floating && latinSFX.contains(orig.uppercased())) {
            return ClassifiedStyle(
                role: .sfx,
                emphasis: .boldUppercase,
                alignment: .center,
                outline: .comicStroke,
                skipOverlay: true
            )
        }

        // Shout / Combat scream (only true spiky shouts, doubled exclamation, or clearly large exclamation — never casual single "!" dialogue!)
        if shape == .spiky
            || trans.contains("!!")
            || ((trans.contains("?!") || trans.contains("!?")) && relativeScale >= 1.12)
            || (relativeScale >= 1.55 && (trans.hasSuffix("!") || orig.hasSuffix("!") || orig.hasSuffix("！"))) {
            return ClassifiedStyle(
                role: .shout,
                emphasis: .boldUppercase,
                alignment: .center,
                outline: shape == .floating ? .comicStroke : .none,
                skipOverlay: false
            )
        }

        // Horror / Dark sinister bubble (require menacing/eerie cues or dramatic scale; do not force every dark flashback to horror)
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

        // Thought / Whisper (cloud balloons, explicit parentheses, or genuinely tiny whispered text — never ordinary small dialogue!)
        if shape == .cloud
            || (orig.hasPrefix("(") && orig.hasSuffix(")"))
            || (orig.hasPrefix("（") && orig.hasSuffix("）"))
            || (relativeScale <= 0.68 && shape != .rectBox) {
            return ClassifiedStyle(
                role: .thought,
                emphasis: .italic,
                alignment: .center,
                outline: shape == .floating ? .subtleHalo : .none,
                skipOverlay: false
            )
        }

        // Narration / Editorial square box
        if shape == .rectBox || (shape == .roundedRect && trans.count > 75 && !trans.contains("!") && !trans.contains("?")) {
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

    /// Assigns `MangaFontRole` and `MangaTextEmphasis` locally from bubble geometry & punctuation when using On-Device Local AI NMT
    /// (`shape == .spiky -> .shout`, `.cloud -> .thought`, `.rectBox -> .narration`, `!`/`?!` + large scale -> `.bold`, else `.dialogue`).
    static func classifyLocalNMT(
        originalText: String,
        translatedText: String,
        shape: MangaBubbleShape,
        bgLuminance: Double,
        bgConfidence: Double,
        relativeScale: Double
    ) -> ClassifiedStyle {
        var base = classify(
            originalText: originalText,
            translatedText: translatedText,
            shape: shape,
            bgLuminance: bgLuminance,
            bgConfidence: bgConfidence,
            relativeScale: relativeScale
        )
        if base.skipOverlay || base.role == .sfx || base.role == .system {
            return base
        }
        let orig = originalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trans = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasExclaim = trans.contains("!") || trans.contains("?!") || trans.contains("!?")
            || orig.contains("!") || orig.contains("！")

        switch shape {
        case .spiky:
            base.role = .shout
            base.emphasis = .bold
        case .cloud:
            base.role = .thought
        case .rectBox:
            base.role = .narration
        case .oval, .roundedRect, .floating:
            if hasExclaim && relativeScale >= 1.15 {
                if trans.contains("!!") || relativeScale >= 1.45 {
                    base.role = .shout
                } else if base.role != .horror && base.role != .cute {
                    base.role = .dialogue
                }
                base.emphasis = .bold
            } else if base.role != .horror && base.role != .cute && base.role != .thought {
                base.role = .dialogue
            }
        }
        return base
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
                        let wrongStr = String(wrong)
                        let rightStr = String(right)
                        let hasNoSpaceCJK = wrongStr.unicodeScalars.contains { s in
                            let v = s.value
                            return (0x3040...0x30FF).contains(v)
                                || (0x3400...0x4DBF).contains(v)
                                || (0x4E00...0x9FFF).contains(v)
                        }
                        if hasNoSpaceCJK {
                            out = out.replacingOccurrences(of: wrongStr, with: rightStr, options: [.caseInsensitive])
                        } else {
                            let escaped = NSRegularExpression.escapedPattern(for: wrongStr)
                            let startsWord = wrongStr.first.map { $0.isLetter || $0.isNumber } ?? false
                            let endsWord = wrongStr.last.map { $0.isLetter || $0.isNumber } ?? false
                            let prefix = startsWord ? #"(?<![\p{L}\p{N}_])"# : ""
                            let suffix = endsWord ? #"(?![\p{L}\p{N}_])"# : ""
                            if let rx = try? NSRegularExpression(pattern: "\(prefix)\(escaped)\(suffix)", options: [.caseInsensitive, .useUnicodeWordBoundaries]) {
                                let template = NSRegularExpression.escapedTemplate(for: rightStr)
                                let range = NSRange(location: 0, length: (out as NSString).length)
                                out = rx.stringByReplacingMatches(in: out, options: [], range: range, withTemplate: template)
                            } else {
                                out = out.replacingOccurrences(of: wrongStr, with: rightStr, options: [.caseInsensitive])
                            }
                        }
                    }
                    break
                }
            }
        }
        return out
    }
}

/// CoreText binary-search speech-bubble typesetter with contour-aware Knuth-Plass DP line breaking
/// (exact Vietnamese diacritic height, zero border clipping, 5.5pt floor, zero mid-word splitting, cached at 120fps).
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

    static func balanceLines(
        _ text: String,
        maxWidth: CGFloat,
        font: UIFont,
        lineSpacing: CGFloat = 1.2,
        contourWidths: [Double]? = nil
    ) -> String {
        guard !text.contains("\n"), maxWidth > 24 else { return text }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count >= 3, words.count <= 28 else { return text }

        if contourWidths == nil {
            let singleAttrs: [NSAttributedString.Key: Any] = [.font: font]
            let fullW = (text as NSString).size(withAttributes: singleAttrs).width

            if fullW > maxWidth * 1.04 && fullW <= maxWidth * 1.92 && words.count <= 18 {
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

            if fullW > maxWidth * 1.92 && fullW <= maxWidth * 2.85 && words.count >= 5 && words.count <= 18 {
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

        return dpWrapLines(
            words: words,
            font: font,
            maxWidth: maxWidth,
            contourWidths: contourWidths,
            maxLines: min(words.count, 8)
        ) ?? text
    }

    private static func sampledContourFraction(at normalizedY: Double, contourWidths: [Double]?, isOvalFallback: Bool) -> Double {
        let clampedY = min(0.86, max(0.14, normalizedY))
        if let contour = contourWidths, !contour.isEmpty {
            let scaled = clampedY * Double(max(0, contour.count - 1))
            let lo = min(contour.count - 1, max(0, Int(floor(scaled))))
            let hi = min(contour.count - 1, lo + 1)
            let t = scaled - Double(lo)
            let v = contour[lo] * (1.0 - t) + contour[hi] * t
            return min(1.0, max(0.40, v))
        }
        if isOvalFallback {
            let dy = 2.0 * clampedY - 1.0
            return min(1.0, max(0.58, sqrt(max(0.15, 1.0 - dy * dy * 0.42))))
        }
        return 1.0
    }

    /// Knuth-Plass DP balanced line breaking constrained to the balloon's vertical width profile.
    private static func dpWrapLines(
        words: [String],
        font: UIFont,
        maxWidth: CGFloat,
        contourWidths: [Double]?,
        maxLines: Int
    ) -> String? {
        let n = words.count
        guard n >= 2, maxLines >= 1 else { return nil }
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let wordWidths = words.map { ($0 as NSString).size(withAttributes: attrs).width }
        let spaceW = (" " as NSString).size(withAttributes: attrs).width

        func spanWidth(_ i: Int, _ j: Int) -> CGFloat {
            var total: CGFloat = 0
            for idx in i..<j {
                total += wordWidths[idx]
            }
            if j - i > 1 {
                total += spaceW * CGFloat(j - i - 1)
            }
            return total
        }

        let centerFrac = sampledContourFraction(at: 0.5, contourWidths: contourWidths, isOvalFallback: contourWidths != nil)
        let fullW = spanWidth(0, n)
        if fullW <= (maxWidth - 2.0) * CGFloat(centerFrac) {
            return words.joined(separator: " ")
        }

        let lowerK = 2
        let upperK = max(lowerK, min(maxLines, n))
        var overallBestLines: [String]? = nil
        var overallBestScore = Double.greatestFiniteMagnitude

        for k in lowerK...upperK {
            let caps: [CGFloat] = (0..<k).map { row in
                let normY = (Double(row) + 0.5) / Double(k)
                let frac = sampledContourFraction(at: normY, contourWidths: contourWidths, isOvalFallback: true)
                return max(12.0, (maxWidth - 2.0) * CGFloat(frac))
            }

            // dp[row][j] = min cost to place first `j` words onto `row` lines
            var dp = Array(repeating: Array(repeating: Double.infinity, count: n + 1), count: k + 1)
            var back = Array(repeating: Array(repeating: -1, count: n + 1), count: k + 1)
            dp[0][0] = 0

            for row in 1...k {
                let cap = caps[row - 1]
                for i in (row - 1)..<n where dp[row - 1][i].isFinite {
                    var runningW: CGFloat = 0
                    for j in (i + 1)...n {
                        if j > i + 1 { runningW += spaceW }
                        runningW += wordWidths[j - 1]
                        guard runningW <= cap else { break }
                        let slackRatio = Double(cap - runningW) / Double(max(1.0, cap))
                        var pen = slackRatio * slackRatio
                        if row == k && (j - i) == 1 && k >= 2 && runningW < cap * 0.36 {
                            pen += 0.22 // Discourage orphan 1-short-word trailing line
                        }
                        let candidate = dp[row - 1][i] + pen
                        if candidate < dp[row][j] {
                            dp[row][j] = candidate
                            back[row][j] = i
                        }
                    }
                }
            }

            if dp[k][n].isFinite {
                // Favor compact line count while honoring contour fit
                let adjusted = dp[k][n] + Double(k - lowerK) * 0.10
                if adjusted < overallBestScore {
                    overallBestScore = adjusted
                    var splits: [String] = []
                    splits.reserveCapacity(k)
                    var curJ = n
                    for row in stride(from: k, through: 1, by: -1) {
                        let prevI = back[row][curJ]
                        guard prevI >= 0, prevI < curJ else {
                            splits.removeAll()
                            break
                        }
                        splits.append(words[prevI..<curJ].joined(separator: " "))
                        curJ = prevI
                    }
                    if splits.count == k {
                        overallBestLines = splits.reversed()
                    }
                }
            }
        }

        return overallBestLines?.joined(separator: "\n")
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
        supportsUppercaseVN: Bool,
        contourWidths: [Double]? = nil
    ) -> FitResult {
        let shouldUpper = (emphasis == .uppercase || emphasis == .boldUppercase || isAllCapsFont) && supportsUppercaseVN
        let rawDisplay = shouldUpper ? text.uppercased(with: Locale(identifier: "vi_VN")) : text

        let qw = Int((boxSize.width / 4.0).rounded()) * 4
        let qh = Int((boxSize.height / 4.0).rounded()) * 4
        let contourTag = contourWidths?.map { String(Int(($0 * 100).rounded())) }.joined(separator: ",") ?? "none"
        let cacheKey = "\(bubbleID)|\(qw)x\(qh)|\(postScriptName ?? role.rawValue)|\(emphasis.rawValue)|\(Int((fontScale * 100).rounded()))|\(shouldUpper ? 1 : 0)|\(rawDisplay.count)|\(contourTag)"
        fitCache.lock.lock()
        if let hit = fitCache.entries[cacheKey] {
            fitCache.lock.unlock()
            return hit
        }
        fitCache.lock.unlock()

        // Oval balloons narrow horizontally near top/bottom — CoreText uses tight safe inset so rendered SwiftUI text
        // never overflows curved corners and honors narrow-bubble invariants.
        let insetXFactor: CGFloat = (shape == .oval) ? 0.11 : 0.05
        let insetYFactor: CGFloat = (shape == .oval) ? 0.08 : 0.05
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

        let effectiveContour: [Double]? = (contourWidths?.isEmpty == false)
            ? contourWidths
            : (shape == .oval ? [0.64, 0.76, 0.86, 0.94, 0.98, 0.98, 0.94, 0.86, 0.76, 0.64] : nil)

        for _ in 0..<9 {
            let mid = (low + high) * 0.5
            let uiFont = CustomFontManager.comicUIFont(postScriptName: postScriptName, size: mid, emphasis: emphasis, role: role)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: uiFont,
                .paragraphStyle: para
            ]

            let wordSize = (longestWord as NSString).size(withAttributes: attrs)
            let wordFits = wordSize.width <= innerW + 1.0 || mid <= 6.0

            let dpCandidate = (!rawDisplay.contains("\n") && words.count >= 2 && words.count <= 28 && contourWidths != nil)
                ? dpWrapLines(words: words, font: uiFont, maxWidth: innerW, contourWidths: effectiveContour, maxLines: min(words.count, max(2, Int(floor(innerH / max(1.0, uiFont.lineHeight * 1.16))))))
                : nil
            let measuredSource = dpCandidate ?? rawDisplay
            let rect = (measuredSource as NSString).boundingRect(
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

        // Contour-aware DP balanced wrapping (re-checked strictly against innerW / innerH so it never causes overflow)
        let fittedFont = CustomFontManager.comicUIFont(postScriptName: postScriptName, size: verifiedSize, emphasis: emphasis, role: role)
        var finalText = rawDisplay
        let candidateBalanced: String = {
            if let contourWidths, !contourWidths.isEmpty,
               let dp = dpWrapLines(words: words, font: fittedFont, maxWidth: innerW, contourWidths: contourWidths, maxLines: min(words.count, 8)) {
                return dp
            }
            return balanceLines(rawDisplay, maxWidth: innerW, font: fittedFont, contourWidths: contourWidths)
        }()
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
    var lastErrorMessage: String? = nil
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
            self.diskURL = dir.appendingPathComponent("phrase-memory-v2.json")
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

    private func key(text: String, targetLang: String, scope: String = "default") -> String? {
        let norm = Self.normalize(text)
        guard !norm.isEmpty, norm.count <= 180 else { return nil }
        return "\(scope)|\(targetLang)|\(norm)"
    }

    func lookup(text: String, targetLang: String, scope: String = "default") -> PhraseEntry? {
        loadIfNeeded()
        guard let k = key(text: text, targetLang: targetLang, scope: scope), let hit = entries[k] else { return nil }
        return hit
    }

    func lookupMany(texts: [String], targetLang: String, scope: String = "default") -> [String: PhraseEntry] {
        loadIfNeeded()
        var out: [String: PhraseEntry] = [:]
        out.reserveCapacity(texts.count)
        for text in texts {
            let norm = Self.normalize(text)
            guard !norm.isEmpty, norm.count <= 180 else { continue }
            if let hit = entries["\(scope)|\(targetLang)|\(norm)"] {
                out[norm] = hit
            }
        }
        return out
    }

    func store(text: String, targetLang: String, scope: String = "default", entry: PhraseEntry) {
        loadIfNeeded()
        guard let k = key(text: text, targetLang: targetLang, scope: scope) else { return }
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

    func storeMany(_ pairs: [(String, PhraseEntry)], targetLang: String, scope: String = "default") {
        guard !pairs.isEmpty else { return }
        loadIfNeeded()
        for (text, entry) in pairs {
            guard let k = key(text: text, targetLang: targetLang, scope: scope) else { continue }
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

    // Decoupled concurrency pools: ANE-friendly max 2 concurrent OCR jobs (prevents thermal/RAM spikes with 2-pass CJK rescue) + HTTP/2 concurrent AI waves
    private let maxOCRJobs = 2
    private var activeOCRJobs = 0
    private var ocrWaiters: [CheckedContinuation<Void, Never>] = []

    private let maxAIJobs = 10
    private var activeAIJobs = 0
    private var aiWaiters: [CheckedContinuation<Void, Never>] = []

    private func recordSeriesScript(_ script: MangaSourceLanguage, for seriesTitle: String) {
        guard !seriesTitle.isEmpty, script != .auto else { return }
        if let existing = detectedSeriesScript[seriesTitle] {
            // Cover pages & SFX often contain English or Kanji-only titles —
            // always allow genuine CJK (`.ja`/`.ko`/`.zh`) to override `.en`, and allow `.ja`/`.ko` to override `.zh`!
            if existing == .en && script.isCJK {
                detectedSeriesScript[seriesTitle] = script
            } else if existing == .zh && (script == .ja || script == .ko) {
                detectedSeriesScript[seriesTitle] = script
            }
            return
        }
        // Never permanently lock `.en` from a single sparse page; only cache strong CJK/Cyrillic detections immediately.
        if script != .en {
            detectedSeriesScript[seriesTitle] = script
        }
    }

    private nonisolated static func phraseMemoryScope(
        backend: MangaTranslateBackend,
        seriesKey: String,
        contextDigest: String
    ) -> String {
        let normSeries = seriesKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let seriesDigest = normSeries.isEmpty ? "noseries" : String(StableHash.sha256Hex(of: normSeries).prefix(12))
        return "\(backend.rawValue)|\(seriesDigest)|\(contextDigest)"
    }

    private nonisolated static func computeMaxCharBudget(appearance: MangaBubbleAppearance, isVertical: Bool) -> Int {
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
        detectedSeriesScript.removeAll()
        try? FileManager.default.removeItem(at: cacheRoot.appendingPathComponent("\(key).json"))
    }

    func clearSeriesHistory(seriesKey: String) {
        recentSeriesPairs.removeValue(forKey: seriesKey)
        detectedSeriesScript.removeValue(forKey: seriesKey)
        Task { await StoryMangaPhraseCache.shared.clear(storyKey: seriesKey) }
    }

    func clearAllCache() {
        memoryCache.removeAll()
        lruOrder.removeAll()
        recentSeriesPairs.removeAll()
        detectedSeriesScript.removeAll()
        for t in inFlight.values { t.cancel() }
        inFlight.removeAll()
        Task {
            await StoryMangaPhraseCache.shared.clearAll()
            await MangaPhraseMemoryCache.shared.clear()
        }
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
        image: UIImage? = nil,
        decodedPage: DecodedMangaPage? = nil,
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
        aiConfig: AIGatewayConfig?,
        colabOCRServerURL: String = "",
        maskStyle: MangaMaskStyle = .tightTextFit,
        maskBorderPaddingPx: Double = 1.5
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
        let activeOCREngineMode = MangaOCREngineMode.current
        let task = Task<([TranslatedBubble], MangaSourceLanguage?), Error> {
            // Stage 1: V2 Dialogue-Only Detector (Sliding-window 4096px on tall strips + Vision/PP-OCRv6 + SFX skip)
            await self.acquireOCRSlot()
            let ocrResult: (detected: [(cluster: MangaClusteredBubble, appearance: MangaBubbleAppearance, patchRect: CGRect?)], detectedScript: MangaSourceLanguage?)
            do {
                try Task.checkCancellation()
                ocrResult = try await Task.detached(priority: .userInitiated) {
                    let resolvedPage: DecodedMangaPage? = {
                        if let decodedPage { return decodedPage }
                        if let image { return DecodedMangaPage(singleUIImage: image) }
                        return nil
                    }()
                    guard let resolvedPage else { return ([], nil) }
                    let rawDetected = await MangaDialogueDetectorV2.detectAndRecognize(
                        decodedPage: resolvedPage,
                        speed: ocrSpeed,
                        sourceLanguage: effectiveLang,
                        isRTLPage: isRTLPage,
                        colabServerURL: colabOCRServerURL,
                        ocrEngineMode: activeOCREngineMode
                    )
                    guard !rawDetected.isEmpty else { return ([], nil) }
                    let scriptBlocks = rawDetected.map { MangaBubbleOCRBlock(rect: $0.cluster.rect, text: $0.cluster.text) }
                    let script = (sourceLanguage == .auto) ? Self.detectDominantScript(from: scriptBlocks) : nil
                    var mapped: [(MangaClusteredBubble, MangaBubbleAppearance, CGRect?)] = []
                    mapped.reserveCapacity(rawDetected.count)
                    for (idx, item) in rawDetected.enumerated() {
                        let enclosed = (item.appearance.shape == .floating) ? false : (item.appearance.isEnclosedBalloon ?? true)
                        var pRect: CGRect? = nil
                        if let patch = MangaCleanerV2.generatePatch(
                            pagePixelWidth: resolvedPage.pixelWidth,
                            pagePixelHeight: resolvedPage.pixelHeight,
                            cropNormalized: { resolvedPage.cropCGImage(normalizedRect: $0) },
                            ocrRect: item.appearance.ocrRect,
                            lineRects: item.cluster.lineRects,
                            style: maskStyle,
                            paddingPx: maskBorderPaddingPx,
                            isEnclosedBalloon: enclosed,
                            bgR: item.appearance.bgR,
                            bgG: item.appearance.bgG,
                            bgB: item.appearance.bgB,
                            bg2R: item.appearance.bg2R,
                            bg2G: item.appearance.bg2G,
                            bg2B: item.appearance.bg2B,
                            fgDark: item.appearance.fgDark
                        ) {
                            pRect = patch.patchRect
                            MangaCleanedPatchStore.shared.store(
                                patch.image,
                                patchRect: patch.patchRect,
                                pageKey: pageKey,
                                bubbleID: "\(key)-\(idx)",
                                style: maskStyle,
                                paddingPx: maskBorderPaddingPx
                            )
                        }
                        mapped.append((item.cluster, item.appearance, pRect))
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

            // Stage 2: Compact Numbered Multi-Bubble Translation (or Direct Clean Segments for Local AI NMT) + Story Phrase Cache
            await self.acquireAISlot()
            defer { Task { await self.releaseAISlot() } }
            try Task.checkCancellation()

            var bubbles: [TranslatedBubble] = []
            bubbles.reserveCapacity(detected.count)

            func buildTranslatedBubble(
                idx: Int,
                item: (cluster: MangaClusteredBubble, appearance: MangaBubbleAppearance, patchRect: CGRect?),
                translatedText: String,
                role: MangaFontRole,
                customFontID: String?,
                emphasis: MangaTextEmphasis,
                alignment: MangaTextAlign,
                outline: MangaOutlineStyle
            ) -> TranslatedBubble {
                TranslatedBubble(
                    id: "\(key)-\(idx)",
                    rect: item.appearance.maskRect,
                    ocrRect: item.appearance.ocrRect,
                    textRect: item.appearance.textRect,
                    lineRects: item.cluster.lineRects,
                    originalText: item.cluster.text,
                    translatedText: translatedText,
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
                    role: role,
                    customFontID: customFontID,
                    emphasis: emphasis,
                    alignment: alignment,
                    outline: outline,
                    originalFontProfile: item.appearance.originalFontProfile,
                    lineBgHexes: item.appearance.lineBgHexes,
                    isEnclosedBalloon: item.appearance.isEnclosedBalloon,
                    contourWidths: item.appearance.contourWidths,
                    opticalCenterX: item.appearance.opticalCenterX,
                    opticalCenterY: item.appearance.opticalCenterY,
                    fgR: item.appearance.fgR,
                    fgG: item.appearance.fgG,
                    fgB: item.appearance.fgB,
                    patchRect: item.patchRect,
                    originalRelativeScale: item.cluster.relativeScale
                )
            }

            let phraseScope = Self.phraseMemoryScope(backend: backend, seriesKey: seriesKey, contextDigest: ctxDigest)
            switch backend {
            case .aiGateway:
                let isLocalNMT = (aiConfig?.provider == .localOnDevice)
                let rawTexts = detected.map(\.cluster.text)
                let storyHits = await StoryMangaPhraseCache.shared.lookup(
                    storyKey: "\(seriesKey)|\(ctxDigest)",
                    targetLang: targetLanguage.code,
                    texts: rawTexts
                )
                let phraseHits = await MangaPhraseMemoryCache.shared.lookupMany(
                    texts: rawTexts,
                    targetLang: targetLanguage.code,
                    scope: phraseScope
                )

                var cachedStrings: [Int: String] = [:]
                var uncachedIndices: [Int] = []
                uncachedIndices.reserveCapacity(detected.count)
                for (idx, item) in detected.enumerated() {
                    let normKey = MangaPhraseMemoryCache.normalize(item.cluster.text)
                    if let sHit = storyHits[normKey] {
                        cachedStrings[idx] = sHit
                    } else if let gHit = phraseHits[normKey] {
                        cachedStrings[idx] = gHit.translated
                    } else {
                        uncachedIndices.append(idx)
                    }
                }

                var translatedByOrigIdx: [Int: String] = [:]
                var aiRoleByOrigIdx: [Int: MangaFontRole] = [:]
                var aiFontByOrigIdx: [Int: String] = [:]
                if !uncachedIndices.isEmpty {
                    let batchTexts = uncachedIndices.map { detected[$0].cluster.text }
                    let batchHints = uncachedIndices.map { i -> String in
                        let it = detected[i]
                        let isFloat = (it.appearance.shape == .floating) || (it.appearance.isEnclosedBalloon == false)
                        let tag = isFloat ? "nền" : "khung"
                        let budget = Self.computeMaxCharBudget(appearance: it.appearance, isVertical: it.cluster.isVertical)
                        return "(\(tag), ~\(budget)kt)"
                    }
                    let tagged = try await Self.translateWithCompactPrompt(
                        texts: batchTexts,
                        seriesTitle: seriesTitle,
                        targetLangName: targetLanguage.aiName,
                        storyContext: storyContext,
                        previousPairs: prevPairs,
                        customFontHints: customFontHints,
                        aiConfig: aiConfig,
                        bubbleHints: batchHints
                    )
                    for (localPos, origIdx) in uncachedIndices.enumerated() {
                        if let val = tagged[localPos + 1] {
                            translatedByOrigIdx[origIdx] = val.text
                            if let r = val.role { aiRoleByOrigIdx[origIdx] = r }
                            if let fid = val.customFontID { aiFontByOrigIdx[origIdx] = fid }
                        }
                    }
                }

                let missingIndices = uncachedIndices.filter { idx in
                    (translatedByOrigIdx[idx] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
                var googleFallbackIndices = Set<Int>()
                if !missingIndices.isEmpty {
                    let missingTexts = missingIndices.map { detected[$0].cluster.text }
                    if let gTranslations = try? await NonAITranslator.translateGoogleWeb(
                        missingTexts,
                        targetLang: targetLanguage.code
                    ) {
                        for (pos, idx) in missingIndices.enumerated() where pos < gTranslations.count {
                            let trimmed = gTranslations[pos].trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                translatedByOrigIdx[idx] = trimmed
                                googleFallbackIndices.insert(idx)
                            }
                        }
                    }
                }

                var newPhrasesToStore: [(String, MangaPhraseMemoryCache.PhraseEntry)] = []
                var storyPairsToStore: [(original: String, translated: String)] = []
                newPhrasesToStore.reserveCapacity(uncachedIndices.count)
                storyPairsToStore.reserveCapacity(uncachedIndices.count)
                let validCustomFontIDs = Set(customFontHints.map(\.id))

                for (idx, item) in detected.enumerated() {
                    let bgLum = RelativeLuminance.value(r: item.appearance.bgR, g: item.appearance.bgG, b: item.appearance.bgB)
                    var rawChoice = item.cluster.text
                    if let c = cachedStrings[idx] {
                        rawChoice = c
                    } else if let t = translatedByOrigIdx[idx] {
                        rawChoice = t
                    }
                    let fixedTrans = MangaBubbleStyleClassifier.applyCharacterFixRules(
                        rawChoice,
                        context: storyContext
                    )
                    let styled: MangaBubbleStyleClassifier.ClassifiedStyle = isLocalNMT
                        ? MangaBubbleStyleClassifier.classifyLocalNMT(
                            originalText: item.cluster.text,
                            translatedText: fixedTrans,
                            shape: item.appearance.shape,
                            bgLuminance: bgLum,
                            bgConfidence: item.appearance.confidence,
                            relativeScale: item.cluster.relativeScale
                        )
                        : MangaBubbleStyleClassifier.classify(
                            originalText: item.cluster.text,
                            translatedText: fixedTrans,
                            shape: item.appearance.shape,
                            bgLuminance: bgLum,
                            bgConfidence: item.appearance.confidence,
                            relativeScale: item.cluster.relativeScale
                        )
                    if styled.skipOverlay || aiRoleByOrigIdx[idx] == .sfx || fixedTrans.uppercased() == "SKIP" { continue }
                    let reconciled: MangaBubbleStyleClassifier.ClassifiedStyle = {
                        if let aiRole = aiRoleByOrigIdx[idx] {
                            return MangaBubbleStyleClassifier.reconcileAIRole(
                                aiRole: aiRole,
                                aiEmphasis: aiRole == .dialogue ? .normal : styled.emphasis,
                                aiOutline: (aiRole == .dialogue && item.appearance.shape != .floating) ? .none : styled.outline,
                                aiAlignment: styled.alignment,
                                originalText: item.cluster.text,
                                translatedText: fixedTrans,
                                shape: item.appearance.shape,
                                bgLuminance: bgLum,
                                bgConfidence: item.appearance.confidence,
                                relativeScale: item.cluster.relativeScale
                            )
                        }
                        return styled
                    }()
                    if reconciled.skipOverlay || reconciled.role == .sfx { continue }
                    let finalRole: MangaFontRole = reconciled.role
                    let resolvedFontID: String? = {
                        if let fid = aiFontByOrigIdx[idx], validCustomFontIDs.contains(fid) {
                            return fid
                        }
                        return nil
                    }()
                    let finalEmphasis: MangaTextEmphasis = {
                        if finalRole == .shout && reconciled.emphasis == .normal { return .bold }
                        return reconciled.emphasis
                    }()
                    let finalOutline: MangaOutlineStyle = reconciled.outline
                    // Never save Google-fallback translations under backend = aiGateway!
                    if cachedStrings[idx] == nil
                        && !googleFallbackIndices.contains(idx)
                        && translatedByOrigIdx[idx] != nil
                        && fixedTrans != item.cluster.text
                        && item.cluster.text.count <= 96 {
                        storyPairsToStore.append((item.cluster.text, fixedTrans))
                        newPhrasesToStore.append((
                            item.cluster.text,
                            MangaPhraseMemoryCache.PhraseEntry(
                                translated: fixedTrans,
                                role: finalRole,
                                emphasis: finalEmphasis,
                                alignment: reconciled.alignment,
                                outline: finalOutline
                            )
                        ))
                    }
                    bubbles.append(buildTranslatedBubble(
                        idx: idx,
                        item: item,
                        translatedText: fixedTrans,
                        role: finalRole,
                        customFontID: resolvedFontID,
                        emphasis: finalEmphasis,
                        alignment: reconciled.alignment,
                        outline: finalOutline
                    ))
                }
                if !newPhrasesToStore.isEmpty {
                    await MangaPhraseMemoryCache.shared.storeMany(newPhrasesToStore, targetLang: targetLanguage.code, scope: phraseScope)
                }
                if !storyPairsToStore.isEmpty {
                    await StoryMangaPhraseCache.shared.storeMany(storyPairsToStore, storyKey: "\(seriesKey)|\(ctxDigest)", targetLang: targetLanguage.code)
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
                    let safeRole: MangaFontRole = styled.role
                    bubbles.append(buildTranslatedBubble(
                        idx: idx,
                        item: item,
                        translatedText: finalTrans,
                        role: safeRole,
                        customFontID: nil,
                        emphasis: styled.emphasis,
                        alignment: styled.alignment,
                        outline: styled.outline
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
            let nonTrivial = result.filter { $0.role != .sfx && $0.originalText.count >= 4 }
            let untranslatedCount = nonTrivial.filter {
                $0.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(
                    $0.originalText.trimmingCharacters(in: .whitespacesAndNewlines)
                ) == .orderedSame
            }.count
            let isLikelyUntranslatedFallback = !nonTrivial.isEmpty && untranslatedCount > 0 && untranslatedCount * 4 >= nonTrivial.count
            if !isLikelyUntranslatedFallback {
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
        let patchRect: CGRect?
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

    private struct TurboWaveResult: Sendable {
        let items: [TurboWaveItemResult]
        let errorMessage: String?
    }

    private nonisolated static func translateWithCompactPrompt(
        texts: [String],
        seriesTitle: String,
        targetLangName: String,
        storyContext: StoryAIContext?,
        previousPairs: [(String, String)],
        customFontHints: [(id: String, role: String, name: String)] = [],
        aiConfig: AIGatewayConfig?,
        bubbleHints: [String] = []
    ) async throws -> [Int: MangaTranslatorV2.TaggedLineResult] {
        guard !texts.isEmpty else { return [:] }

        // Semantic Local AI NMT Routing: NEVER wrap bubble texts in `[1|dialogue]` / `(oval, light_bg)` LLM prompts!
        // Send clean bubble segments directly to `AIGatewayClient.shared.translate` and assign `MangaFontRole` + `emphasis` locally.
        if let cfg = aiConfig, cfg.provider == .localOnDevice {
            let cleanBubbleTexts = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let effectiveContext = storyContext ?? StoryAIContext(storyID: seriesTitle)
            let translatedSegments = try await AIGatewayClient.shared.translate(
                segments: cleanBubbleTexts,
                context: effectiveContext,
                using: cfg,
                targetLanguageName: targetLangName
            )
            var localOut: [Int: MangaTranslatorV2.TaggedLineResult] = [:]
            for (idx, seg) in translatedSegments.enumerated() {
                let cleaned = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    localOut[idx + 1] = MangaTranslatorV2.TaggedLineResult(text: cleaned, role: nil, customFontID: nil)
                }
            }
            return localOut
        }

        var rulesText = ""
        if let ctx = storyContext {
            var pieces: [String] = []
            if !ctx.storySynopsis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pieces.append("Bối cảnh truyện: \(ctx.storySynopsis.prefix(480))")
            }
            if !ctx.genrePrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pieces.append("Thể loại/văn phong: \(ctx.genrePrompt.prefix(240))")
            }
            if !ctx.pronounRules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pieces.append("Quy tắc xưng hô: \(ctx.pronounRules.prefix(320))")
            }
            if !ctx.glossaryEntries.isEmpty {
                let entries = ctx.glossaryEntries.prefix(40).map { e in
                    let pron = e.pronoun.trimmingCharacters(in: .whitespacesAndNewlines)
                    return pron.isEmpty ? "\(e.original)=\(e.translated)" : "\(e.original)=\(e.translated) (\(pron))"
                }.joined(separator: "; ")
                pieces.append("Bảng tên & thuật ngữ: \(entries)")
            }
            if !ctx.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pieces.append("Chỉ thị thêm: \(ctx.customPrompt.prefix(280))")
            }
            let negList = ctx.negative.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if !negList.isEmpty {
                pieces.append("TRÁNH / Cấm dùng: \(negList.prefix(20).joined(separator: ", "))")
            }
            if !pieces.isEmpty {
                rulesText = "\n" + pieces.joined(separator: "\n")
            }
        }
        let fontHintText: String = {
            guard !customFontHints.isEmpty else { return "" }
            let list = customFontHints.prefix(12).map { "\($0.id)(\($0.role):\($0.name))" }.joined(separator: ", ")
            return "\nFont tùy chỉnh có sẵn (có thể gắn sau role): \(list)"
        }()
        let historyText: String = previousPairs.isEmpty ? "" : "\nThoại trang trước:\n" + previousPairs.suffix(6).map { "\($0.0) -> \($0.1)" }.joined(separator: "\n")
        let system = """
        Bạn là biên dịch viên truyện tranh chuyên nghiệp. Dịch các câu thoại của "\(seriesTitle)" sang \(targetLangName) thật tự nhiên, súc tích, đúng cảm xúc, thể loại và mối quan hệ nhân vật.
        Quy tắc bắt buộc:
        - Văn phong nói tự nhiên như bản dịch truyện chất lượng cao; tránh dịch máy (MTL) hoặc Hán-Việt cứng nhắc (vd: "ngươi làm cái gì vậy a", "tên khốn kiếp đó thật là...").
        - Chọn đại từ xưng hô phù hợp thể loại và quan hệ (không dùng "Tôi/Bạn" máy móc trong tiên hiệp/kiếm hiệp, không dùng "Ta/Ngươi" gượng gạo trong đời thường/tình cảm hiện đại).
        - Tự sửa lỗi OCR nhẹ, ký tự rác hoặc chữ bị tách rời. Chuyển chữ OCR tiếng Anh VIẾT HOA TOÀN BỘ sang kiểu viết câu tự nhiên (trừ khi gào thét, tên chiêu thức hoặc tiêu đề).
        - Mỗi bong bóng viết gọn trên MỘT DÒNG duy nhất (không tự chèn ký tự xuống dòng), giữ độ dài gần gợi ý ~Nkt (số ký tự), phân biệt (khung) thoại trong bóng với (nền) chữ nổi/dẫn chuyện ngoài nền.
        - KHÔNG dịch tiếng động SFX thuần túy (vd: ざ, キャハハ, ドキ, VDA, BAM...) và KHÔNG dịch các từ tượng thanh/rên/thở vô nghĩa đơn lẻ (vd: mm, uog, hmm, aaaa, agh, ahh, hh, uh, ngh, ん, あっ, 음, 嗯...); khi gặp hãy trả về `[N|skip] SKIP` để giữ nguyên bản gốc trên tranh.
        \(rulesText)\(fontHintText)\(historyText)
        CHỈ trả về đúng định dạng `[N|role] bản dịch` (role: dialogue|shout|thought|narration|whisper|handwritten|cute|system|horror|skip), không lặp lại gợi ý (khung)/(nền)/~Nkt, không giải thích thêm. Ví dụ:
        [1|dialogue] Đợi đã, chuyện này không giống những gì cậu nói!
        [2|narration] Tại Đế Võ Đại Lục lưu truyền một truyền thuyết cổ xưa.
        [3|skip] SKIP
        """
        let user = texts.enumerated().map { idx, txt in
            let hint = (idx < bubbleHints.count && !bubbleHints[idx].isEmpty) ? " \(bubbleHints[idx])" : ""
            return "[\(idx + 1)]\(hint) \(txt)"
        }.joined(separator: "\n")
        let raw = try await AIGatewayClient.shared.completePrompt(
            system: system,
            user: user,
            using: aiConfig,
            jsonMode: false,
            timeoutSeconds: 45,
            temperature: 0.45
        )
        return MangaTranslatorV2.parseTaggedNumberedResponse(raw, expectedCount: texts.count)
    }

    private nonisolated static func runTurboMegaWave(
        _ slice: [TurboWorkBubble],
        backend: MangaTranslateBackend,
        seriesTitle: String,
        storyKey: String,
        targetLangCode: String,
        targetLangName: String,
        storyContext: StoryAIContext?,
        customFontHints: [(id: String, role: String, name: String)],
        aiConfig: AIGatewayConfig?
    ) async -> TurboWaveResult {
        var waveOut: [TurboWaveItemResult] = []
        waveOut.reserveCapacity(slice.count)
        let validCustomFontIDs = Set(customFontHints.map(\.id))

        switch backend {
        case .aiGateway:
            let isLocalNMT = (aiConfig?.provider == .localOnDevice)
            let texts = slice.map(\.cluster.text)
            let hints = slice.map { wb -> String in
                let isFloat = (wb.appearance.shape == .floating) || (wb.appearance.isEnclosedBalloon == false)
                let tag = isFloat ? "nền" : "khung"
                let budget = Self.computeMaxCharBudget(appearance: wb.appearance, isVertical: wb.cluster.isVertical)
                return "(\(tag), ~\(budget)kt)"
            }
            let parsed: [Int: MangaTranslatorV2.TaggedLineResult]
            do {
                parsed = try await translateWithCompactPrompt(
                    texts: texts,
                    seriesTitle: seriesTitle,
                    targetLangName: targetLangName,
                    storyContext: storyContext,
                    previousPairs: [],
                    customFontHints: customFontHints,
                    aiConfig: aiConfig,
                    bubbleHints: hints
                )
            } catch let gwErr as AIGatewayError {
                return TurboWaveResult(items: [], errorMessage: gwErr.hudText)
            } catch {
                if error is CancellationError {
                    return TurboWaveResult(items: [], errorMessage: nil)
                }
                return TurboWaveResult(items: [], errorMessage: error.localizedDescription)
            }

            let missingIndices = slice.indices.filter { parsed[$0 + 1] == nil }
            var googleByIdx: [Int: String] = [:]
            if !missingIndices.isEmpty {
                let missingTexts = missingIndices.map { slice[$0].cluster.text }
                if let gTrans = try? await NonAITranslator.translateGoogleWeb(missingTexts, targetLang: targetLangCode) {
                    for (pos, idx) in missingIndices.enumerated() where pos < gTrans.count {
                        let t = gTrans[pos].trimmingCharacters(in: .whitespacesAndNewlines)
                        if !t.isEmpty { googleByIdx[idx] = t }
                    }
                }
            }

            var phrasesToStore: [(String, MangaPhraseMemoryCache.PhraseEntry)] = []
            var storyPairs: [(original: String, translated: String)] = []
            phrasesToStore.reserveCapacity(slice.count)
            storyPairs.reserveCapacity(slice.count)

            for (idx, wb) in slice.enumerated() {
                let bgLum = RelativeLuminance.value(r: wb.appearance.bgR, g: wb.appearance.bgG, b: wb.appearance.bgB)
                let tagged = parsed[idx + 1]
                var rawCandidate = wb.cluster.text
                if let t = tagged?.text {
                    rawCandidate = t
                } else if let g = googleByIdx[idx] {
                    rawCandidate = g
                }
                let rawTrans = rawCandidate.trimmingCharacters(in: .whitespacesAndNewlines)
                let fixedTrans = MangaBubbleStyleClassifier.applyCharacterFixRules(
                    rawTrans.isEmpty ? wb.cluster.text : rawTrans,
                    context: storyContext
                )
                let styled: MangaBubbleStyleClassifier.ClassifiedStyle = isLocalNMT
                    ? MangaBubbleStyleClassifier.classifyLocalNMT(
                        originalText: wb.cluster.text,
                        translatedText: fixedTrans,
                        shape: wb.appearance.shape,
                        bgLuminance: bgLum,
                        bgConfidence: wb.appearance.confidence,
                        relativeScale: wb.cluster.relativeScale
                    )
                    : MangaBubbleStyleClassifier.classify(
                        originalText: wb.cluster.text,
                        translatedText: fixedTrans,
                        shape: wb.appearance.shape,
                        bgLuminance: bgLum,
                        bgConfidence: wb.appearance.confidence,
                        relativeScale: wb.cluster.relativeScale
                    )
                let reconciled: MangaBubbleStyleClassifier.ClassifiedStyle = {
                    if let aiRole = tagged?.role {
                        return MangaBubbleStyleClassifier.reconcileAIRole(
                            aiRole: aiRole,
                            aiEmphasis: aiRole == .dialogue ? .normal : styled.emphasis,
                            aiOutline: (aiRole == .dialogue && wb.appearance.shape != .floating) ? .none : styled.outline,
                            aiAlignment: styled.alignment,
                            originalText: wb.cluster.text,
                            translatedText: fixedTrans,
                            shape: wb.appearance.shape,
                            bgLuminance: bgLum,
                            bgConfidence: wb.appearance.confidence,
                            relativeScale: wb.cluster.relativeScale
                        )
                    }
                    return styled
                }()
                let role: MangaFontRole = reconciled.role
                let resolvedFontID: String? = {
                    if let fid = tagged?.customFontID, validCustomFontIDs.contains(fid) {
                        return fid
                    }
                    return nil
                }()
                let finalEmphasis: MangaTextEmphasis = (role == .shout && reconciled.emphasis == .normal) ? .bold : reconciled.emphasis
                // Never persist Google-fallback translations under backend = aiGateway!
                if tagged != nil && !rawTrans.isEmpty && rawTrans != wb.cluster.text && wb.cluster.text.count <= 96 {
                    storyPairs.append((wb.cluster.text, fixedTrans))
                    phrasesToStore.append((
                        wb.cluster.text,
                        MangaPhraseMemoryCache.PhraseEntry(
                            translated: fixedTrans,
                            role: role,
                            emphasis: finalEmphasis,
                            alignment: reconciled.alignment,
                            outline: reconciled.outline
                        )
                    ))
                }
                let shouldSkip = reconciled.skipOverlay || role == .sfx || fixedTrans.uppercased() == "SKIP"
                waveOut.append(TurboWaveItemResult(
                    pageArrayIdx: wb.pageArrayIdx,
                    bubbleIdx: wb.bubbleIdx,
                    resolved: TurboResolvedBubble(
                        translatedText: fixedTrans,
                        role: role,
                        customFontID: resolvedFontID,
                        emphasis: finalEmphasis,
                        alignment: reconciled.alignment,
                        outline: reconciled.outline,
                        skipOverlay: shouldSkip
                    )
                ))
            }
            let waveScope = Self.phraseMemoryScope(backend: backend, seriesKey: storyKey, contextDigest: Self.contextDigest(for: storyContext))
            if !phrasesToStore.isEmpty {
                await MangaPhraseMemoryCache.shared.storeMany(phrasesToStore, targetLang: targetLangCode, scope: waveScope)
            }
            if !storyPairs.isEmpty {
                await StoryMangaPhraseCache.shared.storeMany(storyPairs, storyKey: "\(storyKey)|\(Self.contextDigest(for: storyContext))", targetLang: targetLangCode)
            }

        case .googleFree:
            let texts = slice.map(\.cluster.text)
            let translatedTexts: [String]
            do {
                translatedTexts = try await NonAITranslator.translateGoogleWeb(texts, targetLang: targetLangCode)
            } catch let gwErr as AIGatewayError {
                return TurboWaveResult(items: [], errorMessage: gwErr.hudText)
            } catch {
                if error is CancellationError {
                    return TurboWaveResult(items: [], errorMessage: nil)
                }
                return TurboWaveResult(items: [], errorMessage: error.localizedDescription)
            }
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
                let safeRole: MangaFontRole = styled.role
                if !rawTrans.isEmpty && wb.cluster.text.count <= 80 {
                    phrasesToStore.append((
                        wb.cluster.text,
                        MangaPhraseMemoryCache.PhraseEntry(
                            translated: rawTrans,
                            role: safeRole,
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
                        role: safeRole,
                        customFontID: nil,
                        emphasis: styled.emphasis,
                        alignment: styled.alignment,
                        outline: styled.outline,
                        skipOverlay: styled.skipOverlay
                    )
                ))
            }
            let waveScope = Self.phraseMemoryScope(backend: backend, seriesKey: storyKey, contextDigest: Self.contextDigest(for: storyContext))
            if !phrasesToStore.isEmpty {
                await MangaPhraseMemoryCache.shared.storeMany(phrasesToStore, targetLang: targetLangCode, scope: waveScope)
            }
        }
        return TurboWaveResult(items: waveOut, errorMessage: nil)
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
        colabOCRServerURL: String = "",
        maskStyle: MangaMaskStyle = .tightTextFit,
        maskBorderPaddingPx: Double = 1.5,
        onProgress: @escaping @Sendable (MangaTurboBatchProgress) -> Void
    ) async -> MangaTurboBatchProgress {
        let converted: [(index: Int, pageKey: String, page: DecodedMangaPage)] = pages.compactMap { item in
            guard let dp = DecodedMangaPage(singleUIImage: item.image) else { return nil }
            return (index: item.index, pageKey: item.pageKey, page: dp)
        }
        return await translateDecodedPagesTurboBatch(
            pages: converted,
            startIndex: startIndex,
            seriesTitle: seriesTitle,
            targetLanguage: targetLanguage,
            backend: backend,
            ocrSpeed: ocrSpeed,
            sourceLanguage: sourceLanguage,
            autoCrop: autoCrop,
            isRTLPage: isRTLPage,
            storyContext: storyContext,
            customFontHints: customFontHints,
            aiConfig: aiConfig,
            colabOCRServerURL: colabOCRServerURL,
            maskStyle: maskStyle,
            maskBorderPaddingPx: maskBorderPaddingPx,
            onProgress: onProgress
        )
    }

    func translateDecodedPagesTurboBatch(
        pages: [(index: Int, pageKey: String, page: DecodedMangaPage)],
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
        colabOCRServerURL: String = "",
        maskStyle: MangaMaskStyle = .tightTextFit,
        maskBorderPaddingPx: Double = 1.5,
        onProgress: @escaping @Sendable (MangaTurboBatchProgress) -> Void
    ) async -> MangaTurboBatchProgress {
        let startTime = Date()
        let totalPages = pages.count
        guard totalPages > 0 else {
            let empty = MangaTurboBatchProgress(completedPages: 0, totalPages: 0, cacheHits: 0, elapsedSeconds: 0, isDone: true)
            onProgress(empty)
            return empty
        }

        _ = startIndex
        let ordered = pages.sorted { $0.index < $1.index }
        let modelID = (backend == .aiGateway) ? (aiConfig?.model ?? "") : ""
        let ctxDigest = Self.contextDigest(for: storyContext)
        let targetLangCode = targetLanguage.code
        let targetLangName = targetLanguage.aiName
        let seriesKey = storyContext?.storyID ?? seriesTitle

        var completedPages = 0
        var cacheHits = 0

        struct UncachedOCRInput: Sendable {
            let pageIndex: Int
            let pageKey: String
            let cacheKey: String
            let decodedPage: DecodedMangaPage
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
            } else if !item.page.tiles.isEmpty {
                ocrQueue.append(UncachedOCRInput(pageIndex: item.index, pageKey: item.pageKey, cacheKey: key, decodedPage: item.page))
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

        // Phase 2: Bounded max-2 concurrent Dialogue-Only V2 OCR routed through shared acquireOCRSlot()
        var pendingPages: [TurboPendingPage] = []
        pendingPages.reserveCapacity(ocrQueue.count)
        let effectiveOCRSlots = max(1, min(2, maxOCRJobs))
        var nextOCRIdx = 0
        let effectiveLang = (sourceLanguage == .auto) ? (detectedSeriesScript[seriesTitle] ?? .auto) : sourceLanguage
        let activeOCREngineMode = MangaOCREngineMode.current

        await withTaskGroup(of: (Int, String, String, [TurboDetectedBubble], MangaSourceLanguage?)?.self) { group in
            func enqueueOCR(_ job: UncachedOCRInput) {
                group.addTask { [weak self] in
                    guard let self, !Task.isCancelled else { return nil }
                    await self.acquireOCRSlot()
                    defer { Task { await self.releaseOCRSlot() } }
                    guard !Task.isCancelled else { return nil }
                    let rawDetected = await MangaDialogueDetectorV2.detectAndRecognize(
                        decodedPage: job.decodedPage,
                        speed: ocrSpeed,
                        sourceLanguage: effectiveLang,
                        isRTLPage: isRTLPage,
                        colabServerURL: colabOCRServerURL,
                        ocrEngineMode: activeOCREngineMode
                    )
                    guard !rawDetected.isEmpty else {
                        return (job.pageIndex, job.pageKey, job.cacheKey, [], nil)
                    }
                    let scriptBlocks = rawDetected.map { MangaBubbleOCRBlock(rect: $0.cluster.rect, text: $0.cluster.text) }
                    let detectedScript = (sourceLanguage == .auto) ? Self.detectDominantScript(from: scriptBlocks) : nil
                    var mapped: [TurboDetectedBubble] = []
                    mapped.reserveCapacity(rawDetected.count)
                    let dp = job.decodedPage
                    for (bIdx, item) in rawDetected.enumerated() {
                        let enclosed = (item.appearance.shape == .floating) ? false : (item.appearance.isEnclosedBalloon ?? true)
                        var pRect: CGRect? = nil
                        if let patch = MangaCleanerV2.generatePatch(
                            pagePixelWidth: dp.pixelWidth,
                            pagePixelHeight: dp.pixelHeight,
                            cropNormalized: { dp.cropCGImage(normalizedRect: $0) },
                            ocrRect: item.appearance.ocrRect,
                            lineRects: item.cluster.lineRects,
                            style: maskStyle,
                            paddingPx: maskBorderPaddingPx,
                            isEnclosedBalloon: enclosed,
                            bgR: item.appearance.bgR,
                            bgG: item.appearance.bgG,
                            bgB: item.appearance.bgB,
                            bg2R: item.appearance.bg2R,
                            bg2G: item.appearance.bg2G,
                            bg2B: item.appearance.bg2B,
                            fgDark: item.appearance.fgDark
                        ) {
                            pRect = patch.patchRect
                            MangaCleanedPatchStore.shared.store(
                                patch.image,
                                patchRect: patch.patchRect,
                                pageKey: job.pageKey,
                                bubbleID: "\(job.cacheKey)-\(bIdx)",
                                style: maskStyle,
                                paddingPx: maskBorderPaddingPx
                            )
                        }
                        mapped.append(TurboDetectedBubble(cluster: item.cluster, appearance: item.appearance, patchRect: pRect))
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
                    if let script = res.4 {
                        recordSeriesScript(script, for: seriesTitle)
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

        pendingPages.sort { $0.index < $1.index }

        // Phase 3: Cross-page Story + Series-Scoped Phrase Memory batch lookup
        var resolvedPerPage: [[TurboResolvedBubble?]] = pendingPages.map {
            Array(repeating: nil, count: $0.detected.count)
        }
        var unresolvedWork: [TurboWorkBubble] = []
        let allTexts = pendingPages.flatMap { $0.detected.map(\.cluster.text) }
        let turboScope = Self.phraseMemoryScope(backend: backend, seriesKey: seriesKey, contextDigest: ctxDigest)
        let storyHits = await StoryMangaPhraseCache.shared.lookup(storyKey: "\(seriesKey)|\(ctxDigest)", targetLang: targetLangCode, texts: allTexts)
        let phraseHits = await MangaPhraseMemoryCache.shared.lookupMany(texts: allTexts, targetLang: targetLangCode, scope: turboScope)

        for pIdx in pendingPages.indices {
            let page = pendingPages[pIdx]
            for bIdx in page.detected.indices {
                let b = page.detected[bIdx]
                let normKey = MangaPhraseMemoryCache.normalize(b.cluster.text)
                if let cachedRaw = storyHits[normKey] ?? phraseHits[normKey]?.translated {
                    let fixed = MangaBubbleStyleClassifier.applyCharacterFixRules(cachedRaw, context: storyContext)
                    let bgLum = RelativeLuminance.value(r: b.appearance.bgR, g: b.appearance.bgG, b: b.appearance.bgB)
                    let styled = MangaBubbleStyleClassifier.classify(
                        originalText: b.cluster.text,
                        translatedText: fixed,
                        shape: b.appearance.shape,
                        bgLuminance: bgLum,
                        bgConfidence: b.appearance.confidence,
                        relativeScale: b.cluster.relativeScale
                    )
                    let safeRole: MangaFontRole = styled.role
                    resolvedPerPage[pIdx][bIdx] = TurboResolvedBubble(
                        translatedText: fixed,
                        role: safeRole,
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

        // Phase 4: Coalesce up to 48 dialogue bubbles (~3-4 pages) into a SINGLE compact [1]... request!
        var firstErrorMessage: String? = nil
        if !unresolvedWork.isEmpty && !Task.isCancelled {
            let batchSize = 48
            var slices: [[TurboWorkBubble]] = []
            for start in stride(from: 0, to: unresolvedWork.count, by: batchSize) {
                let end = min(unresolvedWork.count, start + batchSize)
                slices.append(Array(unresolvedWork[start..<end]))
            }

            let effectiveWaves = max(1, min(maxAIJobs, slices.count))
            var nextSliceIdx = 0

            await withTaskGroup(of: TurboWaveResult.self) { group in
                while nextSliceIdx < effectiveWaves {
                    let waveSlice = slices[nextSliceIdx]
                    nextSliceIdx += 1
                    group.addTask {
                        await Self.runTurboMegaWave(
                            waveSlice,
                            backend: backend,
                            seriesTitle: seriesTitle,
                            storyKey: seriesKey,
                            targetLangCode: targetLangCode,
                            targetLangName: targetLangName,
                            storyContext: storyContext,
                            customFontHints: customFontHints,
                            aiConfig: aiConfig
                        )
                    }
                }
                while let waveResult = await group.next() {
                    if let err = waveResult.errorMessage, firstErrorMessage == nil {
                        firstErrorMessage = err
                    }
                    for r in waveResult.items {
                        if resolvedPerPage.indices.contains(r.pageArrayIdx),
                           resolvedPerPage[r.pageArrayIdx].indices.contains(r.bubbleIdx) {
                            resolvedPerPage[r.pageArrayIdx][r.bubbleIdx] = r.resolved
                        }
                    }
                    if nextSliceIdx < slices.count && !Task.isCancelled && firstErrorMessage == nil {
                        let waveSlice = slices[nextSliceIdx]
                        nextSliceIdx += 1
                        group.addTask {
                            await Self.runTurboMegaWave(
                                waveSlice,
                                backend: backend,
                                seriesTitle: seriesTitle,
                                storyKey: seriesKey,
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

        // Phase 5: Assemble & cache only pages whose bubbles actually translated (never cache raw text when AI wave failed!)
        var pendingDiskSaves: [(URL, [TranslatedBubble])] = []
        pendingDiskSaves.reserveCapacity(pendingPages.count)
        for pIdx in pendingPages.indices {
            if Task.isCancelled { break }
            let pending = pendingPages[pIdx]
            let hasMissing = resolvedPerPage[pIdx].contains(where: { $0 == nil })
            if firstErrorMessage != nil && hasMissing {
                continue
            }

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
                        lineBgHexes: item.appearance.lineBgHexes,
                        isEnclosedBalloon: item.appearance.isEnclosedBalloon,
                        contourWidths: item.appearance.contourWidths,
                        opticalCenterX: item.appearance.opticalCenterX,
                        opticalCenterY: item.appearance.opticalCenterY,
                        fgR: item.appearance.fgR,
                        fgG: item.appearance.fgG,
                        fgB: item.appearance.fgB,
                        patchRect: item.patchRect,
                        originalRelativeScale: item.cluster.relativeScale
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
                    let safeFallbackRole: MangaFontRole = fallback.role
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
                        role: safeFallbackRole,
                        emphasis: fallback.emphasis,
                        alignment: fallback.alignment,
                        outline: fallback.outline,
                        originalFontProfile: item.appearance.originalFontProfile,
                        lineBgHexes: item.appearance.lineBgHexes,
                        isEnclosedBalloon: item.appearance.isEnclosedBalloon,
                        contourWidths: item.appearance.contourWidths,
                        opticalCenterX: item.appearance.opticalCenterX,
                        opticalCenterY: item.appearance.opticalCenterY,
                        fgR: item.appearance.fgR,
                        fgG: item.appearance.fgG,
                        fgB: item.appearance.fgB,
                        patchRect: item.patchRect,
                        originalRelativeScale: item.cluster.relativeScale
                    ))
                }
            }

            let nonTrivial = finalBubbles.filter { $0.role != .sfx && $0.originalText.count >= 4 }
            let untranslatedCount = nonTrivial.filter {
                $0.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(
                    $0.originalText.trimmingCharacters(in: .whitespacesAndNewlines)
                ) == .orderedSame
            }.count
            let isLikelyUntranslatedFallback = !nonTrivial.isEmpty && untranslatedCount > 0 && untranslatedCount * 4 >= nonTrivial.count
            if !isLikelyUntranslatedFallback {
                storeMemory(finalBubbles, for: pending.cacheKey)
                pendingDiskSaves.append((cacheRoot.appendingPathComponent("\(pending.cacheKey).json"), finalBubbles))
            }
            completedPages += 1
            onProgress(MangaTurboBatchProgress(
                completedPages: completedPages,
                totalPages: totalPages,
                cacheHits: cacheHits,
                elapsedSeconds: Date().timeIntervalSince(startTime),
                isDone: false,
                lastErrorMessage: firstErrorMessage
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
            isDone: true,
            lastErrorMessage: firstErrorMessage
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
        let ocrMode = MangaOCREngineMode.current.rawValue
        return StableHash.sha256Hex(of: "mb16|\(pageKey)|\(targetLang)|\(backend.rawValue)|\(ocrSpeed.rawValue)|\(ocrMode)|\(sourceLanguage.rawValue)|\(autoCrop ? 1 : 0)|\(modelID)|\(contextDigest)")
    }

    /// Detects the dominant manga script (Japanese/Korean/Chinese/Latin/Russian) from OCR blocks to lock single-script Vision OCR on subsequent pages.
    /// Compares majority counts with full Unicode Latin ranges so 4 stray Katakana SFX chars NEVER lock a French/English/Korean page to `.ja`!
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
                else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v) { koHangul += 1 }
                else if (0x4E00...0x9FFF).contains(v) { han += 1 }
                else if (0x0400...0x04FF).contains(v) { cyrillic += 1 }
                else if (0x0041...0x005A).contains(v)
                    || (0x0061...0x007A).contains(v)
                    || (0x00C0...0x024F).contains(v)
                    || (0x1E00...0x1EFF).contains(v) {
                    latin += 1
                }
            }
        }
        let cjkTotal = jpKana + koHangul + han
        // Majority-Latin page (English/French/Spanish/German/etc.) even if a few Katakana SFX leaked through!
        if latin >= 10 && latin > cjkTotal * 3 && latin > cyrillic * 3 {
            return .en
        }
        // Pick the TRUE dominant CJK script by comparing counts rather than fixed priority order
        if koHangul >= 4 && koHangul > jpKana && koHangul * 2 >= latin {
            return .ko
        }
        if jpKana >= 4 && jpKana >= koHangul && (jpKana + han) * 2 >= latin {
            return .ja
        }
        if han >= 6 && jpKana < 3 && koHangul < 3 && han * 2 >= latin {
            return .zh
        }
        if cyrillic >= 6 && cyrillic > cjkTotal * 2 && cyrillic > latin * 2 {
            return .ru
        }
        if latin >= 16 && jpKana == 0 && koHangul == 0 && han == 0 && cyrillic == 0 {
            return .en
        }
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
        if #available(iOS 16.0, *) {
            request.revision = VNRecognizeTextRequestRevision3
            request.automaticallyDetectsLanguage = useAccurate && (sourceLanguage == .auto)
        } else {
            request.revision = VNRecognizeTextRequestRevision2
        }
        // Disabling dictionary language correction runs 30-50% faster AND preserves katakana SFX / proper character names cleanly!
        request.usesLanguageCorrection = false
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

private struct PatchSmartInvertModifier: ViewModifier {
    var enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            if #available(iOS 17.0, *) {
                content.colorEffect(ShaderLibrary.meineSmartInvert(.float(1.0)))
            } else {
                content.colorInvert()
            }
        } else {
            content
        }
    }
}

/// Two-pass comic translation overlay:
/// - Pass 1 renders exact pixel-space cleaned patches (preserving curved balloon borders & healing open-art strokes via Telea diffusion, with SmartInvert shader parity).
/// - Pass 2 renders Knuth-Plass DP contour-aware typography with original foreground ink hue + WCAG contrast protection.
struct MangaBubbleOverlayView: View {
    let bubbles: [TranslatedBubble]
    var peekOriginal: Bool = false
    var smartInvert: Bool = false
    var settings: MangaTranslationSettings = MangaTranslationSettings()
    var customFonts: [CustomFontRecord] = []
    var pageImage: UIImage? = nil
    var decodedPage: DecodedMangaPage? = nil
    var pageKey: String = ""
    var onLongPressBubble: ((TranslatedBubble) -> Void)? = nil

    @State private var patchesByBubbleID: [String: MangaCleanedPatch] = [:]

    var body: some View {
        let padTenths = Int((settings.maskBorderPaddingPx * 10).rounded())
        let hasImageSource = (decodedPage != nil) || (pageImage != nil)
        let visibleBubbles = settings.showSFX ? bubbles : bubbles.filter { $0.role != .sfx }
        let patchTaskID = [
            pageKey,
            String(visibleBubbles.count),
            visibleBubbles.first?.id ?? "",
            String(hasImageSource),
            String(settings.showSFX),
            settings.maskStyle.rawValue,
            String(padTenths)
        ].joined(separator: "|")
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pageBaseFont = MangaCoreTextTypesetterV2.computePageBaseFontSize(
                for: visibleBubbles,
                pageWidth: w,
                pageHeight: h,
                userScale: settings.fontSizeScale
            )
            let clusterStyles = MangaCoreTextTypesetterV2.computeClusterUniformFontSizes(
                for: visibleBubbles,
                pageWidth: w,
                pageHeight: h,
                userScale: settings.fontSizeScale,
                pageBase: pageBaseFont
            ) { bubble in
                let rf = resolveFontRecord(for: bubble)
                let sig = MangaSourceFontSignature.classify(
                    profile: bubble.originalFontProfile,
                    shape: bubble.shape,
                    role: bubble.role,
                    isEnclosedBalloon: bubble.isEnclosedBalloon
                )
                return (
                    postScriptName: rf?.postScriptName,
                    isAllCapsOnly: rf?.isAllCapsOnly ?? false,
                    isFloatingDisplay: sig == .floatingDisplay,
                    defaultFloatingDarkInk: Self.defaultFloatingDarkInk(for: bubble)
                )
            }
            ZStack(alignment: .topLeading) {
                // PASS 1: Two-Mode Spotless Pixel Cleaning Layer (Mode 1 wall-clipped line cover | Mode 2 bubble interior fill)
                ForEach(visibleBubbles) { bubble in
                    erasureMaskView(bubble, pageWidth: w, pageHeight: h)
                }

                // PASS 2: Shape-Aware CoreText Typography Layer with Automatic Page-Calibrated Per-Bubble & Uniform Cluster Sizing
                ForEach(visibleBubbles) { bubble in
                    translatedTextView(
                        bubble,
                        pageWidth: w,
                        pageHeight: h,
                        pageBaseFont: pageBaseFont,
                        clusterStyle: clusterStyles[bubble.id]
                    )
                }
            }
            .opacity(peekOriginal ? 0.0 : 1.0)
        }
        .task(id: patchTaskID) {
            guard !pageKey.isEmpty, !visibleBubbles.isEmpty else {
                patchesByBubbleID = [:]
                return
            }
            let resolved = await MangaCleanedPatchStore.shared.ensurePatches(
                for: visibleBubbles,
                pageKey: pageKey,
                image: pageImage,
                decodedPage: decodedPage,
                style: settings.maskStyle,
                paddingPx: settings.maskBorderPaddingPx
            )
            guard !Task.isCancelled else { return }
            patchesByBubbleID = resolved
        }
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(onLongPressBubble != nil)
    }

    @ViewBuilder
    private func erasureMaskView(_ bubble: TranslatedBubble, pageWidth w: CGFloat, pageHeight h: CGFloat) -> some View {
        let livePatch: MangaCleanedPatch? = {
            if let stateHit = patchesByBubbleID[bubble.id] { return stateHit }
            if !pageKey.isEmpty,
               let memHit = MangaCleanedPatchStore.shared.cachedPatch(
                   pageKey: pageKey,
                   bubbleID: bubble.id,
                   style: settings.maskStyle,
                   paddingPx: settings.maskBorderPaddingPx
               ) {
                return memHit
            }
            return nil
        }()

        if let patch = livePatch {
            let pr = patch.patchRect
            let pw = max(8, pr.width * w)
            let ph = max(8, pr.height * h)
            let pcx = min(max(pw * 0.5, pr.midX * w), max(pw * 0.5, w - pw * 0.5))
            let pcy = min(max(ph * 0.5, pr.midY * h), max(ph * 0.5, h - ph * 0.5))
            Image(uiImage: patch.image)
                .resizable()
                .interpolation(.medium)
                .modifier(PatchSmartInvertModifier(enabled: smartInvert))
                .frame(width: pw, height: ph)
                .position(x: pcx, y: pcy)
                .allowsHitTesting(false)
        } else {
            let bgLum = RelativeLuminance.value(r: bubble.bgR, g: bubble.bgG, b: bubble.bgB)
            let isCleanLightSurface = (bgLum >= 0.72 && bubble.bgConfidence >= 0.55)
            let isFloating = ((bubble.isEnclosedBalloon == false) || (bubble.shape == .floating)) && !isCleanLightSurface
            let colors = resolvedColors(for: bubble)
            let pad = CGFloat(min(max(settings.maskBorderPaddingPx, 1.5), 4.0))

            if isFloating && bubble.bgConfidence < 0.45 {
                // Textured open artwork without solid color: clean glyph-only patch handles masking once ready
                EmptyView()
            } else if !bubble.lineRects.isEmpty {
                // Minimalist immediate color-matched per-line cover: 100% covers original lettering from Frame 0
                // with zero white spill outside borders and zero pre-patch English flash!
                ForEach(Array(bubble.lineRects.enumerated()), id: \.offset) { lIdx, lr in
                    let lrw = max(10, lr.width * w + pad * 2)
                    let lrh = max(10, lr.height * h + pad * 2)
                    let lcx = min(max(lrw * 0.5, lr.midX * w), max(lrw * 0.5, w - lrw * 0.5))
                    let lcy = min(max(lrh * 0.5, lr.midY * h), max(lrh * 0.5, h - lrh * 0.5))
                    let lineFill = resolvedLineFill(for: bubble, lineIndex: lIdx, fallback: colors.fillTop)
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(lineFill)
                        .frame(width: lrw, height: lrh)
                        .position(x: lcx, y: lcy)
                        .allowsHitTesting(false)
                }
            } else {
                let fillStyle: AnyShapeStyle = {
                    if let bot = colors.fillBottom {
                        return AnyShapeStyle(LinearGradient(colors: [colors.fillTop, bot], startPoint: .top, endPoint: .bottom))
                    }
                    return AnyShapeStyle(colors.fillTop)
                }()
                let ocr = bubble.ocrRect
                let ocrW = max(14, ocr.width * w + pad * 2)
                let ocrH = max(12, ocr.height * h + pad * 2)
                let ocrCX = min(max(ocrW * 0.5, ocr.midX * w), max(ocrW * 0.5, w - ocrW * 0.5))
                let ocrCY = min(max(ocrH * 0.5, ocr.midY * h), max(ocrH * 0.5, h - ocrH * 0.5))
                RoundedRectangle(cornerRadius: 3.0, style: .continuous)
                    .fill(fillStyle)
                    .frame(width: ocrW, height: ocrH)
                    .position(x: ocrCX, y: ocrCY)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func translatedTextView(
        _ bubble: TranslatedBubble,
        pageWidth w: CGFloat,
        pageHeight h: CGFloat,
        pageBaseFont: CGFloat,
        clusterStyle: MangaCoreTextTypesetterV2.ClusterUniformStyle? = nil
    ) -> some View {
        let resolvedFont: CustomFontRecord? = {
            if let unifiedPS = clusterStyle?.unifiedPostScriptName, !unifiedPS.isEmpty,
               let hit = lookupFontRecord(psName: unifiedPS) {
                return hit
            }
            return resolveFontRecord(for: bubble)
        }()
        let psName = clusterStyle?.unifiedPostScriptName ?? resolvedFont?.postScriptName
        let bgLum = RelativeLuminance.value(r: bubble.bgR, g: bubble.bgG, b: bubble.bgB)
        let isCleanLightSurface = (bgLum >= 0.72 && bubble.bgConfidence >= 0.55)
        let isFloating = ((bubble.shape == .floating) || (bubble.isEnclosedBalloon == false)) && !isCleanLightSurface
        let sig = MangaSourceFontSignature.classify(
            profile: bubble.originalFontProfile,
            shape: isCleanLightSurface && bubble.shape == .floating ? .oval : bubble.shape,
            role: bubble.role,
            isEnclosedBalloon: (bubble.isEnclosedBalloon ?? false) || isCleanLightSurface
        )
        let isFloatingDisplay = isFloating && (bubble.role == .shout) && (clusterStyle?.unifiedFloatingAllCaps ?? (sig == .floatingDisplay))
        let isAllCaps = (resolvedFont?.isAllCapsOnly ?? false) || isFloatingDisplay
        let effectiveEmphasis: MangaTextEmphasis = {
            if isFloatingDisplay { return .boldUppercase }
            return bubble.emphasis
        }()

        // Minimalist Exact-Anchor Placement: lock translated text directly onto the original text's exact rect & center
        // (zero opticalCenter drift, zero layout jumping!).
        let anchorRect: CGRect = isFloating ? bubble.ocrRect : bubble.textRect
        let textW = max(28, anchorRect.width * w)
        let textH = max(16, anchorRect.height * h)
        let textCenterX = min(max(textW * 0.5, anchorRect.midX * w), max(textW * 0.5, w - textW * 0.5))
        let textCenterY = min(max(textH * 0.5, anchorRect.midY * h), max(textH * 0.5, h - textH * 0.5))

        let colors = resolvedColors(for: bubble, floatingDarkInkOverride: clusterStyle?.unifiedFloatingDarkInk)
        let effectiveOutline: MangaOutlineStyle = {
            if isCleanLightSurface {
                return (bubble.outline == .horrorGlow) ? .horrorGlow : .none
            }
            if isFloating {
                return (bubble.outline == .horrorGlow) ? .horrorGlow : .comicStroke
            }
            if bubble.outline == .comicStroke || bubble.outline == .horrorGlow || bubble.bgConfidence < 0.52 {
                return bubble.outline
            }
            return .none
        }()
        let desiredPt = MangaCoreTextTypesetterV2.desiredFontSize(for: bubble, pageBase: pageBaseFont)

        MangaCoreTextBubbleView(
            text: bubble.translatedText,
            boxSize: CGSize(width: textW, height: textH),
            postScriptName: psName,
            role: bubble.role,
            emphasis: effectiveEmphasis,
            alignment: bubble.alignment,
            fontScale: settings.fontSizeScale,
            isAllCapsFont: isAllCaps,
            inkColor: colors.ink,
            outlineColor: colors.outline,
            outlineStyle: effectiveOutline,
            shape: isFloating ? .floating : bubble.shape,
            targetFontSize: desiredPt,
            maxBoxSize: CGSize(width: textW, height: textH),
            lockedFontSize: clusterStyle?.lockedFontSize
        )
        .position(x: textCenterX, y: textCenterY)
        .contentShape(Rectangle())
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 0.40).onEnded { _ in
                if let onLongPressBubble {
                    HapticTap.medium()
                    onLongPressBubble(bubble)
                }
            }
        )
        .allowsHitTesting(onLongPressBubble != nil)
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

    /// Minimalist Consistent Comic Font Selection:
    /// Picks the user's preferred comic font (or closest matching bundled Vietnamese comic face)
    /// without random AI font-switching or multi-role roulette across adjacent dialogue boxes.
    private func resolveFontRecord(for bubble: TranslatedBubble) -> CustomFontRecord? {
        if !settings.autoSelectRoleFonts {
            if let overridePS = settings.singleOverrideFontPSName, !overridePS.isEmpty,
               let hit = lookupFontRecord(psName: overridePS) {
                return hit
            }
            return CustomFontManager.defaultBundledComicFont(for: .dialogue)
        }
        let bgLum = RelativeLuminance.value(r: bubble.bgR, g: bubble.bgG, b: bubble.bgB)
        let treatAsEnclosed = (bubble.isEnclosedBalloon ?? false) || (bgLum >= 0.72 && bubble.bgConfidence >= 0.55)
        let sig = MangaSourceFontSignature.classify(
            profile: bubble.originalFontProfile,
            shape: (treatAsEnclosed && bubble.shape == .floating) ? .oval : bubble.shape,
            role: bubble.role,
            isEnclosedBalloon: treatAsEnclosed
        )
        if let mappedPS = settings.assignedFontPSName(forSourceSignature: sig.rawValue), !mappedPS.isEmpty,
           let matched = lookupFontRecord(psName: mappedPS) {
            return matched
        }
        if let rolePS = settings.assignedFontPSName(for: bubble.role), !rolePS.isEmpty,
           let matched = lookupFontRecord(psName: rolePS) {
            return matched
        }
        if let sigDefault = CustomFontManager.defaultFont(forSourceSignature: sig) {
            return sigDefault
        }
        return CustomFontManager.defaultBundledComicFont(for: .dialogue)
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

    /// Default floating text ink polarity (before smartInvert): bold dark ink (#111318) with thick white halo
    /// matching IMG_5488. Only flips to light ink + dark halo when original text was explicitly light without a white halo.
    private static func defaultFloatingDarkInk(for bubble: TranslatedBubble) -> Bool {
        let hasWhiteHalo = (bubble.originalFontProfile?.hasOutline == true)
        let bgLum = RelativeLuminance.value(r: bubble.bgR, g: bubble.bgG, b: bubble.bgB)
        if !bubble.fgDark && !hasWhiteHalo && bgLum < 0.36 {
            return false
        }
        return true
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

    private func resolvedColors(
        for bubble: TranslatedBubble,
        floatingDarkInkOverride: Bool? = nil
    ) -> (fillTop: Color, fillBottom: Color?, ink: Color, outline: Color) {
        let isFloating = (bubble.shape == .floating) || (bubble.isEnclosedBalloon == false)
        var r1 = bubble.bgR, g1 = bubble.bgG, b1 = bubble.bgB
        var r2 = bubble.bg2R, g2 = bubble.bg2G, b2 = bubble.bg2B
        var darkInk = isFloating ? (floatingDarkInkOverride ?? Self.defaultFloatingDarkInk(for: bubble)) : bubble.fgDark

        if settings.maskStyle == .cleanWhite && !isFloating {
            r1 = 0.995; g1 = 0.995; b1 = 0.995
            r2 = nil; g2 = nil; b2 = nil
            darkInk = true
        } else if !isFloating {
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

        if isFloating {
            let ink = darkInk
                ? Color(red: 17.0 / 255.0, green: 19.0 / 255.0, blue: 24.0 / 255.0)
                : Color(red: 0.97, green: 0.98, blue: 0.99)
            let outline = darkInk
                ? Color.white
                : Color(red: 0.04, green: 0.05, blue: 0.07)
            return (fillTop, fillBot, ink, outline)
        }

        let sampledRGB: (r: Double, g: Double, b: Double)? = {
            if let fr = bubble.fgR, let fg = bubble.fgG, let fb = bubble.fgB {
                return (fr, fg, fb)
            }
            return Self.parseHexRGB(bubble.originalFontProfile?.inkColorHex)
        }()

        let ink: Color
        if let sampledInk = sampledRGB {
            ink = Self.huePreservingReadableInk(
                inkRGB: sampledInk,
                bgRGB: (r1, g1, b1),
                preferDark: darkInk,
                invertAchromatic: false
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
