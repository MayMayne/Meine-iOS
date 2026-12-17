import CoreGraphics
import CoreText
import Foundation
import UIKit

// MARK: - Rich Text Labels, 12 Extra Text Fills, Exit & Extra Word Motions (v5.62)
// Pure CoreGraphics + CoreText rendering, thread-safe for parallel export.

enum LyricsVideoTextEffects {

    // MARK: - Shared Pre-Computed Gradients

    private static let metallicGoldGradient: CGGradient? = CGGradient(
        colorsSpace: LyricsVideoRenderCache.sharedColorSpace,
        colors: [
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1.00, g: 0.95, b: 0.72)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.92, g: 0.71, b: 0.22)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.58, g: 0.38, b: 0.06)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.98, g: 0.85, b: 0.42)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1.00, g: 0.97, b: 0.84))
        ] as CFArray,
        locations: [0.0, 0.28, 0.52, 0.78, 1.0]
    )

    private static let chromeSilverGradient: CGGradient? = CGGradient(
        colorsSpace: LyricsVideoRenderCache.sharedColorSpace,
        colors: [
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.98, g: 0.99, b: 1.00)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.74, g: 0.78, b: 0.84)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.30, g: 0.34, b: 0.42)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.88, g: 0.91, b: 0.96)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.52, g: 0.56, b: 0.64))
        ] as CFArray,
        locations: [0.0, 0.26, 0.50, 0.74, 1.0]
    )

    private static let rainbowGradient: CGGradient? = CGGradient(
        colorsSpace: LyricsVideoRenderCache.sharedColorSpace,
        colors: [
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1.00, g: 0.30, b: 0.48)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1.00, g: 0.68, b: 0.20)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.98, g: 0.92, b: 0.28)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.24, g: 0.88, b: 0.58)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.22, g: 0.74, b: 1.00)),
            LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.70, g: 0.40, b: 1.00))
        ] as CFArray,
        locations: [0.0, 0.20, 0.40, 0.60, 0.80, 1.0]
    )

    private static let glitchCyan = UIColor(red: 0.0, green: 0.95, blue: 1.0, alpha: 0.90)
    private static let glitchMagenta = UIColor(red: 1.0, green: 0.14, blue: 0.56, alpha: 0.90)

    // MARK: - 12 Text Label Shapes (Top-Left Flipped Coordinates)

    static func drawTextLabel(
        into ctx: CGContext,
        rect: CGRect,
        style: LyricsVideoTextLabelStyle,
        scale: CGFloat,
        isLit: Bool = true
    ) {
        guard style.shape != .none,
              rect.width.isFinite, rect.height.isFinite,
              rect.width > 0.5, rect.height > 0.5 else { return }

        let s = max(0.25, scale)
        let padX = CGFloat(max(0, style.paddingX)) * s
        let padY = CGFloat(max(0, style.paddingY)) * s
        let box = CGRect(
            x: rect.minX - padX,
            y: rect.minY - padY,
            width: rect.width + padX * 2,
            height: rect.height + padY * 2
        )
        let alpha = min(1.0, max(0.0, style.opacity)) * (isLit ? 1.0 : 0.48)
        let fillCG = LyricsVideoRenderCache.cgColor(from: style.fillColor.withAlpha(alpha))
        let borderCG = LyricsVideoRenderCache.cgColor(from: style.borderColor.withAlpha(style.borderColor.a * (isLit ? 1.0 : 0.55)))
        let bw = CGFloat(max(0, style.borderWidth)) * s
        let cr = CGFloat(max(0, style.cornerRadius)) * s

        ctx.saveGState()
        defer { ctx.restoreGState() }

        switch style.shape {
        case .none:
            return

        case .roundedPill:
            let path = LyricsVideoRenderCache.roundedRectPath(box, radius: box.height * 0.5)
            fillAndStroke(path, into: ctx, fill: fillCG, border: borderCG, borderWidth: bw, shadow: style.shadowEnabled, scale: s)

        case .roundedBox:
            let path = LyricsVideoRenderCache.roundedRectPath(box, radius: cr)
            fillAndStroke(path, into: ctx, fill: fillCG, border: borderCG, borderWidth: bw, shadow: style.shadowEnabled, scale: s)

        case .sharpCinema:
            let path = CGPath(rect: box, transform: nil)
            fillAndStroke(path, into: ctx, fill: fillCG, border: borderCG, borderWidth: bw, shadow: style.shadowEnabled, scale: s)

        case .speechBubble:
            let r = min(cr, min(box.width, box.height) * 0.45)
            let tailW = min(box.width * 0.22, 18 * s)
            let tailH = 11 * s
            let tx = box.midX
            let path = CGMutablePath()
            path.addPath(LyricsVideoRenderCache.roundedRectPath(box, radius: r))
            path.move(to: CGPoint(x: tx - tailW * 0.5, y: box.maxY - 1))
            path.addLine(to: CGPoint(x: tx, y: box.maxY + tailH))
            path.addLine(to: CGPoint(x: tx + tailW * 0.5, y: box.maxY - 1))
            path.closeSubpath()
            if style.shadowEnabled {
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -4 * s), blur: 10 * s, color: LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0.42)))
                ctx.addPath(path)
                ctx.setFillColor(fillCG)
                ctx.fillPath()
                ctx.restoreGState()
            } else {
                ctx.addPath(path)
                ctx.setFillColor(fillCG)
                ctx.fillPath()
            }
            if bw > 0.2 {
                ctx.addPath(LyricsVideoRenderCache.roundedRectPath(box, radius: r))
                ctx.setStrokeColor(borderCG)
                ctx.setLineWidth(bw)
                ctx.strokePath()
            }

        case .tapeStrip:
            ctx.saveGState()
            ctx.translateBy(x: box.midX, y: box.midY)
            ctx.rotate(by: -0.028)
            ctx.concatenate(CGAffineTransform(a: 1.0, b: 0, c: -0.14, d: 1.0, tx: 0, ty: 0))
            let local = CGRect(x: -box.width * 0.5 - 6 * s, y: -box.height * 0.5, width: box.width + 12 * s, height: box.height)
            let tapeFill = LyricsVideoRenderCache.cgColor(from: style.fillColor.withAlpha(alpha * 0.88))
            ctx.setFillColor(tapeFill)
            ctx.fill(local)
            if bw > 0.2 {
                ctx.setStrokeColor(borderCG)
                ctx.setLineWidth(bw)
                ctx.stroke(local)
            }
            ctx.restoreGState()

        case .underlineBar:
            let barH = max(4 * s, min(14 * s, 6.5 * s + bw))
            let bar = CGRect(x: rect.minX - padX * 0.35, y: rect.maxY + padY * 0.25, width: rect.width + padX * 0.7, height: barH)
            let path = LyricsVideoRenderCache.roundedRectPath(bar, radius: min(cr, barH * 0.5))
            ctx.addPath(path)
            ctx.setFillColor(fillCG)
            ctx.fillPath()

        case .frostedGlass:
            let path = LyricsVideoRenderCache.roundedRectPath(box, radius: cr)
            ctx.saveGState()
            ctx.addPath(path)
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: style.fillColor.withAlpha(alpha * 0.56)))
            ctx.fillPath()
            ctx.addPath(path)
            ctx.clip()
            let sheenCols = [
                LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1, g: 1, b: 1, a: 0.24 * (isLit ? 1 : 0.4))),
                LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1, g: 1, b: 1, a: 0.04))
            ] as CFArray
            if let g = CGGradient(colorsSpace: LyricsVideoRenderCache.sharedColorSpace, colors: sheenCols, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY), options: [])
            }
            ctx.restoreGState()
            ctx.addPath(path)
            ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: style.borderColor.withAlpha(max(0.32, style.borderColor.a))))
            ctx.setLineWidth(max(1.2 * s, bw))
            ctx.strokePath()

        case .neonFrame:
            let path = LyricsVideoRenderCache.roundedRectPath(box, radius: cr)
            ctx.addPath(path)
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: style.fillColor.withAlpha(alpha * 0.42)))
            ctx.fillPath()
            let glowCol = style.borderColor.withAlpha(style.borderColor.a > 0.05 ? style.borderColor.a : 0.95)
            // Outer halo strokes (no expensive Gaussian blur)
            ctx.addPath(path)
            ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: glowCol.withAlpha(0.26 * (isLit ? 1 : 0.4))))
            ctx.setLineWidth(max(6 * s, bw * 4.0))
            ctx.strokePath()
            ctx.addPath(path)
            ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: glowCol.withAlpha(0.55 * (isLit ? 1 : 0.5))))
            ctx.setLineWidth(max(3.4 * s, bw * 2.2))
            ctx.strokePath()
            // Bright crisp core
            ctx.addPath(path)
            ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1, g: 1, b: 1, a: isLit ? 0.95 : 0.55)))
            ctx.setLineWidth(max(1.4 * s, bw * 0.9))
            ctx.strokePath()

        case .brutalistOffset:
            let off = 6 * s
            let shadowBox = box.offsetBy(dx: off, dy: off)
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: style.borderColor.withAlpha(0.95)))
            ctx.fill(shadowBox)
            ctx.setFillColor(fillCG)
            ctx.fill(box)
            ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: style.borderColor.withAlpha(0.95)))
            ctx.setLineWidth(max(2.0 * s, bw))
            ctx.stroke(box)

        case .highlighter:
            let bandH = rect.height * 0.56
            let bandY = rect.maxY - bandH + padY * 0.25
            let band = CGRect(x: rect.minX - padX * 0.5, y: bandY, width: rect.width + padX, height: bandH)
            ctx.saveGState()
            ctx.translateBy(x: band.midX, y: band.midY)
            ctx.rotate(by: -0.016)
            ctx.concatenate(CGAffineTransform(a: 1.0, b: 0, c: -0.18, d: 1.0, tx: 0, ty: 0))
            let local = CGRect(x: -band.width * 0.5, y: -band.height * 0.5, width: band.width, height: band.height)
            let path = LyricsVideoRenderCache.roundedRectPath(local, radius: 3 * s)
            ctx.addPath(path)
            ctx.setFillColor(fillCG)
            ctx.fillPath()
            ctx.restoreGState()

        case .bracketFrame:
            if alpha > 0.04 {
                ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: style.fillColor.withAlpha(alpha * 0.35)))
                ctx.fill(box)
            }
            let arm = min(22 * s, min(box.width * 0.22, box.height * 0.42))
            let lw = max(2.2 * s, bw)
            ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: style.borderColor.withAlpha(max(0.75, style.borderColor.a))))
            ctx.setLineWidth(lw)
            ctx.setLineCap(.square)
            let corners: [(CGPoint, CGPoint, CGPoint)] = [
                (CGPoint(x: box.minX, y: box.minY + arm), CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.minX + arm, y: box.minY)),
                (CGPoint(x: box.maxX - arm, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.minY + arm)),
                (CGPoint(x: box.minX, y: box.maxY - arm), CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.minX + arm, y: box.maxY)),
                (CGPoint(x: box.maxX - arm, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY - arm))
            ]
            for (p0, p1, p2) in corners {
                ctx.move(to: p0)
                ctx.addLine(to: p1)
                ctx.addLine(to: p2)
            }
            ctx.strokePath()
        }
    }

    private static func fillAndStroke(
        _ path: CGPath,
        into ctx: CGContext,
        fill: CGColor,
        border: CGColor,
        borderWidth: CGFloat,
        shadow: Bool,
        scale: CGFloat
    ) {
        if shadow {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -4 * scale), blur: 10 * scale, color: LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0.42)))
            ctx.addPath(path)
            ctx.setFillColor(fill)
            ctx.fillPath()
            ctx.restoreGState()
        } else {
            ctx.addPath(path)
            ctx.setFillColor(fill)
            ctx.fillPath()
        }
        if borderWidth > 0.2 {
            ctx.addPath(path)
            ctx.setStrokeColor(border)
            ctx.setLineWidth(borderWidth)
            ctx.strokePath()
        }
    }

    // MARK: - Cached 8-bit Glyph Alpha Mask (Also Reusable by videoInText)

    static func glyphMask(
        for line: CTLine,
        width: CGFloat,
        ascent: CGFloat,
        descent: CGFloat,
        cacheKey: String?,
        cache: LyricsVideoRenderCache?
    ) -> CGImage? {
        let pad: CGFloat = 8
        let h = max(4, ascent + descent)
        let mw = max(8, Int(ceil(width + pad * 2)))
        let mh = max(8, Int(ceil(h + pad * 2)))
        guard mw <= 4096, mh <= 2048 else { return nil }

        let build: () -> CGImage? = {
            guard let maskCtx = LyricsVideoRenderCache.makeBitmapContext(width: mw, height: mh, alphaOnly: true) else {
                return nil
            }
            maskCtx.setFillColor(gray: 0, alpha: 1)
            maskCtx.fill(CGRect(x: 0, y: 0, width: mw, height: mh))
            maskCtx.textMatrix = .identity
            maskCtx.textPosition = CGPoint(x: pad, y: descent + pad)
            CTLineDraw(line, maskCtx)
            return maskCtx.makeImage()
        }

        if let cache, let cacheKey {
            return cache.sprite(forKey: "gmask|\(cacheKey)", originOffset: CGPoint(x: -pad, y: -ascent - pad), logicalSize: CGSize(width: CGFloat(mw), height: CGFloat(mh)), build: build)?.image
        }
        return build()
    }

    private static func halftoneTile(scale: CGFloat, cache: LyricsVideoRenderCache?) -> CGImage? {
        let side = max(4, min(14, Int((6.0 * scale).rounded())))
        let build: () -> CGImage? = {
            guard let off = LyricsVideoRenderCache.makeBitmapContext(width: side, height: side) else { return nil }
            let r = CGFloat(side) * 0.28
            let c = CGFloat(side) * 0.5
            off.setFillColor(LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0.42)))
            off.fillEllipse(in: CGRect(x: c - r, y: c - r, width: r * 2, height: r * 2))
            return off.makeImage()
        }
        if let cache {
            return cache.sprite(forKey: "htile|\(side)", build: build)?.image
        }
        return build()
    }

    // MARK: - 12 Extra Text Fill Modes (Origin = Baseline-Left in Top-Left Flipped Space)

    static func drawStyledGlyphWord(
        text: String,
        font: UIFont,
        tracking: CGFloat,
        fillMode: LyricsVideoTextFillMode,
        width: CGFloat,
        ascent: CGFloat,
        descent: CGFloat,
        fillColor: LyricsVideoRGBA,
        strokeColor: LyricsVideoRGBA,
        strokeWidth: Double,
        accentColor: LyricsVideoRGBA,
        glowColor: LyricsVideoRGBA,
        glowRadius: Double,
        project: LyricsVideoProject,
        scale: CGFloat,
        time: Double,
        cache: LyricsVideoRenderCache?,
        into ctx: CGContext
    ) {
        let s = max(0.25, scale)
        let pad: CGFloat = 8
        let h = max(4, ascent + descent)
        let mw = CGFloat(max(8, Int(ceil(width + pad * 2))))
        let mh = CGFloat(max(8, Int(ceil(h + pad * 2))))
        let targetR = CGRect(x: -pad, y: -ascent - pad, width: mw, height: mh)
        let fKey = "\(font.fontName)|\(Int((font.pointSize * 4).rounded()))|\(Int((tracking * 4).rounded()))|\(text.utf8.count):\(text)"

        let whiteLine: () -> CTLine = {
            if let cache {
                return cache.ctLine(forKey: "wl|\(fKey)") {
                    CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                        .font: font, .foregroundColor: UIColor.white, .kern: tracking
                    ]))
                }.line
            }
            return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: UIColor.white, .kern: tracking
            ]))
        }

        let drawLine: (UIColor, UIColor?, CGFloat, CGPoint) -> Void = { fg, sc, sw, pt in
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: fg, .kern: tracking
            ]
            if let sc, abs(sw) > 0.05 {
                attrs[.strokeColor] = sc
                attrs[.strokeWidth] = sw
            }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
            ctx.saveGState()
            ctx.translateBy(x: pt.x, y: pt.y)
            ctx.scaleBy(x: 1, y: -1)
            ctx.textMatrix = .identity
            ctx.textPosition = .zero
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }

        let drawMaskedGradient: (CGGradient, CGPoint, CGPoint) -> Void = { grad, startPt, endPt in
            guard let mask = glyphMask(for: whiteLine(), width: width, ascent: ascent, descent: descent, cacheKey: fKey, cache: cache) else {
                drawLine(fillColor.uiColor, nil, 0, .zero)
                return
            }
            ctx.saveGState()
            ctx.translateBy(x: 0, y: targetR.minY + targetR.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.clip(to: targetR, mask: mask)
            ctx.drawLinearGradient(grad, start: startPt, end: endPt, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()
        }

        // Optional soft outer shadow behind gradient fills
        if project.baseFont.shadowRadius > 0.5 && (fillMode == .linearGradient || fillMode == .verticalGradient || fillMode == .metallicGold || fillMode == .chromeSilver || fillMode == .rainbowGradient || fillMode == .halftone) {
            let sox = CGFloat(project.shadowOffsetX) * s
            let soy = CGFloat(project.shadowOffsetY) * s
            drawLine(project.shadowColor.withAlpha(0.55).uiColor, nil, 0, CGPoint(x: sox, y: soy))
        }

        switch fillMode {
        case .linearGradient:
            let cols = [
                LyricsVideoRenderCache.cgColor(from: project.gradientTextStart),
                LyricsVideoRenderCache.cgColor(from: project.gradientTextEnd)
            ] as CFArray
            if let g = CGGradient(colorsSpace: LyricsVideoRenderCache.sharedColorSpace, colors: cols, locations: [0, 1]) {
                let rad = CGFloat(project.gradientAngleDeg * .pi / 180.0)
                let dx = cos(rad) * width * 0.5
                let dy = sin(rad) * h * 0.5
                let cx = targetR.midX
                let cy = targetR.midY
                drawMaskedGradient(g, CGPoint(x: cx - dx, y: cy - dy), CGPoint(x: cx + dx, y: cy + dy))
            }
            if strokeWidth > 0.05 {
                drawLine(.clear, strokeColor.uiColor, CGFloat(strokeWidth), .zero)
            }

        case .verticalGradient:
            let cols = [
                LyricsVideoRenderCache.cgColor(from: project.gradientTextStart),
                LyricsVideoRenderCache.cgColor(from: project.gradientTextEnd)
            ] as CFArray
            if let g = CGGradient(colorsSpace: LyricsVideoRenderCache.sharedColorSpace, colors: cols, locations: [0, 1]) {
                // Inside flipped clip, maxY is visually top, minY is visually bottom
                drawMaskedGradient(g, CGPoint(x: targetR.midX, y: targetR.maxY - pad), CGPoint(x: targetR.midX, y: targetR.minY + pad))
            }
            if strokeWidth > 0.05 {
                drawLine(.clear, strokeColor.uiColor, CGFloat(strokeWidth), .zero)
            }

        case .metallicGold:
            if let g = metallicGoldGradient {
                drawMaskedGradient(g, CGPoint(x: targetR.midX, y: targetR.maxY - pad), CGPoint(x: targetR.midX, y: targetR.minY + pad))
            }
            drawLine(.clear, UIColor(red: 0.42, green: 0.24, blue: 0.02, alpha: 0.85), CGFloat(max(1.2, strokeWidth)), .zero)

        case .chromeSilver:
            if let g = chromeSilverGradient {
                drawMaskedGradient(g, CGPoint(x: targetR.midX, y: targetR.maxY - pad), CGPoint(x: targetR.midX, y: targetR.minY + pad))
            }
            drawLine(.clear, UIColor(white: 0.16, alpha: 0.72), CGFloat(max(1.2, strokeWidth)), .zero)

        case .rainbowGradient:
            if let g = rainbowGradient {
                let shift = CGFloat(sin(time * 1.4)) * width * 0.22
                drawMaskedGradient(g, CGPoint(x: targetR.minX + shift, y: targetR.midY), CGPoint(x: targetR.maxX + shift, y: targetR.midY))
            }
            if strokeWidth > 0.05 {
                drawLine(.clear, strokeColor.uiColor, CGFloat(strokeWidth), .zero)
            }

        case .neonTube:
            let tube = (project.glowColor.a > 0.05) ? project.glowColor : accentColor
            let intensity = min(2.0, max(0.3, project.glowIntensity))
            // Layered wide translucent strokes for crisp neon glow (fast, zero Gaussian blur)
            drawLine(.clear, tube.withAlpha(min(0.45, 0.22 * intensity)).uiColor, 14.0, .zero)
            drawLine(.clear, tube.withAlpha(min(0.75, 0.42 * intensity)).uiColor, 8.0, .zero)
            drawLine(.clear, tube.withAlpha(min(0.95, 0.78 * intensity)).uiColor, 3.8, .zero)
            drawLine(.white, .white, -0.6, .zero)

        case .extrude3D:
            let depth = max(2, min(18, Int((project.extrudeDepth * Double(s)).rounded())))
            let extCol = project.extrudeColor.uiColor
            let dirX: CGFloat = project.shadowOffsetX < -0.5 ? -1.0 : 0.75
            let dirY: CGFloat = project.shadowOffsetY < -0.5 ? -1.0 : 0.85
            for step in stride(from: depth, through: 1, by: -1) {
                let f = CGFloat(step)
                drawLine(extCol, nil, 0, CGPoint(x: f * dirX, y: f * dirY))
            }
            drawLine(fillColor.uiColor, strokeWidth > 0.05 ? strokeColor.uiColor : nil, -CGFloat(strokeWidth), .zero)

        case .doubleOutline:
            let innerW = CGFloat(max(2.0, strokeWidth))
            let outerW = innerW + CGFloat(max(3.5, project.outerStrokeWidth * 1.4))
            drawLine(.clear, project.outerStrokeColor.uiColor, outerW, .zero)
            drawLine(.clear, strokeColor.uiColor, innerW * 1.6, .zero)
            drawLine(fillColor.uiColor, nil, 0, .zero)

        case .glitchRGB:
            let jitter = CGFloat(sin(time * 28.0) > 0.65 ? 2.4 : 1.0)
            let dx = 3.2 * s * jitter
            let dy = 1.1 * s * jitter
            drawLine(glitchCyan, nil, 0, CGPoint(x: -dx, y: -dy))
            drawLine(glitchMagenta, nil, 0, CGPoint(x: dx, y: dy))
            drawLine(fillColor.uiColor, nil, 0, .zero)

        case .retroShadow:
            let ox = CGFloat(abs(project.shadowOffsetX) > 0.2 ? project.shadowOffsetX : 5.0) * s
            let oy = CGFloat(abs(project.shadowOffsetY) > 0.2 ? project.shadowOffsetY : 5.0) * s
            drawLine(project.extrudeColor.uiColor, nil, 0, CGPoint(x: ox, y: oy))
            drawLine(accentColor.uiColor, nil, 0, CGPoint(x: ox * 0.48, y: oy * 0.48))
            drawLine(fillColor.uiColor, strokeWidth > 0.05 ? strokeColor.uiColor : nil, -CGFloat(max(1.0, strokeWidth)), .zero)

        case .stickerCutout:
            let cutW = CGFloat(max(7.5, project.outerStrokeWidth > 0.5 ? project.outerStrokeWidth * 2.2 : 9.0))
            let cutCol = (project.outerStrokeColor.a > 0.05 && project.outerStrokeWidth > 0.5)
                ? project.outerStrokeColor
                : LyricsVideoRGBA(r: 1, g: 1, b: 1, a: 1)
            // Soft drop offset for die-cut sticker lift
            drawLine(.clear, UIColor.black.withAlphaComponent(0.38), cutW, CGPoint(x: 0, y: 3.5 * s))
            drawLine(cutCol.uiColor, cutCol.uiColor, -cutW, .zero)
            if strokeWidth > 0.05 {
                drawLine(fillColor.uiColor, strokeColor.uiColor, -CGFloat(strokeWidth), .zero)
            } else {
                drawLine(fillColor.uiColor, nil, 0, .zero)
            }

        case .halftone:
            let cols = [
                LyricsVideoRenderCache.cgColor(from: fillColor),
                LyricsVideoRenderCache.cgColor(from: accentColor)
            ] as CFArray
            if let mask = glyphMask(for: whiteLine(), width: width, ascent: ascent, descent: descent, cacheKey: fKey, cache: cache) {
                ctx.saveGState()
                ctx.translateBy(x: 0, y: targetR.minY + targetR.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.clip(to: targetR, mask: mask)
                if let g = CGGradient(colorsSpace: LyricsVideoRenderCache.sharedColorSpace, colors: cols, locations: [0, 1]) {
                    ctx.drawLinearGradient(g, start: CGPoint(x: targetR.midX, y: targetR.maxY - pad), end: CGPoint(x: targetR.midX, y: targetR.minY + pad), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
                if let tile = halftoneTile(scale: s, cache: cache) {
                    let ts = CGFloat(tile.width)
                    ctx.draw(tile, in: CGRect(x: targetR.minX, y: targetR.minY, width: ts, height: ts), byTiling: true)
                }
                ctx.restoreGState()
            } else {
                drawLine(fillColor.uiColor, nil, 0, .zero)
            }
            if strokeWidth > 0.05 {
                drawLine(.clear, strokeColor.uiColor, CGFloat(strokeWidth), .zero)
            }

        default:
            drawLine(fillColor.uiColor, strokeWidth > 0.05 ? strokeColor.uiColor : nil, -CGFloat(strokeWidth), .zero)
        }
        _ = (glowColor, glowRadius)
    }

    // MARK: - Line Exit Transform (Last 0.35s)

    static func applyExitTransform(
        into ctx: CGContext,
        style: LyricsVideoExitStyle,
        progress: Double,
        size: CGSize,
        scale: CGFloat
    ) -> CGFloat {
        let p = min(1.0, max(0.0, progress))
        guard style != .none, p > 0.001 else { return 1.0 }
        let ease = p * p
        let s = max(0.25, scale)

        switch style {
        case .none:
            return 1.0
        case .fadeOut:
            return CGFloat(1.0 - p)
        case .slideLeft:
            ctx.translateBy(x: -size.width * 0.28 * CGFloat(ease), y: 0)
            return CGFloat(1.0 - p)
        case .slideDown:
            ctx.translateBy(x: 0, y: 64 * s * CGFloat(ease))
            return CGFloat(1.0 - p)
        case .zoomOut:
            let sc = CGFloat(1.0 + 0.36 * ease)
            ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
            ctx.scaleBy(x: sc, y: sc)
            ctx.translateBy(x: -size.width * 0.5, y: -size.height * 0.5)
            return CGFloat(1.0 - p)
        case .blurFade:
            let sx = CGFloat(1.0 + 0.14 * ease)
            ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
            ctx.scaleBy(x: sx, y: 1.0)
            ctx.translateBy(x: -size.width * 0.5, y: -size.height * 0.5)
            return CGFloat(1.0 - ease)
        case .scaleShrink:
            let sc = CGFloat(max(0.2, 1.0 - 0.65 * ease))
            ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
            ctx.scaleBy(x: sc, y: sc)
            ctx.translateBy(x: -size.width * 0.5, y: -size.height * 0.5)
            return CGFloat(1.0 - p)
        }
    }

    // MARK: - 10 Extra Word Motions

    static func applyExtraWordMotion(
        style: LyricsVideoMotionStyle,
        age: Double,
        wordIndex: Int,
        scale: CGFloat
    ) -> (tx: CGFloat, ty: CGFloat, sx: CGFloat, sy: CGFloat, rot: CGFloat, alpha: CGFloat)? {
        let a = max(0.0, age)
        let s = max(0.25, scale)

        switch style {
        case .slideUp:
            let t = min(1.0, a / 0.22)
            let ease = 1.0 - pow(1.0 - t, 3.0)
            return (0, CGFloat(34.0 * (1.0 - ease)) * s, 1, 1, 0, CGFloat(ease))
        case .slideLeft:
            let t = min(1.0, a / 0.22)
            let ease = 1.0 - pow(1.0 - t, 3.0)
            return (CGFloat(42.0 * (1.0 - ease)) * s, 0, 1, 1, 0, CGFloat(ease))
        case .zoomIn:
            let t = min(1.0, a / 0.20)
            let ease = 1.0 - pow(1.0 - t, 3.0)
            let sc = CGFloat(0.45 + 0.55 * ease)
            return (0, 0, sc, sc, 0, CGFloat(ease))
        case .flipX:
            let t = min(1.0, a / 0.24)
            let ease = 1.0 - pow(1.0 - t, 3.0)
            let sy = CGFloat(max(0.06, ease))
            return (0, 0, 1, sy, 0, CGFloat(min(1.0, t * 2.4)))
        case .swingIn:
            let t = min(1.0, a / 0.34)
            let dir: Double = (wordIndex % 2 == 0) ? 1.0 : -1.0
            let damp = exp(-t * 6.5) * cos(t * 14.0)
            let rot = CGFloat(dir * 0.26 * damp)
            return (0, CGFloat(-10.0 * (1.0 - t)) * s, 1, 1, rot, CGFloat(min(1.0, t * 3.0)))
        case .glitchIn:
            if a < 0.16 {
                let phase = sin(a * 140.0 + Double(wordIndex) * 2.1)
                let jx = CGFloat(phase * 10.0 * (1.0 - a / 0.16)) * s
                let jy = CGFloat(cos(a * 110.0) * 3.0 * (1.0 - a / 0.16)) * s
                let sx = CGFloat(1.0 + abs(phase) * 0.18 * (1.0 - a / 0.16))
                return (jx, jy, sx, 1, 0, 0.92)
            }
            return (0, 0, 1, 1, 0, 1)
        case .elasticPop:
            let t = min(1.0, a / 0.32)
            let scVal: Double = t >= 1.0 ? 1.0 : (1.0 + pow(2.0, -8.0 * t) * sin((t - 0.08) * 22.0) * 0.42)
            let sc = CGFloat(max(0.2, scVal))
            return (0, 0, sc, sc, 0, CGFloat(min(1.0, t * 4.0)))
        case .riseFade:
            let t = min(1.0, a / 0.32)
            let ease = 1.0 - pow(1.0 - t, 2.4)
            return (0, CGFloat(22.0 * (1.0 - ease)) * s, CGFloat(0.96 + 0.04 * ease), CGFloat(0.96 + 0.04 * ease), 0, CGFloat(ease))
        case .revealMask:
            let t = min(1.0, a / 0.20)
            let ease = 1.0 - pow(1.0 - t, 3.0)
            return (0, CGFloat(16.0 * (1.0 - ease)) * s, CGFloat(max(0.08, ease)), 1, 0, CGFloat(ease))
        case .karaokePill:
            let t = min(1.0, a / 0.14)
            let sc = CGFloat(0.92 + 0.08 * t)
            return (0, 0, sc, sc, 0, 1)
        default:
            return nil
        }
    }
}
