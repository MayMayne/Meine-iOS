import CoreGraphics
import CoreImage
import CoreText
import Foundation
import UIKit

// MARK: - Lyrics Video Studio Visual Effects & Diegetic UI Renderer (v5.60)
// Keeps LyricsVideoExporter.swift lean and fast to compile on Xcode 26.

enum LyricsVideoEffectsRenderer {
    static let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false
    ])

    // MARK: - Color Grading (CoreGraphics blend overlays — ultra-fast & zero-allocation per frame)

    static func drawColorGrade(into ctx: CGContext, rect: CGRect, grade: LyricsVideoColorGrade) {
        guard grade != .none else { return }
        ctx.saveGState()
        switch grade {
        case .none:
            break
        case .bw:
            ctx.setBlendMode(.saturation)
            ctx.setFillColor(UIColor(white: 0.0, alpha: 1.0).cgColor)
            ctx.fill(rect)
            ctx.setBlendMode(.softLight)
            ctx.setFillColor(UIColor(white: 0.45, alpha: 0.25).cgColor)
            ctx.fill(rect)
        case .burgundyDuotone:
            ctx.setBlendMode(.saturation)
            ctx.setFillColor(UIColor(white: 0.0, alpha: 1.0).cgColor)
            ctx.fill(rect)
            ctx.setBlendMode(.multiply)
            ctx.setFillColor(LyricsVideoRGBA(hex: "#7A1632", alpha: 0.88).cgColor)
            ctx.fill(rect)
            ctx.setBlendMode(.screen)
            ctx.setFillColor(LyricsVideoRGBA(hex: "#380716", alpha: 0.45).cgColor)
            ctx.fill(rect)
        case .tealOrange:
            let colors = [
                LyricsVideoRGBA(hex: "#0A6C7A", alpha: 0.34).cgColor,
                LyricsVideoRGBA(hex: "#C25918", alpha: 0.28).cgColor
            ] as CFArray
            ctx.setBlendMode(.softLight)
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: rect.width, y: rect.height), options: [])
            }
            ctx.setBlendMode(.color)
            ctx.setFillColor(LyricsVideoRGBA(hex: "#0D4E59", alpha: 0.16).cgColor)
            ctx.fill(rect)
        case .darkCyanNoir:
            ctx.setBlendMode(.saturation)
            ctx.setFillColor(UIColor(white: 0.0, alpha: 0.35).cgColor)
            ctx.fill(rect)
            ctx.setBlendMode(.multiply)
            ctx.setFillColor(LyricsVideoRGBA(hex: "#4B8C99", alpha: 0.58).cgColor)
            ctx.fill(rect)
            ctx.setBlendMode(.normal)
            ctx.setFillColor(LyricsVideoRGBA(hex: "#03161C", alpha: 0.24).cgColor)
            ctx.fill(rect)
        case .duskViolet:
            let colors = [
                LyricsVideoRGBA(hex: "#7C3AED", alpha: 0.30).cgColor,
                LyricsVideoRGBA(hex: "#BE185D", alpha: 0.22).cgColor
            ] as CFArray
            ctx.setBlendMode(.softLight)
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: rect.midX, y: 0), end: CGPoint(x: rect.midX, y: rect.height), options: [])
            }
        case .roseTint:
            ctx.setBlendMode(.softLight)
            ctx.setFillColor(LyricsVideoRGBA(hex: "#EC4899", alpha: 0.36).cgColor)
            ctx.fill(rect)
            ctx.setBlendMode(.normal)
            ctx.setFillColor(LyricsVideoRGBA(hex: "#4A0E2E", alpha: 0.18).cgColor)
            ctx.fill(rect)
        case .vhsFaded:
            ctx.setBlendMode(.saturation)
            ctx.setFillColor(UIColor(white: 0.0, alpha: 0.28).cgColor)
            ctx.fill(rect)
            ctx.setBlendMode(.screen)
            ctx.setFillColor(LyricsVideoRGBA(hex: "#1C1430", alpha: 0.42).cgColor)
            ctx.fill(rect)
        }
        ctx.restoreGState()
    }

    // MARK: - Contrast Veil (R34 Left Third / YouTube Bottom Third)

    static func drawContrastVeil(into ctx: CGContext, rect: CGRect, veil: LyricsVideoContrastVeil) {
        guard veil != .none else { return }
        ctx.saveGState()
        let cs = CGColorSpaceCreateDeviceRGB()
        switch veil {
        case .none:
            break
        case .leftThird:
            let cols = [
                LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0.88).cgColor,
                LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0.46).cgColor,
                LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0.0).cgColor
            ] as CFArray
            if let g = CGGradient(colorsSpace: cs, colors: cols, locations: [0, 0.28, 0.52]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: rect.midY), end: CGPoint(x: rect.width, y: rect.midY), options: [])
            }
        case .bottomThird:
            let cols = [
                LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0.0).cgColor,
                LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0.52).cgColor,
                LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0.86).cgColor
            ] as CFArray
            if let g = CGGradient(colorsSpace: cs, colors: cols, locations: [0.52, 0.78, 1.0]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: rect.midX, y: 0), end: CGPoint(x: rect.midX, y: rect.height), options: [])
            }
        }
        ctx.restoreGState()
    }

    // MARK: - Mirror 3x3 Kaleidoscope Tile Background (R01)

    static func drawMirrorTileBackground(_ cg: CGImage, into ctx: CGContext, rect: CGRect, beatPhase: Double) {
        let cellW = rect.width / 3.0
        let cellH = rect.height / 3.0
        let pulse: CGFloat = 1.0 + CGFloat(max(0, 1.0 - beatPhase * 4.0)) * 0.06
        ctx.saveGState()
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.scaleBy(x: pulse, y: pulse)
        ctx.translateBy(x: -rect.midX, y: -rect.midY)
        for row in 0..<3 {
            for col in 0..<3 {
                let cell = CGRect(x: CGFloat(col) * cellW, y: CGFloat(row) * cellH, width: cellW + 0.5, height: cellH + 0.5)
                ctx.saveGState()
                ctx.clip(to: cell)
                let flipX: CGFloat = (col % 2 == 1) ? -1 : 1
                let flipY: CGFloat = (row % 2 == 1) ? 1 : -1
                ctx.translateBy(x: cell.midX, y: cell.midY)
                ctx.scaleBy(x: flipX, y: flipY)
                let drawR = CGRect(x: -cell.width * 0.5, y: -cell.height * 0.5, width: cell.width, height: cell.height)
                ctx.draw(cg, in: drawR)
                ctx.restoreGState()
            }
        }
        ctx.restoreGState()
    }

    // MARK: - Circle / Inset 16:9 / Gold Border / CRT Bezel Overlays

    static func drawFrameMaskBackground(
        _ cg: CGImage?,
        into ctx: CGContext,
        rect: CGRect,
        mask: LyricsVideoFrameMask,
        scale: CGFloat,
        beatPhase: Double,
        drawCover: (CGImage, CGRect) -> Void
    ) {
        guard let cg else { return }
        switch mask {
        case .full, .crtBezel, .goldBorder, .waterReflection:
            drawCover(cg, rect)
        case .mirrorTile3x3:
            drawMirrorTileBackground(cg, into: ctx, rect: rect, beatPhase: beatPhase)
        case .inset16x9Blur:
            // Dim full-bleed background first, then crisp 16:9 box in the center
            drawCover(cg, rect)
            ctx.saveGState()
            ctx.setFillColor(UIColor(white: 0, alpha: 0.48).cgColor)
            ctx.fill(rect)
            let boxW = rect.width
            let boxH = min(rect.height * 0.56, boxW * 9.0 / 16.0)
            let boxR = CGRect(x: 0, y: (rect.height - boxH) * 0.5 - 24 * scale, width: boxW, height: boxH)
            ctx.clip(to: boxR)
            drawCover(cg, boxR)
            ctx.restoreGState()
            ctx.saveGState()
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.18).cgColor)
            ctx.setLineWidth(max(1, 1.5 * scale))
            ctx.stroke(boxR)
            ctx.restoreGState()
        case .circle:
            ctx.saveGState()
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(rect)
            let dia = min(rect.width, rect.height) * 0.72
            let cRect = CGRect(x: rect.midX - dia * 0.5, y: rect.midY - dia * 0.5, width: dia, height: dia)
            ctx.addEllipse(in: cRect)
            ctx.clip()
            drawCover(cg, cRect)
            ctx.restoreGState()
            ctx.saveGState()
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.28).cgColor)
            ctx.setLineWidth(max(1.5, 2.5 * scale))
            ctx.strokeEllipse(in: cRect)
            ctx.restoreGState()
        }
    }

    static func drawFrameMaskOverlay(into ctx: CGContext, rect: CGRect, mask: LyricsVideoFrameMask, scale: CGFloat) {
        switch mask {
        case .crtBezel:
            ctx.saveGState()
            let inset = min(rect.width, rect.height) * 0.048
            let inner = rect.insetBy(dx: inset, dy: inset)
            let radius = 38 * scale
            let outerPath = UIBezierPath(rect: rect)
            let innerPath = UIBezierPath(roundedRect: inner, cornerRadius: radius)
            outerPath.append(innerPath)
            outerPath.usesEvenOddFillRule = true
            ctx.addPath(outerPath.cgPath)
            ctx.setFillColor(UIColor.black.withAlphaComponent(0.92).cgColor)
            ctx.fillPath(using: .evenOdd)

            ctx.addPath(innerPath.cgPath)
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.12).cgColor)
            ctx.setLineWidth(max(1.5, 2.2 * scale))
            ctx.strokePath()

            // Subtle analog CRT scanlines
            ctx.addPath(innerPath.cgPath)
            ctx.clip()
            ctx.setFillColor(UIColor.black.withAlphaComponent(0.14).cgColor)
            let step = max(3, Int(4 * scale))
            var y = Int(inner.minY)
            while y < Int(inner.maxY) {
                ctx.fill(CGRect(x: inner.minX, y: CGFloat(y), width: inner.width, height: max(1, 1.2 * scale)))
                y += step
            }
            ctx.restoreGState()
        case .goldBorder:
            ctx.saveGState()
            let inset = 18 * scale
            let r = rect.insetBy(dx: inset, dy: inset)
            let path = UIBezierPath(roundedRect: r, cornerRadius: 16 * scale).cgPath
            ctx.addPath(path)
            ctx.setStrokeColor(LyricsVideoRGBA(hex: "#F5C451", alpha: 0.90).cgColor)
            ctx.setLineWidth(max(2.5, 4.0 * scale))
            ctx.strokePath()
            let innerR = r.insetBy(dx: 6 * scale, dy: 6 * scale)
            ctx.addPath(UIBezierPath(roundedRect: innerR, cornerRadius: 12 * scale).cgPath)
            ctx.setStrokeColor(LyricsVideoRGBA(hex: "#FDE68A", alpha: 0.45).cgColor)
            ctx.setLineWidth(max(1, 1.2 * scale))
            ctx.strokePath()
            ctx.restoreGState()
        default:
            break
        }
    }

    // MARK: - Water Reflection (R33 — bottom third rippled mirror of rendered frame)

    static func applyWaterReflection(into ctx: CGContext, size: CGSize, time: Double, scale: CGFloat) {
        guard let snap = ctx.makeImage() else { return }
        let horizonY = size.height * 0.67
        let reflH = size.height - horizonY
        guard reflH > 8 else { return }

        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: horizonY, width: size.width, height: reflH))
        // Draw flipped horizontal strips with animated sine wave displacement
        let stripH = max(2.0, 3.0 * scale)
        var dy: CGFloat = 0
        while dy < reflH {
            let norm = dy / reflH // 0 at horizon -> 1 at bottom
            let srcYTop = max(0, horizonY - dy - stripH)
            let srcRect = CGRect(x: 0, y: srcYTop, width: CGFloat(snap.width), height: min(stripH, CGFloat(snap.height) - srcYTop))
            if let slice = snap.cropping(to: srcRect) {
                let amp = (2.0 + 14.0 * norm) * scale
                let wave = CGFloat(sin(Double(norm) * 28.0 - time * 4.4)) * amp
                let dst = CGRect(x: wave, y: horizonY + dy, width: size.width, height: stripH + 0.6)
                ctx.setAlpha(CGFloat(0.62 * (1.0 - 0.58 * norm)))
                // Note: ctx is already top-left flipped; drawing slice without extra flip mirrors it vertically!
                ctx.draw(slice, in: dst)
            }
            dy += stripH
        }
        // Dark watery blue-violet gradient + shimmer line at horizon
        let cs = CGColorSpaceCreateDeviceRGB()
        let cols = [
            LyricsVideoRGBA(hex: "#0A1224", alpha: 0.22).cgColor,
            LyricsVideoRGBA(hex: "#040712", alpha: 0.72).cgColor
        ] as CFArray
        ctx.setAlpha(1.0)
        if let g = CGGradient(colorsSpace: cs, colors: cols, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: horizonY), end: CGPoint(x: 0, y: size.height), options: [])
        }
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.16).cgColor)
        ctx.fill(CGRect(x: 0, y: horizonY, width: size.width, height: max(1, 1.4 * scale)))
        ctx.restoreGState()
    }

    // MARK: - Chromatic Aberration RGB Split (R33 / R35)

    static func applyChromaticAberration(into ctx: CGContext, size: CGSize, strength: Double, scale: CGFloat) {
        guard strength > 0.04, let snap = ctx.makeImage() else { return }
        let shift = CGFloat(strength) * 7.5 * scale
        let rect = CGRect(origin: .zero, size: size)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setBlendMode(.screen)
        ctx.setAlpha(CGFloat(min(0.45, strength * 0.42)))
        // Red fringe right, cyan fringe left via subtle offset tinted draw
        ctx.draw(snap, in: rect.offsetBy(dx: shift, dy: 0))
        ctx.setBlendMode(.plusLighter)
        ctx.setAlpha(CGFloat(min(0.18, strength * 0.16)))
        ctx.setFillColor(LyricsVideoRGBA(hex: "#FF2A5F", alpha: 1.0).cgColor)
        ctx.fill(CGRect(x: size.width - shift * 2, y: 0, width: shift * 2, height: size.height))
        ctx.setFillColor(LyricsVideoRGBA(hex: "#00E5FF", alpha: 1.0).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: shift * 2, height: size.height))
        ctx.restoreGState()
    }

    // MARK: - Clip Transition Overlays (flash, light leak, star wipe)

    static func drawTransitionOverlay(
        into ctx: CGContext,
        rect: CGRect,
        transition: LyricsVideoClipTransition,
        progress: Double, // 0..1 across transition window
        scale: CGFloat
    ) {
        guard progress > 0.005 && progress < 0.995 else { return }
        let peak = sin(progress * .pi)
        ctx.saveGState()
        switch transition {
        case .dissolve, .hardCut, .whipPan:
            break
        case .whiteFlash:
            ctx.setFillColor(UIColor.white.withAlphaComponent(CGFloat(peak * 0.88)).cgColor)
            ctx.fill(rect)
        case .lightLeak:
            drawLightLeakBurst(into: ctx, rect: rect, intensity: peak, time: progress * 6.0)
        case .zoomBurst:
            let cols = [
                UIColor.white.withAlphaComponent(0).cgColor,
                UIColor.white.withAlphaComponent(CGFloat(peak * 0.35)).cgColor
            ] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0.35, 1.0]) {
                ctx.setBlendMode(.screen)
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: rect.midX, y: rect.midY), startRadius: 20, endCenter: CGPoint(x: rect.midX, y: rect.midY), endRadius: hypot(rect.width, rect.height) * 0.55, options: [.drawsAfterEndLocation])
            }
        case .starWipe:
            // Expanding 5-point star covering the cut (R32 #48)
            let maxR = hypot(rect.width, rect.height) * 0.85
            let rOuter = max(4 * scale, maxR * CGFloat(pow(peak, 1.4)))
            let rInner = rOuter * 0.42
            let path = starPath(center: CGPoint(x: rect.midX, y: rect.midY), outerRadius: rOuter, innerRadius: rInner, points: 5, rotation: CGFloat(progress * .pi * 0.5))
            ctx.addPath(path)
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    static func drawStarWipeBookend(into ctx: CGContext, rect: CGRect, elapsed: Double, exportDuration: Double, scale: CGFloat) {
        let win = 0.55
        var tOpen: Double? = nil
        if elapsed < win {
            tOpen = elapsed / win // 0 -> 1 opening
        } else if exportDuration > 2.0 && (exportDuration - elapsed) < win {
            tOpen = max(0, (exportDuration - elapsed) / win) // 1 -> 0 closing
        }
        guard let t = tOpen, t < 0.99 else { return }
        let maxR = hypot(rect.width, rect.height) * 1.15
        let rOuter = max(2, maxR * CGFloat(pow(t, 1.9)))
        let rInner = rOuter * 0.42
        ctx.saveGState()
        let outer = UIBezierPath(rect: rect)
        let star = UIBezierPath(cgPath: starPath(center: CGPoint(x: rect.midX, y: rect.midY), outerRadius: rOuter, innerRadius: rInner, points: 5, rotation: CGFloat((1 - t) * 0.4)))
        outer.append(star)
        outer.usesEvenOddFillRule = true
        ctx.addPath(outer.cgPath)
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()
    }

    private static func starPath(center: CGPoint, outerRadius: CGFloat, innerRadius: CGFloat, points: Int, rotation: CGFloat) -> CGPath {
        let p = CGMutablePath()
        let count = max(4, points) * 2
        for i in 0..<count {
            let r = (i % 2 == 0) ? outerRadius : innerRadius
            let angle = rotation + CGFloat(i) * .pi / CGFloat(points) - .pi * 0.5
            let pt = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }

    // MARK: - Light Leaks, Film Grain & Particles

    static func drawLightLeakBurst(into ctx: CGContext, rect: CGRect, intensity: Double, time: Double) {
        guard intensity > 0.02 else { return }
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        let cs = CGColorSpaceCreateDeviceRGB()
        let palette: [String] = ["#FF8A2B", "#FF3D8B", "#2DD4BF", "#FBBF24"]
        let idx = Int(floor(time * 0.9)) % palette.count
        let c1 = LyricsVideoRGBA(hex: palette[abs(idx)], alpha: min(0.75, intensity * 0.65)).cgColor
        let c2 = LyricsVideoRGBA(hex: palette[abs((idx + 1) % palette.count)], alpha: 0.0).cgColor
        let cx = rect.width * CGFloat(0.2 + 0.6 * (0.5 + 0.5 * sin(time * 1.7)))
        let cy = rect.height * CGFloat(0.15 + 0.7 * (0.5 + 0.5 * cos(time * 1.1)))
        if let g = CGGradient(colorsSpace: cs, colors: [c1, c2] as CFArray, locations: [0, 1]) {
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: 10, endCenter: CGPoint(x: cx, y: cy), endRadius: max(rect.width, rect.height) * 0.65, options: [.drawsAfterEndLocation])
        }
        ctx.restoreGState()
    }

    static func drawFilmGrain(into ctx: CGContext, rect: CGRect, intensity: Double, time: Double, scale: CGFloat) {
        guard intensity > 0.02 else { return }
        let count = Int(min(900, max(120, intensity * 680)))
        var seed = UInt64(max(1, Int(time * 24.0))) &* 6364136223846793005 &+ 1442695040888963407
        let dot = max(1.0, 1.8 * scale)
        ctx.saveGState()
        for i in 0..<count {
            seed = seed &* 2862933555777941757 &+ 3037000493
            let rx = CGFloat((seed >> 16) & 0xFFFF) / 65535.0
            let ry = CGFloat((seed >> 32) & 0xFFFF) / 65535.0
            let bright = (i & 1) == 0 ? 1.0 : 0.0
            let a = CGFloat(intensity * 0.22 * (0.4 + 0.6 * Double((seed >> 48) & 0xFF) / 255.0))
            ctx.setFillColor(UIColor(white: bright, alpha: a).cgColor)
            ctx.fill(CGRect(x: rx * rect.width, y: ry * rect.height, width: dot, height: dot))
        }
        ctx.restoreGState()
    }

    static func drawParticles(
        into ctx: CGContext,
        rect: CGRect,
        style: LyricsVideoParticleStyle,
        intensity: Double,
        time: Double,
        scale: CGFloat,
        accentColor: LyricsVideoRGBA
    ) {
        guard style != .none, intensity > 0.02 else { return }
        let count = Int(min(64, max(10, intensity * 46)))
        let glyphs = ["A", "E", "I", "O", "M", "Y", "N", "H", "S", "T", "L", "R"]
        ctx.saveGState()
        for i in 0..<count {
            let fi = Double(i)
            let s1 = fract(sin(fi * 12.9898 + 78.233) * 43758.5453)
            let s2 = fract(sin(fi * 93.9898 + 67.345) * 24634.6345)
            let s3 = fract(sin(fi * 41.231 + 19.871) * 19283.1234)
            switch style {
            case .none:
                break
            case .dustSparks:
                let x = CGFloat(fract(s1 + time * (0.04 + s3 * 0.09))) * rect.width
                let y = CGFloat(fract(s2 - time * (0.05 + s1 * 0.07))) * rect.height
                let r = CGFloat(1.4 + s3 * 3.2) * scale
                let col = (i % 3 == 0) ? accentColor : LyricsVideoRGBA(hex: "#FFE4B5")
                ctx.setFillColor(col.withAlpha(0.35 + 0.55 * s3).cgColor)
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            case .flyingLetters:
                let x = CGFloat(fract(s1 + time * (0.07 + s3 * 0.14))) * rect.width
                let y = CGFloat(fract(s2 - time * (0.06 + s1 * 0.08) + sin(time * 2 + fi) * 0.02)) * rect.height
                let pt = CGFloat(14 + s3 * 22) * scale
                let font = CustomFontManager.resolvedStudioUIFont(choice: "PlayfairDisplay-Italic", size: pt, weight: 600, italic: true)
                let attr = NSAttributedString(string: glyphs[i % glyphs.count], attributes: [
                    .font: font,
                    .foregroundColor: LyricsVideoRGBA(hex: "#F6D365", alpha: 0.25 + 0.45 * s3).uiColor
                ])
                let line = CTLineCreateWithAttributedString(attr)
                ctx.saveGState()
                ctx.translateBy(x: x, y: y)
                ctx.rotate(by: CGFloat(s2 * 6.28 + time * (s3 - 0.5) * 1.4))
                ctx.scaleBy(x: 1, y: -1)
                ctx.textPosition = .zero
                CTLineDraw(line, ctx)
                ctx.restoreGState()
            case .rain:
                let x = CGFloat(fract(s1 - time * 0.18)) * rect.width
                let y = CGFloat(fract(s2 + time * (0.75 + s3 * 0.55))) * rect.height
                let len = CGFloat(24 + s3 * 36) * scale
                ctx.setStrokeColor(LyricsVideoRGBA(hex: "#CFE4FF", alpha: 0.18 + 0.28 * s3).cgColor)
                ctx.setLineWidth(max(1, 1.2 * scale))
                ctx.move(to: CGPoint(x: x, y: y))
                ctx.addLine(to: CGPoint(x: x - len * 0.22, y: y + len))
                ctx.strokePath()
            case .snow:
                let x = CGFloat(fract(s1 + sin(time * (0.7 + s3) + fi) * 0.04)) * rect.width
                let y = CGFloat(fract(s2 + time * (0.08 + s3 * 0.10))) * rect.height
                let r = CGFloat(2.0 + s3 * 4.0) * scale
                ctx.setFillColor(UIColor.white.withAlphaComponent(CGFloat(0.35 + 0.5 * s3)).cgColor)
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            case .stars:
                let x = CGFloat(s1) * rect.width
                let y = CGFloat(s2) * rect.height
                let twinkle = 0.25 + 0.75 * abs(sin(time * (1.8 + s3 * 3.2) + fi))
                let r = CGFloat(2.2 + s3 * 5.0) * scale * CGFloat(twinkle)
                let p = starPath(center: CGPoint(x: x, y: y), outerRadius: r, innerRadius: r * 0.28, points: 4, rotation: 0)
                ctx.addPath(p)
                ctx.setFillColor(UIColor.white.withAlphaComponent(CGFloat(0.35 + 0.6 * twinkle)).cgColor)
                ctx.fillPath()
            case .bokeh:
                let x = CGFloat(fract(s1 + time * (0.015 * (s3 - 0.5)))) * rect.width
                let y = CGFloat(fract(s2 - time * (0.012 + s1 * 0.02))) * rect.height
                let r = CGFloat(14 + s3 * 44) * scale
                let col = (i % 2 == 0) ? accentColor : LyricsVideoRGBA(hex: "#FFFFFF")
                ctx.setFillColor(col.withAlpha(0.08 + 0.12 * s2).cgColor)
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
        }
        ctx.restoreGState()
    }

    private static func fract(_ x: Double) -> Double {
        let f = x - floor(x)
        return f < 0 ? f + 1 : f
    }

    // MARK: - Diegetic Track Cards (Spotify Card / Blurred UI / CC Pill)

    static func drawSpotifyCard(
        into ctx: CGContext,
        size: CGSize,
        scale: CGFloat,
        title: String,
        artist: String,
        artwork: CGImage?,
        time: Double,
        duration: Double,
        isBlurredBackdrop: Bool,
        titleFontChoice: String
    ) {
        let cardW = isBlurredBackdrop ? min(size.width * 0.80, 420 * scale) : min(size.width * 0.66, 360 * scale)
        let cardH = isBlurredBackdrop ? 320 * scale : 108 * scale
        let x = isBlurredBackdrop ? (size.width - cardW) * 0.5 : 32 * scale
        let y = isBlurredBackdrop ? (size.height * 0.14) : (size.height - cardH - 36 * scale)
        let cardR = CGRect(x: x, y: y, width: cardW, height: cardH)

        ctx.saveGState()
        if isBlurredBackdrop { ctx.setAlpha(0.28) }
        let bgPath = UIBezierPath(roundedRect: cardR, cornerRadius: 18 * scale).cgPath
        ctx.addPath(bgPath)
        ctx.setFillColor(UIColor(white: 0.08, alpha: 0.84).cgColor)
        ctx.fillPath()
        ctx.addPath(bgPath)
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.18).cgColor)
        ctx.setLineWidth(max(1, 1.2 * scale))
        ctx.strokePath()

        if isBlurredBackdrop {
            let artS = min(cardW - 44 * scale, 180 * scale)
            let artR = CGRect(x: cardR.midX - artS * 0.5, y: cardR.minY + 22 * scale, width: artS, height: artS)
            drawArtwork(artwork, in: artR, radius: 14 * scale, into: ctx)
            drawSimpleText(title, font: CustomFontManager.resolvedStudioUIFont(choice: titleFontChoice, size: 22 * scale, weight: 700), color: .white, at: CGPoint(x: cardR.minX + 24 * scale, y: artR.maxY + 34 * scale), maxW: cardW - 48 * scale, into: ctx)
            drawSimpleText(artist, font: CustomFontManager.resolvedStudioUIFont(choice: titleFontChoice, size: 16 * scale, weight: 500), color: UIColor.white.withAlphaComponent(0.72), at: CGPoint(x: cardR.minX + 24 * scale, y: artR.maxY + 58 * scale), maxW: cardW - 48 * scale, into: ctx)
            let barR = CGRect(x: cardR.minX + 24 * scale, y: artR.maxY + 78 * scale, width: cardW - 48 * scale, height: 4 * scale)
            drawProgressBar(in: barR, progress: duration > 0 ? min(1, max(0, time / duration)) : 0, into: ctx)
        } else {
            let artS = 68 * scale
            let artR = CGRect(x: cardR.minX + 16 * scale, y: cardR.minY + 14 * scale, width: artS, height: artS)
            drawArtwork(artwork, in: artR, radius: 10 * scale, into: ctx)
            let tx = artR.maxX + 14 * scale
            let mw = cardR.maxX - tx - 16 * scale
            drawSimpleText(title.uppercased(), font: CustomFontManager.resolvedStudioUIFont(choice: titleFontChoice, size: 16 * scale, weight: 800), color: .white, at: CGPoint(x: tx, y: artR.minY + 26 * scale), maxW: mw, into: ctx)
            drawSimpleText(artist, font: CustomFontManager.resolvedStudioUIFont(choice: titleFontChoice, size: 13 * scale, weight: 500), color: UIColor.white.withAlphaComponent(0.72), at: CGPoint(x: tx, y: artR.minY + 46 * scale), maxW: mw, into: ctx)
            let barR = CGRect(x: cardR.minX + 16 * scale, y: cardR.maxY - 14 * scale, width: cardW - 32 * scale, height: 3.5 * scale)
            drawProgressBar(in: barR, progress: duration > 0 ? min(1, max(0, time / duration)) : 0, into: ctx)
        }
        ctx.restoreGState()
    }

    static func drawCCPill(into ctx: CGContext, size: CGSize, scale: CGFloat, title: String) {
        let label = "CC · \(title)"
        let font = CustomFontManager.resolvedStudioUIFont(choice: "JetBrainsMono-Regular", size: 13 * scale, weight: 700)
        let attr = NSAttributedString(string: label, attributes: [.font: font, .foregroundColor: UIColor.white])
        let line = CTLineCreateWithAttributedString(attr)
        let w = min(size.width * 0.7, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) + 28 * scale)
        let h = 30 * scale
        let r = CGRect(x: 28 * scale, y: 28 * scale, width: w, height: h)
        ctx.saveGState()
        ctx.addPath(UIBezierPath(roundedRect: r, cornerRadius: h * 0.5).cgPath)
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.78).cgColor)
        ctx.fillPath()
        ctx.addPath(UIBezierPath(roundedRect: r, cornerRadius: h * 0.5).cgPath)
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.32).cgColor)
        ctx.setLineWidth(max(1, 1.0 * scale))
        ctx.strokePath()
        drawSimpleText(label, font: font, color: .white, at: CGPoint(x: r.minX + 14 * scale, y: r.midY + font.capHeight * 0.5), maxW: w - 28 * scale, into: ctx)
        ctx.restoreGState()
    }

    // MARK: - Intro Flash Title (R30), Outro End Card (R05/R07), Watermark & Sticker

    static func drawIntroFlashTitle(into ctx: CGContext, size: CGSize, scale: CGFloat, wordsCSV: String, elapsed: Double, introDuration: Double) -> Bool {
        guard introDuration > 0.2, elapsed >= 0, elapsed < introDuration else { return false }
        let words = wordsCSV.split(whereSeparator: { $0 == "," || $0 == "|" || $0 == "/" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return false }
        let idx = min(words.count - 1, Int(floor((elapsed / introDuration) * Double(words.count))))
        let word = words[idx].uppercased()
        let font = CustomFontManager.resolvedStudioUIFont(choice: "PlayfairDisplay-Regular", size: 112 * scale, weight: 700)
        let attr = NSAttributedString(string: word, attributes: [
            .font: font,
            .foregroundColor: UIColor.white.withAlphaComponent(0.55),
            .kern: 6 * scale
        ])
        let line = CTLineCreateWithAttributedString(attr)
        let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        ctx.saveGState()
        ctx.translateBy(x: (size.width - w) * 0.5, y: size.height * 0.5 + font.capHeight * 0.5)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
        return true
    }

    static func drawOutroEndCard(into ctx: CGContext, size: CGSize, scale: CGFloat, text: String, bg: LyricsVideoRGBA, elapsed: Double, exportDuration: Double) -> Bool {
        let outroDur = min(2.2, max(1.2, exportDuration * 0.14))
        guard exportDuration > 4.0, elapsed >= exportDuration - outroDur else { return false }
        let t = min(1, max(0, (elapsed - (exportDuration - outroDur)) / 0.28))
        ctx.saveGState()
        ctx.setAlpha(CGFloat(t))
        ctx.setFillColor(bg.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        let display = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "MADE BY MEINE" : text
        let font = CustomFontManager.resolvedStudioUIFont(choice: "Montserrat-Thin", size: 30 * scale, weight: 800)
        let isLightBG = (0.299 * bg.r + 0.587 * bg.g + 0.114 * bg.b) > 0.6
        let fg: UIColor = isLightBG ? .black : .white
        let attr = NSAttributedString(string: display.uppercased(), attributes: [.font: font, .foregroundColor: fg, .kern: 4.5 * scale])
        let line = CTLineCreateWithAttributedString(attr)
        let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        ctx.translateBy(x: (size.width - w) * 0.5, y: size.height * 0.5 + font.capHeight * 0.5)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
        return t > 0.92
    }

    static func drawWatermark(into ctx: CGContext, size: CGSize, scale: CGFloat, position: LyricsVideoWatermarkPosition, text: String, fgColor: LyricsVideoRGBA) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard position != .off, !clean.isEmpty else { return }
        let font = CustomFontManager.resolvedStudioUIFont(choice: "BeVietnamPro-Light", size: 17 * scale, weight: 400)
        let attr = NSAttributedString(string: clean, attributes: [.font: font, .foregroundColor: fgColor.withAlpha(0.62).uiColor, .kern: 0.6 * scale])
        let line = CTLineCreateWithAttributedString(attr)
        let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let pad = 28 * scale
        let pt: CGPoint
        switch position {
        case .off: return
        case .topLeft: pt = CGPoint(x: pad, y: pad + font.ascender)
        case .bottomCenter: pt = CGPoint(x: (size.width - w) * 0.5, y: size.height - pad)
        case .bottomRight: pt = CGPoint(x: size.width - w - pad, y: size.height - pad)
        }
        ctx.saveGState()
        ctx.translateBy(x: pt.x, y: pt.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    static func drawSticker(into ctx: CGContext, size: CGSize, scale: CGFloat, emoji: String, time: Double) {
        let clean = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let font = UIFont.systemFont(ofSize: 44 * scale)
        let attr = NSAttributedString(string: clean, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attr)
        let bob = CGFloat(sin(time * 2.8)) * 7 * scale
        ctx.saveGState()
        ctx.translateBy(x: size.width - 78 * scale, y: 78 * scale + bob)
        ctx.rotate(by: CGFloat(sin(time * 2.0) * 0.14))
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func drawArtwork(_ art: CGImage?, in rect: CGRect, radius: CGFloat, into ctx: CGContext) {
        ctx.saveGState()
        let p = UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
        ctx.addPath(p)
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

    private static func drawProgressBar(in rect: CGRect, progress: Double, into ctx: CGContext) {
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.24).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: rect, cornerRadius: rect.height * 0.5).cgPath)
        ctx.fillPath()
        let fillR = CGRect(x: rect.minX, y: rect.minY, width: max(rect.height, rect.width * CGFloat(progress)), height: rect.height)
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.addPath(UIBezierPath(roundedRect: fillR, cornerRadius: rect.height * 0.5).cgPath)
        ctx.fillPath()
    }

    private static func drawSimpleText(_ text: String, font: UIFont, color: UIColor, at pt: CGPoint, maxW: CGFloat, into ctx: CGContext) {
        let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let line = CTLineCreateWithAttributedString(attr)
        let trunc = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: font, .foregroundColor: color]))
        let drawn = CTLineCreateTruncatedLine(line, Double(max(20, maxW)), .end, trunc) ?? line
        ctx.saveGState()
        ctx.translateBy(x: pt.x, y: pt.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(drawn, ctx)
        ctx.restoreGState()
    }
}
