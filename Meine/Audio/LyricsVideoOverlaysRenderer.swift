import CoreGraphics
import CoreText
import Foundation
import UIKit

// MARK: - Floating Stickers, Symbols & 12 Text Badge Overlays Renderer (v5.62)
// Pure CoreGraphics + CoreText rendering, thread-safe for parallel export.

enum LyricsVideoOverlaysRenderer {

    static func drawOverlays(
        into ctx: CGContext,
        size: CGSize,
        scale: CGFloat,
        overlays: [LyricsVideoOverlayItem],
        time: Double,
        audioEnergy: Double,
        bpm: Double,
        cache: LyricsVideoRenderCache?
    ) {
        guard !overlays.isEmpty, size.width > 0, size.height > 0 else { return }
        let s = max(0.25, scale)
        let sorted = overlays.sorted { $0.zIndex < $1.zIndex }
        let beatDur = 60.0 / max(60.0, min(200.0, bpm))
        let beatPhase = (time / beatDur) - floor(time / beatDur)
        let beatHit = pow(max(0.0, 1.0 - beatPhase * 4.5), 2.0)

        for item in sorted {
            if let st = item.startTime, time < st { continue }
            if let et = item.endTime, time > et { continue }
            let baseOpacity = min(1.0, max(0.0, item.opacity))
            guard baseOpacity > 0.01 else { continue }

            let anim = animationTransform(item.animation, time: time, beatHit: beatHit, energy: audioEnergy, scale: s)
            let cx = (0.5 + CGFloat(item.x)) * size.width + anim.tx
            let cy = (0.5 + CGFloat(item.y)) * size.height + anim.ty
            let itemScale = CGFloat(min(4.0, max(0.2, item.scale))) * anim.scale
            let rotRad = CGFloat(item.rotationDeg * .pi / 180.0) + anim.rot

            ctx.saveGState()
            ctx.setAlpha(CGFloat(baseOpacity))
            ctx.translateBy(x: cx, y: cy)
            if abs(rotRad) > 0.0005 { ctx.rotate(by: rotRad) }
            if abs(itemScale - 1.0) > 0.0005 { ctx.scaleBy(x: itemScale, y: itemScale) }

            switch item.kind {
            case .emoji(let raw):
                drawEmoji(raw, scale: s, item: item, cache: cache, into: ctx)
            case .symbol(let name):
                drawSymbol(name, scale: s, item: item, into: ctx)
            case .textBadge(let text, let subtitle, let preset):
                drawTextBadge(text: text, subtitle: subtitle, preset: preset, scale: s, item: item, time: time, audioEnergy: audioEnergy, cache: cache, into: ctx)
            case .sticker(let art):
                LyricsVideoStickersRenderer.drawSticker(art, scale: s, item: item, time: time, audioEnergy: audioEnergy, cache: cache, into: ctx)
            case .customImage(let path):
                LyricsVideoStickersRenderer.drawCustomImage(path: path, scale: s, item: item, cache: cache, into: ctx)
            }
            ctx.restoreGState()
        }
    }

    private static func animationTransform(
        _ animation: LyricsVideoOverlayAnimation,
        time: Double,
        beatHit: Double,
        energy: Double,
        scale: CGFloat
    ) -> (tx: CGFloat, ty: CGFloat, scale: CGFloat, rot: CGFloat) {
        switch animation {
        case .none:
            return (0, 0, 1, 0)
        case .float:
            return (0, CGFloat(sin(time * 2.4)) * 7.0 * scale, 1, CGFloat(sin(time * 1.4)) * 0.03)
        case .pulse:
            return (0, 0, CGFloat(1.0 + 0.08 * sin(time * 3.8)), 0)
        case .wobble:
            return (0, 0, 1, CGFloat(sin(time * 4.2)) * 0.14)
        case .spin:
            return (0, 0, 1, CGFloat(time * 1.35))
        case .beatPop:
            let boost = max(beatHit, min(1.0, max(0.0, energy)) * 0.45)
            return (0, 0, CGFloat(1.0 + 0.18 * boost), 0)
        }
    }

    // MARK: - Emoji Overlay

    private static func drawEmoji(
        _ raw: String,
        scale: CGFloat,
        item: LyricsVideoOverlayItem,
        cache: LyricsVideoRenderCache?,
        into ctx: CGContext
    ) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let pt = 54.0 * scale
        let key = "ov_em|\(Int((pt * 2).rounded()))|\(clean)"
        let line: CTLine
        if let cache {
            line = cache.ctLine(forKey: key) {
                let font = UIFont.systemFont(ofSize: pt)
                return CTLineCreateWithAttributedString(NSAttributedString(string: clean, attributes: [.font: font]))
            }.line
        } else {
            let font = UIFont.systemFont(ofSize: pt)
            line = CTLineCreateWithAttributedString(NSAttributedString(string: clean, attributes: [.font: font]))
        }
        var asc: CGFloat = 0, desc: CGFloat = 0
        let w = CGFloat(CTLineGetTypographicBounds(line, &asc, &desc, nil))
        ctx.saveGState()
        ctx.translateBy(x: -w * 0.5, y: (asc - desc) * 0.5)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
        _ = item
    }

    // MARK: - SF Symbol Overlay

    private static func drawSymbol(
        _ name: String,
        scale: CGFloat,
        item: LyricsVideoOverlayItem,
        into ctx: CGContext
    ) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let pt = 44.0 * scale
        let cfg = UIImage.SymbolConfiguration(pointSize: pt, weight: .bold)
        guard let img = UIImage(systemName: clean, withConfiguration: cfg),
              let cg = img.cgImage else { return }
        let aspect = CGFloat(max(1, cg.width)) / CGFloat(max(1, cg.height))
        let drawH = pt * 1.15
        let drawW = drawH * aspect
        let r = CGRect(x: -drawW * 0.5, y: -drawH * 0.5, width: drawW, height: drawH)

        ctx.saveGState()
        ctx.translateBy(x: 0, y: r.minY + r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.clip(to: r, mask: cg)
        ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: item.fgColor))
        ctx.fill(r)
        ctx.restoreGState()
    }

    // MARK: - 12 Text Badge Presets

    private struct BadgeMetrics {
        let box: CGRect
        let padX: CGFloat
        let padY: CGFloat
        let leadingExtra: CGFloat
        let trailingExtra: CGFloat
        let titleLine: CTLine
        let titleW: CGFloat
        let titleFont: UIFont
        let subLine: CTLine?
        let subW: CGFloat
        let subFont: UIFont
    }

    private static func measureBadge(
        text: String,
        subtitle: String?,
        preset: LyricsVideoBadgePreset,
        item: LyricsVideoOverlayItem,
        s: CGFloat
    ) -> BadgeMetrics {
        let displayTitle = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "NHÃN" : text
        let titleFontChoice: String = {
            switch preset {
            case .dateStamp, .vietsubStamp: return "JetBrainsMono-Regular"
            default: return item.fontChoice
            }
        }()
        let titleSize: CGFloat = (preset == .dateStamp ? 18 : (preset == .vietsubStamp ? 17 : 19)) * s
        let titleFont = CustomFontManager.resolvedStudioUIFont(choice: titleFontChoice, size: titleSize, weight: 800)
        let titleKern: CGFloat = (preset == .vietsubStamp || preset == .dateStamp) ? 2.0 * s : 0.4 * s
        let titleLine = CTLineCreateWithAttributedString(NSAttributedString(string: displayTitle, attributes: [
            .font: titleFont,
            .foregroundColor: item.fgColor.uiColor,
            .kern: titleKern
        ]))
        let titleW = CGFloat(CTLineGetTypographicBounds(titleLine, nil, nil, nil))

        let subFont = CustomFontManager.resolvedStudioUIFont(choice: titleFontChoice, size: 11.5 * s, weight: 600)
        let cleanSub = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var subLine: CTLine? = nil
        var subW: CGFloat = 0
        if !cleanSub.isEmpty {
            let sl = CTLineCreateWithAttributedString(NSAttributedString(string: cleanSub, attributes: [
                .font: subFont,
                .foregroundColor: item.fgColor.withAlpha(0.76).uiColor
            ]))
            subLine = sl
            subW = CGFloat(CTLineGetTypographicBounds(sl, nil, nil, nil))
        }

        let leadingExtra: CGFloat = {
            switch preset {
            case .liveDot: return 18 * s
            case .nowPlaying: return 24 * s
            case .tagSticker: return 16 * s
            default: return 0
            }
        }()
        let trailingExtra: CGFloat = (preset == .verified) ? 22 * s : 0
        let padX: CGFloat = (preset == .ribbon) ? 28 * s : 18 * s
        let padY: CGFloat = (subLine != nil) ? 10 * s : 9 * s
        let textW = max(titleW, subW)
        let textH = (titleFont.ascender - titleFont.descender) + (subLine != nil ? (subFont.ascender - subFont.descender + 2 * s) : 0)
        let totalW = max(60 * s, padX * 2 + leadingExtra + textW + trailingExtra)
        let totalH = max(32 * s, padY * 2 + textH)
        let box = CGRect(x: -totalW * 0.5, y: -totalH * 0.5, width: totalW, height: totalH)
        return BadgeMetrics(
            box: box, padX: padX, padY: padY,
            leadingExtra: leadingExtra, trailingExtra: trailingExtra,
            titleLine: titleLine, titleW: titleW, titleFont: titleFont,
            subLine: subLine, subW: subW, subFont: subFont
        )
    }

    private static func drawTextBadge(
        text: String,
        subtitle: String?,
        preset: LyricsVideoBadgePreset,
        scale: CGFloat,
        item: LyricsVideoOverlayItem,
        time: Double,
        audioEnergy: Double,
        cache: LyricsVideoRenderCache?,
        into ctx: CGContext
    ) {
        let m = measureBadge(text: text, subtitle: subtitle, preset: preset, item: item, s: scale)
        let rs: CGFloat = CGFloat(max(0.5, min(2.5, (item.scale * 10.0).rounded() / 10.0)))
        let pad: CGFloat = (preset == .vietsubStamp ? 18 : 12) * scale
        let spriteBounds = m.box.insetBy(dx: -pad, dy: -pad)

        if let cache {
            let key = "badge|\(item.id.uuidString)|\(preset.rawValue)|\(Int((scale * 100).rounded()))|\(Int((rs * 100).rounded()))|\(LyricsVideoRenderCache.colorKey(item.bgColor))|\(LyricsVideoRenderCache.colorKey(item.fgColor))|\(LyricsVideoRenderCache.colorKey(item.borderColor))|\(item.fontChoice)|\(text.utf8.count):\(text)|\(subtitle ?? "")"
            let pw = Int(ceil(spriteBounds.width * rs))
            let ph = Int(ceil(spriteBounds.height * rs))
            if pw > 0, ph > 0, pw <= 2048, ph <= 1024 {
                let logicalSize = CGSize(width: CGFloat(pw) / rs, height: CGFloat(ph) / rs)
                if let box = cache.sprite(forKey: key, originOffset: spriteBounds.origin, logicalSize: logicalSize, build: {
                    guard let off = LyricsVideoRenderCache.makeBitmapContext(width: pw, height: ph) else { return nil }
                    off.translateBy(x: 0, y: CGFloat(ph))
                    off.scaleBy(x: rs, y: -rs)
                    off.translateBy(x: -spriteBounds.origin.x, y: -spriteBounds.origin.y)
                    drawBadgeStatic(metrics: m, preset: preset, item: item, s: scale, into: off)
                    return off.makeImage()
                }) {
                    let r = CGRect(origin: box.originOffset, size: box.logicalSize)
                    ctx.saveGState()
                    ctx.translateBy(x: 0, y: r.minY + r.maxY)
                    ctx.scaleBy(x: 1, y: -1)
                    ctx.draw(box.image, in: r)
                    ctx.restoreGState()
                    drawBadgeDynamic(metrics: m, preset: preset, item: item, s: scale, time: time, audioEnergy: audioEnergy, into: ctx)
                    return
                }
            }
        }

        drawBadgeStatic(metrics: m, preset: preset, item: item, s: scale, into: ctx)
        drawBadgeDynamic(metrics: m, preset: preset, item: item, s: scale, time: time, audioEnergy: audioEnergy, into: ctx)
    }

    private static func drawBadgeStatic(
        metrics m: BadgeMetrics,
        preset: LyricsVideoBadgePreset,
        item: LyricsVideoOverlayItem,
        s: CGFloat,
        into ctx: CGContext
    ) {
        let box = m.box
        let bgCG = LyricsVideoRenderCache.cgColor(from: item.bgColor)
        let borderCG = LyricsVideoRenderCache.cgColor(from: item.borderColor)
        let fgCG = LyricsVideoRenderCache.cgColor(from: item.fgColor)

        ctx.saveGState()
        defer { ctx.restoreGState() }

        switch preset {
        case .pill, .liveDot, .nowPlaying, .verified:
            let p = LyricsVideoRenderCache.roundedRectPath(box, radius: box.height * 0.5)
            ctx.addPath(p); ctx.setFillColor(bgCG); ctx.fillPath()
            ctx.addPath(p); ctx.setStrokeColor(borderCG); ctx.setLineWidth(max(1.0, 1.4 * s)); ctx.strokePath()
            if preset == .verified {
                let cr = 7.5 * s
                let cx = box.maxX - m.padX - cr
                let cy = box.midY
                ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0.14, g: 0.62, b: 1.0)))
                ctx.fillEllipse(in: CGRect(x: cx - cr, y: cy - cr, width: cr * 2, height: cr * 2))
                ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1, g: 1, b: 1)))
                ctx.setLineWidth(max(1.2, 1.8 * s))
                ctx.setLineCap(.round); ctx.setLineJoin(.round)
                ctx.move(to: CGPoint(x: cx - 3.2 * s, y: cy + 0.2 * s))
                ctx.addLine(to: CGPoint(x: cx - 0.8 * s, y: cy + 2.8 * s))
                ctx.addLine(to: CGPoint(x: cx + 3.6 * s, y: cy - 2.6 * s))
                ctx.strokePath()
            }

        case .tagSticker:
            let tip = 10 * s
            let p = CGMutablePath()
            p.move(to: CGPoint(x: box.minX + tip, y: box.minY))
            p.addLine(to: CGPoint(x: box.maxX - 4 * s, y: box.minY))
            p.addQuadCurve(to: CGPoint(x: box.maxX, y: box.minY + 4 * s), control: CGPoint(x: box.maxX, y: box.minY))
            p.addLine(to: CGPoint(x: box.maxX, y: box.maxY - 4 * s))
            p.addQuadCurve(to: CGPoint(x: box.maxX - 4 * s, y: box.maxY), control: CGPoint(x: box.maxX, y: box.maxY))
            p.addLine(to: CGPoint(x: box.minX + tip, y: box.maxY))
            p.addLine(to: CGPoint(x: box.minX, y: box.midY))
            p.closeSubpath()
            ctx.addPath(p); ctx.setFillColor(bgCG); ctx.fillPath()
            ctx.addPath(p); ctx.setStrokeColor(borderCG); ctx.setLineWidth(max(1.0, 1.4 * s)); ctx.strokePath()
            let hr = 3.2 * s
            ctx.setFillColor(fgCG)
            ctx.fillEllipse(in: CGRect(x: box.minX + tip + 2 * s, y: box.midY - hr, width: hr * 2, height: hr * 2))

        case .vietsubStamp:
            ctx.rotate(by: -0.06)
            let p = LyricsVideoRenderCache.roundedRectPath(box, radius: 5 * s)
            ctx.addPath(p)
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: item.bgColor.withAlpha(item.bgColor.a * 0.45)))
            ctx.fillPath()
            ctx.addPath(p)
            ctx.setStrokeColor(fgCG)
            ctx.setLineWidth(max(1.8, 2.6 * s))
            ctx.strokePath()
            let inner = box.insetBy(dx: 4 * s, dy: 4 * s)
            ctx.addPath(LyricsVideoRenderCache.roundedRectPath(inner, radius: 2.5 * s))
            ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: item.fgColor.withAlpha(0.72)))
            ctx.setLineWidth(max(0.8, 1.0 * s))
            ctx.strokePath()

        case .dateStamp:
            let p = LyricsVideoRenderCache.roundedRectPath(box, radius: 4 * s)
            ctx.addPath(p)
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 0, g: 0, b: 0, a: 0.42)))
            ctx.fillPath()

        case .ribbon:
            let notch = 10 * s
            let p = CGMutablePath()
            p.move(to: CGPoint(x: box.minX, y: box.minY))
            p.addLine(to: CGPoint(x: box.maxX, y: box.minY))
            p.addLine(to: CGPoint(x: box.maxX - notch, y: box.midY))
            p.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
            p.addLine(to: CGPoint(x: box.minX, y: box.maxY))
            p.addLine(to: CGPoint(x: box.minX + notch, y: box.midY))
            p.closeSubpath()
            ctx.addPath(p); ctx.setFillColor(bgCG); ctx.fillPath()
            ctx.addPath(p); ctx.setStrokeColor(borderCG); ctx.setLineWidth(max(1.0, 1.2 * s)); ctx.strokePath()

        case .neonTag:
            let p = LyricsVideoRenderCache.roundedRectPath(box, radius: 10 * s)
            ctx.addPath(p)
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: item.bgColor.withAlpha(item.bgColor.a * 0.55)))
            ctx.fillPath()
            ctx.addPath(p); ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: item.borderColor.withAlpha(0.28))); ctx.setLineWidth(6.5 * s); ctx.strokePath()
            ctx.addPath(p); ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: item.borderColor.withAlpha(0.75))); ctx.setLineWidth(2.6 * s); ctx.strokePath()
            ctx.addPath(p); ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1, g: 1, b: 1, a: 0.92))); ctx.setLineWidth(1.0 * s); ctx.strokePath()

        case .glassChip:
            let p = LyricsVideoRenderCache.roundedRectPath(box, radius: box.height * 0.5)
            ctx.saveGState()
            ctx.addPath(p)
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1, g: 1, b: 1, a: 0.16)))
            ctx.fillPath()
            ctx.addPath(p); ctx.clip()
            let cols = [
                LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1, g: 1, b: 1, a: 0.30)),
                LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1, g: 1, b: 1, a: 0.02))
            ] as CFArray
            if let g = CGGradient(colorsSpace: LyricsVideoRenderCache.sharedColorSpace, colors: cols, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY), options: [])
            }
            ctx.restoreGState()
            ctx.addPath(p); ctx.setStrokeColor(LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1, g: 1, b: 1, a: 0.38))); ctx.setLineWidth(max(1.0, 1.3 * s)); ctx.strokePath()

        case .outlineBox:
            let p = LyricsVideoRenderCache.roundedRectPath(box, radius: 6 * s)
            ctx.addPath(p); ctx.setStrokeColor(fgCG); ctx.setLineWidth(max(1.6, 2.2 * s)); ctx.strokePath()

        case .tape:
            ctx.rotate(by: -0.03)
            ctx.concatenate(CGAffineTransform(a: 1.0, b: 0, c: -0.14, d: 1.0, tx: 0, ty: 0))
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: item.bgColor.withAlpha(0.84)))
            ctx.fill(box)
        }

        // Draw title (and optional subtitle)
        let textAreaX = box.minX + m.padX + m.leadingExtra
        let textAreaW = box.width - m.padX * 2 - m.leadingExtra - m.trailingExtra
        let titleX = textAreaX + (textAreaW - m.titleW) * 0.5
        let titleH = m.titleFont.ascender - m.titleFont.descender
        let subH = m.subLine != nil ? (m.subFont.ascender - m.subFont.descender + 2 * s) : 0
        let startY = box.midY - (titleH + subH) * 0.5
        drawBaselineLine(m.titleLine, at: CGPoint(x: titleX, y: startY + m.titleFont.ascender), into: ctx)
        if let sl = m.subLine {
            let subX = textAreaX + (textAreaW - m.subW) * 0.5
            drawBaselineLine(sl, at: CGPoint(x: subX, y: startY + titleH + 2 * s + m.subFont.ascender), into: ctx)
        }
    }

    private static func drawBadgeDynamic(
        metrics m: BadgeMetrics,
        preset: LyricsVideoBadgePreset,
        item: LyricsVideoOverlayItem,
        s: CGFloat,
        time: Double,
        audioEnergy: Double,
        into ctx: CGContext
    ) {
        let box = m.box
        switch preset {
        case .liveDot:
            let pulse = 0.55 + 0.45 * sin(time * 6.0)
            let cx = box.minX + m.padX + 5 * s
            let cy = box.midY
            let r = 4.6 * s
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1.0, g: 0.22, b: 0.26, a: 0.35 * pulse)))
            ctx.fillEllipse(in: CGRect(x: cx - r * 1.7, y: cy - r * 1.7, width: r * 3.4, height: r * 3.4))
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: LyricsVideoRGBA(r: 1.0, g: 0.20, b: 0.24, a: 0.7 + 0.3 * pulse)))
            ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))

        case .nowPlaying:
            let baseX = box.minX + m.padX + 2 * s
            let e = max(0.35, min(1.0, audioEnergy))
            ctx.setFillColor(LyricsVideoRenderCache.cgColor(from: item.fgColor))
            for i in 0..<3 {
                let wave = 0.35 + 0.65 * abs(sin(time * 5.8 + Double(i) * 1.3))
                let bh = max(4 * s, 14 * s * CGFloat(wave * e))
                let br = CGRect(x: baseX + CGFloat(i) * 5.0 * s, y: box.midY - bh * 0.5, width: 2.8 * s, height: bh)
                ctx.addPath(LyricsVideoRenderCache.roundedRectPath(br, radius: 1.4 * s))
                ctx.fillPath()
            }

        default:
            break
        }
    }

    private static func drawBaselineLine(_ line: CTLine, at pt: CGPoint, into ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: pt.x, y: pt.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
