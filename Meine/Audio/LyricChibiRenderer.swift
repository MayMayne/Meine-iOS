import SwiftUI

// MARK: - Word-Level Flow Layout + Coordinate Tracking (Zero 60fps State Feedback Loops)

private struct LyricWordFrameKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct LyricWordFlowLayout: Layout {
    var alignment: HorizontalAlignment = .center
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = max(proposal.width ?? 300, 80)
        let rows = computeRows(maxWidth: maxW, subviews: subviews)
        var totalH: CGFloat = 0
        var maxRowW: CGFloat = 0
        for (idx, row) in rows.enumerated() {
            totalH += row.height
            if idx + 1 < rows.count {
                totalH += lineSpacing
            }
            maxRowW = max(maxRowW, row.width)
        }
        return CGSize(width: proposal.width ?? maxRowW, height: totalH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxW = max(bounds.width, 80)
        let rows = computeRows(maxWidth: maxW, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            let startX: CGFloat
            switch alignment {
            case .leading:
                startX = bounds.minX
            case .trailing:
                startX = bounds.maxX - row.width
            default:
                startX = bounds.minX + (bounds.width - row.width) * 0.5
            }
            var x = startX
            for item in row.items {
                let sz = item.size
                let dy = (row.height - sz.height) * 0.5
                subviews[item.index].place(
                    at: CGPoint(x: x, y: y + dy),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(sz)
                )
                x += sz.width
            }
            y += row.height + lineSpacing
        }
    }

    private struct RowItem {
        let index: Int
        let size: CGSize
    }

    private struct Row {
        var items: [RowItem] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for idx in subviews.indices {
            let sz = subviews[idx].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if !current.items.isEmpty && current.width + sz.width > maxWidth + 0.5 {
                rows.append(current)
                current = Row()
            }
            current.items.append(RowItem(index: idx, size: sz))
            current.width += sz.width
            current.height = max(current.height, sz.height)
        }
        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

// MARK: - 5 Procedural Vector Canvas Chibi Mascots (Gwen, Shin, Doraemon, Mochi, Usagi)

struct LyricChibiSpriteView: View {
    var mascot: LyricChibiMascot
    var phase: Double
    var hopHeight: Double
    var reduceMotion: Bool

    var body: some View {
        let verticalOffset: CGFloat = reduceMotion ? 0 : CGFloat(-max(0, hopHeight) * 9.5)
        let tiltDeg: Double = reduceMotion ? 0 : sin(phase * .pi * 2.0) * 6.5

        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let cx = w * 0.5
            let cy = h * 0.54
            let r = min(w, h) * 0.36

            // Soft ground contact shadow
            let shadowScale = CGFloat(reduceMotion ? 1.0 : max(0.55, 1.0 - hopHeight * 0.45))
            let shadowRect = Path(ellipseIn: CGRect(
                x: cx - r * 0.65 * shadowScale,
                y: h - 4.5,
                width: r * 1.3 * shadowScale,
                height: 4.0
            ))
            ctx.fill(shadowRect, with: .color(.black.opacity(0.28 * Double(shadowScale))))

            switch mascot {
            case .none:
                break

            case .gwen:
                // Pastel pink/white hood + cyan web-lens eyes
                let hoodRect = CGRect(x: cx - r, y: cy - r * 0.92, width: r * 2, height: r * 1.85)
                ctx.fill(Path(ellipseIn: hoodRect), with: .color(Color(hex: "#F8FAFC")))
                ctx.stroke(Path(ellipseIn: hoodRect), with: .color(Color(hex: "#F472B6")), lineWidth: 2.2)

                let maskRect = CGRect(x: cx - r * 0.68, y: cy - r * 0.55, width: r * 1.36, height: r * 1.1)
                ctx.fill(Path(ellipseIn: maskRect), with: .color(.white))

                let leftEye = Path(ellipseIn: CGRect(x: cx - r * 0.50, y: cy - r * 0.22, width: r * 0.36, height: r * 0.28))
                let rightEye = Path(ellipseIn: CGRect(x: cx + r * 0.14, y: cy - r * 0.22, width: r * 0.36, height: r * 0.28))
                ctx.fill(leftEye, with: .color(Color(hex: "#0F172A")))
                ctx.fill(rightEye, with: .color(Color(hex: "#0F172A")))
                ctx.stroke(leftEye, with: .color(Color(hex: "#38BDF8")), lineWidth: 1.1)
                ctx.stroke(rightEye, with: .color(Color(hex: "#38BDF8")), lineWidth: 1.1)

                // Pink collar accent
                let collar = Path(roundedRect: CGRect(x: cx - r * 0.55, y: cy + r * 0.72, width: r * 1.1, height: r * 0.34), cornerRadius: 3)
                ctx.fill(collar, with: .color(Color(hex: "#EC4899")))

            case .shin:
                // Round cheek face + dark cap hair + signature thick brows + red shirt
                let hairRect = CGRect(x: cx - r * 0.96, y: cy - r * 0.98, width: r * 1.92, height: r * 0.92)
                ctx.fill(Path(roundedRect: hairRect, cornerRadius: r * 0.45), with: .color(Color(hex: "#111827")))

                let faceRect = CGRect(x: cx - r * 0.90, y: cy - r * 0.70, width: r * 1.88, height: r * 1.44)
                ctx.fill(Path(roundedRect: faceRect, cornerRadius: r * 0.62), with: .color(Color(hex: "#FDE2C8")))

                // Thick caterpillar eyebrows
                let lBrow = Path(roundedRect: CGRect(x: cx - r * 0.56, y: cy - r * 0.46, width: r * 0.44, height: r * 0.17), cornerRadius: 2)
                let rBrow = Path(roundedRect: CGRect(x: cx + r * 0.12, y: cy - r * 0.46, width: r * 0.44, height: r * 0.17), cornerRadius: 2)
                ctx.fill(lBrow, with: .color(Color(hex: "#111827")))
                ctx.fill(rBrow, with: .color(Color(hex: "#111827")))

                ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.44, y: cy - r * 0.22, width: r * 0.24, height: r * 0.22)), with: .color(.black))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.20, y: cy - r * 0.22, width: r * 0.24, height: r * 0.22)), with: .color(.black))

                // Blush + red tee
                ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.72, y: cy + r * 0.08, width: r * 0.30, height: r * 0.22)), with: .color(Color(hex: "#FB7185").opacity(0.6)))
                ctx.fill(Path(roundedRect: CGRect(x: cx - r * 0.55, y: cy + r * 0.66, width: r * 1.1, height: r * 0.40), cornerRadius: 3), with: .color(Color(hex: "#EF4444")))

            case .doraemon:
                // Sky-blue round head, white muzzle/face, red nose, gold bell & spinning bamboo-copter
                let rotorAngle = reduceMotion ? 0 : (phase * 1440.0).truncatingRemainder(dividingBy: 360)
                let bladeSpan = max(CGFloat(3.5), CGFloat(abs(cos(rotorAngle * .pi / 180.0))) * r * 1.25)
                ctx.fill(Path(roundedRect: CGRect(x: cx - 1, y: cy - r * 1.28, width: 2, height: r * 0.38), cornerRadius: 1), with: .color(Color(hex: "#FBBF24")))
                ctx.fill(Path(roundedRect: CGRect(x: cx - bladeSpan, y: cy - r * 1.32, width: bladeSpan * 2, height: 2.4), cornerRadius: 1.2), with: .color(Color(hex: "#FDE047")))

                let headRect = CGRect(x: cx - r, y: cy - r * 0.90, width: r * 2, height: r * 1.82)
                ctx.fill(Path(ellipseIn: headRect), with: .color(Color(hex: "#0EA5E9")))

                let innerFace = CGRect(x: cx - r * 0.80, y: cy - r * 0.46, width: r * 1.60, height: r * 1.30)
                ctx.fill(Path(ellipseIn: innerFace), with: .color(.white))

                // Eyes
                ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.42, y: cy - r * 0.68, width: r * 0.38, height: r * 0.46)), with: .color(.white))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.04, y: cy - r * 0.68, width: r * 0.38, height: r * 0.46)), with: .color(.white))
                ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.25, y: cy - r * 0.50, width: r * 0.14, height: r * 0.16)), with: .color(.black))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.11, y: cy - r * 0.50, width: r * 0.14, height: r * 0.16)), with: .color(.black))

                // Red nose + red collar + gold bell
                ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.16, y: cy - r * 0.26, width: r * 0.32, height: r * 0.28)), with: .color(Color(hex: "#EF4444")))
                ctx.fill(Path(roundedRect: CGRect(x: cx - r * 0.68, y: cy + r * 0.72, width: r * 1.36, height: r * 0.22), cornerRadius: 3), with: .color(Color(hex: "#EF4444")))
                ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.18, y: cy + r * 0.74, width: r * 0.36, height: r * 0.36)), with: .color(Color(hex: "#FBBF24")))

            case .mochi:
                // Squishy sakura-white mochi cat
                let squash: CGFloat = reduceMotion ? 1.0 : (1.0 + CGFloat(sin(phase * .pi * 2.0)) * 0.08)
                let bodyW = r * 1.95 * squash
                let bodyH = r * 1.65 / squash

                // Cat ears
                var lEar = Path()
                lEar.move(to: CGPoint(x: cx - bodyW * 0.36, y: cy - bodyH * 0.30))
                lEar.addLine(to: CGPoint(x: cx - bodyW * 0.44, y: cy - bodyH * 0.74))
                lEar.addLine(to: CGPoint(x: cx - bodyW * 0.12, y: cy - bodyH * 0.44))
                lEar.closeSubpath()
                ctx.fill(lEar, with: .color(.white))

                var rEar = Path()
                rEar.move(to: CGPoint(x: cx + bodyW * 0.36, y: cy - bodyH * 0.30))
                rEar.addLine(to: CGPoint(x: cx + bodyW * 0.44, y: cy - bodyH * 0.74))
                rEar.addLine(to: CGPoint(x: cx + bodyW * 0.12, y: cy - bodyH * 0.44))
                rEar.closeSubpath()
                ctx.fill(rEar, with: .color(.white))

                let blob = Path(roundedRect: CGRect(x: cx - bodyW * 0.5, y: cy - bodyH * 0.46, width: bodyW, height: bodyH), cornerRadius: bodyH * 0.48)
                ctx.fill(blob, with: .color(Color(hex: "#FFF7FA")))
                ctx.stroke(blob, with: .color(Color(hex: "#FDA4AF")), lineWidth: 1.4)

                ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.44, y: cy - r * 0.10, width: r * 0.18, height: r * 0.18)), with: .color(Color(hex: "#1E293B")))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.26, y: cy - r * 0.10, width: r * 0.18, height: r * 0.18)), with: .color(Color(hex: "#1E293B")))
                ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.68, y: cy + r * 0.06, width: r * 0.28, height: r * 0.18)), with: .color(Color(hex: "#FB7185").opacity(0.62)))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.40, y: cy + r * 0.06, width: r * 0.28, height: r * 0.18)), with: .color(Color(hex: "#FB7185").opacity(0.62)))

            case .usagi:
                // Cream energetic bunny with bouncy ears
                let earFlop: CGFloat = reduceMotion ? 0 : CGFloat(sin(phase * .pi * 3.0) * 3.0)
                let lEar = Path(roundedRect: CGRect(x: cx - r * 0.52, y: cy - r * 1.45 + earFlop, width: r * 0.36, height: r * 0.85), cornerRadius: r * 0.18)
                let rEar = Path(roundedRect: CGRect(x: cx + r * 0.16, y: cy - r * 1.45 - earFlop, width: r * 0.36, height: r * 0.85), cornerRadius: r * 0.18)
                ctx.fill(lEar, with: .color(Color(hex: "#FEF3C7")))
                ctx.fill(rEar, with: .color(Color(hex: "#FEF3C7")))
                ctx.stroke(lEar, with: .color(Color(hex: "#F59E0B")), lineWidth: 1.0)
                ctx.stroke(rEar, with: .color(Color(hex: "#F59E0B")), lineWidth: 1.0)

                let head = Path(ellipseIn: CGRect(x: cx - r * 0.88, y: cy - r * 0.68, width: r * 1.76, height: r * 1.48))
                ctx.fill(head, with: .color(Color(hex: "#FFFBEB")))
                ctx.stroke(head, with: .color(Color(hex: "#FBBF24")), lineWidth: 1.3)

                ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.42, y: cy - r * 0.12, width: r * 0.18, height: r * 0.20)), with: .color(Color(hex: "#1E293B")))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.24, y: cy - r * 0.12, width: r * 0.18, height: r * 0.20)), with: .color(Color(hex: "#1E293B")))
                ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.64, y: cy + r * 0.10, width: r * 0.26, height: r * 0.16)), with: .color(Color(hex: "#FCA5A5").opacity(0.75)))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.38, y: cy + r * 0.10, width: r * 0.26, height: r * 0.16)), with: .color(Color(hex: "#FCA5A5").opacity(0.75)))
            }
        }
        .frame(width: 28, height: 28)
        .offset(y: verticalOffset)
        .rotationEffect(.degrees(tiltDeg))
        .allowsHitTesting(false)
    }
}

// MARK: - Isolated 60Hz Kinetic Active-Row Renderer (Dead-Reckoned Playback Sync + Format-Matched Effects)

struct ActiveKineticLyricRowView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var line: LyricLine
    var nextLineTime: Double?
    var translation: String?
    var displayStyle: LyricDisplayStyle
    var syncMode: LyricSyncMode
    var chibi: LyricChibiMascot
    var isPlaying: Bool
    var accent: Color
    var stageInk: Color
    var secondaryInk: Color
    var fontName: String
    var fontSize: Double
    var centered: Bool
    var isSecondaryDuetAgent: Bool
    var liveTimeProvider: @MainActor (Date) -> Double

    @State private var wordFrames: [Int: CGRect] = [:]
    @State private var flowWidth: CGFloat = 240
    @State private var didAppearFlip: Bool = false

    private var flowHorizontalAlignment: HorizontalAlignment {
        if isSecondaryDuetAgent { return .trailing }
        return centered ? .center : .leading
    }

    private var textAlignment: TextAlignment {
        if isSecondaryDuetAgent { return .trailing }
        return centered ? .center : .leading
    }

    var body: some View {
        let fallbackDesign: Font.Design = (displayStyle == .editorialWave)
            ? .serif
            : (displayStyle == .typewriterGlow ? .monospaced : .default)
        let primaryFont = CustomFontManager.resolvedFont(
            choice: fontName,
            size: fontSize,
            fallbackDesign: fallbackDesign
        )
        let activeTick = isPlaying && !reduceMotion && scenePhase == .active
        let endBoundary = max(line.time + 0.45, line.endTime ?? nextLineTime ?? (line.time + 3.5))

        return TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !activeTick)) { ctx in
            let now = liveTimeProvider(ctx.date)
            let lineDur = max(0.35, endBoundary - line.time)
            let lineProgress = min(max((now - line.time) / lineDur, 0), 1)
            let headShift = (chibi != .none) ? CGFloat(28) : 0

            VStack(alignment: flowHorizontalAlignment, spacing: 7) {
                if displayStyle == .editorialWave {
                    Text(TimeCodes.format(line.time))
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(accent)
                        .tracking(1.1)
                }

                primaryLineBody(
                    now: now,
                    lineProgress: lineProgress,
                    font: primaryFont
                )
                .padding(.top, headShift)
                .overlay(alignment: .topLeading) {
                    if chibi != .none {
                        chibiOverlay(now: now, lineProgress: lineProgress)
                    }
                }
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { flowWidth = geo.size.width }
                            .onChange(of: geo.size.width) { _, w in flowWidth = w }
                    }
                )

                // TTML Nested Background Vocals (`ttm:role="x-bg"`)
                if !line.backgroundLines.isEmpty {
                    ForEach(line.backgroundLines) { bg in
                        backgroundVocalView(bg: bg, now: now, baseFontSize: max(12, fontSize * 0.76))
                    }
                }

                // Bilingual Original + Translated Subline
                if let translation, !translation.isEmpty {
                    if displayStyle == .bilingualFocus {
                        Rectangle()
                            .fill(stageInk.opacity(0.18))
                            .frame(height: 0.7)
                    }
                    Text(translation)
                        .font(
                            CustomFontManager.resolvedFont(
                                choice: fontName,
                                size: max(12, fontSize * (displayStyle == .bilingualFocus ? 0.72 : 0.66)),
                                fallbackDesign: fallbackDesign == .serif ? .serif : .default
                            )
                            .weight(displayStyle == .bilingualFocus ? .semibold : .medium)
                        )
                        .italic(displayStyle == .editorialWave)
                        .foregroundStyle(
                            (displayStyle == .karaokeSweep || displayStyle == .waveRipple || displayStyle == .typewriterGlow || displayStyle == .cometSweep || displayStyle == .bilingualFocus)
                                ? accent.opacity(0.94)
                                : stageInk.opacity(0.86)
                        )
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(textAlignment)
            .frame(maxWidth: .infinity, alignment: frameAlignment)
            .rotation3DEffect(
                .degrees(displayStyle == .kineticFlip && !reduceMotion && !didAppearFlip ? 14 : 0),
                axis: (1, 0, 0),
                perspective: 0.65
            )
            .onAppear {
                if displayStyle == .kineticFlip {
                    didAppearFlip = false
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.36, dampingFraction: 0.76)) {
                        didAppearFlip = true
                    }
                }
            }
            .onChange(of: line.id) { _, _ in
                wordFrames = [:]
                if displayStyle == .kineticFlip {
                    didAppearFlip = false
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.36, dampingFraction: 0.76)) {
                        didAppearFlip = true
                    }
                }
            }
        }
    }

    private var frameAlignment: Alignment {
        if isSecondaryDuetAgent { return .trailing }
        return centered ? .center : .leading
    }

    @ViewBuilder
    private func chibiOverlay(now: Double, lineProgress: Double) -> some View {
        let activePosition = resolveChibiTarget(now: now, lineProgress: lineProgress)
        LyricChibiSpriteView(
            mascot: chibi,
            phase: lineProgress * 3.0,
            hopHeight: activePosition.hop,
            reduceMotion: reduceMotion
        )
        .position(x: activePosition.x, y: max(14, activePosition.y))
        .animation(reduceMotion ? .linear(duration: 0.12) : .interpolatingSpring(stiffness: 210, damping: 20), value: activePosition.wordIndex)
    }

    private func resolveChibiTarget(now: Double, lineProgress: Double) -> (x: CGFloat, y: CGFloat, hop: Double, wordIndex: Int) {
        if syncMode == .wordSynced && !line.words.isEmpty && !wordFrames.isEmpty {
            var activeIdx = 0
            for (idx, w) in line.words.enumerated() {
                let end = max(w.time + 0.08, w.endTime ?? (w.time + 0.35))
                if now >= w.time && now <= end {
                    let frac = min(max((now - w.time) / (end - w.time), 0), 1)
                    if let frame = wordFrames[idx] {
                        let cx = frame.minX + frame.width * (0.2 + 0.6 * frac)
                        let hop = sin(frac * .pi)
                        // Position inside reserved 28pt headroom above top of word's row
                        return (min(max(16, cx), max(16, flowWidth - 16)), max(14, frame.minY + 14), hop, idx)
                    }
                }
                if now >= w.time {
                    activeIdx = idx
                }
            }
            if let fallbackFrame = wordFrames[activeIdx] {
                return (min(max(16, fallbackFrame.midX), max(16, flowWidth - 16)), max(14, fallbackFrame.minY + 14), 0.15, activeIdx)
            }
        }
        // Line-synced track: glide gently along the 28pt headroom rail
        let usable = max(40, flowWidth - 32)
        let x: CGFloat
        switch flowHorizontalAlignment {
        case .trailing:
            x = max(16, flowWidth - 16 - usable * (1.0 - CGFloat(lineProgress)))
        default:
            x = 16 + usable * CGFloat(lineProgress)
        }
        let bounce = abs(sin(lineProgress * .pi * 4.0))
        return (x, 14, bounce, Int((lineProgress * 6.0).rounded(.down)))
    }

    @ViewBuilder
    private func primaryLineBody(now: Double, lineProgress: Double, font: Font) -> some View {
        let hasWords = (syncMode == .wordSynced && !line.words.isEmpty)
        switch displayStyle {
        case .karaokeSweep:
            karaokeSweepBody(hasWords: hasWords, now: now, lineProgress: lineProgress, font: font)
        case .waveRipple:
            waveRippleBody(hasWords: hasWords, now: now, lineProgress: lineProgress, font: font)
        case .typewriterGlow:
            typewriterGlowBody(lineProgress: lineProgress, font: font)
        case .cometSweep:
            cometSweepBody(hasWords: hasWords, now: now, lineProgress: lineProgress, font: font)
        case .liquidPulse:
            liquidPulseBody(hasWords: hasWords, now: now, lineProgress: lineProgress, font: font)
        case .kineticFlip:
            kineticFlipBody(hasWords: hasWords, now: now, font: font)
        case .standard, .fullScreenFlow, .centerSpotlight, .editorialWave, .bilingualFocus:
            defaultLineBody(hasWords: hasWords, now: now, font: font)
        }
    }

    @ViewBuilder
    private func karaokeSweepBody(hasWords: Bool, now: Double, lineProgress: Double, font: Font) -> some View {
        VStack(alignment: flowHorizontalAlignment, spacing: 8) {
            if hasWords {
                wordFlowView(now: now, font: font, waveBounce: false, cometGlow: false)
            } else {
                sweepMaskLineText(text: line.text, font: font, progress: lineProgress)
            }
            GeometryReader { pGeo in
                let barW = max(CGFloat(6), pGeo.size.width * CGFloat(lineProgress))
                ZStack(alignment: .leading) {
                    Capsule().fill(stageInk.opacity(0.16))
                    Capsule()
                        .fill(LinearGradient(colors: [accent.opacity(0.65), accent], startPoint: .leading, endPoint: .trailing))
                        .frame(width: barW)
                }
            }
            .frame(maxWidth: 168, minHeight: 3, maxHeight: 3)
        }
    }

    @ViewBuilder
    private func waveRippleBody(hasWords: Bool, now: Double, lineProgress: Double, font: Font) -> some View {
        if hasWords {
            wordFlowView(now: now, font: font, waveBounce: true, cometGlow: false)
        } else {
            let scale: CGFloat = reduceMotion ? 1.0 : CGFloat(1.0 + 0.015 * sin(lineProgress * .pi * 2.0))
            Text(line.text)
                .font(font.weight(.bold))
                .foregroundStyle(stageInk)
                .scaleEffect(scale)
                .shadow(color: accent.opacity(0.32 * lineProgress), radius: 8, y: 0)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func typewriterGlowBody(lineProgress: Double, font: Font) -> some View {
        let count = line.text.count
        let litChars = min(count, max(1, Int(Double(count) * (0.12 + 0.88 * lineProgress))))
        let prefixStr = String(line.text.prefix(litChars))
        let restStr = String(line.text.dropFirst(litChars))
        let litText = Text(prefixStr).foregroundColor(stageInk)
        let dimText = Text(restStr).foregroundColor(stageInk.opacity(0.24))
        let combined: Text = litText + dimText
        let caretAlpha: Double = 0.5 + 0.5 * sin(lineProgress * .pi * 10.0)
        HStack(spacing: 0) {
            combined
                .font(font.weight(.bold))
            if lineProgress < 0.98 && !reduceMotion {
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(accent)
                    .frame(width: 2.5, height: CGFloat(fontSize) * 1.05)
                    .opacity(caretAlpha)
                    .padding(.leading, 2)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func cometSweepBody(hasWords: Bool, now: Double, lineProgress: Double, font: Font) -> some View {
        VStack(alignment: flowHorizontalAlignment, spacing: 8) {
            if hasWords {
                wordFlowView(now: now, font: font, waveBounce: false, cometGlow: true)
            } else {
                sweepMaskLineText(text: line.text, font: font, progress: lineProgress)
            }
            GeometryReader { cGeo in
                let span = cGeo.size.width
                let headX = max(CGFloat(8), span * CGFloat(lineProgress))
                ZStack(alignment: .leading) {
                    Capsule().fill(stageInk.opacity(0.14)).frame(height: 2.5)
                    Capsule()
                        .fill(LinearGradient(colors: [.clear, accent.opacity(0.75), .white], startPoint: .leading, endPoint: .trailing))
                        .frame(width: headX, height: 2.5)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 6, height: 6)
                        .shadow(color: accent, radius: 5)
                        .offset(x: max(CGFloat(0), headX - 3))
                }
            }
            .frame(maxWidth: 190, minHeight: 6, maxHeight: 6)
        }
    }

    @ViewBuilder
    private func liquidPulseBody(hasWords: Bool, now: Double, lineProgress: Double, font: Font) -> some View {
        let beatGlow: Double = reduceMotion ? 0.28 : (0.18 + 0.22 * abs(sin(lineProgress * .pi * 4.0)))
        VStack(spacing: 7) {
            if hasWords {
                wordFlowView(now: now, font: font, waveBounce: false, cometGlow: false)
            } else {
                Text(line.text)
                    .font(font.weight(.bold))
                    .foregroundStyle(stageInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 3.5) {
                ForEach(0..<10, id: \.self) { idx in
                    let wave: Double = abs(sin((lineProgress * .pi * 5.0) + Double(idx) * 0.65))
                    let barH: CGFloat = reduceMotion ? 6 : CGFloat(4.0 + wave * 9.0)
                    Capsule()
                        .fill(accent.opacity(0.85))
                        .frame(width: 3, height: barH)
                }
            }
            .frame(height: 14)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(accent.opacity(beatGlow * 0.42))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(accent.opacity(beatGlow), lineWidth: 1.0)
                )
        )
    }

    @ViewBuilder
    private func kineticFlipBody(hasWords: Bool, now: Double, font: Font) -> some View {
        Group {
            if hasWords {
                wordFlowView(now: now, font: font, waveBounce: false, cometGlow: false)
            } else {
                Text(line.text)
                    .font(font.weight(.bold))
                    .foregroundStyle(stageInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(stageInk.opacity(0.09))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(accent.opacity(0.34), lineWidth: 0.9)
                )
        )
    }

    @ViewBuilder
    private func defaultLineBody(hasWords: Bool, now: Double, font: Font) -> some View {
        if hasWords {
            wordFlowView(now: now, font: font, waveBounce: false, cometGlow: false)
        } else {
            Text(line.text)
                .font(font.weight(.bold))
                .foregroundStyle(stageInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func wordFlowView(now: Double, font: Font, waveBounce: Bool, cometGlow: Bool) -> some View {
        LyricWordFlowLayout(alignment: flowHorizontalAlignment, lineSpacing: 4) {
            ForEach(Array(line.words.enumerated()), id: \.offset) { idx, word in
                let end = max(word.time + 0.06, word.endTime ?? (word.time + 0.30))
                let progress = min(max((now - word.time) / (end - word.time), 0), 1)
                let isLit = progress > 0.02
                let isCurrentlySung = progress > 0.02 && progress < 0.95
                let spacer = (idx + 1 < line.words.count && word.trailingSpace) ? " " : ""
                let lift: CGFloat = (waveBounce && !reduceMotion && isCurrentlySung)
                    ? CGFloat(-sin(progress * .pi) * 4.5)
                    : 0

                Text(word.text + spacer)
                    .font(font.weight(isLit ? .bold : .medium))
                    .foregroundStyle(
                        isCurrentlySung
                            ? accent
                            : stageInk.opacity(progress >= 0.95 ? 1.0 : 0.38)
                    )
                    .shadow(color: (cometGlow && isCurrentlySung) ? accent.opacity(0.7) : .clear, radius: 6, y: 0)
                    .offset(y: lift)
                    .background(
                        GeometryReader { wg in
                            Color.clear.preference(
                                key: LyricWordFrameKey.self,
                                value: [idx: wg.frame(in: .named("activeLyricFlow"))]
                            )
                        }
                    )
            }
        }
        .coordinateSpace(name: "activeLyricFlow")
        .onPreferenceChange(LyricWordFrameKey.self) { frames in
            if frames != wordFrames {
                wordFrames = frames
            }
        }
    }

    private func sweepMaskLineText(text: String, font: Font, progress: Double) -> some View {
        let clamped = CGFloat(min(max(progress, 0.02), 1.0))
        return Text(text)
            .font(font.weight(.bold))
            .foregroundStyle(stageInk.opacity(0.36))
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Text(text)
                        .font(font.weight(.bold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [stageInk, accent.opacity(0.95)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: geo.size.width, alignment: .leading)
                        .mask(
                            Rectangle()
                                .frame(width: geo.size.width * clamped)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        )
                }
            }
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func backgroundVocalView(bg: LyricLine, now: Double, baseFontSize: Double) -> some View {
        let bgEnd = max(bg.time + 0.3, bg.endTime ?? (bg.time + 2.5))
        let bgActive = (now >= bg.time && now <= bgEnd)
        let bgFont = CustomFontManager.resolvedFont(
            choice: fontName,
            size: baseFontSize,
            fallbackDesign: .default
        ).italic()
        Text("(\(bg.text))")
            .font(bgFont.weight(bgActive ? .semibold : .regular))
            .foregroundStyle(bgActive ? accent.opacity(0.88) : secondaryInk.opacity(0.65))
            .fixedSize(horizontal: false, vertical: true)
    }
}
