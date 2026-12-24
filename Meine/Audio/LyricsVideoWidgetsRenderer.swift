import CoreGraphics
import CoreText
import Foundation
import UIKit

// MARK: - Rich Player Widgets & 9 Music Wave Visualizers (v5.61)
// Rendered via CoreGraphics/CoreText for 100% WYSIWYG parity between live preview and H.264 export.

enum LyricsVideoWidgetsRenderer {

    // MARK: - Pre-Computed Colors, Gradients & Sprite Helpers

    private static let shadowBlack65 = UIColor.black.withAlphaComponent(0.65).cgColor
    private static let shadowBlack60 = UIColor.black.withAlphaComponent(0.60).cgColor
    private static let shadowBlack58 = UIColor.black.withAlphaComponent(0.58).cgColor
    private static let shadowBlack55 = UIColor.black.withAlphaComponent(0.55).cgColor
    private static let shadowBlack45 = UIColor.black.withAlphaComponent(0.45).cgColor

    private static let white92 = UIColor.white.withAlphaComponent(0.92).cgColor
    private static let white75 = UIColor.white.withAlphaComponent(0.75).cgColor
    private static let white65 = UIColor.white.withAlphaComponent(0.65).cgColor
    private static let white35 = UIColor.white.withAlphaComponent(0.35).cgColor
    private static let white30 = UIColor.white.withAlphaComponent(0.30).cgColor
    private static let white26 = UIColor.white.withAlphaComponent(0.26).cgColor
    private static let white25 = UIColor.white.withAlphaComponent(0.25).cgColor
    private static let white24 = UIColor.white.withAlphaComponent(0.24).cgColor
    private static let white22 = UIColor.white.withAlphaComponent(0.22).cgColor

    private static let nowPlayingTimeColor = UIColor.white.withAlphaComponent(0.62)
    private static let hubWhiteColor = UIColor(white: 0.92, alpha: 1).cgColor
    private static let hubSpokeColor = UIColor(white: 0.15, alpha: 1).cgColor
    private static let hubCenterColor = UIColor(white: 0.12, alpha: 1).cgColor

    private static let vinylSheenGradient: CGGradient? = CGGradient(
        colorsSpace: LyricsVideoRenderCache.sharedColorSpace,
        colors: [
            UIColor(white: 0.14, alpha: 1).cgColor,
            UIColor(white: 0.04, alpha: 1).cgColor,
            UIColor(white: 0.11, alpha: 1).cgColor
        ] as CFArray,
        locations: [0, 0.5, 1]
    )

    private static let cdIridescentGradient: CGGradient? = CGGradient(
        colorsSpace: LyricsVideoRenderCache.sharedColorSpace,
        colors: [
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 56.0 / 255.0, g: 189.0 / 255.0, b: 248.0 / 255.0)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 244.0 / 255.0, g: 114.0 / 255.0, b: 182.0 / 255.0)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 253.0 / 255.0, g: 224.0 / 255.0, b: 71.0 / 255.0)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 52.0 / 255.0, g: 211.0 / 255.0, b: 153.0 / 255.0))
        ] as CFArray,
        locations: [0, 0.35, 0.68, 1]
    )

    private struct WidgetCacheContext {
        let cache: LyricsVideoRenderCache
        let rasterScale: CGFloat
        let sKey: Int
        let rsKey: Int
        let artKey: String
    }

    private static func makeCacheContext(_ cache: LyricsVideoRenderCache?, s: CGFloat, userScale: CGFloat, artwork: CGImage?) -> WidgetCacheContext? {
        guard let cache, s.isFinite, s > 0, userScale.isFinite, userScale > 0 else { return nil }
        let qRS = max(0.25, min(3.0, (userScale * 20.0).rounded() / 20.0))
        let artKey = artwork.map { "\(ObjectIdentifier($0).hashValue)" } ?? "nil"
        return WidgetCacheContext(
            cache: cache,
            rasterScale: qRS,
            sKey: Int((s * 100.0).rounded()),
            rsKey: Int((qRS * 100.0).rounded()),
            artKey: artKey
        )
    }

    private static func shadowPad(blur: CGFloat, offset: CGSize, rasterScale: CGFloat) -> CGFloat {
        // CGContext.setShadow blur and offset operate in base-space device pixels (unscaled by CTM).
        let pixelPad = ceil(blur * 2.25 + max(abs(offset.width), abs(offset.height)) + 2.0)
        return ceil(pixelPad / min(1.0, max(0.25, rasterScale)))
    }

    private static func cachedWidgetSprite(
        cc: WidgetCacheContext,
        key: String,
        bounds: CGRect,
        draw: (CGContext) -> Void
    ) -> LyricsVideoRenderCache.CGImageBox? {
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else { return nil }
        let rs = cc.rasterScale
        let pw = Int(ceil(bounds.width * rs))
        let ph = Int(ceil(bounds.height * rs))
        guard pw > 0, ph > 0, pw <= 4096, ph <= 4096, pw * ph * 4 <= 32 * 1024 * 1024 else { return nil }
        let logicalSize = CGSize(width: CGFloat(pw) / rs, height: CGFloat(ph) / rs)
        return cc.cache.sprite(forKey: key, originOffset: bounds.origin, logicalSize: logicalSize) {
            guard let off = LyricsVideoRenderCache.makeBitmapContext(width: pw, height: ph) else { return nil }
            off.interpolationQuality = .high
            // Match renderFrame's top-left flipped CTM with bounds.origin at top-left pixel (0, 0).
            off.translateBy(x: 0, y: CGFloat(ph))
            off.scaleBy(x: rs, y: -rs)
            off.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
            draw(off)
            return off.makeImage()
        }
    }

    private static func blitSprite(_ box: LyricsVideoRenderCache.CGImageBox, into ctx: CGContext) {
        let r = CGRect(origin: box.originOffset, size: box.logicalSize)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: r.minY + r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(box.image, in: r)
        ctx.restoreGState()
    }

    private static func textPairKey(_ title: String, _ artist: String) -> String {
        "\(title.utf8.count):\(title)|\(artist.utf8.count):\(artist)"
    }

    // MARK: - Player Widget Dispatcher (Vinyl, CD, Cover, Polaroid, iPhone UI, Cassette, iPod)

    static func drawPlayerWidget(
        into ctx: CGContext,
        size: CGSize,
        scale: CGFloat,
        project: LyricsVideoProject,
        title: String,
        artist: String,
        artwork: CGImage?,
        time: Double,
        duration: Double,
        cache: LyricsVideoRenderCache? = nil
    ) {
        let style = project.trackCardStyle
        guard project.showTrackInfo, style != .none, style != .blurredUIBackdrop else { return }

        let userScale = CGFloat(min(max(project.trackCardScale, 0.35), 2.4))
        let isPortrait = size.height >= size.width
        let defaultCenter: CGPoint = {
            switch style {
            case .vinyl, .cdDisc, .coverSquare, .polaroid, .cassette, .ipodClassic:
                return CGPoint(x: size.width * 0.5, y: size.height * (isPortrait ? 0.27 : 0.30))
            case .iphoneNowPlaying:
                return CGPoint(x: size.width * 0.5, y: size.height * (isPortrait ? 0.22 : 0.24))
            case .spotifyCard:
                return CGPoint(x: size.width * 0.5, y: size.height - 94 * scale)
            case .compactCorner:
                let placeBottom = (project.layoutPreset == .minimalTop)
                return CGPoint(x: size.width * 0.5, y: placeBottom ? (size.height - 76 * scale) : (80 * scale))
            case .ccPill:
                return CGPoint(x: 110 * scale, y: 44 * scale)
            case .none, .blurredUIBackdrop:
                return CGPoint(x: size.width * 0.5, y: size.height * 0.25)
            }
        }()

        let cx = defaultCenter.x + CGFloat(project.trackCardOffsetX) * size.width
        let cy = defaultCenter.y + CGFloat(project.trackCardOffsetY) * size.height

        ctx.saveGState()
        ctx.translateBy(x: cx, y: cy)
        ctx.scaleBy(x: userScale, y: userScale)

        let s = scale
        let progress = duration > 0 ? min(1, max(0, time / duration)) : 0
        let cc = makeCacheContext(cache, s: s, userScale: userScale, artwork: artwork)
        switch style {
        case .vinyl:
            drawVinyl(into: ctx, s: s, artwork: artwork, time: time, accent: project.accentColor, cc: cc)
        case .cdDisc:
            drawCDDisc(into: ctx, s: s, artwork: artwork, time: time, accent: project.accentColor, cc: cc)
        case .coverSquare:
            drawCoverSquare(into: ctx, s: s, artwork: artwork, title: title, artist: artist, fontChoice: project.titleFontChoice, activeColor: project.activeColor, cc: cc)
        case .polaroid:
            drawPolaroid(into: ctx, s: s, artwork: artwork, title: title, artist: artist, time: time, cc: cc)
        case .iphoneNowPlaying:
            drawIPhoneNowPlaying(into: ctx, s: s, isPortrait: isPortrait, title: title, artist: artist, artwork: artwork, time: time, duration: duration, progress: progress, fontChoice: project.titleFontChoice, cc: cc)
        case .cassette:
            drawCassette(into: ctx, s: s, title: title, artist: artist, time: time, accent: project.accentColor, cc: cc)
        case .ipodClassic:
            drawIPodClassic(into: ctx, s: s, title: title, artist: artist, artwork: artwork, progress: progress, accent: project.accentColor, cc: cc)
        case .spotifyCard:
            ctx.translateBy(x: -defaultCenter.x, y: -defaultCenter.y)
            LyricsVideoEffectsRenderer.drawSpotifyCard(
                into: ctx, size: size, scale: scale, title: title, artist: artist,
                artwork: artwork, time: time, duration: duration, isBlurredBackdrop: false,
                titleFontChoice: project.titleFontChoice
            )
        case .ccPill:
            ctx.translateBy(x: -defaultCenter.x, y: -defaultCenter.y)
            LyricsVideoEffectsRenderer.drawCCPill(into: ctx, size: size, scale: scale, title: title)
        case .compactCorner:
            drawCompactCornerCentered(into: ctx, width: size.width, s: s, title: title, artist: artist, artwork: artwork, fontChoice: project.titleFontChoice, activeColor: project.activeColor, shadowColor: project.shadowColor, cc: cc)
        case .none, .blurredUIBackdrop:
            break
        }
        ctx.restoreGState()
    }

    // 1. Spinning Vinyl Record + Grooves + Center Artwork Label + Tonearm
    private static func drawVinyl(into ctx: CGContext, s: CGFloat, artwork: CGImage?, time: Double, accent: LyricsVideoRGBA, cc: WidgetCacheContext?) {
        let r = 132 * s
        let discRect = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)

        // Outer soft shadow
        if let cc {
            let pad = shadowPad(blur: 28 * s, offset: CGSize(width: 0, height: 14 * s), rasterScale: cc.rasterScale)
            if let sh = cachedWidgetSprite(cc: cc, key: "vinyl_sh|\(cc.sKey)|\(cc.rsKey)", bounds: discRect.insetBy(dx: -pad, dy: -pad), draw: { off in
                drawVinylShadow(into: off, discRect: discRect, s: s)
            }) {
                blitSprite(sh, into: ctx)
            } else {
                drawVinylShadow(into: ctx, discRect: discRect, s: s)
            }
        } else {
            drawVinylShadow(into: ctx, discRect: discRect, s: s)
        }

        // Rotating vinyl body (includes rotationally invariant outer rim highlight)
        ctx.saveGState()
        ctx.rotate(by: CGFloat(time * 0.95))
        if let cc {
            let discPad = ceil(max(1.2, 1.8 * s) + 2.0)
            let discKey = "vinyl_disc|\(cc.sKey)|\(cc.rsKey)|\(cc.artKey)|\(LyricsVideoRenderCache.colorKey(accent))"
            if let disc = cachedWidgetSprite(cc: cc, key: discKey, bounds: discRect.insetBy(dx: -discPad, dy: -discPad), draw: { off in
                drawVinylDisc(into: off, r: r, discRect: discRect, s: s, artwork: artwork, accent: accent)
            }) {
                blitSprite(disc, into: ctx)
            } else {
                drawVinylDisc(into: ctx, r: r, discRect: discRect, s: s, artwork: artwork, accent: accent)
            }
        } else {
            drawVinylDisc(into: ctx, r: r, discRect: discRect, s: s, artwork: artwork, accent: accent)
        }
        ctx.restoreGState()

        // Minimalist silver tonearm (pivoted top-right, baked at resting angle 0.42)
        let pivot = CGPoint(x: r * 0.86, y: -r * 0.78)
        let sway = CGFloat(sin(time * 0.7) * 0.015)
        ctx.saveGState()
        ctx.translateBy(x: pivot.x, y: pivot.y)
        ctx.rotate(by: sway)
        if let cc {
            let armPad = shadowPad(blur: 6 * s, offset: CGSize(width: 2 * s, height: 4 * s), rasterScale: cc.rasterScale)
            let armBounds = CGRect(x: -100 * s, y: -24 * s, width: 126 * s, height: 176 * s).insetBy(dx: -armPad, dy: -armPad)
            if let arm = cachedWidgetSprite(cc: cc, key: "vinyl_arm|\(cc.sKey)|\(cc.rsKey)", bounds: armBounds, draw: { off in
                drawVinylTonearmAtPivot(into: off, r: r, s: s)
            }) {
                blitSprite(arm, into: ctx)
            } else {
                drawVinylTonearmAtPivot(into: ctx, r: r, s: s)
            }
        } else {
            drawVinylTonearmAtPivot(into: ctx, r: r, s: s)
        }
        ctx.restoreGState()
    }

    private static func drawVinylShadow(into ctx: CGContext, discRect: CGRect, s: CGFloat) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14 * s), blur: 28 * s, color: shadowBlack65)
        ctx.setFillColor(UIColor(white: 0.06, alpha: 1).cgColor)
        ctx.fillEllipse(in: discRect)
        ctx.restoreGState()
    }

    private static func drawVinylDisc(into ctx: CGContext, r: CGFloat, discRect: CGRect, s: CGFloat, artwork: CGImage?, accent: LyricsVideoRGBA) {
        // Metallic radial sheen
        ctx.saveGState()
        ctx.addEllipse(in: discRect)
        ctx.clip()
        if let g = vinylSheenGradient {
            ctx.drawLinearGradient(g, start: CGPoint(x: -r, y: -r), end: CGPoint(x: r, y: r), options: [])
        }
        ctx.restoreGState()

        // Concentric vinyl grooves
        ctx.setLineWidth(max(0.6, 0.9 * s))
        for i in stride(from: 56, through: 124, by: 5) {
            let gr = CGFloat(i) * s
            let alpha: CGFloat = (i % 15 == 0) ? 0.16 : 0.08
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(alpha).cgColor)
            ctx.strokeEllipse(in: CGRect(x: -gr, y: -gr, width: gr * 2, height: gr * 2))
        }

        // Center artwork label
        let labelR = 48 * s
        let labelRect = CGRect(x: -labelR, y: -labelR, width: labelR * 2, height: labelR * 2)
        drawClippedCircleArtwork(artwork, in: labelRect, fallback: accent, into: ctx)
        ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: accent.withAlpha(0.75)))
        ctx.setLineWidth(max(1.5, 2.2 * s))
        ctx.strokeEllipse(in: labelRect)

        // Spindle hole
        let holeR = 7.5 * s
        ctx.setFillColor(UIColor(white: 0.05, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: -holeR, y: -holeR, width: holeR * 2, height: holeR * 2))
        ctx.setStrokeColor(white35)
        ctx.setLineWidth(max(0.8, 1.0 * s))
        ctx.strokeEllipse(in: CGRect(x: -holeR, y: -holeR, width: holeR * 2, height: holeR * 2))

        // Outer subtle rim highlight
        ctx.setStrokeColor(white22)
        ctx.setLineWidth(max(1.2, 1.8 * s))
        ctx.strokeEllipse(in: discRect)
    }

    private static func drawVinylTonearmAtPivot(into ctx: CGContext, r: CGFloat, s: CGFloat) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 2 * s, height: 4 * s), blur: 6 * s, color: shadowBlack55)
        ctx.setFillColor(UIColor(white: 0.78, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: -13 * s, y: -13 * s, width: 26 * s, height: 26 * s))
        ctx.setFillColor(UIColor(white: 0.25, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: -5 * s, y: -5 * s, width: 10 * s, height: 10 * s))
        ctx.rotate(by: 0.42)
        ctx.setStrokeColor(UIColor(white: 0.84, alpha: 1).cgColor)
        ctx.setLineWidth(4.5 * s)
        ctx.setLineCap(.round)
        ctx.move(to: .zero)
        ctx.addLine(to: CGPoint(x: 0, y: r * 0.92))
        ctx.addLine(to: CGPoint(x: -14 * s, y: r * 1.08))
        ctx.strokePath()
        // Cartridge head
        let head = CGRect(x: -22 * s, y: r * 1.04, width: 14 * s, height: 20 * s)
        ctx.setFillColor(UIColor(white: 0.16, alpha: 1).cgColor)
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(head, radius: 3 * s))
        ctx.fillPath()
        ctx.restoreGState()
    }

    // 2. Spinning Iridescent CD Disc
    private static func drawCDDisc(into ctx: CGContext, s: CGFloat, artwork: CGImage?, time: Double, accent: LyricsVideoRGBA, cc: WidgetCacheContext?) {
        let r = 122 * s
        let rect = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)

        if let cc {
            let pad = shadowPad(blur: 24 * s, offset: CGSize(width: 0, height: 12 * s), rasterScale: cc.rasterScale)
            if let sh = cachedWidgetSprite(cc: cc, key: "cd_sh|\(cc.sKey)|\(cc.rsKey)", bounds: rect.insetBy(dx: -pad, dy: -pad), draw: { off in
                drawCDShadow(into: off, rect: rect, s: s)
            }) {
                blitSprite(sh, into: ctx)
            } else {
                drawCDShadow(into: ctx, rect: rect, s: s)
            }
        } else {
            drawCDShadow(into: ctx, rect: rect, s: s)
        }

        ctx.saveGState()
        ctx.rotate(by: CGFloat(time * 1.25))
        if let cc {
            let discPad = ceil(max(1.2, 1.8 * s) + 2.0)
            let discKey = "cd_disc|\(cc.sKey)|\(cc.rsKey)|\(cc.artKey)|\(LyricsVideoRenderCache.colorKey(accent))"
            if let disc = cachedWidgetSprite(cc: cc, key: discKey, bounds: rect.insetBy(dx: -discPad, dy: -discPad), draw: { off in
                drawCDBody(into: off, r: r, rect: rect, s: s, artwork: artwork, accent: accent)
            }) {
                blitSprite(disc, into: ctx)
            } else {
                drawCDBody(into: ctx, r: r, rect: rect, s: s, artwork: artwork, accent: accent)
            }
        } else {
            drawCDBody(into: ctx, r: r, rect: rect, s: s, artwork: artwork, accent: accent)
        }
        ctx.restoreGState()
    }

    private static func drawCDShadow(into ctx: CGContext, rect: CGRect, s: CGFloat) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 12 * s), blur: 24 * s, color: shadowBlack55)
        ctx.setFillColor(UIColor(white: 0.85, alpha: 1).cgColor)
        ctx.fillEllipse(in: rect)
        ctx.restoreGState()
    }

    private static func drawCDBody(into ctx: CGContext, r: CGFloat, rect: CGRect, s: CGFloat, artwork: CGImage?, accent: LyricsVideoRGBA) {
        drawClippedCircleArtwork(artwork, in: rect, fallback: accent, into: ctx)
        // Iridescent rainbow sheen overlay
        ctx.saveGState()
        ctx.addEllipse(in: rect)
        ctx.clip()
        ctx.setBlendMode(.screen)
        ctx.setAlpha(0.38)
        if let g = cdIridescentGradient {
            ctx.drawLinearGradient(g, start: CGPoint(x: -r, y: -r * 0.4), end: CGPoint(x: r, y: r * 0.4), options: [])
        }
        ctx.restoreGState()
        // Clear inner plastic ring + hole
        let innerR = 32 * s
        ctx.setFillColor(white30)
        ctx.fillEllipse(in: CGRect(x: -innerR, y: -innerR, width: innerR * 2, height: innerR * 2))
        let holeR = 16 * s
        ctx.setFillColor(UIColor(white: 0.08, alpha: 0.92).cgColor)
        ctx.fillEllipse(in: CGRect(x: -holeR, y: -holeR, width: holeR * 2, height: holeR * 2))
        ctx.setStrokeColor(white65)
        ctx.setLineWidth(max(1.2, 1.8 * s))
        ctx.strokeEllipse(in: rect)
        ctx.strokeEllipse(in: CGRect(x: -holeR, y: -holeR, width: holeR * 2, height: holeR * 2))
    }

    // 3. Rounded Cover Art Card + Title/Artist
    private static func drawCoverSquare(into ctx: CGContext, s: CGFloat, artwork: CGImage?, title: String, artist: String, fontChoice: String, activeColor: LyricsVideoRGBA, cc: WidgetCacheContext?) {
        let box = 204 * s
        let r = CGRect(x: -box * 0.5, y: -box * 0.5 - 16 * s, width: box, height: box)
        if let cc {
            let pad = shadowPad(blur: 28 * s, offset: CGSize(width: 0, height: 14 * s), rasterScale: cc.rasterScale)
            let bounds = CGRect(x: -170 * s, y: r.minY, width: 340 * s, height: (r.maxY + 74 * s) - r.minY).insetBy(dx: -pad, dy: -pad)
            let key = "cover|\(cc.sKey)|\(cc.rsKey)|\(cc.artKey)|\(fontChoice)|\(LyricsVideoRenderCache.colorKey(activeColor))|\(textPairKey(title, artist))"
            if let sprite = cachedWidgetSprite(cc: cc, key: key, bounds: bounds, draw: { off in
                drawCoverSquareDirect(into: off, r: r, s: s, artwork: artwork, title: title, artist: artist, fontChoice: fontChoice, activeColor: activeColor)
            }) {
                blitSprite(sprite, into: ctx)
                return
            }
        }
        drawCoverSquareDirect(into: ctx, r: r, s: s, artwork: artwork, title: title, artist: artist, fontChoice: fontChoice, activeColor: activeColor)
    }

    private static func drawCoverSquareDirect(into ctx: CGContext, r: CGRect, s: CGFloat, artwork: CGImage?, title: String, artist: String, fontChoice: String, activeColor: LyricsVideoRGBA) {
        let cardPath = LyricsVideoRenderCache.roundedRectPath(r, radius: 22 * s)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14 * s), blur: 28 * s, color: shadowBlack58)
        ctx.setFillColor(UIColor(white: 0.14, alpha: 1).cgColor)
        ctx.addPath(cardPath)
        ctx.fillPath()
        ctx.restoreGState()
        drawRoundedArtwork(artwork, in: r, radius: 22 * s, into: ctx)
        ctx.setStrokeColor(white24)
        ctx.setLineWidth(max(1.0, 1.5 * s))
        ctx.addPath(cardPath)
        ctx.strokePath()

        drawCenteredText(title, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 22 * s, weight: 700), color: activeColor.uiColor, centerY: r.maxY + 26 * s, maxW: 320 * s, into: ctx)
        drawCenteredText(artist, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 15 * s, weight: 500), color: activeColor.withAlpha(0.72).uiColor, centerY: r.maxY + 48 * s, maxW: 300 * s, into: ctx)
    }

    // 4. Vintage Polaroid Frame
    private static func drawPolaroid(into ctx: CGContext, s: CGFloat, artwork: CGImage?, title: String, artist: String, time: Double, cc: WidgetCacheContext?) {
        let tilt = CGFloat(-0.045 + sin(time * 0.9) * 0.012)
        let w = 224 * s
        let h = 268 * s
        let frameR = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
        ctx.saveGState()
        ctx.rotate(by: tilt)
        if let cc {
            let pad = shadowPad(blur: 26 * s, offset: CGSize(width: 0, height: 14 * s), rasterScale: cc.rasterScale)
            let key = "polaroid|\(cc.sKey)|\(cc.rsKey)|\(cc.artKey)|\(textPairKey(title, artist))"
            if let sprite = cachedWidgetSprite(cc: cc, key: key, bounds: frameR.insetBy(dx: -pad, dy: -pad), draw: { off in
                drawPolaroidDirect(into: off, w: w, frameR: frameR, s: s, artwork: artwork, title: title, artist: artist)
            }) {
                blitSprite(sprite, into: ctx)
                ctx.restoreGState()
                return
            }
        }
        drawPolaroidDirect(into: ctx, w: w, frameR: frameR, s: s, artwork: artwork, title: title, artist: artist)
        ctx.restoreGState()
    }

    private static func drawPolaroidDirect(into ctx: CGContext, w: CGFloat, frameR: CGRect, s: CGFloat, artwork: CGImage?, title: String, artist: String) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14 * s), blur: 26 * s, color: shadowBlack55)
        ctx.setFillColor(UIColor(red: 0.97, green: 0.96, blue: 0.93, alpha: 1).cgColor)
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(frameR, radius: 4 * s))
        ctx.fillPath()
        ctx.restoreGState()

        let photoR = CGRect(x: frameR.minX + 14 * s, y: frameR.minY + 14 * s, width: w - 28 * s, height: w - 28 * s)
        drawRoundedArtwork(artwork, in: photoR, radius: 2 * s, into: ctx)

        drawCenteredText(title, font: CustomFontManager.resolvedStudioUIFont(choice: "PatrickHand-Regular", size: 21 * s, weight: 400), color: UIColor(white: 0.14, alpha: 1), centerY: photoR.maxY + 24 * s, maxW: w - 24 * s, into: ctx)
        drawCenteredText(artist, font: CustomFontManager.resolvedStudioUIFont(choice: "PatrickHand-Regular", size: 13 * s, weight: 400), color: UIColor(white: 0.42, alpha: 1), centerY: photoR.maxY + 43 * s, maxW: w - 24 * s, into: ctx)
    }

    // 5. iPhone Lock Screen / Now Playing Glass Widget
    private static func drawIPhoneNowPlaying(into ctx: CGContext, s: CGFloat, isPortrait: Bool, title: String, artist: String, artwork: CGImage?, time: Double, duration: Double, progress: Double, fontChoice: String, cc: WidgetCacheContext?) {
        let w = (isPortrait ? 520 : 480) * s
        let h = 196 * s
        let cardR = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
        let pad = 22 * s
        let artS = 72 * s
        let artR = CGRect(x: cardR.minX + pad, y: cardR.minY + pad, width: artS, height: artS)
        let barW = w - pad * 2
        let barR = CGRect(x: cardR.minX + pad, y: artR.maxY + 22 * s, width: barW, height: 6 * s)

        if let cc {
            let sPad = shadowPad(blur: 32 * s, offset: CGSize(width: 0, height: 14 * s), rasterScale: cc.rasterScale)
            let key = "iphone|\(isPortrait ? 1 : 0)|\(cc.sKey)|\(cc.rsKey)|\(cc.artKey)|\(fontChoice)|\(textPairKey(title, artist))"
            if let sprite = cachedWidgetSprite(cc: cc, key: key, bounds: cardR.insetBy(dx: -sPad, dy: -sPad), draw: { off in
                drawIPhoneNowPlayingStatic(into: off, cardR: cardR, artR: artR, barR: barR, s: s, title: title, artist: artist, artwork: artwork, fontChoice: fontChoice)
            }) {
                blitSprite(sprite, into: ctx)
            } else {
                drawIPhoneNowPlayingStatic(into: ctx, cardR: cardR, artR: artR, barR: barR, s: s, title: title, artist: artist, artwork: artwork, fontChoice: fontChoice)
            }
        } else {
            drawIPhoneNowPlayingStatic(into: ctx, cardR: cardR, artR: artR, barR: barR, s: s, title: title, artist: artist, artwork: artwork, fontChoice: fontChoice)
        }

        // Dynamic overlay: waveform glyph, progress fill, and quantized elapsed/remaining time labels
        ctx.saveGState()
        let waveX = cardR.maxX - pad - 22 * s
        ctx.setFillColor(white75)
        for i in 0..<4 {
            let bh = (6 + 12 * abs(sin(time * 5.4 + Double(i) * 1.1))) * s
            let br = CGRect(x: waveX + CGFloat(i) * 5.5 * s, y: artR.midY - bh * 0.5, width: 3.0 * s, height: bh)
            ctx.addPath(LyricsVideoRenderCache.roundedRectPath(br, radius: 1.5 * s))
            ctx.fillPath()
        }

        let fillR = CGRect(x: barR.minX, y: barR.minY, width: max(6 * s, barW * CGFloat(progress)), height: 6 * s)
        ctx.setFillColor(white92)
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(fillR, radius: 3 * s))
        ctx.fillPath()

        let elapsedSec = quantizedSeconds(time)
        let remSec = quantizedSeconds(duration - time)
        let timeY = barR.maxY + 14 * s
        if let cc {
            let elBox = cc.cache.ctLine(forKey: "np_el|\(cc.sKey)|\(elapsedSec)") {
                let tFont = UIFont.monospacedDigitSystemFont(ofSize: 12 * s, weight: .medium)
                return makeTruncatedLine(fmtSeconds(elapsedSec), font: tFont, color: nowPlayingTimeColor, maxW: 60 * s)
            }
            drawCTLine(elBox.line, at: CGPoint(x: barR.minX, y: timeY), into: ctx)
            let rmBox = cc.cache.ctLine(forKey: "np_rm|\(cc.sKey)|\(remSec)") {
                let tFont = UIFont.monospacedDigitSystemFont(ofSize: 12 * s, weight: .medium)
                return makeTruncatedLine("-" + fmtSeconds(remSec), font: tFont, color: nowPlayingTimeColor, maxW: 50 * s)
            }
            drawCTLine(rmBox.line, at: CGPoint(x: barR.maxX - 42 * s, y: timeY), into: ctx)
        } else {
            let tFont = UIFont.monospacedDigitSystemFont(ofSize: 12 * s, weight: .medium)
            drawLeftText(fmtSeconds(elapsedSec), font: tFont, color: nowPlayingTimeColor, at: CGPoint(x: barR.minX, y: timeY), maxW: 60 * s, into: ctx)
            drawLeftText("-" + fmtSeconds(remSec), font: tFont, color: nowPlayingTimeColor, at: CGPoint(x: barR.maxX - 42 * s, y: timeY), maxW: 50 * s, into: ctx)
        }
        ctx.restoreGState()
    }

    private static func drawIPhoneNowPlayingStatic(into ctx: CGContext, cardR: CGRect, artR: CGRect, barR: CGRect, s: CGFloat, title: String, artist: String, artwork: CGImage?, fontChoice: String) {
        let bgPath = LyricsVideoRenderCache.roundedRectPath(cardR, radius: 34 * s)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14 * s), blur: 32 * s, color: shadowBlack45)
        ctx.addPath(bgPath)
        ctx.setFillColor(UIColor(white: 0.12, alpha: 0.72).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(bgPath)
        ctx.setStrokeColor(white26)
        ctx.setLineWidth(max(1, 1.3 * s))
        ctx.strokePath()

        drawRoundedArtwork(artwork, in: artR, radius: 14 * s, into: ctx)

        let tx = artR.maxX + 16 * s
        let maxTW = cardR.maxX - tx - 56 * s
        drawLeftText(title, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 20 * s, weight: 700), color: .white, at: CGPoint(x: tx, y: artR.minY + 30 * s), maxW: maxTW, into: ctx)
        drawLeftText(artist, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 15 * s, weight: 500), color: UIColor.white.withAlphaComponent(0.68), at: CGPoint(x: tx, y: artR.minY + 54 * s), maxW: maxTW, into: ctx)

        // Progress bar track
        ctx.setFillColor(white24)
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(barR, radius: 3 * s))
        ctx.fillPath()

        // Transport glyphs: ⏮  ⏸  ⏭
        let ctrlY = cardR.maxY - 34 * s
        drawTransportControls(into: ctx, center: CGPoint(x: 0, y: ctrlY), s: s, color: .white)
        ctx.restoreGState()
    }

    // 6. Retro Spinning Cassette Tape
    private static func drawCassette(into ctx: CGContext, s: CGFloat, title: String, artist: String, time: Double, accent: LyricsVideoRGBA, cc: WidgetCacheContext?) {
        let w = 310 * s
        let h = 194 * s
        let bodyR = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
        let labelR = CGRect(x: -w * 0.44, y: -h * 0.40, width: w * 0.88, height: h * 0.60)
        let winR = CGRect(x: -w * 0.34, y: labelR.minY + 46 * s, width: w * 0.68, height: 50 * s)

        if let cc {
            let pad = shadowPad(blur: 26 * s, offset: CGSize(width: 0, height: 12 * s), rasterScale: cc.rasterScale)
            let key = "cassette|\(cc.sKey)|\(cc.rsKey)|\(LyricsVideoRenderCache.colorKey(accent))|\(textPairKey(title, artist))"
            if let sprite = cachedWidgetSprite(cc: cc, key: key, bounds: bodyR.insetBy(dx: -pad, dy: -pad), draw: { off in
                drawCassetteStatic(into: off, w: w, h: h, bodyR: bodyR, labelR: labelR, winR: winR, s: s, title: title, artist: artist, accent: accent)
            }) {
                blitSprite(sprite, into: ctx)
            } else {
                drawCassetteStatic(into: ctx, w: w, h: h, bodyR: bodyR, labelR: labelR, winR: winR, s: s, title: title, artist: artist, accent: accent)
            }
        } else {
            drawCassetteStatic(into: ctx, w: w, h: h, bodyR: bodyR, labelR: labelR, winR: winR, s: s, title: title, artist: artist, accent: accent)
        }

        // Spinning left & right reel hubs
        let hubR = 11 * s
        let hubRect = CGRect(x: -hubR, y: -hubR, width: hubR * 2, height: hubR * 2)
        let holeRect = CGRect(x: -4 * s, y: -4 * s, width: 8 * s, height: 8 * s)
        let spokeW = max(1.5, 2.2 * s)
        for side in [-1.0, 1.0] {
            let rx = CGFloat(side) * 56 * s
            let ry = winR.midY
            ctx.saveGState()
            ctx.translateBy(x: rx, y: ry)
            ctx.rotate(by: CGFloat(-time * (side < 0 ? 2.2 : 2.9)))
            ctx.setFillColor(hubWhiteColor)
            ctx.fillEllipse(in: hubRect)
            ctx.setStrokeColor(hubSpokeColor)
            ctx.setLineWidth(spokeW)
            for k in 0..<6 {
                let ang = CGFloat(k) * .pi / 3.0
                let ca = cos(ang)
                let sa = sin(ang)
                ctx.move(to: CGPoint(x: ca * 4 * s, y: sa * 4 * s))
                ctx.addLine(to: CGPoint(x: ca * hubR, y: sa * hubR))
            }
            ctx.strokePath()
            ctx.setFillColor(hubCenterColor)
            ctx.fillEllipse(in: holeRect)
            ctx.restoreGState()
        }
    }

    private static func drawCassetteStatic(into ctx: CGContext, w: CGFloat, h: CGFloat, bodyR: CGRect, labelR: CGRect, winR: CGRect, s: CGFloat, title: String, artist: String, accent: LyricsVideoRGBA) {
        let bodyPath = LyricsVideoRenderCache.roundedRectPath(bodyR, radius: 16 * s)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 12 * s), blur: 26 * s, color: shadowBlack60)
        ctx.setFillColor(UIColor(red: 0.14, green: 0.14, blue: 0.16, alpha: 1).cgColor)
        ctx.addPath(bodyPath)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setStrokeColor(white22)
        ctx.setLineWidth(max(1.2, 1.8 * s))
        ctx.addPath(bodyPath)
        ctx.strokePath()

        // Corner screws
        let screwOffsets: [(CGFloat, CGFloat)] = [(-1, -1), (1, -1), (-1, 1), (1, 1)]
        ctx.setFillColor(UIColor(white: 0.45, alpha: 1).cgColor)
        for (ox, oy) in screwOffsets {
            let sx = ox * (w * 0.5 - 12 * s)
            let sy = oy * (h * 0.5 - 12 * s)
            ctx.fillEllipse(in: CGRect(x: sx - 3.5 * s, y: sy - 3.5 * s, width: 7 * s, height: 7 * s))
        }

        // Paper label sticker
        ctx.setFillColor(UIColor(red: 0.96, green: 0.93, blue: 0.86, alpha: 1).cgColor)
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(labelR, radius: 8 * s))
        ctx.fillPath()

        // Accent color stripe on label
        let stripeR = CGRect(x: labelR.minX, y: labelR.minY + 28 * s, width: labelR.width, height: 10 * s)
        ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: accent))
        ctx.fill(stripeR)

        drawCenteredText(title, font: CustomFontManager.resolvedStudioUIFont(choice: "PatrickHand-Regular", size: 17 * s, weight: 400), color: UIColor(white: 0.12, alpha: 1), centerY: labelR.minY + 15 * s, maxW: labelR.width - 20 * s, into: ctx)

        // Central dark tape window + static magnetic tape spools
        ctx.setFillColor(UIColor(white: 0.10, alpha: 1).cgColor)
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(winR, radius: 22 * s))
        ctx.fillPath()
        ctx.setFillColor(UIColor(red: 0.24, green: 0.15, blue: 0.10, alpha: 1).cgColor)
        for side in [-1.0, 1.0] {
            let rx = CGFloat(side) * 56 * s
            let ry = winR.midY
            let spoolR: CGFloat = (side < 0 ? 22 : 17) * s
            ctx.fillEllipse(in: CGRect(x: rx - spoolR, y: ry - spoolR, width: spoolR * 2, height: spoolR * 2))
        }

        // Bottom trapezoid cassette head bay + artist caption
        drawCenteredText(artist.isEmpty ? "SIDE A · C-90" : artist.uppercased(), font: CustomFontManager.resolvedStudioUIFont(choice: "JetBrainsMono-Regular", size: 10 * s, weight: 700), color: UIColor.white.withAlphaComponent(0.60), centerY: bodyR.maxY - 18 * s, maxW: w * 0.6, into: ctx)
        ctx.restoreGState()
    }

    // 7. iPod Classic Mini Widget
    private static func drawIPodClassic(into ctx: CGContext, s: CGFloat, title: String, artist: String, artwork: CGImage?, progress: Double, accent: LyricsVideoRGBA, cc: WidgetCacheContext?) {
        let w = 176 * s
        let h = 282 * s
        let bodyR = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
        let scrR = CGRect(x: bodyR.minX + 14 * s, y: bodyR.minY + 14 * s, width: w - 28 * s, height: 112 * s)
        let barR = CGRect(x: scrR.minX + 8 * s, y: scrR.maxY - 14 * s, width: scrR.width - 16 * s, height: 4 * s)

        if let cc {
            let pad = shadowPad(blur: 26 * s, offset: CGSize(width: 0, height: 14 * s), rasterScale: cc.rasterScale)
            let key = "ipod|\(cc.sKey)|\(cc.rsKey)|\(cc.artKey)|\(textPairKey(title, artist))"
            if let sprite = cachedWidgetSprite(cc: cc, key: key, bounds: bodyR.insetBy(dx: -pad, dy: -pad), draw: { off in
                drawIPodClassicStatic(into: off, bodyR: bodyR, scrR: scrR, barR: barR, s: s, title: title, artist: artist, artwork: artwork)
            }) {
                blitSprite(sprite, into: ctx)
            } else {
                drawIPodClassicStatic(into: ctx, bodyR: bodyR, scrR: scrR, barR: barR, s: s, title: title, artist: artist, artwork: artwork)
            }
        } else {
            drawIPodClassicStatic(into: ctx, bodyR: bodyR, scrR: scrR, barR: barR, s: s, title: title, artist: artist, artwork: artwork)
        }

        // Dynamic progress bar fill
        ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: accent))
        ctx.fill(CGRect(x: barR.minX, y: barR.minY, width: max(3, barR.width * CGFloat(progress)), height: 4 * s))
    }

    private static func drawIPodClassicStatic(into ctx: CGContext, bodyR: CGRect, scrR: CGRect, barR: CGRect, s: CGFloat, title: String, artist: String, artwork: CGImage?) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14 * s), blur: 26 * s, color: shadowBlack55)
        ctx.setFillColor(UIColor(white: 0.90, alpha: 1).cgColor)
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(bodyR, radius: 22 * s))
        ctx.fillPath()
        ctx.restoreGState()

        // Screen
        ctx.setFillColor(UIColor(white: 0.12, alpha: 1).cgColor)
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(scrR, radius: 8 * s))
        ctx.fillPath()
        let artS = 54 * s
        drawRoundedArtwork(artwork, in: CGRect(x: scrR.minX + 8 * s, y: scrR.minY + 20 * s, width: artS, height: artS), radius: 5 * s, into: ctx)
        drawLeftText(title, font: UIFont.systemFont(ofSize: 11 * s, weight: .bold), color: .white, at: CGPoint(x: scrR.minX + 68 * s, y: scrR.minY + 42 * s), maxW: scrR.width - 74 * s, into: ctx)
        drawLeftText(artist, font: UIFont.systemFont(ofSize: 9.5 * s, weight: .regular), color: UIColor.white.withAlphaComponent(0.70), at: CGPoint(x: scrR.minX + 68 * s, y: scrR.minY + 58 * s), maxW: scrR.width - 74 * s, into: ctx)
        ctx.setFillColor(white25)
        ctx.fill(barR)

        // Click Wheel
        let wheelR = 54 * s
        let wy = scrR.maxY + 76 * s
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: -wheelR, y: wy - wheelR, width: wheelR * 2, height: wheelR * 2))
        ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.12).cgColor)
        ctx.setLineWidth(max(1, 1.2 * s))
        ctx.strokeEllipse(in: CGRect(x: -wheelR, y: wy - wheelR, width: wheelR * 2, height: wheelR * 2))
        let btnR = 20 * s
        ctx.setFillColor(UIColor(white: 0.86, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: -btnR, y: wy - btnR, width: btnR * 2, height: btnR * 2))
        drawCenteredText("MENU", font: UIFont.systemFont(ofSize: 8.5 * s, weight: .bold), color: UIColor(white: 0.48, alpha: 1), centerY: wy - 37 * s, maxW: 50 * s, into: ctx)
        drawCenteredText("▶❚❚", font: UIFont.systemFont(ofSize: 8 * s, weight: .bold), color: UIColor(white: 0.48, alpha: 1), centerY: wy + 37 * s, maxW: 50 * s, into: ctx)
    }

    private static func drawCompactCornerCentered(into ctx: CGContext, width: CGFloat, s: CGFloat, title: String, artist: String, artwork: CGImage?, fontChoice: String, activeColor: LyricsVideoRGBA, shadowColor: LyricsVideoRGBA, cc: WidgetCacheContext?) {
        let padX = 36 * s
        let leftX = -width * 0.5 + padX
        if let cc {
            let sPad = shadowPad(blur: 4 * s, offset: CGSize(width: 0, height: 2 * s), rasterScale: cc.rasterScale)
            let bounds = CGRect(x: leftX - 4 * s, y: -44 * s, width: max(1, width - padX * 2 + 8 * s), height: 88 * s).insetBy(dx: -sPad, dy: -sPad)
            let key = "compact|\(Int(width.rounded()))|\(cc.sKey)|\(cc.rsKey)|\(cc.artKey)|\(fontChoice)|\(LyricsVideoRenderCache.colorKey(activeColor))|\(LyricsVideoRenderCache.colorKey(shadowColor))|\(textPairKey(title, artist))"
            if let sprite = cachedWidgetSprite(cc: cc, key: key, bounds: bounds, draw: { off in
                drawCompactCornerDirect(into: off, width: width, padX: padX, leftX: leftX, s: s, title: title, artist: artist, artwork: artwork, fontChoice: fontChoice, activeColor: activeColor, shadowColor: shadowColor)
            }) {
                blitSprite(sprite, into: ctx)
                return
            }
        }
        drawCompactCornerDirect(into: ctx, width: width, padX: padX, leftX: leftX, s: s, title: title, artist: artist, artwork: artwork, fontChoice: fontChoice, activeColor: activeColor, shadowColor: shadowColor)
    }

    private static func drawCompactCornerDirect(into ctx: CGContext, width: CGFloat, padX: CGFloat, leftX: CGFloat, s: CGFloat, title: String, artist: String, artwork: CGImage?, fontChoice: String, activeColor: LyricsVideoRGBA, shadowColor: LyricsVideoRGBA) {
        let artS = 58 * s
        if let art = artwork {
            drawRoundedArtwork(art, in: CGRect(x: leftX, y: -artS * 0.5, width: artS, height: artS), radius: 12 * s, into: ctx)
        }
        let tx = artwork != nil ? (leftX + artS + 14 * s) : leftX
        let maxW = width - padX * 2 - (artwork != nil ? artS + 14 * s : 0)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2 * s), blur: 4 * s, color: LyricsVideoRenderCache.cgColor(from: shadowColor.withAlpha(0.5)))
        drawLeftText(title, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 22 * s, weight: 700), color: activeColor.uiColor, at: CGPoint(x: tx, y: -3 * s), maxW: maxW, into: ctx)
        drawLeftText(artist, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 16 * s, weight: 500), color: activeColor.withAlpha(0.72).uiColor, at: CGPoint(x: tx, y: 19 * s), maxW: maxW, into: ctx)
        ctx.restoreGState()
    }

    private static func drawTransportControls(into ctx: CGContext, center: CGPoint, s: CGFloat, color: UIColor) {
        ctx.setFillColor(color.cgColor)
        // Pause bars in center
        let bw = 6 * s, bh = 22 * s, gap = 6 * s
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(CGRect(x: center.x - gap * 0.5 - bw, y: center.y - bh * 0.5, width: bw, height: bh), radius: 2.5 * s))
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(CGRect(x: center.x + gap * 0.5, y: center.y - bh * 0.5, width: bw, height: bh), radius: 2.5 * s))
        ctx.fillPath()
        // Prev / Next triangles
        for dir in [-1.0, 1.0] {
            let ox = center.x + CGFloat(dir) * 58 * s
            for t in 0..<2 {
                let tx = ox + CGFloat(dir) * CGFloat(t) * 11 * s
                let p = CGMutablePath()
                p.move(to: CGPoint(x: tx + CGFloat(dir) * 10 * s, y: center.y))
                p.addLine(to: CGPoint(x: tx - CGFloat(dir) * 4 * s, y: center.y - 8 * s))
                p.addLine(to: CGPoint(x: tx - CGFloat(dir) * 4 * s, y: center.y + 8 * s))
                p.closeSubpath()
                ctx.addPath(p)
                ctx.fillPath()
            }
        }
    }

    // MARK: - 9 Music Wave Visualizers (with independent scale, offset, thickness & color)

    static func drawVisualizer(
        into ctx: CGContext,
        size: CGSize,
        scale: CGFloat,
        project: LyricsVideoProject,
        time: Double,
        energy: Double,
        cache: LyricsVideoRenderCache? = nil
    ) {
        _ = cache
        guard project.showVisualizer else { return }
        let userScale = CGFloat(min(max(project.visualizerScale, 0.35), 2.6))
        let thick = CGFloat(min(max(project.visualizerThickness, 0.5), 2.2))
        let isPortrait = size.height >= size.width
        let isCircle = (project.visualizerStyle == .circleRadial || project.visualizerStyle == .circleRing)
        let defaultY: CGFloat = {
            if isCircle {
                return size.height * (isPortrait ? 0.27 : 0.30)
            }
            return (project.layoutPreset == .cinemaBottom) ? (size.height - 34 * scale) : (size.height - 62 * scale)
        }()
        let cx = size.width * 0.5 + CGFloat(project.visualizerOffsetX) * size.width
        let cy = defaultY + CGFloat(project.visualizerOffsetY) * size.height
        let baseColor = project.visualizerColor ?? project.accentColor
        let e = min(1.0, max(0.18, energy))

        ctx.saveGState()
        if project.visualizerStyle != .dualEdge {
            ctx.translateBy(x: cx, y: cy)
            ctx.scaleBy(x: userScale, y: userScale)
        }

        let s = scale
        switch project.visualizerStyle {
        case .bars:
            let n = 26
            let bw = 4.2 * s * thick
            let gap = 5.5 * s
            let totalW = CGFloat(n) * bw + CGFloat(n - 1) * gap
            let maxH = 42 * s
            let radius = bw * 0.5
            for i in 0..<n {
                let norm = Double(i) / Double(n - 1)
                let env = sin(norm * .pi)
                let amp = env * waveSample(i: i, time: time, e: e)
                let h = max(4 * s, maxH * CGFloat(amp))
                let x = -totalW * 0.5 + CGFloat(i) * (bw + gap)
                ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: baseColor.withAlpha(0.45 + 0.50 * env)))
                ctx.addPath(LyricsVideoRenderCache.roundedRectPath(CGRect(x: x, y: -h * 0.5, width: bw, height: h), radius: radius))
                ctx.fillPath()
            }

        case .mirroredBars:
            let n = 34
            let bw = 3.6 * s * thick
            let gap = 4.2 * s
            let totalW = CGFloat(n) * bw + CGFloat(n - 1) * gap
            let maxH = 38 * s
            let radius = bw * 0.5
            let topColor = LyricsVideoRenderCache.cgColor(from: baseColor.withAlpha(0.88))
            let botColor = LyricsVideoRenderCache.cgColor(from: baseColor.withAlpha(0.32))
            for i in 0..<n {
                let mirrorIdx = min(i, n - 1 - i)
                let norm = Double(i) / Double(n - 1)
                let amp = (0.25 + 0.75 * sin(norm * .pi)) * waveSample(i: mirrorIdx, time: time, e: e)
                let h = max(3 * s, maxH * CGFloat(amp))
                let x = -totalW * 0.5 + CGFloat(i) * (bw + gap)
                ctx.setFillColor(topColor)
                ctx.addPath(LyricsVideoRenderCache.roundedRectPath(CGRect(x: x, y: -h, width: bw, height: h), radius: radius))
                ctx.fillPath()
                ctx.setFillColor(botColor)
                ctx.addPath(LyricsVideoRenderCache.roundedRectPath(CGRect(x: x, y: 2 * s, width: bw, height: h * 0.65), radius: radius))
                ctx.fillPath()
            }

        case .flatLine:
            let w = min(size.width * 0.78, 460 * s)
            let pts = 64
            let path = CGMutablePath()
            for i in 0...pts {
                let norm = Double(i) / Double(pts)
                let env = pow(sin(norm * .pi), 1.4)
                let y = CGFloat((sin(norm * 26.0 - time * 8.5) * 0.55 + cos(norm * 47.0 + time * 5.2) * 0.45) * env * e) * 32 * s
                let x = -w * 0.5 + CGFloat(norm) * w
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            ctx.setShadow(offset: .zero, blur: 8 * s, color: LyricsVideoRenderCache.cgColor(from: baseColor.withAlpha(0.75)))
            ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: baseColor))
            ctx.setLineWidth(max(1.8, 3.0 * s * thick))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(path)
            ctx.strokePath()

        case .sineWave:
            let w = min(size.width * 0.86, 520 * s)
            for layer in 0..<2 {
                let pts = 72
                let path = CGMutablePath()
                let phase = time * (layer == 0 ? 4.2 : -3.1) + Double(layer) * 1.4
                let ampScale = (layer == 0 ? 28.0 : 18.0) * e * Double(s)
                for i in 0...pts {
                    let norm = Double(i) / Double(pts)
                    let env = sin(norm * .pi)
                    let y = CGFloat(sin(norm * 12.0 + phase) * env * ampScale)
                    let x = -w * 0.5 + CGFloat(norm) * w
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
                ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: baseColor.withAlpha(layer == 0 ? 0.90 : 0.42)))
                ctx.setLineWidth(max(1.5, (layer == 0 ? 3.2 : 2.0) * s * thick))
                ctx.addPath(path)
                ctx.strokePath()
            }

        case .circleRadial:
            let rays = 56
            let baseR = 148 * s
            let maxLen = 44 * s
            ctx.setLineCap(.round)
            ctx.setLineWidth(max(1.6, 3.2 * s * thick))
            for i in 0..<rays {
                let ang = CGFloat(i) * (.pi * 2.0) / CGFloat(rays) - .pi * 0.5
                let ca = cos(ang)
                let sa = sin(ang)
                let len = max(5 * s, maxLen * CGFloat(waveSample(i: i % 28, time: time, e: e)))
                ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: baseColor.withAlpha(0.55 + 0.42 * Double(len / maxLen))))
                ctx.move(to: CGPoint(x: ca * baseR, y: sa * baseR))
                ctx.addLine(to: CGPoint(x: ca * (baseR + len), y: sa * (baseR + len)))
                ctx.strokePath()
            }

        case .circleRing:
            let segs = 96
            let baseR = 148 * s
            let path = CGMutablePath()
            for i in 0...segs {
                let norm = Double(i % segs) / Double(segs)
                let ang = norm * .pi * 2.0
                let ripple = (sin(ang * 8.0 + time * 4.5) * 0.5 + cos(ang * 14.0 - time * 3.2) * 0.5) * 18.0 * e * Double(s)
                let r = baseR + CGFloat(ripple)
                let pt = CGPoint(x: CGFloat(cos(ang)) * r, y: CGFloat(sin(ang)) * r)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            ctx.setShadow(offset: .zero, blur: 12 * s, color: LyricsVideoRenderCache.cgColor(from: baseColor.withAlpha(0.8)))
            ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: baseColor))
            ctx.setLineWidth(max(2.0, 3.4 * s * thick))
            ctx.addPath(path)
            ctx.strokePath()

        case .dots:
            let n = 20
            let gap = 14 * s
            let totalW = CGFloat(n - 1) * gap
            for i in 0..<n {
                let norm = Double(i) / Double(n - 1)
                let v = waveSample(i: i, time: time, e: e) * sin(norm * .pi)
                let rad = max(2.2 * s, CGFloat(3.0 + v * 6.5) * s * thick)
                let y = -CGFloat(v) * 20 * s
                let x = -totalW * 0.5 + CGFloat(i) * gap
                ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: baseColor.withAlpha(0.55 + 0.45 * v)))
                ctx.fillEllipse(in: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2))
            }

        case .capsuleSpectrum:
            let n = 16
            let bw = 10 * s * thick
            let gap = 7 * s
            let totalW = CGFloat(n) * bw + CGFloat(n - 1) * gap
            let maxH = 52 * s
            let radius = bw * 0.5
            let baseCG = LyricsVideoRenderCache.cgColor(from: baseColor)
            let cols = [baseCG, LyricsVideoRenderCache.cgColor(from: project.activeColor)] as CFArray
            let grad = CGGradient(colorsSpace: LyricsVideoRenderCache.sharedColorSpace, colors: cols, locations: [0, 1])
            for i in 0..<n {
                let norm = Double(i) / Double(n - 1)
                let h = max(bw, maxH * CGFloat((0.28 + 0.72 * sin(norm * .pi)) * waveSample(i: i, time: time, e: e)))
                let x = -totalW * 0.5 + CGFloat(i) * (bw + gap)
                let r = CGRect(x: x, y: -h * 0.5, width: bw, height: h)
                ctx.saveGState()
                ctx.addPath(LyricsVideoRenderCache.roundedRectPath(r, radius: radius))
                ctx.clip()
                if let grad {
                    ctx.drawLinearGradient(grad, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
                } else {
                    ctx.setFillColor(baseCG)
                    ctx.fill(r)
                }
                ctx.restoreGState()
            }

        case .dualEdge:
            let n = 20
            let bh = 5.0 * s * thick
            let gap = (size.height * 0.56) / CGFloat(n)
            let startY = size.height * 0.22
            let maxW = 46 * s * userScale
            let radius = bh * 0.5
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: baseColor.withAlpha(0.75)))
            for i in 0..<n {
                let norm = Double(i) / Double(n - 1)
                let len = max(6 * s, maxW * CGFloat(sin(norm * .pi) * waveSample(i: i, time: time, e: e)))
                let y = startY + CGFloat(i) * gap
                ctx.addPath(LyricsVideoRenderCache.roundedRectPath(CGRect(x: 0, y: y, width: len, height: bh), radius: radius))
                ctx.addPath(LyricsVideoRenderCache.roundedRectPath(CGRect(x: size.width - len, y: y, width: len, height: bh), radius: radius))
            }
            ctx.fillPath()

        case .paperCut:
            // 4 stacked die-cut paper wave ribbons with warm drop shadows & crisp backlit rims
            let layers = 4
            let width = size.width * 0.88 * userScale
            let totalH = 92 * s * userScale
            let originX = -width * 0.5
            let bottomY = totalH * 0.52
            let samplePts = 44
            for layer in 0..<layers {
                let fl = Double(layer)
                let depth = fl / Double(max(1, layers - 1))
                let baseY = -totalH * 0.24 + CGFloat(depth) * totalH * 0.52
                let path = CGMutablePath()
                path.move(to: CGPoint(x: originX, y: bottomY))
                for p in 0...samplePts {
                    let u = Double(p) / Double(samplePts)
                    let x = originX + CGFloat(u) * width
                    let bell = 0.35 + 0.65 * sin(u * .pi)
                    let w1 = sin(u * .pi * (2.6 + fl * 0.9) + time * (1.1 + fl * 0.35) * (layer.isMultiple(of: 2) ? 1.0 : -1.0) + fl * 1.4)
                    let w2 = cos(u * .pi * (5.2 + fl * 1.1) - time * 0.8 + fl)
                    let amp = (12.0 + 18.0 * waveSample(i: p + layer * 5, time: time, e: e)) * bell * Double(s * userScale)
                    let y = baseY - CGFloat((w1 * 0.68 + w2 * 0.32) * amp)
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: originX + width, y: bottomY))
                path.closeSubpath()

                let tintMix = LyricsVideoRGBA(
                    r: baseColor.r * (1.0 - depth * 0.52) + project.activeColor.r * (depth * 0.38),
                    g: baseColor.g * (1.0 - depth * 0.52) + project.activeColor.g * (depth * 0.38),
                    b: baseColor.b * (1.0 - depth * 0.52) + project.activeColor.b * (depth * 0.38),
                    a: 0.94
                )
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -4.0 * s),
                    blur: (9.0 + CGFloat(layer) * 2.0) * s,
                    color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.42)
                )
                ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: tintMix))
                ctx.addPath(path)
                ctx.fillPath()
                ctx.restoreGState()

                // Crisp sunlit cut-paper rim bevel
                ctx.setStrokeColor(CGColor(red: 1, green: 0.97, blue: 0.92, alpha: 0.36 * (1.0 - depth * 0.4)))
                ctx.setLineWidth(1.3 * s * thick)
                ctx.addPath(path)
                ctx.strokePath()
            }
        }
        ctx.restoreGState()
    }

    private static func waveSample(i: Int, time: Double, e: Double) -> Double {
        let w = 0.5 + 0.5 * sin(time * (5.0 + Double(i % 7) * 0.85) + Double(i) * 0.62)
        return min(1.0, (0.24 + 0.76 * w) * e)
    }

    // MARK: - Drawing Primitives

    private static func drawClippedCircleArtwork(_ art: CGImage?, in rect: CGRect, fallback: LyricsVideoRGBA, into ctx: CGContext) {
        ctx.saveGState()
        ctx.addEllipse(in: rect)
        ctx.clip()
        if let art {
            ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(art, in: rect)
        } else {
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: fallback))
            ctx.fill(rect)
        }
        ctx.restoreGState()
    }

    private static func drawRoundedArtwork(_ art: CGImage?, in rect: CGRect, radius: CGFloat, into ctx: CGContext) {
        ctx.saveGState()
        ctx.addPath(LyricsVideoRenderCache.roundedRectPath(rect, radius: radius))
        ctx.clip()
        if let art {
            ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(art, in: rect)
        } else {
            ctx.setFillColor(UIColor(white: 0.22, alpha: 1).cgColor)
            ctx.fill(rect)
        }
        ctx.restoreGState()
    }

    private static func makeTruncatedLine(_ text: String, font: UIFont, color: UIColor, maxW: CGFloat) -> CTLine {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let raw = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        let trunc = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attrs))
        return CTLineCreateTruncatedLine(raw, Double(max(20, maxW)), .end, trunc) ?? raw
    }

    private static func drawCTLine(_ line: CTLine, at pt: CGPoint, into ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: pt.x, y: pt.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func drawCenteredText(_ text: String, font: UIFont, color: UIColor, centerY: CGFloat, maxW: CGFloat, into ctx: CGContext) {
        let line = makeTruncatedLine(text, font: font, color: color, maxW: maxW)
        let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        drawCTLine(line, at: CGPoint(x: -w * 0.5, y: centerY + font.capHeight * 0.5), into: ctx)
    }

    private static func drawLeftText(_ text: String, font: UIFont, color: UIColor, at pt: CGPoint, maxW: CGFloat, into ctx: CGContext) {
        let line = makeTruncatedLine(text, font: font, color: color, maxW: maxW)
        drawCTLine(line, at: pt, into: ctx)
    }

    private static func quantizedSeconds(_ sec: Double) -> Int {
        guard sec.isFinite, sec > 0 else { return 0 }
        return sec >= 3_600_000 ? 3_600_000 : Int(sec)
    }

    private static func fmtSeconds(_ total: Int) -> String {
        guard total > 0 else { return "0:00" }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
