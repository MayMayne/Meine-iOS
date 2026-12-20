import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UIKit

// MARK: - 36 Illustrated Lyrics-Video Stickers & Custom PNG Renderer (v5.63)
// Pure CoreGraphics + CoreText + ImageIO, thread-safe and sprite-cached for fast parallel export.

enum LyricsVideoStickersRenderer {

    private final class ThumbCacheBox: @unchecked Sendable {
        let cache: NSCache<NSString, UIImage> = {
            let c = NSCache<NSString, UIImage>()
            c.countLimit = 64
            c.totalCostLimit = 24 * 1024 * 1024
            return c
        }()

        init() {
            ThermalGovernor.registerReliefHandler { [weak self] tier, didEnterBackground in
                if didEnterBackground || tier >= .critical {
                    self?.cache.removeAllObjects()
                }
            }
        }
    }
    private static let thumbCacheBox = ThumbCacheBox()
    private static var thumbCache: NSCache<NSString, UIImage> { thumbCacheBox.cache }

    static func thumbnail(for art: LyricsVideoStickerArt, size: CGFloat = 112) -> UIImage? {
        let key = "stk_thumb|\(art.rawValue)|\(Int(size.rounded()))" as NSString
        if let hit = thumbCache.object(forKey: key) { return hit }
        let px = max(32, Int((size * 2.0).rounded()))
        guard let ctx = LyricsVideoRenderCache.makeBitmapContext(width: px, height: px) else { return nil }
        ctx.translateBy(x: CGFloat(px) * 0.5, y: CGFloat(px) * 0.5)
        ctx.scaleBy(x: 1, y: -1)
        let logical = art.logicalSize
        let fit = (CGFloat(px) * 0.80) / max(1, max(logical.width, logical.height))
        ctx.scaleBy(x: fit, y: fit)
        let defaultItem = LyricsVideoOverlayItem(kind: .sticker(art))
        drawArt(art, item: defaultItem, time: 18.0, audioEnergy: 0.65, into: ctx)
        guard let cg = ctx.makeImage() else { return nil }
        let img = UIImage(cgImage: cg, scale: 2.0, orientation: .up)
        let byteCost = max(1, cg.width * cg.height * 4)
        thumbCache.setObject(img, forKey: key, cost: byteCost)
        return img
    }

    static func drawSticker(
        _ art: LyricsVideoStickerArt,
        scale: CGFloat,
        item: LyricsVideoOverlayItem,
        time: Double,
        audioEnergy: Double,
        cache: LyricsVideoRenderCache?,
        into ctx: CGContext
    ) {
        let s = max(0.25, scale)
        let logical = art.logicalSize
        let pad: CGFloat = 14
        let spriteLogical = CGSize(width: (logical.width + pad * 2) * s, height: (logical.height + pad * 2) * s)
        let origin = CGPoint(x: -spriteLogical.width * 0.5, y: -spriteLogical.height * 0.5)

        if let cache {
            let rs = CGFloat(max(0.5, min(2.2, (item.scale * 8.0).rounded() / 8.0)))
            let secBucket = art.isDynamic ? Int(floor(max(0, time) * 2.0)) : 0
            let key = "stk|\(art.rawValue)|\(Int((s * 100).rounded()))|\(Int((rs * 100).rounded()))|\(LyricsVideoRenderCache.colorKey(item.fgColor))|\(LyricsVideoRenderCache.colorKey(item.bgColor))|\(LyricsVideoRenderCache.colorKey(item.borderColor))|\(secBucket)"
            let pw = Int(ceil(spriteLogical.width * rs))
            let ph = Int(ceil(spriteLogical.height * rs))
            if pw > 0, ph > 0, pw <= 1536, ph <= 1536 {
                let adjSize = CGSize(width: CGFloat(pw) / rs, height: CGFloat(ph) / rs)
                if let box = cache.sprite(forKey: key, originOffset: origin, logicalSize: adjSize, build: {
                    guard let off = LyricsVideoRenderCache.makeBitmapContext(width: pw, height: ph) else { return nil }
                    off.translateBy(x: CGFloat(pw) * 0.5, y: CGFloat(ph) * 0.5)
                    off.scaleBy(x: s * rs, y: -(s * rs))
                    drawArt(art, item: item, time: time, audioEnergy: audioEnergy, into: off)
                    return off.makeImage()
                }) {
                    let r = CGRect(origin: box.originOffset, size: box.logicalSize)
                    drawFlipped(box.image, in: r, into: ctx)
                    return
                }
            }
        }

        ctx.saveGState()
        ctx.scaleBy(x: s, y: s)
        drawArt(art, item: item, time: time, audioEnergy: audioEnergy, into: ctx)
        ctx.restoreGState()
    }

    static func drawCustomImage(
        path: String,
        scale: CGFloat,
        item: LyricsVideoOverlayItem,
        cache: LyricsVideoRenderCache?,
        into ctx: CGContext
    ) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let s = max(0.25, scale)
        let imgKey = "cimg|\(trimmed)"
        let loaded: CGImage? = {
            if let cache, let hit = cache.cachedSprite(forKey: imgKey) {
                return hit.image
            }
            let url = URL(fileURLWithPath: trimmed)
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 512
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            cache?.storeSprite(cg, forKey: imgKey)
            return cg
        }()
        guard let cg = loaded else { return }
        let aspect = CGFloat(max(1, cg.width)) / CGFloat(max(1, cg.height))
        let baseSide: CGFloat = 136 * s
        let drawW = aspect >= 1 ? baseSide : baseSide * aspect
        let drawH = aspect >= 1 ? baseSide / aspect : baseSide
        let r = CGRect(x: -drawW * 0.5, y: -drawH * 0.5, width: drawW, height: drawH)

        if item.borderColor.a > 0.55 {
            let bw = 5 * s
            let outer = r.insetBy(dx: -bw, dy: -bw)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 3 * s), blur: 8 * s, color: rgba(0, 0, 0, 0.35))
            let p = LyricsVideoRenderCache.roundedRectPath(outer, radius: 14 * s)
            ctx.addPath(p)
            ctx.setFillColor(rgba(1, 1, 1, 0.96))
            ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(LyricsVideoRenderCache.roundedRectPath(r, radius: 10 * s))
            ctx.clip()
            drawFlipped(cg, in: r, into: ctx)
            ctx.restoreGState()
        } else {
            drawFlipped(cg, in: r, into: ctx)
        }
    }

    // MARK: - Art Dispatch (draws in logical unit coordinates centered at (0,0), y downward)

    private static func drawArt(
        _ art: LyricsVideoStickerArt,
        item: LyricsVideoOverlayItem,
        time: Double,
        audioEnergy: Double,
        into ctx: CGContext
    ) {
        let accent = LyricsVideoRenderCache.cgColor(from: item.fgColor)
        switch art {
        case .vinylDecal: drawVinyl(ctx)
        case .cassetteMini: drawCassette(ctx)
        case .spotifyCode: drawSpotifyCode(ctx, accent: accent)
        case .miniPlayerBar: drawMiniPlayer(ctx, accent: accent)
        case .headphoneBadge: drawHeadphoneBadge(ctx)
        case .musicNotes: drawMusicNotes(ctx, accent: accent)
        case .recTimecode: drawRecTimecode(ctx, time: time)
        case .camcorderFrame: drawCamcorderFrame(ctx)
        case .batteryHD: drawBatteryHD(ctx)
        case .vhsDateStamp: drawVHSDate(ctx)
        case .filmStrip: drawFilmStrip(ctx)
        case .barcodeLabel: drawBarcode(ctx)
        case .washiTapeCream: drawWashiTape(ctx, isGrid: false)
        case .washiTapeGrid: drawWashiTape(ctx, isGrid: true)
        case .postageStamp: drawPostageStamp(ctx)
        case .memoPaper: drawMemoPaper(ctx)
        case .loadingBar: drawLoadingBar(ctx)
        case .parentalAdvisory: drawParentalAdvisory(ctx)
        case .heartEnvelope: drawHeartEnvelope(ctx)
        case .polaroidTag: drawPolaroidTag(ctx)
        case .sparkleCluster: drawSparkleCluster(ctx, accent: accent)
        case .shootingStar: drawShootingStar(ctx, accent: accent)
        case .doodleHeart: drawDoodleHeart(ctx)
        case .pixelHeart: drawPixelHeart(ctx)
        case .butterfly: drawButterfly(ctx, accent: accent)
        case .crescentMoon: drawCrescentMoon(ctx)
        case .fluffyCloud: drawFluffyCloud(ctx)
        case .ribbonBow: drawRibbonBow(ctx)
        case .daisyFlower: drawDaisyFlower(ctx)
        case .handCrown: drawHandCrown(ctx)
        case .vietsubOfficial: drawStampBadge(ctx, text: "VIETSUB", sub: "LYRICS", fg: rgba(1, 0.90, 0.38, 1), bg: rgba(0.08, 0.08, 0.10, 0.65), tilt: -0.07)
        case .slowedReverb: drawPillSticker(ctx, text: "SLOWED + REVERB", bg: rgba(0.11, 0.08, 0.22, 0.90), fg: rgba(0.84, 0.72, 1.0, 1), border: rgba(0.72, 0.56, 1.0, 0.9))
        case .spedUp: drawTiltedBanner(ctx, text: "SPED UP ⚡", bg: rgba(1.0, 0.24, 0.52, 0.95), fg: rgba(1, 1, 1, 1))
        case .repeatOne: drawPillSticker(ctx, text: "ON REPEAT ↻", bg: rgba(0.08, 0.10, 0.14, 0.82), fg: rgba(0.45, 0.92, 0.98, 1), border: rgba(0.45, 0.92, 0.98, 0.8))
        case .soundOn: drawPillSticker(ctx, text: "USE HEADPHONES", bg: rgba(0.08, 0.08, 0.10, 0.84), fg: rgba(1, 1, 1, 0.96), border: rgba(1, 1, 1, 0.55))
        case .moodHeart: drawMoodSticker(ctx)
        }
        _ = audioEnergy
    }

    // MARK: - Music Stickers

    private static func drawVinyl(_ ctx: CGContext) {
        let r: CGFloat = 44
        fillCircle(ctx, .zero, r + 5, rgba(1, 1, 1, 0.95), shadow: true)
        fillCircle(ctx, .zero, r, rgba(0.08, 0.08, 0.10, 1))
        for gr in stride(from: 20.0, through: 39.0, by: 4.5) {
            strokeCircle(ctx, .zero, CGFloat(gr), rgba(1, 1, 1, 0.14), 1.0)
        }
        // Subtle specular sheen
        ctx.saveGState()
        ctx.addArc(center: .zero, radius: 34, startAngle: -0.9, endAngle: -0.2, clockwise: false)
        ctx.setStrokeColor(rgba(1, 1, 1, 0.22)); ctx.setLineWidth(5); ctx.setLineCap(.round); ctx.strokePath()
        ctx.addArc(center: .zero, radius: 34, startAngle: 2.25, endAngle: 2.95, clockwise: false)
        ctx.strokePath()
        ctx.restoreGState()
        fillCircle(ctx, .zero, 16, rgba(0.98, 0.44, 0.58, 1))
        strokeCircle(ctx, .zero, 13, rgba(1, 1, 1, 0.45), 1.0)
        fillCircle(ctx, .zero, 3.6, rgba(0.10, 0.10, 0.12, 1))
    }

    private static func drawCassette(_ ctx: CGContext) {
        let box = CGRect(x: -62, y: -38, width: 124, height: 76)
        fillRoundRect(ctx, box.insetBy(dx: -4, dy: -4), 12, rgba(1, 1, 1, 0.95), shadow: true)
        fillRoundRect(ctx, box, 9, rgba(0.14, 0.15, 0.20, 1))
        let label = CGRect(x: -52, y: -30, width: 104, height: 42)
        fillRoundRect(ctx, label, 5, rgba(0.99, 0.95, 0.85, 1))
        ctx.setFillColor(rgba(0.96, 0.45, 0.24, 1))
        ctx.fill(CGRect(x: -52, y: -30, width: 104, height: 11))
        ctx.setFillColor(rgba(0.98, 0.78, 0.24, 1))
        ctx.fill(CGRect(x: -52, y: -19, width: 104, height: 4))
        drawText("SIDE A  •  90", at: CGPoint(x: 0, y: -24.5), size: 7.5, weight: .heavy, color: .white, mono: true, into: ctx)
        let win = CGRect(x: -34, y: -8, width: 68, height: 16)
        fillRoundRect(ctx, win, 8, rgba(0.16, 0.17, 0.22, 1))
        fillCircle(ctx, CGPoint(x: -20, y: 0), 5.5, rgba(0.96, 0.96, 0.98, 1))
        fillCircle(ctx, CGPoint(x: 20, y: 0), 5.5, rgba(0.96, 0.96, 0.98, 1))
        fillCircle(ctx, CGPoint(x: -20, y: 0), 2.2, rgba(0.16, 0.17, 0.22, 1))
        fillCircle(ctx, CGPoint(x: 20, y: 0), 2.2, rgba(0.16, 0.17, 0.22, 1))
        let trap = CGMutablePath()
        trap.move(to: CGPoint(x: -38, y: 38))
        trap.addLine(to: CGPoint(x: -30, y: 20))
        trap.addLine(to: CGPoint(x: 30, y: 20))
        trap.addLine(to: CGPoint(x: 38, y: 38))
        trap.closeSubpath()
        ctx.addPath(trap); ctx.setFillColor(rgba(0.24, 0.26, 0.33, 1)); ctx.fillPath()
        fillCircle(ctx, CGPoint(x: -18, y: 30), 2.5, rgba(0.08, 0.08, 0.10, 1))
        fillCircle(ctx, CGPoint(x: 18, y: 30), 2.5, rgba(0.08, 0.08, 0.10, 1))
    }

    private static func drawSpotifyCode(_ ctx: CGContext, accent: CGColor) {
        let box = CGRect(x: -82, y: -21, width: 164, height: 42)
        fillRoundRect(ctx, box, 12, rgba(0.06, 0.06, 0.08, 0.78), shadow: true)
        fillCircle(ctx, CGPoint(x: -62, y: 0), 11, rgba(0.11, 0.73, 0.33, 1))
        ctx.saveGState()
        ctx.setStrokeColor(rgba(0.05, 0.05, 0.06, 1)); ctx.setLineWidth(1.9); ctx.setLineCap(.round)
        for (dy, span) in [(-3.0, 6.0), (0.0, 5.0), (3.0, 3.8)] {
            ctx.move(to: CGPoint(x: -62 - span, y: CGFloat(dy) + 0.8))
            ctx.addQuadCurve(to: CGPoint(x: -62 + span, y: CGFloat(dy) + 1.2), control: CGPoint(x: -62, y: CGFloat(dy) - 2.0))
            ctx.strokePath()
        }
        ctx.restoreGState()
        let heights: [CGFloat] = [8, 16, 12, 22, 10, 24, 18, 8, 20, 14, 24, 11, 17, 22, 9, 15, 20, 12, 8]
        ctx.setFillColor(accent)
        for (i, h) in heights.enumerated() {
            let x = -42 + CGFloat(i) * 6.0
            let r = CGRect(x: x, y: -h * 0.5, width: 3.2, height: h)
            ctx.addPath(LyricsVideoRenderCache.roundedRectPath(r, radius: 1.6)); ctx.fillPath()
        }
    }

    private static func drawMiniPlayer(_ ctx: CGContext, accent: CGColor) {
        let box = CGRect(x: -82, y: -22, width: 164, height: 44)
        fillRoundRect(ctx, box, 14, rgba(0.08, 0.09, 0.13, 0.84), shadow: true)
        strokeRoundRect(ctx, box, 14, rgba(1, 1, 1, 0.25), 1.1)
        // Progress line
        let track = CGRect(x: -68, y: -9, width: 136, height: 3.2)
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(track, radius: 1.6))
        ctx.setFillColor(rgba(1, 1, 1, 0.26)); ctx.fillPath()
        let fill = CGRect(x: -68, y: -9, width: 64, height: 3.2)
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(fill, radius: 1.6))
        ctx.setFillColor(accent); ctx.fillPath()
        fillCircle(ctx, CGPoint(x: -4, y: -7.4), 3.8, accent)
        // Controls
        drawText("01:24", at: CGPoint(x: -54, y: 10), size: 8, weight: .semibold, color: UIColor.white.withAlphaComponent(0.72), mono: true, into: ctx)
        drawText("◀◀   ▶   ▶▶", at: CGPoint(x: 0, y: 10), size: 9, weight: .bold, color: .white, mono: false, into: ctx)
        drawText("03:48", at: CGPoint(x: 54, y: 10), size: 8, weight: .semibold, color: UIColor.white.withAlphaComponent(0.72), mono: true, into: ctx)
    }

    private static func drawHeadphoneBadge(_ ctx: CGContext) {
        fillCircle(ctx, .zero, 42, rgba(1, 1, 1, 0.95), shadow: true)
        fillCircle(ctx, .zero, 37, rgba(0.11, 0.12, 0.17, 1))
        ctx.saveGState()
        ctx.addArc(center: CGPoint(x: 0, y: 2), radius: 20, startAngle: .pi, endAngle: 0, clockwise: false)
        ctx.setStrokeColor(rgba(1, 1, 1, 0.96)); ctx.setLineWidth(5.5); ctx.setLineCap(.round); ctx.strokePath()
        ctx.restoreGState()
        fillRoundRect(ctx, CGRect(x: -24, y: 0, width: 10, height: 19), 5, rgba(0.32, 0.86, 0.98, 1))
        fillRoundRect(ctx, CGRect(x: 14, y: 0, width: 10, height: 19), 5, rgba(0.32, 0.86, 0.98, 1))
    }

    private static func drawMusicNotes(_ ctx: CGContext, accent: CGColor) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -16, y: 22))
        p.addLine(to: CGPoint(x: -16, y: -18))
        p.addLine(to: CGPoint(x: 20, y: -26))
        p.addLine(to: CGPoint(x: 20, y: 14))
        ctx.saveGState()
        ctx.addPath(p); ctx.setStrokeColor(rgba(1, 1, 1, 0.95)); ctx.setLineWidth(11); ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
        ctx.addPath(p); ctx.setStrokeColor(accent); ctx.setLineWidth(5); ctx.strokePath()
        ctx.restoreGState()
        for pt in [CGPoint(x: -24, y: 22), CGPoint(x: 12, y: 14)] {
            ctx.saveGState()
            ctx.translateBy(x: pt.x, y: pt.y); ctx.rotate(by: -0.3)
            let er = CGRect(x: -11, y: -8, width: 22, height: 16)
            ctx.setFillColor(rgba(1, 1, 1, 0.95)); ctx.fillEllipse(in: er.insetBy(dx: -3, dy: -3))
            ctx.setFillColor(accent); ctx.fillEllipse(in: er)
            ctx.restoreGState()
        }
        drawFourPointStar(ctx, center: CGPoint(x: 32, y: -22), r: 8, color: rgba(1, 0.92, 0.45, 1))
        drawFourPointStar(ctx, center: CGPoint(x: -32, y: -8), r: 6, color: rgba(1, 1, 1, 0.9))
    }

    // MARK: - Camera / VHS / Film Stickers

    private static func drawRecTimecode(_ ctx: CGContext, time: Double) {
        let box = CGRect(x: -78, y: -16, width: 156, height: 32)
        fillRoundRect(ctx, box, 16, rgba(0, 0, 0, 0.56))
        strokeRoundRect(ctx, box, 16, rgba(1, 1, 1, 0.24), 1.0)
        let blink = Int(floor(max(0, time) * 2.0)) % 2 == 0
        if blink {
            fillCircle(ctx, CGPoint(x: -60, y: 0), 7.5, rgba(1, 0.20, 0.24, 0.36))
            fillCircle(ctx, CGPoint(x: -60, y: 0), 4.6, rgba(1, 0.20, 0.24, 1))
        } else {
            fillCircle(ctx, CGPoint(x: -60, y: 0), 4.6, rgba(0.6, 0.14, 0.16, 0.45))
        }
        let sec = max(0, Int(time.rounded(.down)))
        let tc = String(format: "REC  %02d:%02d:%02d", sec / 3600, (sec % 3600) / 60, sec % 60)
        drawText(tc, at: CGPoint(x: 8, y: 0), size: 12.5, weight: .bold, color: .white, mono: true, into: ctx)
    }

    private static func drawCamcorderFrame(_ ctx: CGContext) {
        let r = CGRect(x: -72, y: -46, width: 144, height: 92)
        let arm: CGFloat = 18
        ctx.saveGState()
        ctx.setStrokeColor(rgba(1, 1, 1, 0.92)); ctx.setLineWidth(2.6); ctx.setLineCap(.square)
        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: r.minX, y: r.minY), 1, 1),
            (CGPoint(x: r.maxX, y: r.minY), -1, 1),
            (CGPoint(x: r.minX, y: r.maxY), 1, -1),
            (CGPoint(x: r.maxX, y: r.maxY), -1, -1)
        ]
        for (pt, dx, dy) in corners {
            ctx.move(to: CGPoint(x: pt.x, y: pt.y + dy * arm))
            ctx.addLine(to: pt)
            ctx.addLine(to: CGPoint(x: pt.x + dx * arm, y: pt.y))
            ctx.strokePath()
        }
        ctx.restoreGState()
        drawText("PLAY ▶", at: CGPoint(x: -36, y: -30), size: 10, weight: .bold, color: .white, mono: true, into: ctx)
        drawText("SP", at: CGPoint(x: 50, y: 32), size: 10, weight: .bold, color: UIColor.white.withAlphaComponent(0.85), mono: true, into: ctx)
        // Crosshair
        ctx.setStrokeColor(rgba(1, 1, 1, 0.55)); ctx.setLineWidth(1.4)
        ctx.move(to: CGPoint(x: -7, y: 0)); ctx.addLine(to: CGPoint(x: 7, y: 0))
        ctx.move(to: CGPoint(x: 0, y: -7)); ctx.addLine(to: CGPoint(x: 0, y: 7))
        ctx.strokePath()
    }

    private static func drawBatteryHD(_ ctx: CGContext) {
        let box = CGRect(x: -66, y: -18, width: 132, height: 36)
        fillRoundRect(ctx, box, 8, rgba(0, 0, 0, 0.52))
        drawText("HD 60P", at: CGPoint(x: -22, y: 0), size: 11.5, weight: .bold, color: .white, mono: true, into: ctx)
        let bat = CGRect(x: 20, y: -8, width: 32, height: 16)
        strokeRoundRect(ctx, bat, 3, rgba(1, 1, 1, 0.92), 1.8)
        ctx.setFillColor(rgba(1, 1, 1, 0.92))
        ctx.fill(CGRect(x: 53, y: -4, width: 3, height: 8))
        ctx.setFillColor(rgba(0.28, 0.90, 0.45, 1))
        for i in 0..<3 {
            ctx.fill(CGRect(x: 23 + CGFloat(i) * 9, y: -5, width: 7, height: 10))
        }
    }

    private static func drawVHSDate(_ ctx: CGContext) {
        let box = CGRect(x: -66, y: -17, width: 132, height: 34)
        fillRoundRect(ctx, box, 5, rgba(0, 0, 0, 0.40))
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 6, color: rgba(1.0, 0.42, 0.08, 0.9))
        let cal = Calendar.current
        let yr = cal.component(.year, from: Date()) % 100
        let mo = cal.component(.month, from: Date())
        let dy = cal.component(.day, from: Date())
        let str = String(format: "'%02d  %02d  %02d", yr, mo, dy)
        drawText(str, at: .zero, size: 15, weight: .bold, color: UIColor(red: 1.0, green: 0.62, blue: 0.22, alpha: 1), mono: true, into: ctx)
        ctx.restoreGState()
    }

    private static func drawFilmStrip(_ ctx: CGContext) {
        let box = CGRect(x: -86, y: -25, width: 172, height: 50)
        fillRoundRect(ctx, box, 4, rgba(0.08, 0.08, 0.09, 0.95), shadow: true)
        ctx.setFillColor(rgba(0.95, 0.95, 0.96, 0.85))
        for i in 0..<11 {
            let x = -78 + CGFloat(i) * 14.8
            ctx.addPath(LyricsVideoRenderCache.roundedRectPath(CGRect(x: x, y: -21, width: 8, height: 5), radius: 1.2))
            ctx.addPath(LyricsVideoRenderCache.roundedRectPath(CGRect(x: x, y: 16, width: 8, height: 5), radius: 1.2))
        }
        ctx.fillPath()
        drawText("KODAK PORTRA 400  •  36A", at: .zero, size: 9.2, weight: .bold, color: UIColor(red: 1.0, green: 0.78, blue: 0.34, alpha: 0.96), mono: true, into: ctx)
    }

    private static func drawBarcode(_ ctx: CGContext) {
        let box = CGRect(x: -66, y: -22, width: 132, height: 44)
        fillRoundRect(ctx, box, 5, rgba(0.99, 0.99, 0.99, 0.96), shadow: true)
        let widths: [CGFloat] = [3, 1.5, 2, 1, 4, 2, 1.5, 3, 1, 2, 3.5, 1.5, 2, 1, 3, 2, 1.5, 4, 1, 2.5, 2, 1.5, 3, 1, 2, 3]
        var x: CGFloat = -54
        ctx.setFillColor(rgba(0.06, 0.06, 0.08, 1))
        for (i, w) in widths.enumerated() {
            if i % 2 == 0 {
                ctx.fill(CGRect(x: x, y: -15, width: w, height: 21))
            }
            x += w + 1.8
            if x > 54 { break }
        }
        drawText("0 121826 56301", at: CGPoint(x: 0, y: 13.5), size: 7.5, weight: .semibold, color: .black, mono: true, into: ctx)
    }

    // MARK: - Y2K / Scrapbook / Aesthetic Stickers

    private static func drawWashiTape(_ ctx: CGContext, isGrid: Bool) {
        let w: CGFloat = 158
        let h: CGFloat = 34
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -w * 0.5, y: -h * 0.5))
        p.addLine(to: CGPoint(x: w * 0.5, y: -h * 0.5))
        // Torn right edge
        for i in 1...4 {
            let y = -h * 0.5 + CGFloat(i) * (h / 4)
            let dx: CGFloat = (i % 2 == 1) ? -5 : 2
            p.addLine(to: CGPoint(x: w * 0.5 + dx, y: y))
        }
        p.addLine(to: CGPoint(x: -w * 0.5, y: h * 0.5))
        // Torn left edge
        for i in stride(from: 3, through: 0, by: -1) {
            let y = -h * 0.5 + CGFloat(i) * (h / 4)
            let dx: CGFloat = (i % 2 == 1) ? 5 : -2
            p.addLine(to: CGPoint(x: -w * 0.5 + dx, y: y))
        }
        p.closeSubpath()
        ctx.saveGState()
        ctx.addPath(p)
        ctx.setFillColor(isGrid ? rgba(0.76, 0.88, 0.99, 0.78) : rgba(0.98, 0.92, 0.74, 0.80))
        ctx.fillPath()
        ctx.addPath(p); ctx.clip()
        if isGrid {
            ctx.setStrokeColor(rgba(0.32, 0.56, 0.82, 0.30)); ctx.setLineWidth(1.0)
            for gx in stride(from: -80.0, through: 80.0, by: 10.0) {
                ctx.move(to: CGPoint(x: gx, y: -20)); ctx.addLine(to: CGPoint(x: gx, y: 20))
            }
            for gy in stride(from: -20.0, through: 20.0, by: 10.0) {
                ctx.move(to: CGPoint(x: -85, y: gy)); ctx.addLine(to: CGPoint(x: 85, y: gy))
            }
            ctx.strokePath()
        } else {
            ctx.setStrokeColor(rgba(0.84, 0.68, 0.42, 0.28)); ctx.setLineWidth(4.0)
            for sx in stride(from: -110.0, through: 110.0, by: 14.0) {
                ctx.move(to: CGPoint(x: sx, y: -24)); ctx.addLine(to: CGPoint(x: sx + 22, y: 24))
            }
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private static func drawPostageStamp(_ ctx: CGContext) {
        let box = CGRect(x: -44, y: -38, width: 88, height: 76)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 7, color: rgba(0, 0, 0, 0.35))
        ctx.setFillColor(rgba(0.99, 0.98, 0.94, 1))
        ctx.fill(box)
        // Scallop dots around edges
        for x in stride(from: box.minX + 4, through: box.maxX - 4, by: 10) {
            ctx.fillEllipse(in: CGRect(x: x - 3.5, y: box.minY - 3.5, width: 7, height: 7))
            ctx.fillEllipse(in: CGRect(x: x - 3.5, y: box.maxY - 3.5, width: 7, height: 7))
        }
        for y in stride(from: box.minY + 4, through: box.maxY - 4, by: 10) {
            ctx.fillEllipse(in: CGRect(x: box.minX - 3.5, y: y - 3.5, width: 7, height: 7))
            ctx.fillEllipse(in: CGRect(x: box.maxX - 3.5, y: y - 3.5, width: 7, height: 7))
        }
        ctx.restoreGState()
        let inner = box.insetBy(dx: 8, dy: 8)
        fillRoundRect(ctx, inner, 3, rgba(0.98, 0.84, 0.88, 1))
        strokeRoundRect(ctx, inner, 3, rgba(0.86, 0.32, 0.44, 0.8), 1.4)
        drawText("AIR MAIL", at: CGPoint(x: 0, y: -15), size: 9, weight: .heavy, color: UIColor(red: 0.78, green: 0.18, blue: 0.30, alpha: 1), mono: true, into: ctx)
        drawText("♥", at: CGPoint(x: 0, y: 2), size: 19, weight: .bold, color: UIColor(red: 0.92, green: 0.22, blue: 0.36, alpha: 1), mono: false, into: ctx)
        drawText("LOVE NOTE", at: CGPoint(x: 0, y: 19), size: 7.5, weight: .bold, color: UIColor(red: 0.50, green: 0.20, blue: 0.26, alpha: 0.9), mono: true, into: ctx)
    }

    private static func drawMemoPaper(_ ctx: CGContext) {
        let box = CGRect(x: -44, y: -38, width: 88, height: 76)
        ctx.saveGState()
        ctx.rotate(by: -0.05)
        fillRoundRect(ctx, box, 4, rgba(1.0, 0.96, 0.72, 0.96), shadow: true)
        ctx.setStrokeColor(rgba(0.80, 0.72, 0.42, 0.38)); ctx.setLineWidth(1.0)
        for gy in stride(from: -14.0, through: 26.0, by: 12.0) {
            ctx.move(to: CGPoint(x: -34, y: gy)); ctx.addLine(to: CGPoint(x: 34, y: gy))
        }
        ctx.strokePath()
        fillCircle(ctx, CGPoint(x: 0, y: -30), 6.5, rgba(0.95, 0.26, 0.32, 1))
        fillCircle(ctx, CGPoint(x: -2, y: -32), 2.0, rgba(1, 1, 1, 0.65))
        drawText("MEMO", at: CGPoint(x: 0, y: -2), size: 12, weight: .heavy, color: UIColor(red: 0.26, green: 0.22, blue: 0.14, alpha: 0.92), mono: true, into: ctx)
        drawText("♪ my song", at: CGPoint(x: 0, y: 16), size: 9, weight: .semibold, color: UIColor(red: 0.38, green: 0.32, blue: 0.20, alpha: 0.85), mono: false, into: ctx)
        ctx.restoreGState()
    }

    private static func drawLoadingBar(_ ctx: CGContext) {
        let box = CGRect(x: -80, y: -20, width: 160, height: 40)
        fillRoundRect(ctx, box, 6, rgba(0.08, 0.08, 0.11, 0.86), shadow: true)
        strokeRoundRect(ctx, box, 6, rgba(1, 1, 1, 0.85), 1.8)
        drawText("LOADING... 99%", at: CGPoint(x: 0, y: -8), size: 9.2, weight: .bold, color: .white, mono: true, into: ctx)
        let bar = CGRect(x: -66, y: 3, width: 132, height: 10)
        strokeRoundRect(ctx, bar, 2, rgba(1, 1, 1, 0.8), 1.2)
        ctx.setFillColor(rgba(0.42, 0.95, 0.62, 1))
        for i in 0..<11 {
            ctx.fill(CGRect(x: -63 + CGFloat(i) * 11.4, y: 5, width: 8.5, height: 6))
        }
    }

    private static func drawParentalAdvisory(_ ctx: CGContext) {
        let box = CGRect(x: -66, y: -38, width: 132, height: 76)
        fillRoundRect(ctx, box, 3, rgba(1, 1, 1, 0.98), shadow: true)
        strokeRoundRect(ctx, box.insetBy(dx: 2.5, dy: 2.5), 2, rgba(0, 0, 0, 1), 2.8)
        drawText("PARENTAL", at: CGPoint(x: 0, y: -23), size: 12.5, weight: .black, color: .black, mono: false, into: ctx)
        ctx.setFillColor(rgba(0, 0, 0, 1))
        ctx.fill(CGRect(x: -62, y: -12, width: 124, height: 24))
        drawText("ADVISORY", at: CGPoint(x: 0, y: 0), size: 17.5, weight: .black, color: .white, mono: false, into: ctx)
        drawText("EXPLICIT LYRICS", at: CGPoint(x: 0, y: 23), size: 10.5, weight: .heavy, color: .black, mono: false, into: ctx)
    }

    private static func drawHeartEnvelope(_ ctx: CGContext) {
        let box = CGRect(x: -46, y: -32, width: 92, height: 64)
        ctx.saveGState()
        ctx.rotate(by: -0.06)
        fillRoundRect(ctx, box.insetBy(dx: -4, dy: -4), 10, rgba(1, 1, 1, 0.96), shadow: true)
        fillRoundRect(ctx, box, 7, rgba(0.99, 0.96, 0.96, 1))
        strokeRoundRect(ctx, box, 7, rgba(0.82, 0.72, 0.74, 0.9), 1.6)
        let flap = CGMutablePath()
        flap.move(to: CGPoint(x: -44, y: -28))
        flap.addLine(to: CGPoint(x: 0, y: 6))
        flap.addLine(to: CGPoint(x: 44, y: -28))
        ctx.addPath(flap); ctx.setStrokeColor(rgba(0.82, 0.72, 0.74, 0.9)); ctx.setLineWidth(1.6); ctx.strokePath()
        drawHeartPath(ctx, center: CGPoint(x: 0, y: 4), size: 15, fill: rgba(0.96, 0.24, 0.40, 1), stroke: rgba(1, 1, 1, 0.95), lineWidth: 2.0)
        ctx.restoreGState()
    }

    private static func drawPolaroidTag(_ ctx: CGContext) {
        let box = CGRect(x: -40, y: -42, width: 80, height: 86)
        ctx.saveGState()
        ctx.rotate(by: 0.05)
        fillRoundRect(ctx, box, 4, rgba(1, 1, 1, 0.98), shadow: true)
        fillRoundRect(ctx, CGRect(x: -33, y: -35, width: 66, height: 54), 2, rgba(0.16, 0.19, 0.26, 1))
        drawFourPointStar(ctx, center: CGPoint(x: 0, y: -8), r: 12, color: rgba(1, 0.90, 0.56, 0.95))
        drawText("memories", at: CGPoint(x: 0, y: 31), size: 10.5, weight: .semibold, color: UIColor(white: 0.2, alpha: 0.9), mono: false, into: ctx)
        ctx.restoreGState()
    }

    // MARK: - Doodle / Decorative Stickers

    private static func drawSparkleCluster(_ ctx: CGContext, accent: CGColor) {
        drawFourPointStar(ctx, center: CGPoint(x: -10, y: -6), r: 28, color: accent, outline: rgba(1, 1, 1, 0.35))
        drawFourPointStar(ctx, center: CGPoint(x: 24, y: -22), r: 14, color: rgba(1, 0.94, 0.62, 1))
        drawFourPointStar(ctx, center: CGPoint(x: 22, y: 20), r: 17, color: accent)
        fillCircle(ctx, CGPoint(x: -32, y: 22), 3.2, accent)
    }

    private static func drawShootingStar(_ ctx: CGContext, accent: CGColor) {
        ctx.saveGState()
        let cols = [rgba(1, 0.95, 0.65, 0.0), accent] as CFArray
        if let g = CGGradient(colorsSpace: LyricsVideoRenderCache.sharedColorSpace, colors: cols, locations: [0, 1]) {
            ctx.saveGState()
            let tail = CGMutablePath()
            tail.move(to: CGPoint(x: -44, y: 24))
            tail.addQuadCurve(to: CGPoint(x: 18, y: -18), control: CGPoint(x: -12, y: -8))
            tail.addQuadCurve(to: CGPoint(x: -44, y: 24), control: CGPoint(x: -4, y: 12))
            tail.closeSubpath()
            ctx.addPath(tail); ctx.clip()
            ctx.drawLinearGradient(g, start: CGPoint(x: -44, y: 24), end: CGPoint(x: 20, y: -18), options: [])
            ctx.restoreGState()
        }
        drawFourPointStar(ctx, center: CGPoint(x: 20, y: -16), r: 20, color: rgba(1, 0.95, 0.56, 1), outline: rgba(1, 1, 1, 0.95))
        ctx.restoreGState()
    }

    private static func drawDoodleHeart(_ ctx: CGContext) {
        drawHeartPath(ctx, center: CGPoint(x: -4, y: 2), size: 32, fill: rgba(1, 0.34, 0.52, 0.92), stroke: rgba(1, 1, 1, 0.96), lineWidth: 5.5)
        drawHeartPath(ctx, center: CGPoint(x: 24, y: -20), size: 12, fill: rgba(1, 0.62, 0.74, 0.95), stroke: rgba(1, 1, 1, 0.96), lineWidth: 2.5)
    }

    private static func drawPixelHeart(_ ctx: CGContext) {
        let grid = [
            "01100110",
            "11111111",
            "11111111",
            "11111111",
            "01111110",
            "00111100",
            "00011000"
        ]
        let cell: CGFloat = 9.0
        let ox = -CGFloat(8) * cell * 0.5
        let oy = -CGFloat(7) * cell * 0.5
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 6, color: rgba(0, 0, 0, 0.35))
        for (r, row) in grid.enumerated() {
            for (c, ch) in row.enumerated() where ch == "1" {
                let rect = CGRect(x: ox + CGFloat(c) * cell, y: oy + CGFloat(r) * cell, width: cell + 0.5, height: cell + 0.5)
                let isHighlight = (r == 1 && (c == 1 || c == 2)) || (r == 2 && c == 1)
                ctx.setFillColor(isHighlight ? rgba(1, 0.78, 0.84, 1) : rgba(0.98, 0.22, 0.42, 1))
                ctx.fill(rect)
            }
        }
        ctx.restoreGState()
    }

    private static func drawButterfly(_ ctx: CGContext, accent: CGColor) {
        ctx.saveGState()
        for sx in [-1.0, 1.0] as [CGFloat] {
            ctx.saveGState()
            ctx.scaleBy(x: sx, y: 1)
            let upper = CGMutablePath()
            upper.move(to: CGPoint(x: 2, y: 0))
            upper.addCurve(to: CGPoint(x: 40, y: -16), control1: CGPoint(x: 8, y: -38), control2: CGPoint(x: 42, y: -38))
            upper.addCurve(to: CGPoint(x: 4, y: 4), control1: CGPoint(x: 38, y: 2), control2: CGPoint(x: 18, y: 6))
            upper.closeSubpath()
            ctx.addPath(upper); ctx.setFillColor(rgba(0.70, 0.86, 1.0, 0.88)); ctx.fillPath()
            ctx.addPath(upper); ctx.setStrokeColor(accent); ctx.setLineWidth(2.4); ctx.strokePath()

            let lower = CGMutablePath()
            lower.move(to: CGPoint(x: 3, y: 2))
            lower.addCurve(to: CGPoint(x: 28, y: 26), control1: CGPoint(x: 28, y: 6), control2: CGPoint(x: 38, y: 18))
            lower.addCurve(to: CGPoint(x: 2, y: 8), control1: CGPoint(x: 16, y: 34), control2: CGPoint(x: 4, y: 22))
            lower.closeSubpath()
            ctx.addPath(lower); ctx.setFillColor(rgba(0.84, 0.72, 1.0, 0.88)); ctx.fillPath()
            ctx.addPath(lower); ctx.setStrokeColor(accent); ctx.setLineWidth(2.4); ctx.strokePath()
            ctx.restoreGState()
        }
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(CGRect(x: -2.2, y: -18, width: 4.4, height: 34), radius: 2.2))
        ctx.setFillColor(accent); ctx.fillPath()
        ctx.restoreGState()
    }

    private static func drawCrescentMoon(_ ctx: CGContext) {
        ctx.saveGState()
        let p = CGMutablePath()
        p.addArc(center: .zero, radius: 30, startAngle: 0.45, endAngle: .pi * 2 - 0.85, clockwise: false)
        p.addArc(center: CGPoint(x: 12, y: -6), radius: 24, startAngle: .pi * 2 - 1.15, endAngle: 0.82, clockwise: true)
        p.closeSubpath()
        ctx.setShadow(offset: .zero, blur: 8, color: rgba(1, 0.90, 0.48, 0.65))
        ctx.addPath(p); ctx.setFillColor(rgba(1, 0.93, 0.62, 1)); ctx.fillPath()
        ctx.restoreGState()
        drawFourPointStar(ctx, center: CGPoint(x: 20, y: -10), r: 10, color: rgba(1, 1, 1, 0.96))
        drawFourPointStar(ctx, center: CGPoint(x: 28, y: 10), r: 6.5, color: rgba(1, 0.94, 0.68, 0.95))
    }

    private static func drawFluffyCloud(_ ctx: CGContext) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 7, color: rgba(0, 0, 0, 0.25))
        ctx.setFillColor(rgba(1, 1, 1, 0.95))
        ctx.fillEllipse(in: CGRect(x: -38, y: -10, width: 32, height: 28))
        ctx.fillEllipse(in: CGRect(x: -20, y: -26, width: 42, height: 38))
        ctx.fillEllipse(in: CGRect(x: 8, y: -12, width: 32, height: 30))
        ctx.fill(CGRect(x: -24, y: 2, width: 48, height: 16))
        ctx.restoreGState()
        for dx in [-14.0, 0.0, 14.0] as [CGFloat] {
            ctx.addPath(LyricsVideoRenderCache.roundedRectPath(CGRect(x: dx - 2, y: 24, width: 4, height: 10), radius: 2))
            ctx.setFillColor(rgba(0.62, 0.86, 1.0, 0.9)); ctx.fillPath()
        }
    }

    private static func drawRibbonBow(_ ctx: CGContext) {
        let pink = rgba(0.99, 0.54, 0.72, 0.96)
        let darkPink = rgba(0.86, 0.34, 0.56, 1)
        let white = rgba(1, 1, 1, 0.96)
        ctx.saveGState()
        for sx in [-1.0, 1.0] as [CGFloat] {
            ctx.saveGState()
            ctx.scaleBy(x: sx, y: 1)
            // Tail
            let tail = CGMutablePath()
            tail.move(to: CGPoint(x: 4, y: 6))
            tail.addQuadCurve(to: CGPoint(x: 24, y: 38), control: CGPoint(x: 10, y: 28))
            ctx.addPath(tail); ctx.setStrokeColor(white); ctx.setLineWidth(14); ctx.setLineCap(.round); ctx.strokePath()
            ctx.addPath(tail); ctx.setStrokeColor(pink); ctx.setLineWidth(8); ctx.strokePath()
            // Loop
            let loop = CGMutablePath()
            loop.move(to: CGPoint(x: 2, y: -2))
            loop.addCurve(to: CGPoint(x: 40, y: -10), control1: CGPoint(x: 16, y: -32), control2: CGPoint(x: 44, y: -30))
            loop.addCurve(to: CGPoint(x: 2, y: 4), control1: CGPoint(x: 38, y: 14), control2: CGPoint(x: 16, y: 18))
            loop.closeSubpath()
            ctx.addPath(loop); ctx.setStrokeColor(white); ctx.setLineWidth(6); ctx.strokePath()
            ctx.addPath(loop); ctx.setFillColor(pink); ctx.fillPath()
            ctx.addPath(loop); ctx.setStrokeColor(darkPink); ctx.setLineWidth(1.5); ctx.strokePath()
            ctx.restoreGState()
        }
        fillRoundRect(ctx, CGRect(x: -9, y: -10, width: 18, height: 18), 7, white)
        fillRoundRect(ctx, CGRect(x: -6.5, y: -7.5, width: 13, height: 13), 5, darkPink)
        ctx.restoreGState()
    }

    private static func drawDaisyFlower(_ ctx: CGContext) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 6, color: rgba(0, 0, 0, 0.28))
        for i in 0..<8 {
            ctx.saveGState()
            ctx.rotate(by: CGFloat(i) * (.pi / 4.0))
            ctx.setFillColor(rgba(1, 1, 1, 0.98))
            ctx.fillEllipse(in: CGRect(x: -10, y: -36, width: 20, height: 30))
            ctx.setStrokeColor(rgba(0.86, 0.86, 0.90, 0.7)); ctx.setLineWidth(1.0)
            ctx.strokeEllipse(in: CGRect(x: -10, y: -36, width: 20, height: 30))
            ctx.restoreGState()
        }
        ctx.restoreGState()
        fillCircle(ctx, .zero, 14, rgba(1.0, 0.82, 0.18, 1))
        strokeCircle(ctx, .zero, 11, rgba(0.92, 0.62, 0.08, 0.55), 1.4)
    }

    private static func drawHandCrown(_ ctx: CGContext) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -32, y: 18))
        p.addLine(to: CGPoint(x: -38, y: -14))
        p.addLine(to: CGPoint(x: -14, y: 4))
        p.addLine(to: CGPoint(x: 0, y: -24))
        p.addLine(to: CGPoint(x: 14, y: 4))
        p.addLine(to: CGPoint(x: 38, y: -14))
        p.addLine(to: CGPoint(x: 32, y: 18))
        p.closeSubpath()
        ctx.saveGState()
        ctx.addPath(p); ctx.setStrokeColor(rgba(1, 1, 1, 0.96)); ctx.setLineWidth(8); ctx.setLineJoin(.round); ctx.strokePath()
        ctx.addPath(p); ctx.setFillColor(rgba(1.0, 0.82, 0.22, 1)); ctx.fillPath()
        ctx.addPath(p); ctx.setStrokeColor(rgba(0.88, 0.58, 0.06, 1)); ctx.setLineWidth(2.0); ctx.strokePath()
        for pt in [CGPoint(x: -38, y: -16), CGPoint(x: 0, y: -26), CGPoint(x: 38, y: -16)] {
            fillCircle(ctx, pt, 4.5, rgba(1, 1, 1, 0.98))
            fillCircle(ctx, pt, 2.8, rgba(1.0, 0.82, 0.22, 1))
        }
        ctx.restoreGState()
    }

    // MARK: - Vietsub / Mood Graphic Stamps

    private static func drawStampBadge(_ ctx: CGContext, text: String, sub: String, fg: CGColor, bg: CGColor, tilt: CGFloat) {
        ctx.saveGState()
        ctx.rotate(by: tilt)
        let box = CGRect(x: -68, y: -22, width: 136, height: 44)
        fillRoundRect(ctx, box, 6, bg, shadow: true)
        strokeRoundRect(ctx, box, 6, fg, 2.6)
        strokeRoundRect(ctx, box.insetBy(dx: 4, dy: 4), 3, fg.copy(alpha: 0.72) ?? fg, 1.0)
        drawText(text, at: CGPoint(x: 0, y: -5), size: 14, weight: .black, color: UIColor(cgColor: fg), mono: true, into: ctx)
        drawText(sub, at: CGPoint(x: 0, y: 10), size: 7.8, weight: .bold, color: UIColor(cgColor: fg).withAlphaComponent(0.88), mono: true, into: ctx)
        ctx.restoreGState()
    }

    private static func drawPillSticker(_ ctx: CGContext, text: String, bg: CGColor, fg: CGColor, border: CGColor) {
        let box = CGRect(x: -74, y: -18, width: 148, height: 36)
        fillRoundRect(ctx, box, 18, bg, shadow: true)
        strokeRoundRect(ctx, box, 18, border, 1.8)
        drawText(text, at: .zero, size: 10.8, weight: .heavy, color: UIColor(cgColor: fg), mono: false, into: ctx)
    }

    private static func drawTiltedBanner(_ ctx: CGContext, text: String, bg: CGColor, fg: CGColor) {
        ctx.saveGState()
        ctx.rotate(by: -0.05)
        let box = CGRect(x: -68, y: -18, width: 136, height: 36)
        fillRoundRect(ctx, box.insetBy(dx: -3, dy: -3), 10, rgba(1, 1, 1, 0.96), shadow: true)
        fillRoundRect(ctx, box, 7, bg)
        drawText(text, at: .zero, size: 13, weight: .black, color: UIColor(cgColor: fg), mono: false, into: ctx)
        ctx.restoreGState()
    }

    private static func drawMoodSticker(_ ctx: CGContext) {
        ctx.saveGState()
        ctx.rotate(by: 0.04)
        let box = CGRect(x: -66, y: -20, width: 132, height: 40)
        fillRoundRect(ctx, box.insetBy(dx: -3, dy: -3), 23, rgba(1, 1, 1, 0.98), shadow: true)
        fillRoundRect(ctx, box, 20, rgba(1.0, 0.90, 0.24, 1))
        strokeRoundRect(ctx, box, 20, rgba(0.10, 0.10, 0.12, 1), 2.2)
        drawText("100% MOOD ♥", at: .zero, size: 12.2, weight: .black, color: UIColor(white: 0.08, alpha: 1), mono: false, into: ctx)
        ctx.restoreGState()
    }

    // MARK: - Low-level Primitives

    private static func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CGColor {
        CGColor(colorSpace: LyricsVideoRenderCache.sharedColorSpace, components: [r, g, b, a])
            ?? LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: Double(r), g: Double(g), b: Double(b), a: Double(a)))
    }

    private static func fillCircle(_ ctx: CGContext, _ center: CGPoint, _ r: CGFloat, _ color: CGColor, shadow: Bool = false) {
        ctx.saveGState()
        if shadow { ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 7, color: rgba(0, 0, 0, 0.34)) }
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        ctx.restoreGState()
    }

    private static func strokeCircle(_ ctx: CGContext, _ center: CGPoint, _ r: CGFloat, _ color: CGColor, _ lw: CGFloat) {
        ctx.setStrokeColor(color); ctx.setLineWidth(lw)
        ctx.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    }

    private static func fillRoundRect(_ ctx: CGContext, _ rect: CGRect, _ radius: CGFloat, _ color: CGColor, shadow: Bool = false) {
        ctx.saveGState()
        if shadow { ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 7, color: rgba(0, 0, 0, 0.34)) }
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(rect, radius: radius))
        ctx.setFillColor(color); ctx.fillPath()
        ctx.restoreGState()
    }

    private static func strokeRoundRect(_ ctx: CGContext, _ rect: CGRect, _ radius: CGFloat, _ color: CGColor, _ lw: CGFloat) {
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(rect, radius: radius))
        ctx.setStrokeColor(color); ctx.setLineWidth(lw); ctx.strokePath()
    }

    private static func drawFourPointStar(_ ctx: CGContext, center: CGPoint, r: CGFloat, color: CGColor, outline: CGColor? = nil) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: center.x, y: center.y - r))
        p.addQuadCurve(to: CGPoint(x: center.x + r, y: center.y), control: center)
        p.addQuadCurve(to: CGPoint(x: center.x, y: center.y + r), control: center)
        p.addQuadCurve(to: CGPoint(x: center.x - r, y: center.y), control: center)
        p.addQuadCurve(to: CGPoint(x: center.x, y: center.y - r), control: center)
        p.closeSubpath()
        if let outline {
            ctx.addPath(p); ctx.setStrokeColor(outline); ctx.setLineWidth(3.0); ctx.setLineJoin(.round); ctx.strokePath()
        }
        ctx.addPath(p); ctx.setFillColor(color); ctx.fillPath()
    }

    private static func drawHeartPath(_ ctx: CGContext, center: CGPoint, size: CGFloat, fill: CGColor, stroke: CGColor, lineWidth: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        let s = size / 32.0
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: 26 * s))
        p.addCurve(to: CGPoint(x: -30 * s, y: -6 * s), control1: CGPoint(x: -22 * s, y: 12 * s), control2: CGPoint(x: -32 * s, y: 2 * s))
        p.addCurve(to: CGPoint(x: 0, y: -12 * s), control1: CGPoint(x: -28 * s, y: -24 * s), control2: CGPoint(x: -8 * s, y: -26 * s))
        p.addCurve(to: CGPoint(x: 30 * s, y: -6 * s), control1: CGPoint(x: 8 * s, y: -26 * s), control2: CGPoint(x: 28 * s, y: -24 * s))
        p.addCurve(to: CGPoint(x: 0, y: 26 * s), control1: CGPoint(x: 32 * s, y: 2 * s), control2: CGPoint(x: 22 * s, y: 12 * s))
        p.closeSubpath()
        ctx.addPath(p); ctx.setStrokeColor(stroke); ctx.setLineWidth(lineWidth); ctx.setLineJoin(.round); ctx.strokePath()
        ctx.addPath(p); ctx.setFillColor(fill); ctx.fillPath()
        ctx.restoreGState()
    }

    private static func drawText(_ text: String, at center: CGPoint, size: CGFloat, weight: UIFont.Weight, color: UIColor, mono: Bool, into ctx: CGContext) {
        let font = mono ? UIFont.monospacedSystemFont(ofSize: size, weight: weight) : UIFont.systemFont(ofSize: size, weight: weight)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .kern: mono ? 0.6 : 0.4
        ]))
        var asc: CGFloat = 0, desc: CGFloat = 0
        let w = CGFloat(CTLineGetTypographicBounds(line, &asc, &desc, nil))
        ctx.saveGState()
        ctx.translateBy(x: center.x - w * 0.5, y: center.y + (asc - desc) * 0.5)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func drawFlipped(_ image: CGImage, in rect: CGRect, into ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: rect)
        ctx.restoreGState()
    }
}
