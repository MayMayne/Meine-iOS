import CoreGraphics
import CoreText
import Foundation
import UIKit

// MARK: - Rich Player Widgets & 9 Music Wave Visualizers (v5.61)
// Rendered via CoreGraphics/CoreText for 100% WYSIWYG parity between live preview and H.264 export.

enum LyricsVideoWidgetsRenderer {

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
        duration: Double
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
        switch style {
        case .vinyl:
            drawVinyl(into: ctx, s: s, artwork: artwork, time: time, accent: project.accentColor)
        case .cdDisc:
            drawCDDisc(into: ctx, s: s, artwork: artwork, time: time, accent: project.accentColor)
        case .coverSquare:
            drawCoverSquare(into: ctx, s: s, artwork: artwork, title: title, artist: artist, fontChoice: project.titleFontChoice, activeColor: project.activeColor)
        case .polaroid:
            drawPolaroid(into: ctx, s: s, artwork: artwork, title: title, artist: artist, time: time)
        case .iphoneNowPlaying:
            drawIPhoneNowPlaying(into: ctx, s: s, isPortrait: isPortrait, title: title, artist: artist, artwork: artwork, time: time, duration: duration, progress: progress, fontChoice: project.titleFontChoice)
        case .cassette:
            drawCassette(into: ctx, s: s, title: title, artist: artist, time: time, accent: project.accentColor)
        case .ipodClassic:
            drawIPodClassic(into: ctx, s: s, title: title, artist: artist, artwork: artwork, progress: progress, accent: project.accentColor)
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
            drawCompactCornerCentered(into: ctx, width: size.width, s: s, title: title, artist: artist, artwork: artwork, fontChoice: project.titleFontChoice, activeColor: project.activeColor, shadowColor: project.shadowColor)
        case .none, .blurredUIBackdrop:
            break
        }
        ctx.restoreGState()
    }

    // 1. Spinning Vinyl Record + Grooves + Center Artwork Label + Tonearm
    private static func drawVinyl(into ctx: CGContext, s: CGFloat, artwork: CGImage?, time: Double, accent: LyricsVideoRGBA) {
        let r = 132 * s
        let discRect = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)

        // Outer soft shadow
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14 * s), blur: 28 * s, color: UIColor.black.withAlphaComponent(0.65).cgColor)
        ctx.setFillColor(UIColor(white: 0.06, alpha: 1).cgColor)
        ctx.fillEllipse(in: discRect)
        ctx.restoreGState()

        // Rotating vinyl body
        ctx.saveGState()
        ctx.rotate(by: CGFloat(time * 0.95))

        // Metallic radial sheen
        let cs = CGColorSpaceCreateDeviceRGB()
        let sheenCols = [
            UIColor(white: 0.14, alpha: 1).cgColor,
            UIColor(white: 0.04, alpha: 1).cgColor,
            UIColor(white: 0.11, alpha: 1).cgColor
        ] as CFArray
        ctx.saveGState()
        ctx.addEllipse(in: discRect)
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: sheenCols, locations: [0, 0.5, 1]) {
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
        ctx.setStrokeColor(accent.withAlpha(0.75).cgColor)
        ctx.setLineWidth(max(1.5, 2.2 * s))
        ctx.strokeEllipse(in: labelRect)

        // Spindle hole
        let holeR = 7.5 * s
        ctx.setFillColor(UIColor(white: 0.05, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: -holeR, y: -holeR, width: holeR * 2, height: holeR * 2))
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(max(0.8, 1.0 * s))
        ctx.strokeEllipse(in: CGRect(x: -holeR, y: -holeR, width: holeR * 2, height: holeR * 2))
        ctx.restoreGState()

        // Outer subtle rim highlight
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.22).cgColor)
        ctx.setLineWidth(max(1.2, 1.8 * s))
        ctx.strokeEllipse(in: discRect)

        // Minimalist silver tonearm (pivoted top-right)
        let pivot = CGPoint(x: r * 0.86, y: -r * 0.78)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 2 * s, height: 4 * s), blur: 6 * s, color: UIColor.black.withAlphaComponent(0.55).cgColor)
        ctx.setFillColor(UIColor(white: 0.78, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: pivot.x - 13 * s, y: pivot.y - 13 * s, width: 26 * s, height: 26 * s))
        ctx.setFillColor(UIColor(white: 0.25, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: pivot.x - 5 * s, y: pivot.y - 5 * s, width: 10 * s, height: 10 * s))
        let sway = CGFloat(sin(time * 0.7) * 0.015)
        ctx.translateBy(x: pivot.x, y: pivot.y)
        ctx.rotate(by: 0.42 + sway)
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
        ctx.addPath(UIBezierPath(roundedRect: head, cornerRadius: 3 * s).cgPath)
        ctx.fillPath()
        ctx.restoreGState()
    }

    // 2. Spinning Iridescent CD Disc
    private static func drawCDDisc(into ctx: CGContext, s: CGFloat, artwork: CGImage?, time: Double, accent: LyricsVideoRGBA) {
        let r = 122 * s
        let rect = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 12 * s), blur: 24 * s, color: UIColor.black.withAlphaComponent(0.55).cgColor)
        ctx.setFillColor(UIColor(white: 0.85, alpha: 1).cgColor)
        ctx.fillEllipse(in: rect)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.rotate(by: CGFloat(time * 1.25))
        drawClippedCircleArtwork(artwork, in: rect, fallback: accent, into: ctx)
        // Iridescent rainbow sheen overlay
        ctx.saveGState()
        ctx.addEllipse(in: rect)
        ctx.clip()
        ctx.setBlendMode(.screen)
        ctx.setAlpha(0.38)
        let cols = [
            LyricsVideoRGBA(hex: "#38BDF8").cgColor,
            LyricsVideoRGBA(hex: "#F472B6").cgColor,
            LyricsVideoRGBA(hex: "#FDE047").cgColor,
            LyricsVideoRGBA(hex: "#34D399").cgColor
        ] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 0.35, 0.68, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: -r, y: -r * 0.4), end: CGPoint(x: r, y: r * 0.4), options: [])
        }
        ctx.restoreGState()
        // Clear inner plastic ring + hole
        let innerR = 32 * s
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.30).cgColor)
        ctx.fillEllipse(in: CGRect(x: -innerR, y: -innerR, width: innerR * 2, height: innerR * 2))
        let holeR = 16 * s
        ctx.setFillColor(UIColor(white: 0.08, alpha: 0.92).cgColor)
        ctx.fillEllipse(in: CGRect(x: -holeR, y: -holeR, width: holeR * 2, height: holeR * 2))
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.65).cgColor)
        ctx.setLineWidth(max(1.2, 1.8 * s))
        ctx.strokeEllipse(in: rect)
        ctx.strokeEllipse(in: CGRect(x: -holeR, y: -holeR, width: holeR * 2, height: holeR * 2))
        ctx.restoreGState()
    }

    // 3. Rounded Cover Art Card + Title/Artist
    private static func drawCoverSquare(into ctx: CGContext, s: CGFloat, artwork: CGImage?, title: String, artist: String, fontChoice: String, activeColor: LyricsVideoRGBA) {
        let box = 204 * s
        let r = CGRect(x: -box * 0.5, y: -box * 0.5 - 16 * s, width: box, height: box)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14 * s), blur: 28 * s, color: UIColor.black.withAlphaComponent(0.58).cgColor)
        ctx.setFillColor(UIColor(white: 0.14, alpha: 1).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: r, cornerRadius: 22 * s).cgPath)
        ctx.fillPath()
        ctx.restoreGState()
        drawRoundedArtwork(artwork, in: r, radius: 22 * s, into: ctx)
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.24).cgColor)
        ctx.setLineWidth(max(1.0, 1.5 * s))
        ctx.addPath(UIBezierPath(roundedRect: r, cornerRadius: 22 * s).cgPath)
        ctx.strokePath()

        drawCenteredText(title, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 22 * s, weight: 700), color: activeColor.uiColor, centerY: r.maxY + 26 * s, maxW: 320 * s, into: ctx)
        drawCenteredText(artist, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 15 * s, weight: 500), color: activeColor.withAlpha(0.72).uiColor, centerY: r.maxY + 48 * s, maxW: 300 * s, into: ctx)
    }

    // 4. Vintage Polaroid Frame
    private static func drawPolaroid(into ctx: CGContext, s: CGFloat, artwork: CGImage?, title: String, artist: String, time: Double) {
        let tilt = CGFloat(-0.045 + sin(time * 0.9) * 0.012)
        ctx.saveGState()
        ctx.rotate(by: tilt)
        let w = 224 * s
        let h = 268 * s
        let frameR = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14 * s), blur: 26 * s, color: UIColor.black.withAlphaComponent(0.55).cgColor)
        ctx.setFillColor(UIColor(red: 0.97, green: 0.96, blue: 0.93, alpha: 1).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: frameR, cornerRadius: 4 * s).cgPath)
        ctx.fillPath()
        ctx.restoreGState()

        let photoR = CGRect(x: frameR.minX + 14 * s, y: frameR.minY + 14 * s, width: w - 28 * s, height: w - 28 * s)
        drawRoundedArtwork(artwork, in: photoR, radius: 2 * s, into: ctx)

        drawCenteredText(title, font: CustomFontManager.resolvedStudioUIFont(choice: "PatrickHand-Regular", size: 21 * s, weight: 400), color: UIColor(white: 0.14, alpha: 1), centerY: photoR.maxY + 24 * s, maxW: w - 24 * s, into: ctx)
        drawCenteredText(artist, font: CustomFontManager.resolvedStudioUIFont(choice: "PatrickHand-Regular", size: 13 * s, weight: 400), color: UIColor(white: 0.42, alpha: 1), centerY: photoR.maxY + 43 * s, maxW: w - 24 * s, into: ctx)
        ctx.restoreGState()
    }

    // 5. iPhone Lock Screen / Now Playing Glass Widget
    private static func drawIPhoneNowPlaying(into ctx: CGContext, s: CGFloat, isPortrait: Bool, title: String, artist: String, artwork: CGImage?, time: Double, duration: Double, progress: Double, fontChoice: String) {
        let w = (isPortrait ? 520 : 480) * s
        let h = 196 * s
        let cardR = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14 * s), blur: 32 * s, color: UIColor.black.withAlphaComponent(0.45).cgColor)
        let bgPath = UIBezierPath(roundedRect: cardR, cornerRadius: 34 * s).cgPath
        ctx.addPath(bgPath)
        ctx.setFillColor(UIColor(white: 0.12, alpha: 0.72).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(UIBezierPath(roundedRect: cardR, cornerRadius: 34 * s).cgPath)
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.26).cgColor)
        ctx.setLineWidth(max(1, 1.3 * s))
        ctx.strokePath()

        let pad = 22 * s
        let artS = 72 * s
        let artR = CGRect(x: cardR.minX + pad, y: cardR.minY + pad, width: artS, height: artS)
        drawRoundedArtwork(artwork, in: artR, radius: 14 * s, into: ctx)

        let tx = artR.maxX + 16 * s
        let maxTW = cardR.maxX - tx - 56 * s
        drawLeftText(title, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 20 * s, weight: 700), color: .white, at: CGPoint(x: tx, y: artR.minY + 30 * s), maxW: maxTW, into: ctx)
        drawLeftText(artist, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 15 * s, weight: 500), color: UIColor.white.withAlphaComponent(0.68), at: CGPoint(x: tx, y: artR.minY + 54 * s), maxW: maxTW, into: ctx)

        // Small live waveform glyph on top-right
        let waveX = cardR.maxX - pad - 22 * s
        for i in 0..<4 {
            let bh = (6 + 12 * abs(sin(time * 5.4 + Double(i) * 1.1))) * s
            let br = CGRect(x: waveX + CGFloat(i) * 5.5 * s, y: artR.midY - bh * 0.5, width: 3.0 * s, height: bh)
            ctx.setFillColor(UIColor.white.withAlphaComponent(0.75).cgColor)
            ctx.addPath(UIBezierPath(roundedRect: br, cornerRadius: 1.5 * s).cgPath)
            ctx.fillPath()
        }

        // Progress bar + elapsed / remaining labels
        let barY = artR.maxY + 22 * s
        let barW = w - pad * 2
        let barR = CGRect(x: cardR.minX + pad, y: barY, width: barW, height: 6 * s)
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.24).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: barR, cornerRadius: 3 * s).cgPath)
        ctx.fillPath()
        let fillR = CGRect(x: barR.minX, y: barR.minY, width: max(6 * s, barW * CGFloat(progress)), height: 6 * s)
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.92).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: fillR, cornerRadius: 3 * s).cgPath)
        ctx.fillPath()

        let tFont = UIFont.monospacedDigitSystemFont(ofSize: 12 * s, weight: .medium)
        drawLeftText(fmtTime(time), font: tFont, color: UIColor.white.withAlphaComponent(0.62), at: CGPoint(x: barR.minX, y: barR.maxY + 14 * s), maxW: 60 * s, into: ctx)
        let remStr = "-" + fmtTime(max(0, duration - time))
        drawLeftText(remStr, font: tFont, color: UIColor.white.withAlphaComponent(0.62), at: CGPoint(x: barR.maxX - 42 * s, y: barR.maxY + 14 * s), maxW: 50 * s, into: ctx)

        // Transport glyphs: ⏮  ⏸  ⏭
        let ctrlY = cardR.maxY - 34 * s
        drawTransportControls(into: ctx, center: CGPoint(x: 0, y: ctrlY), s: s, color: .white)
        ctx.restoreGState()
    }

    // 6. Retro Spinning Cassette Tape
    private static func drawCassette(into ctx: CGContext, s: CGFloat, title: String, artist: String, time: Double, accent: LyricsVideoRGBA) {
        let w = 310 * s
        let h = 194 * s
        let bodyR = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 12 * s), blur: 26 * s, color: UIColor.black.withAlphaComponent(0.60).cgColor)
        ctx.setFillColor(UIColor(red: 0.14, green: 0.14, blue: 0.16, alpha: 1).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: bodyR, cornerRadius: 16 * s).cgPath)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.22).cgColor)
        ctx.setLineWidth(max(1.2, 1.8 * s))
        ctx.addPath(UIBezierPath(roundedRect: bodyR, cornerRadius: 16 * s).cgPath)
        ctx.strokePath()

        // Corner screws
        let screwOffsets: [(CGFloat, CGFloat)] = [(-1, -1), (1, -1), (-1, 1), (1, 1)]
        for (ox, oy) in screwOffsets {
            let sx = ox * (w * 0.5 - 12 * s)
            let sy = oy * (h * 0.5 - 12 * s)
            ctx.setFillColor(UIColor(white: 0.45, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: sx - 3.5 * s, y: sy - 3.5 * s, width: 7 * s, height: 7 * s))
        }

        // Paper label sticker
        let labelR = CGRect(x: -w * 0.44, y: -h * 0.40, width: w * 0.88, height: h * 0.60)
        ctx.setFillColor(UIColor(red: 0.96, green: 0.93, blue: 0.86, alpha: 1).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: labelR, cornerRadius: 8 * s).cgPath)
        ctx.fillPath()

        // Accent color stripe on label
        let stripeR = CGRect(x: labelR.minX, y: labelR.minY + 28 * s, width: labelR.width, height: 10 * s)
        ctx.setFillColor(accent.cgColor)
        ctx.fill(stripeR)

        drawCenteredText(title, font: CustomFontManager.resolvedStudioUIFont(choice: "PatrickHand-Regular", size: 17 * s, weight: 400), color: UIColor(white: 0.12, alpha: 1), centerY: labelR.minY + 15 * s, maxW: labelR.width - 20 * s, into: ctx)

        // Central dark tape window
        let winR = CGRect(x: -w * 0.34, y: labelR.minY + 46 * s, width: w * 0.68, height: 50 * s)
        ctx.setFillColor(UIColor(white: 0.10, alpha: 1).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: winR, cornerRadius: 22 * s).cgPath)
        ctx.fillPath()

        // Spinning left & right tape reels
        for side in [-1.0, 1.0] {
            let rx = CGFloat(side) * 56 * s
            let ry = winR.midY
            let spoolR: CGFloat = (side < 0 ? 22 : 17) * s
            ctx.setFillColor(UIColor(red: 0.24, green: 0.15, blue: 0.10, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: rx - spoolR, y: ry - spoolR, width: spoolR * 2, height: spoolR * 2))

            ctx.saveGState()
            ctx.translateBy(x: rx, y: ry)
            ctx.rotate(by: CGFloat(-time * (side < 0 ? 2.2 : 2.9)))
            let hubR = 11 * s
            ctx.setFillColor(UIColor(white: 0.92, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: -hubR, y: -hubR, width: hubR * 2, height: hubR * 2))
            ctx.setStrokeColor(UIColor(white: 0.15, alpha: 1).cgColor)
            ctx.setLineWidth(max(1.5, 2.2 * s))
            for k in 0..<6 {
                let ang = CGFloat(k) * .pi / 3.0
                ctx.move(to: CGPoint(x: cos(ang) * 4 * s, y: sin(ang) * 4 * s))
                ctx.addLine(to: CGPoint(x: cos(ang) * hubR, y: sin(ang) * hubR))
            }
            ctx.strokePath()
            ctx.setFillColor(UIColor(white: 0.12, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: -4 * s, y: -4 * s, width: 8 * s, height: 8 * s))
            ctx.restoreGState()
        }

        // Bottom trapezoid cassette head bay + artist caption
        drawCenteredText(artist.isEmpty ? "SIDE A · C-90" : artist.uppercased(), font: CustomFontManager.resolvedStudioUIFont(choice: "JetBrainsMono-Regular", size: 10 * s, weight: 700), color: UIColor.white.withAlphaComponent(0.60), centerY: bodyR.maxY - 18 * s, maxW: w * 0.6, into: ctx)
        ctx.restoreGState()
    }

    // 7. iPod Classic Mini Widget
    private static func drawIPodClassic(into ctx: CGContext, s: CGFloat, title: String, artist: String, artwork: CGImage?, progress: Double, accent: LyricsVideoRGBA) {
        let w = 176 * s
        let h = 282 * s
        let bodyR = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14 * s), blur: 26 * s, color: UIColor.black.withAlphaComponent(0.55).cgColor)
        ctx.setFillColor(UIColor(white: 0.90, alpha: 1).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: bodyR, cornerRadius: 22 * s).cgPath)
        ctx.fillPath()
        ctx.restoreGState()

        // Screen
        let scrR = CGRect(x: bodyR.minX + 14 * s, y: bodyR.minY + 14 * s, width: w - 28 * s, height: 112 * s)
        ctx.setFillColor(UIColor(white: 0.12, alpha: 1).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: scrR, cornerRadius: 8 * s).cgPath)
        ctx.fillPath()
        let artS = 54 * s
        drawRoundedArtwork(artwork, in: CGRect(x: scrR.minX + 8 * s, y: scrR.minY + 20 * s, width: artS, height: artS), radius: 5 * s, into: ctx)
        drawLeftText(title, font: UIFont.systemFont(ofSize: 11 * s, weight: .bold), color: .white, at: CGPoint(x: scrR.minX + 68 * s, y: scrR.minY + 42 * s), maxW: scrR.width - 74 * s, into: ctx)
        drawLeftText(artist, font: UIFont.systemFont(ofSize: 9.5 * s, weight: .regular), color: UIColor.white.withAlphaComponent(0.70), at: CGPoint(x: scrR.minX + 68 * s, y: scrR.minY + 58 * s), maxW: scrR.width - 74 * s, into: ctx)
        let barR = CGRect(x: scrR.minX + 8 * s, y: scrR.maxY - 14 * s, width: scrR.width - 16 * s, height: 4 * s)
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.25).cgColor)
        ctx.fill(barR)
        ctx.setFillColor(accent.cgColor)
        ctx.fill(CGRect(x: barR.minX, y: barR.minY, width: max(3, barR.width * CGFloat(progress)), height: 4 * s))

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

    private static func drawCompactCornerCentered(into ctx: CGContext, width: CGFloat, s: CGFloat, title: String, artist: String, artwork: CGImage?, fontChoice: String, activeColor: LyricsVideoRGBA, shadowColor: LyricsVideoRGBA) {
        let padX = 36 * s
        let artS = 58 * s
        let leftX = -width * 0.5 + padX
        if let art = artwork {
            drawRoundedArtwork(art, in: CGRect(x: leftX, y: -artS * 0.5, width: artS, height: artS), radius: 12 * s, into: ctx)
        }
        let tx = artwork != nil ? (leftX + artS + 14 * s) : leftX
        let maxW = width - padX * 2 - (artwork != nil ? artS + 14 * s : 0)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2 * s), blur: 4 * s, color: shadowColor.withAlpha(0.5).cgColor)
        drawLeftText(title, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 22 * s, weight: 700), color: activeColor.uiColor, at: CGPoint(x: tx, y: -3 * s), maxW: maxW, into: ctx)
        drawLeftText(artist, font: CustomFontManager.resolvedStudioUIFont(choice: fontChoice, size: 16 * s, weight: 500), color: activeColor.withAlpha(0.72).uiColor, at: CGPoint(x: tx, y: 19 * s), maxW: maxW, into: ctx)
        ctx.restoreGState()
    }

    private static func drawTransportControls(into ctx: CGContext, center: CGPoint, s: CGFloat, color: UIColor) {
        ctx.setFillColor(color.cgColor)
        // Pause bars in center
        let bw = 6 * s, bh = 22 * s, gap = 6 * s
        ctx.addPath(UIBezierPath(roundedRect: CGRect(x: center.x - gap * 0.5 - bw, y: center.y - bh * 0.5, width: bw, height: bh), cornerRadius: 2.5 * s).cgPath)
        ctx.addPath(UIBezierPath(roundedRect: CGRect(x: center.x + gap * 0.5, y: center.y - bh * 0.5, width: bw, height: bh), cornerRadius: 2.5 * s).cgPath)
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
        energy: Double
    ) {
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
            for i in 0..<n {
                let norm = Double(i) / Double(n - 1)
                let amp = sin(norm * .pi) * waveSample(i: i, time: time, e: e)
                let h = max(4 * s, maxH * CGFloat(amp))
                let x = -totalW * 0.5 + CGFloat(i) * (bw + gap)
                ctx.setFillColor(baseColor.withAlpha(0.45 + 0.50 * sin(norm * .pi)).cgColor)
                ctx.addPath(UIBezierPath(roundedRect: CGRect(x: x, y: -h * 0.5, width: bw, height: h), cornerRadius: bw * 0.5).cgPath)
                ctx.fillPath()
            }

        case .mirroredBars:
            let n = 34
            let bw = 3.6 * s * thick
            let gap = 4.2 * s
            let totalW = CGFloat(n) * bw + CGFloat(n - 1) * gap
            let maxH = 38 * s
            for i in 0..<n {
                let mirrorIdx = min(i, n - 1 - i)
                let norm = Double(i) / Double(n - 1)
                let amp = (0.25 + 0.75 * sin(norm * .pi)) * waveSample(i: mirrorIdx, time: time, e: e)
                let h = max(3 * s, maxH * CGFloat(amp))
                let x = -totalW * 0.5 + CGFloat(i) * (bw + gap)
                ctx.setFillColor(baseColor.withAlpha(0.88).cgColor)
                ctx.addPath(UIBezierPath(roundedRect: CGRect(x: x, y: -h, width: bw, height: h), cornerRadius: bw * 0.5).cgPath)
                ctx.fillPath()
                ctx.setFillColor(baseColor.withAlpha(0.32).cgColor)
                ctx.addPath(UIBezierPath(roundedRect: CGRect(x: x, y: 2 * s, width: bw, height: h * 0.65), cornerRadius: bw * 0.5).cgPath)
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
            ctx.setShadow(offset: .zero, blur: 8 * s, color: baseColor.withAlpha(0.75).cgColor)
            ctx.setStrokeColor(baseColor.cgColor)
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
                ctx.setStrokeColor(baseColor.withAlpha(layer == 0 ? 0.90 : 0.42).cgColor)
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
                let len = max(5 * s, maxLen * CGFloat(waveSample(i: i % 28, time: time, e: e)))
                ctx.setStrokeColor(baseColor.withAlpha(0.55 + 0.42 * (len / maxLen)).cgColor)
                ctx.move(to: CGPoint(x: cos(ang) * baseR, y: sin(ang) * baseR))
                ctx.addLine(to: CGPoint(x: cos(ang) * (baseR + len), y: sin(ang) * (baseR + len)))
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
                let pt = CGPoint(x: cos(ang) * r, y: sin(ang) * r)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            ctx.setShadow(offset: .zero, blur: 12 * s, color: baseColor.withAlpha(0.8).cgColor)
            ctx.setStrokeColor(baseColor.cgColor)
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
                ctx.setFillColor(baseColor.withAlpha(0.55 + 0.45 * v).cgColor)
                ctx.fillEllipse(in: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2))
            }

        case .capsuleSpectrum:
            let n = 16
            let bw = 10 * s * thick
            let gap = 7 * s
            let totalW = CGFloat(n) * bw + CGFloat(n - 1) * gap
            let maxH = 52 * s
            let cols = [baseColor.cgColor, project.activeColor.cgColor] as CFArray
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 1])
            for i in 0..<n {
                let norm = Double(i) / Double(n - 1)
                let h = max(bw, maxH * CGFloat((0.28 + 0.72 * sin(norm * .pi)) * waveSample(i: i, time: time, e: e)))
                let x = -totalW * 0.5 + CGFloat(i) * (bw + gap)
                let r = CGRect(x: x, y: -h * 0.5, width: bw, height: h)
                ctx.saveGState()
                ctx.addPath(UIBezierPath(roundedRect: r, cornerRadius: bw * 0.5).cgPath)
                ctx.clip()
                if let grad {
                    ctx.drawLinearGradient(grad, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
                } else {
                    ctx.setFillColor(baseColor.cgColor)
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
            for i in 0..<n {
                let norm = Double(i) / Double(n - 1)
                let len = max(6 * s, maxW * CGFloat(sin(norm * .pi) * waveSample(i: i, time: time, e: e)))
                let y = startY + CGFloat(i) * gap
                ctx.setFillColor(baseColor.withAlpha(0.75).cgColor)
                ctx.addPath(UIBezierPath(roundedRect: CGRect(x: 0, y: y, width: len, height: bh), cornerRadius: bh * 0.5).cgPath)
                ctx.addPath(UIBezierPath(roundedRect: CGRect(x: size.width - len, y: y, width: len, height: bh), cornerRadius: bh * 0.5).cgPath)
                ctx.fillPath()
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
            ctx.setFillColor(fallback.cgColor)
            ctx.fill(rect)
        }
        ctx.restoreGState()
    }

    private static func drawRoundedArtwork(_ art: CGImage?, in rect: CGRect, radius: CGFloat, into ctx: CGContext) {
        ctx.saveGState()
        ctx.addPath(UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath)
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

    private static func drawCenteredText(_ text: String, font: UIFont, color: UIColor, centerY: CGFloat, maxW: CGFloat, into ctx: CGContext) {
        let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let raw = CTLineCreateWithAttributedString(attr)
        let trunc = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: font, .foregroundColor: color]))
        let line = CTLineCreateTruncatedLine(raw, Double(max(20, maxW)), .end, trunc) ?? raw
        let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        ctx.saveGState()
        ctx.translateBy(x: -w * 0.5, y: centerY + font.capHeight * 0.5)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func drawLeftText(_ text: String, font: UIFont, color: UIColor, at pt: CGPoint, maxW: CGFloat, into ctx: CGContext) {
        let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let raw = CTLineCreateWithAttributedString(attr)
        let trunc = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: font, .foregroundColor: color]))
        let line = CTLineCreateTruncatedLine(raw, Double(max(20, maxW)), .end, trunc) ?? raw
        ctx.saveGState()
        ctx.translateBy(x: pt.x, y: pt.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func fmtTime(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let s = Int(sec)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
