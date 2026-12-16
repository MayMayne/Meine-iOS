import SwiftUI

// MARK: - Word-Level Flow Layout + Coordinate Tracking (Zero 60fps State Feedback Loops)

private struct LyricWordFrameKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct LyricWordJoinsNextKey: LayoutValueKey {
    static let defaultValue: Bool = false
}

private struct LyricWordSpaceAfterKey: LayoutValueKey {
    static let defaultValue: CGFloat = 0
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
            for (itemIdx, item) in row.items.enumerated() {
                let sz = item.size
                let dy = (row.height - sz.height) * 0.5
                subviews[item.index].place(
                    at: CGPoint(x: x, y: y + dy),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(sz)
                )
                x += sz.width
                if itemIdx + 1 < row.items.count {
                    x += item.spaceAfter
                }
            }
            y += row.height + lineSpacing
        }
    }

    private struct RowItem {
        let index: Int
        let size: CGSize
        let spaceAfter: CGFloat
    }

    private struct Row {
        var items: [RowItem] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        // Group consecutive syllables with `LyricWordJoinsNextKey == true` into atomic clusters
        // so TTML `part="true"`, KRC, and QRC multi-syllable words never split mid-word across lines!
        var clusters: [[RowItem]] = []
        var currentCluster: [RowItem] = []
        for idx in subviews.indices {
            let sz = subviews[idx].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            let sp = max(0, subviews[idx][LyricWordSpaceAfterKey.self])
            currentCluster.append(RowItem(index: idx, size: sz, spaceAfter: sp))
            if !subviews[idx][LyricWordJoinsNextKey.self] {
                clusters.append(currentCluster)
                currentCluster = []
            }
        }
        if !currentCluster.isEmpty {
            clusters.append(currentCluster)
        }

        var rows: [Row] = []
        var current = Row()
        for cluster in clusters {
            let clusterW = cluster.enumerated().reduce(CGFloat(0)) { acc, pair in
                acc + pair.element.size.width + (pair.offset + 1 < cluster.count ? pair.element.spaceAfter : 0)
            }
            let leadingGap = current.items.last?.spaceAfter ?? 0
            if !current.items.isEmpty && current.width + leadingGap + clusterW > maxWidth + 0.5 {
                rows.append(current)
                current = Row()
            }
            for item in cluster {
                let itemGap = current.items.last?.spaceAfter ?? 0
                if !current.items.isEmpty && current.width + itemGap + item.size.width > maxWidth + 0.5 && clusterW > maxWidth {
                    rows.append(current)
                    current = Row()
                }
                if let prev = current.items.last {
                    current.width += prev.spaceAfter
                }
                current.items.append(item)
                current.width += item.size.width
                current.height = max(current.height, item.size.height)
            }
        }
        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

// MARK: - Expressive Chibi Sprite View (Custom Transparent PNG Sprites + Upgraded Built-in Mascots)

struct LyricChibiSpriteView: View {
    var mascot: LyricChibiMascot
    var customChibiID: String? = nil
    var phase: Double
    var hopHeight: Double
    var reduceMotion: Bool

    var body: some View {
        let customProfile = CustomChibiManager.shared.profile(for: customChibiID)
        let customFrames = CustomChibiManager.shared.frames(for: customChibiID)
        let scaleMul = CGFloat(customProfile?.scale ?? 1.0)
        let bounceMul = customProfile?.bounceHeight ?? 1.0
        let hopClamped = max(0, hopHeight)
        let verticalOffset: CGFloat = reduceMotion ? 0 : CGFloat(-hopClamped * 12.5 * bounceMul)
        let tiltDeg: Double = reduceMotion ? 0 : sin(phase * .pi * 2.0) * 7.0
        let squashX: CGFloat = reduceMotion ? 1.0 : (1.0 + CGFloat(0.09 * (1.0 - hopClamped * 1.45)))
        let squashY: CGFloat = reduceMotion ? 1.0 : (1.0 / squashX)
        let shadowScale = CGFloat(reduceMotion ? 1.0 : max(0.42, 1.0 - hopClamped * 0.50))

        if !customFrames.isEmpty {
            let frameIdx = customFrames.count > 1
                ? Int(floor(abs(phase) * 2.2)) % customFrames.count
                : 0
            let spriteSize = 42.0 * scaleMul

            ZStack(alignment: .bottom) {
                Ellipse()
                    .fill(.black.opacity(0.28 * Double(shadowScale)))
                    .frame(width: spriteSize * 0.54 * shadowScale, height: 4.5)
                    .offset(y: 1.5)

                Image(uiImage: customFrames[frameIdx])
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .scaledToFit()
                    .frame(width: spriteSize, height: spriteSize)
                    .scaleEffect(x: squashX, y: squashY, anchor: .bottom)
                    .rotationEffect(.degrees(tiltDeg), anchor: .bottom)
                    .offset(y: verticalOffset)
                    .shadow(color: .black.opacity(0.26), radius: 3, y: 1.5)
            }
            .frame(width: spriteSize + 4, height: spriteSize + 4)
            .allowsHitTesting(false)
        } else if let assetName = mascot.assetName, let bundledImage = UIImage(named: assetName) {
            let spriteSize: CGFloat = 42.0

            ZStack(alignment: .bottom) {
                Ellipse()
                    .fill(.black.opacity(0.28 * Double(shadowScale)))
                    .frame(width: spriteSize * 0.52 * shadowScale, height: 4.5)
                    .offset(y: 1.5)

                Image(uiImage: bundledImage)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .scaledToFit()
                    .frame(width: spriteSize, height: spriteSize)
                    .scaleEffect(x: squashX, y: squashY, anchor: .bottom)
                    .rotationEffect(.degrees(tiltDeg), anchor: .bottom)
                    .offset(y: verticalOffset)
                    .shadow(color: .black.opacity(0.28), radius: 3.2, y: 1.8)
            }
            .frame(width: spriteSize + 4, height: spriteSize + 4)
            .allowsHitTesting(false)
        } else {
            Canvas { ctx, size in
                let w = size.width
                let h = size.height
                let cx = w * 0.5
                let cy = h * 0.54
                let r = min(w, h) * 0.35

                // Soft ground contact shadow
                let shadowRect = Path(ellipseIn: CGRect(
                    x: cx - r * 0.68 * shadowScale,
                    y: h - 4.5,
                    width: r * 1.36 * shadowScale,
                    height: 4.0
                ))
                ctx.fill(shadowRect, with: .color(.black.opacity(0.26 * Double(shadowScale))))

                func drawSparkleEye(x: CGFloat, y: CGFloat, w ew: CGFloat, h eh: CGFloat, iris: Color = Color(hex: "#0F172A")) {
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: ew, height: eh)), with: .color(iris))
                    ctx.fill(Path(ellipseIn: CGRect(x: x + ew * 0.22, y: y + eh * 0.16, width: ew * 0.36, height: eh * 0.36)), with: .color(.white))
                    ctx.fill(Path(ellipseIn: CGRect(x: x + ew * 0.56, y: y + eh * 0.56, width: ew * 0.20, height: eh * 0.20)), with: .color(.white.opacity(0.85)))
                }

                switch mascot {
                case .none:
                    break
                case .gwen, .kurage:
                    // Crisp chibi hood with pastel pink rim, cyan glowing lenses & hoodie collar
                    let hoodRect = CGRect(x: cx - r * 1.05, y: cy - r * 0.96, width: r * 2.10, height: r * 1.88)
                    ctx.fill(Path(ellipseIn: hoodRect), with: .color(Color(hex: "#F8FAFC")))
                    ctx.stroke(Path(ellipseIn: hoodRect), with: .color(Color(hex: "#EC4899")), lineWidth: 2.0)

                    let innerHood = CGRect(x: cx - r * 0.80, y: cy - r * 0.72, width: r * 1.60, height: r * 1.44)
                    ctx.fill(Path(ellipseIn: innerHood), with: .color(Color(hex: "#FCE7F3")))

                    let maskRect = CGRect(x: cx - r * 0.68, y: cy - r * 0.58, width: r * 1.36, height: r * 1.18)
                    ctx.fill(Path(ellipseIn: maskRect), with: .color(.white))
                    ctx.stroke(Path(ellipseIn: maskRect), with: .color(Color(hex: "#334155").opacity(0.35)), lineWidth: 0.9)

                    // Expressive slanted Spider-Gwen lenses
                    let lEye = Path(ellipseIn: CGRect(x: cx - r * 0.52, y: cy - r * 0.24, width: r * 0.40, height: r * 0.30))
                    let rEye = Path(ellipseIn: CGRect(x: cx + r * 0.12, y: cy - r * 0.24, width: r * 0.40, height: r * 0.30))
                    ctx.fill(lEye, with: .color(Color(hex: "#0F172A")))
                    ctx.fill(rEye, with: .color(Color(hex: "#0F172A")))
                    ctx.stroke(lEye, with: .color(Color(hex: "#38BDF8")), lineWidth: 1.4)
                    ctx.stroke(rEye, with: .color(Color(hex: "#38BDF8")), lineWidth: 1.4)
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.40, y: cy - r * 0.16, width: r * 0.16, height: r * 0.12)), with: .color(.white))
                    ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.24, y: cy - r * 0.16, width: r * 0.16, height: r * 0.12)), with: .color(.white))

                    // Cute hoodie torso & teal ribbon accent
                    let torso = Path(roundedRect: CGRect(x: cx - r * 0.58, y: cy + r * 0.66, width: r * 1.16, height: r * 0.46), cornerRadius: 5)
                    ctx.fill(torso, with: .color(Color(hex: "#1E1B4B")))
                    ctx.stroke(torso, with: .color(Color(hex: "#EC4899")), lineWidth: 1.2)

                case .shin:
                    // Adorable round cheek chibi with dark bob hair, playful smile & red shirt
                    let hairRect = CGRect(x: cx - r * 0.98, y: cy - r * 1.02, width: r * 1.96, height: r * 0.98)
                    ctx.fill(Path(roundedRect: hairRect, cornerRadius: r * 0.48), with: .color(Color(hex: "#111827")))

                    let faceRect = CGRect(x: cx - r * 0.92, y: cy - r * 0.68, width: r * 1.92, height: r * 1.44)
                    ctx.fill(Path(roundedRect: faceRect, cornerRadius: r * 0.64), with: .color(Color(hex: "#FDE2C8")))
                    ctx.stroke(Path(roundedRect: faceRect, cornerRadius: r * 0.64), with: .color(Color(hex: "#78350F").opacity(0.35)), lineWidth: 1.0)

                    // Thick expressive brows
                    ctx.fill(Path(roundedRect: CGRect(x: cx - r * 0.56, y: cy - r * 0.48, width: r * 0.44, height: r * 0.16), cornerRadius: 3), with: .color(Color(hex: "#111827")))
                    ctx.fill(Path(roundedRect: CGRect(x: cx + r * 0.14, y: cy - r * 0.48, width: r * 0.44, height: r * 0.16), cornerRadius: 3), with: .color(Color(hex: "#111827")))

                    drawSparkleEye(x: cx - r * 0.46, y: cy - r * 0.24, w: r * 0.28, h: r * 0.28)
                    drawSparkleEye(x: cx + r * 0.20, y: cy - r * 0.24, w: r * 0.28, h: r * 0.28)

                    // Rosy cheeks + cheerful open smile
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.76, y: cy + r * 0.06, width: r * 0.34, height: r * 0.22)), with: .color(Color(hex: "#FB7185").opacity(0.55)))
                    ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.44, y: cy + r * 0.06, width: r * 0.34, height: r * 0.22)), with: .color(Color(hex: "#FB7185").opacity(0.55)))
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.14, y: cy + r * 0.16, width: r * 0.30, height: r * 0.24)), with: .color(Color(hex: "#EF4444")))

                    let shirt = Path(roundedRect: CGRect(x: cx - r * 0.56, y: cy + r * 0.68, width: r * 1.12, height: r * 0.42), cornerRadius: 4)
                    ctx.fill(shirt, with: .color(Color(hex: "#EF4444")))
                    ctx.stroke(shirt, with: .color(Color(hex: "#7F1D1D").opacity(0.45)), lineWidth: 1.0)

                case .doraemon:
                    // Crisp chibi robotic cat with spinning bamboo-copter, whiskers, smile & gold bell
                    let rotorAngle = reduceMotion ? 0 : (phase * 1440.0).truncatingRemainder(dividingBy: 360)
                    let bladeSpan = max(CGFloat(4.0), CGFloat(abs(cos(rotorAngle * .pi / 180.0))) * r * 1.30)
                    ctx.fill(Path(roundedRect: CGRect(x: cx - 1.2, y: cy - r * 1.30, width: 2.4, height: r * 0.40), cornerRadius: 1), with: .color(Color(hex: "#F59E0B")))
                    ctx.fill(Path(roundedRect: CGRect(x: cx - bladeSpan, y: cy - r * 1.34, width: bladeSpan * 2, height: 2.8), cornerRadius: 1.4), with: .color(Color(hex: "#FDE047")))

                    let headRect = CGRect(x: cx - r * 1.02, y: cy - r * 0.90, width: r * 2.04, height: r * 1.84)
                    ctx.fill(Path(ellipseIn: headRect), with: .color(Color(hex: "#0284C7")))
                    ctx.stroke(Path(ellipseIn: headRect), with: .color(Color(hex: "#0C4A6E").opacity(0.6)), lineWidth: 1.2)

                    let innerFace = CGRect(x: cx - r * 0.82, y: cy - r * 0.44, width: r * 1.64, height: r * 1.30)
                    ctx.fill(Path(ellipseIn: innerFace), with: .color(.white))

                    // Expressive big white eyes with sparkle pupils
                    let lSocket = Path(ellipseIn: CGRect(x: cx - r * 0.44, y: cy - r * 0.72, width: r * 0.42, height: r * 0.50))
                    let rSocket = Path(ellipseIn: CGRect(x: cx + r * 0.02, y: cy - r * 0.72, width: r * 0.42, height: r * 0.50))
                    ctx.fill(lSocket, with: .color(.white))
                    ctx.fill(rSocket, with: .color(.white))
                    ctx.stroke(lSocket, with: .color(Color(hex: "#0F172A")), lineWidth: 0.9)
                    ctx.stroke(rSocket, with: .color(Color(hex: "#0F172A")), lineWidth: 0.9)
                    drawSparkleEye(x: cx - r * 0.28, y: cy - r * 0.54, w: r * 0.20, h: r * 0.22)
                    drawSparkleEye(x: cx + r * 0.08, y: cy - r * 0.54, w: r * 0.20, h: r * 0.22)

                    // Glossy red nose + happy mouth arc + whiskers
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.17, y: cy - r * 0.28, width: r * 0.34, height: r * 0.30)), with: .color(Color(hex: "#EF4444")))
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.08, y: cy - r * 0.22, width: r * 0.10, height: r * 0.08)), with: .color(.white.opacity(0.85)))
                    var smile = Path()
                    smile.addArc(center: CGPoint(x: cx, y: cy + r * 0.08), radius: r * 0.42, startAngle: .degrees(18), endAngle: .degrees(162), clockwise: false)
                    ctx.stroke(smile, with: .color(Color(hex: "#1E293B")), lineWidth: 1.2)

                    // Red collar + shiny gold bell
                    ctx.fill(Path(roundedRect: CGRect(x: cx - r * 0.68, y: cy + r * 0.72, width: r * 1.36, height: r * 0.22), cornerRadius: 3), with: .color(Color(hex: "#DC2626")))
                    let bell = Path(ellipseIn: CGRect(x: cx - r * 0.20, y: cy + r * 0.72, width: r * 0.40, height: r * 0.40))
                    ctx.fill(bell, with: .color(Color(hex: "#FACC15")))
                    ctx.stroke(bell, with: .color(Color(hex: "#A16207")), lineWidth: 0.9)

                case .mochi:
                    // Soft pastel kawaii mochi cat with inner pink ears, sparkling eyes & w-smile
                    let bodyW = r * 2.02
                    let bodyH = r * 1.72

                    var lEar = Path()
                    lEar.move(to: CGPoint(x: cx - bodyW * 0.38, y: cy - bodyH * 0.26))
                    lEar.addLine(to: CGPoint(x: cx - bodyW * 0.46, y: cy - bodyH * 0.76))
                    lEar.addLine(to: CGPoint(x: cx - bodyW * 0.10, y: cy - bodyH * 0.42))
                    lEar.closeSubpath()
                    ctx.fill(lEar, with: .color(Color(hex: "#FFF7FA")))
                    ctx.stroke(lEar, with: .color(Color(hex: "#F472B6")), lineWidth: 1.3)

                    var rEar = Path()
                    rEar.move(to: CGPoint(x: cx + bodyW * 0.38, y: cy - bodyH * 0.26))
                    rEar.addLine(to: CGPoint(x: cx + bodyW * 0.46, y: cy - bodyH * 0.76))
                    rEar.addLine(to: CGPoint(x: cx + bodyW * 0.10, y: cy - bodyH * 0.42))
                    rEar.closeSubpath()
                    ctx.fill(rEar, with: .color(Color(hex: "#FFF7FA")))
                    ctx.stroke(rEar, with: .color(Color(hex: "#F472B6")), lineWidth: 1.3)

                    let blob = Path(roundedRect: CGRect(x: cx - bodyW * 0.5, y: cy - bodyH * 0.46, width: bodyW, height: bodyH), cornerRadius: bodyH * 0.48)
                    ctx.fill(blob, with: .color(Color(hex: "#FFF7FA")))
                    ctx.stroke(blob, with: .color(Color(hex: "#F472B6")), lineWidth: 1.5)

                    drawSparkleEye(x: cx - r * 0.48, y: cy - r * 0.12, w: r * 0.24, h: r * 0.26)
                    drawSparkleEye(x: cx + r * 0.24, y: cy - r * 0.12, w: r * 0.24, h: r * 0.26)
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.74, y: cy + r * 0.08, width: r * 0.32, height: r * 0.20)), with: .color(Color(hex: "#FB7185").opacity(0.60)))
                    ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.42, y: cy + r * 0.08, width: r * 0.32, height: r * 0.20)), with: .color(Color(hex: "#FB7185").opacity(0.60)))
                    // Cute cat ":3" mouth
                    var catMouth = Path()
                    catMouth.move(to: CGPoint(x: cx - r * 0.18, y: cy + r * 0.14))
                    catMouth.addQuadCurve(to: CGPoint(x: cx, y: cy + r * 0.16), control: CGPoint(x: cx - r * 0.09, y: cy + r * 0.28))
                    catMouth.addQuadCurve(to: CGPoint(x: cx + r * 0.18, y: cy + r * 0.14), control: CGPoint(x: cx + r * 0.09, y: cy + r * 0.28))
                    ctx.stroke(catMouth, with: .color(Color(hex: "#334155")), lineWidth: 1.2)

                case .usagi:
                    // Energetic cream bunny with inner pink ears, sparkle eyes & tiny scarf
                    let earFlop: CGFloat = reduceMotion ? 0 : CGFloat(sin(phase * .pi * 3.0) * 3.0)
                    let lEar = Path(roundedRect: CGRect(x: cx - r * 0.56, y: cy - r * 1.48 + earFlop, width: r * 0.40, height: r * 0.90), cornerRadius: r * 0.20)
                    let rEar = Path(roundedRect: CGRect(x: cx + r * 0.16, y: cy - r * 1.48 - earFlop, width: r * 0.40, height: r * 0.90), cornerRadius: r * 0.20)
                    ctx.fill(lEar, with: .color(Color(hex: "#FEF3C7")))
                    ctx.fill(rEar, with: .color(Color(hex: "#FEF3C7")))
                    ctx.stroke(lEar, with: .color(Color(hex: "#D97706")), lineWidth: 1.2)
                    ctx.stroke(rEar, with: .color(Color(hex: "#D97706")), lineWidth: 1.2)
                    ctx.fill(Path(roundedRect: CGRect(x: cx - r * 0.46, y: cy - r * 1.32 + earFlop, width: r * 0.20, height: r * 0.56), cornerRadius: r * 0.10), with: .color(Color(hex: "#FDA4AF").opacity(0.75)))
                    ctx.fill(Path(roundedRect: CGRect(x: cx + r * 0.26, y: cy - r * 1.32 - earFlop, width: r * 0.20, height: r * 0.56), cornerRadius: r * 0.10), with: .color(Color(hex: "#FDA4AF").opacity(0.75)))

                    let head = Path(ellipseIn: CGRect(x: cx - r * 0.92, y: cy - r * 0.68, width: r * 1.84, height: r * 1.54))
                    ctx.fill(head, with: .color(Color(hex: "#FFFBEB")))
                    ctx.stroke(head, with: .color(Color(hex: "#D97706")), lineWidth: 1.35)

                    drawSparkleEye(x: cx - r * 0.46, y: cy - r * 0.14, w: r * 0.24, h: r * 0.26)
                    drawSparkleEye(x: cx + r * 0.22, y: cy - r * 0.14, w: r * 0.24, h: r * 0.26)
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.70, y: cy + r * 0.10, width: r * 0.30, height: r * 0.18)), with: .color(Color(hex: "#FDA4AF").opacity(0.80)))
                    ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.40, y: cy + r * 0.10, width: r * 0.30, height: r * 0.18)), with: .color(Color(hex: "#FDA4AF").opacity(0.80)))
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.10, y: cy + r * 0.06, width: r * 0.20, height: r * 0.14)), with: .color(Color(hex: "#FB7185")))
                }
            }
            .frame(width: 36, height: 36)
            .scaleEffect(x: squashX, y: squashY, anchor: .bottom)
            .offset(y: verticalOffset)
            .rotationEffect(.degrees(tiltDeg), anchor: .bottom)
            .allowsHitTesting(false)
        }
    }
}

// MARK: - 120Hz Sinusoidal Breathing Interlude Wave (Pre-Vocal Intro & >3.5s Instrumental Breaks)

struct LyricInterludeBreathingDotsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var isPlaying: Bool
    var accent: Color
    var dotSize: CGFloat = 8
    var spacing: CGFloat = 8

    var body: some View {
        let activeTick = isPlaying && scenePhase == .active && ThermalGovernor.shared.tier < .critical
        let interval = ThermalGovernor.shared.tier >= .moderate ? (1.0 / 15.0) : (1.0 / 30.0)
        TimelineView(.animation(minimumInterval: interval, paused: !activeTick)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: spacing) {
                ForEach(0..<3, id: \.self) { dotIdx in
                    let phase = isPlaying
                        ? (0.5 + 0.5 * sin((t * .pi * 2.1) - Double(dotIdx) * 0.85))
                        : 0.28
                    let dotScale: CGFloat = reduceMotion ? 1.0 : CGFloat(0.76 + 0.36 * phase)
                    let dotLift: CGFloat = reduceMotion ? 0 : CGFloat(-2.2 * phase)
                    Circle()
                        .fill(accent.opacity(0.32 + 0.68 * phase))
                        .frame(width: dotSize, height: dotSize)
                        .scaleEffect(dotScale)
                        .offset(y: dotLift)
                        .shadow(color: accent.opacity(0.46 * phase), radius: 5)
                }
            }
        }
    }
}

// MARK: - Isolated ProMotion Kinetic Active-Row Renderer (Thermal-Governed Dead-Reckoned Playback Sync + Signature Format Motion)

struct ActiveKineticLyricRowView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var line: LyricLine
    var nextLineTime: Double?
    var translation: String?
    var displayStyle: LyricDisplayStyle
    var syncMode: LyricSyncMode
    var lyricFormat: LyricFormat = .lrc
    var chibi: LyricChibiMascot
    var customChibiID: String? = nil
    var isPlaying: Bool
    var accent: Color
    var stageInk: Color
    var secondaryInk: Color
    var fontName: String
    var fontSize: Double
    var centered: Bool
    var isSecondaryDuetAgent: Bool
    var agentRole: LyricAgentRole? = nil
    var userAlignment: LyricTextAlignment? = nil
    var vocalEnergyProvider: @MainActor () -> (energy: Float, isLiveTap: Bool) = { (0, false) }
    var liveTimeProvider: @MainActor (Date) -> Double

    @State private var wordFrames: [Int: CGRect] = [:]
    @State private var flowWidth: CGFloat = 240
    @State private var didAppearFlip: Bool = false
    @State private var cinemaAppearWallTime: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()

    private var hasActiveCustomChibi: Bool {
        guard let cid = customChibiID, !cid.isEmpty else { return false }
        return !CustomChibiManager.shared.frames(for: cid).isEmpty
    }

    private var hasActiveChibi: Bool {
        hasActiveCustomChibi || chibi != .none
    }

    private var effectiveExplicitRole: LyricAgentRole? {
        if isSecondaryDuetAgent { return .secondary }
        if let agentRole { return agentRole }
        if line.agentRole != .primary { return line.agentRole }
        return nil
    }

    private var flowHorizontalAlignment: HorizontalAlignment {
        if let role = effectiveExplicitRole {
            switch role {
            case .primary: return .leading
            case .secondary: return .trailing
            case .chorus: return .center
            }
        }
        if let userAlignment { return userAlignment.swiftUIAlignment }
        return centered ? .center : .leading
    }

    private var textAlignment: TextAlignment {
        if let role = effectiveExplicitRole {
            switch role {
            case .primary: return .leading
            case .secondary: return .trailing
            case .chorus: return .center
            }
        }
        if let userAlignment { return userAlignment.textAlignment }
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
        let hasWordSync = (syncMode == .wordSynced && !line.words.isEmpty) || !line.backgroundLines.isEmpty
        let needsContinuousAnimation = hasActiveChibi
            || hasWordSync
            || displayStyle == .appleVocalStage
            || displayStyle == .karaokeNeonBounce
            || displayStyle == .enhancedWordCascade
            || displayStyle == .editorialCinemaWave
            || displayStyle == .karaokeSweep
            || displayStyle == .waveRipple
            || displayStyle == .typewriterGlow
            || displayStyle == .cometSweep
            || displayStyle == .liquidPulse
            || displayStyle == .kineticFlip
        let activeTick = isPlaying && scenePhase == .active && needsContinuousAnimation
        let tickInterval = ThermalGovernor.shared.lyricAnimationInterval(hasWordSync: hasWordSync || hasActiveChibi)
        let endBoundary = max(line.time + 0.45, line.endTime ?? nextLineTime ?? (line.time + 3.5))
        let customScale = CGFloat(CustomChibiManager.shared.profile(for: customChibiID)?.scale ?? 1.0)
        let headShift: CGFloat = hasActiveChibi ? (hasActiveCustomChibi ? max(42, 46 * customScale) : 44) : 0

        return TimelineView(.animation(minimumInterval: tickInterval, paused: !activeTick)) { ctx in
            let now = liveTimeProvider(ctx.date)
            let lineDur = max(0.35, endBoundary - line.time)
            let lineProgress = min(max((now - line.time) / lineDur, 0), 1)
            let vocalEnergy = resolvedVocalEnergy(now: now, date: ctx.date)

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
                    vocalEnergy: vocalEnergy,
                    font: primaryFont
                )
                .padding(.top, headShift)
                .overlay(alignment: .topLeading) {
                    if hasActiveChibi {
                        chibiOverlay(now: now, lineProgress: lineProgress, headShift: headShift)
                    }
                }
                .background {
                    if hasActiveChibi {
                        GeometryReader { geo in
                            Color.clear
                                .onAppear { flowWidth = geo.size.width }
                                .onChange(of: geo.size.width) { _, w in flowWidth = w }
                        }
                    }
                }

                // TTML Nested Background Vocals (`ttm:role="x-bg"`) with frosted whisper pill / word-by-word kinetic sweep
                if !line.backgroundLines.isEmpty {
                    ForEach(line.backgroundLines) { bg in
                        backgroundVocalView(
                            bg: bg,
                            now: now,
                            vocalEnergy: vocalEnergy,
                            baseFontSize: max(12, fontSize * 0.76)
                        )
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
                            (displayStyle == .karaokeSweep || displayStyle == .karaokeNeonBounce || displayStyle == .enhancedWordCascade || displayStyle == .waveRipple || displayStyle == .typewriterGlow || displayStyle == .cometSweep || displayStyle == .bilingualFocus)
                                ? accent.opacity(0.94)
                                : stageInk.opacity(0.86)
                        )
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Live 3-dot `• • •` sinusoidal breathing wave when > 3.5s musical break follows this line
                if let nextStart = nextLineTime,
                   nextStart - endBoundary > 3.5,
                   now > endBoundary + 0.20,
                   now < nextStart - 0.20 {
                    let waveTime = ctx.date.timeIntervalSinceReferenceDate
                    HStack(spacing: 8) {
                        ForEach(0..<3, id: \.self) { dotIdx in
                            let phase = isPlaying
                                ? (0.5 + 0.5 * sin((waveTime * .pi * 2.1) - Double(dotIdx) * 0.85))
                                : 0.30
                            let dotScale: CGFloat = reduceMotion ? 1.0 : CGFloat(0.76 + 0.36 * phase)
                            let dotLift: CGFloat = reduceMotion ? 0 : CGFloat(-2.2 * phase)
                            Circle()
                                .fill(accent.opacity(0.32 + 0.68 * phase))
                                .frame(width: 7.5, height: 7.5)
                                .scaleEffect(dotScale)
                                .offset(y: dotLift)
                                .shadow(color: accent.opacity(0.46 * phase), radius: 5)
                        }
                    }
                    .padding(.top, 4)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
            }
            .multilineTextAlignment(textAlignment)
            .frame(maxWidth: .infinity, alignment: frameAlignment)
            .rotation3DEffect(
                .degrees(displayStyle == .kineticFlip && line.words.isEmpty && !reduceMotion && !didAppearFlip ? 14 : 0),
                axis: (1, 0, 0),
                perspective: 0.65
            )
            .onAppear {
                cinemaAppearWallTime = CFAbsoluteTimeGetCurrent()
                if displayStyle == .kineticFlip {
                    didAppearFlip = false
                    withAnimation(reduceMotion ? MeineMotion.reducedFade : .spring(response: 0.36, dampingFraction: 0.76)) {
                        didAppearFlip = true
                    }
                }
            }
            .onChange(of: line.id) { _, _ in
                wordFrames = [:]
                cinemaAppearWallTime = CFAbsoluteTimeGetCurrent()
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
        if let role = effectiveExplicitRole {
            switch role {
            case .primary: return .leading
            case .secondary: return .trailing
            case .chorus: return .center
            }
        }
        if let userAlignment { return userAlignment.frameAlignment }
        return centered ? .center : .leading
    }

    /// Reads zero-allocation DSP vocal/mid-band energy (`meterBars[3...9]`) when a live PCM tap is active,
    /// gracefully falling back to a multi-harmonic vocal breath envelope on HLS / VLC streams.
    private func resolvedVocalEnergy(now: Double, date: Date) -> Double {
        let needsVocalEnergy = (displayStyle == .karaokeNeonBounce || displayStyle == .editorialCinemaWave)
        guard needsVocalEnergy, isPlaying else { return 0.0 }
        let sample = vocalEnergyProvider()
        if sample.isLiveTap {
            return Double(min(max(sample.energy, 0), 1))
        }
        let t = date.timeIntervalSinceReferenceDate
        let primaryBreath = 0.5 + 0.5 * sin(t * 3.4 + now * 0.7)
        let harmonic = 0.5 + 0.5 * cos(t * 5.3 - 0.8)
        return min(1.0, max(0.08, 0.22 + 0.54 * primaryBreath * (0.55 + 0.45 * harmonic)))
    }

    @ViewBuilder
    private func chibiOverlay(now: Double, lineProgress: Double, headShift: CGFloat) -> some View {
        let activePosition = resolveChibiTarget(now: now, lineProgress: lineProgress)
        LyricChibiSpriteView(
            mascot: chibi,
            customChibiID: customChibiID,
            phase: activePosition.phase,
            hopHeight: activePosition.hop,
            reduceMotion: reduceMotion
        )
        .position(x: activePosition.x, y: max(headShift * 0.5, activePosition.y))
        .animation(reduceMotion ? .linear(duration: 0.12) : .interpolatingSpring(stiffness: 225, damping: 19), value: activePosition.wordIndex)
    }

    private func resolveChibiTarget(now: Double, lineProgress: Double) -> (x: CGFloat, y: CGFloat, hop: Double, phase: Double, wordIndex: Int) {
        if syncMode == .wordSynced && !line.words.isEmpty && !wordFrames.isEmpty {
            var activeIdx = 0
            for (idx, w) in line.words.enumerated() {
                let end = max(w.time + 0.08, w.endTime ?? (w.time + 0.35))
                let dur = end - w.time
                if now >= w.time && now <= end {
                    let frac = min(max((now - w.time) / dur, 0), 1)
                    if let frame = wordFrames[idx] {
                        let isLongSustain = dur > 0.65
                        let bounceCycles = isLongSustain ? max(2.0, round(dur / 0.40)) : 1.0
                        let hop = isLongSustain
                            ? abs(sin(frac * .pi * bounceCycles)) * (0.76 + 0.24 * sin(frac * .pi))
                            : sin(frac * .pi)
                        let swayX: CGFloat = (!reduceMotion && isLongSustain)
                            ? CGFloat(sin(frac * .pi * bounceCycles * 2.0) * min(5.5, Double(frame.width) * 0.14))
                            : 0
                        let cx = frame.minX + frame.width * (0.2 + 0.6 * frac) + swayX
                        let phase = isLongSustain ? ((now - w.time) * 2.6) : (lineProgress * 3.0)
                        return (min(max(18, cx), max(18, flowWidth - 18)), max(18, frame.minY + 18), hop, phase, idx)
                    }
                }
                if now >= w.time {
                    activeIdx = idx
                }
            }
            if let fallbackFrame = wordFrames[activeIdx] {
                return (min(max(18, fallbackFrame.midX), max(18, flowWidth - 18)), max(18, fallbackFrame.minY + 18), 0.15, lineProgress * 3.0, activeIdx)
            }
        }
        // Line-synced track: glide gently along the headroom rail
        let usable = max(40, flowWidth - 32)
        let x: CGFloat
        switch flowHorizontalAlignment {
        case .trailing:
            x = max(16, flowWidth - 16 - usable * (1.0 - CGFloat(lineProgress)))
        default:
            x = 16 + usable * CGFloat(lineProgress)
        }
        let bounce = abs(sin(lineProgress * .pi * 4.0))
        return (x, 14, bounce, lineProgress * 3.0, Int((lineProgress * 6.0).rounded(.down)))
    }

    private enum WordKineticMode {
        case appleVocalStage
        case karaokeNeonBounce
        case enhancedWordCascade
        case appleGlowFlow
        case karaokeSweep
        case waveRipple
        case typewriterWord
        case cometSweep
        case liquidPulse
        case kineticFlip
    }

    @ViewBuilder
    private func primaryLineBody(now: Double, lineProgress: Double, vocalEnergy: Double, font: Font) -> some View {
        let hasWords = (syncMode == .wordSynced && !line.words.isEmpty)
        switch displayStyle {
        case .appleVocalStage:
            appleVocalStageBody(hasWords: hasWords, now: now, lineProgress: lineProgress, vocalEnergy: vocalEnergy, font: font)
        case .karaokeNeonBounce:
            karaokeNeonBounceBody(hasWords: hasWords, now: now, lineProgress: lineProgress, vocalEnergy: vocalEnergy, font: font)
        case .enhancedWordCascade:
            enhancedWordCascadeBody(hasWords: hasWords, now: now, lineProgress: lineProgress, vocalEnergy: vocalEnergy, font: font)
        case .editorialCinemaWave:
            editorialCinemaWaveBody(hasWords: hasWords, now: now, lineProgress: lineProgress, vocalEnergy: vocalEnergy, font: font)
        case .karaokeSweep:
            karaokeSweepBody(hasWords: hasWords, now: now, lineProgress: lineProgress, vocalEnergy: vocalEnergy, font: font)
        case .waveRipple:
            waveRippleBody(hasWords: hasWords, now: now, lineProgress: lineProgress, vocalEnergy: vocalEnergy, font: font)
        case .typewriterGlow:
            typewriterGlowBody(hasWords: hasWords, now: now, lineProgress: lineProgress, vocalEnergy: vocalEnergy, font: font)
        case .cometSweep:
            cometSweepBody(hasWords: hasWords, now: now, lineProgress: lineProgress, vocalEnergy: vocalEnergy, font: font)
        case .liquidPulse:
            liquidPulseBody(hasWords: hasWords, now: now, lineProgress: lineProgress, vocalEnergy: vocalEnergy, font: font)
        case .kineticFlip:
            kineticFlipBody(hasWords: hasWords, now: now, vocalEnergy: vocalEnergy, font: font)
        case .standard, .fullScreenFlow, .centerSpotlight, .editorialWave, .bilingualFocus:
            defaultLineBody(hasWords: hasWords, now: now, vocalEnergy: vocalEnergy, font: font)
        }
    }

    // MARK: - 4 Signature Format-Matched 120Hz Renderers

    @ViewBuilder
    private func appleVocalStageBody(hasWords: Bool, now: Double, lineProgress: Double, vocalEnergy: Double, font: Font) -> some View {
        if hasWords {
            wordFlowView(
                words: line.words,
                now: now,
                vocalEnergy: vocalEnergy,
                font: font,
                mode: .appleVocalStage,
                trackChibiFrames: hasActiveChibi
            )
        } else {
            let lineFloat: CGFloat = reduceMotion ? 0 : CGFloat(-1.6 * sin(lineProgress * .pi))
            let lineScale: CGFloat = reduceMotion ? 1.0 : CGFloat(1.0 + 0.018 * sin(lineProgress * .pi))
            appleVocalLineSheenText(text: line.text, font: font, progress: lineProgress)
                .scaleEffect(lineScale)
                .offset(y: lineFloat)
        }
    }

    @ViewBuilder
    private func karaokeNeonBounceBody(hasWords: Bool, now: Double, lineProgress: Double, vocalEnergy: Double, font: Font) -> some View {
        let haloMul = 1.0 + 0.22 * vocalEnergy
        VStack(alignment: flowHorizontalAlignment, spacing: 8) {
            if hasWords {
                wordFlowView(
                    words: line.words,
                    now: now,
                    vocalEnergy: vocalEnergy,
                    font: font,
                    mode: .karaokeNeonBounce,
                    trackChibiFrames: hasActiveChibi
                )
            } else {
                sweepMaskLineText(text: line.text, font: font, progress: lineProgress)
                    .shadow(color: accent.opacity(min(1.0, 0.42 * haloMul)), radius: CGFloat(8.0 * haloMul), y: 0)
            }
            GeometryReader { pGeo in
                let barW = max(CGFloat(8), pGeo.size.width * CGFloat(lineProgress))
                ZStack(alignment: .leading) {
                    Capsule().fill(stageInk.opacity(0.15))
                    Capsule()
                        .fill(LinearGradient(colors: [accent.opacity(0.72), accent, .white], startPoint: .leading, endPoint: .trailing))
                        .frame(width: barW)
                        .shadow(color: accent.opacity(min(1.0, 0.58 * haloMul)), radius: CGFloat(4.5 * haloMul))
                }
            }
            .frame(maxWidth: 176, minHeight: 3.5, maxHeight: 3.5)
        }
    }

    @ViewBuilder
    private func enhancedWordCascadeBody(hasWords: Bool, now: Double, lineProgress: Double, vocalEnergy: Double, font: Font) -> some View {
        let cursorProgress: Double = {
            if hasWords {
                let rawCursor = continuousActiveWordCursor(words: line.words, now: now)
                return min(max(rawCursor / Double(max(1, line.words.count)), 0.0), 1.0)
            }
            return lineProgress
        }()

        VStack(alignment: flowHorizontalAlignment, spacing: 8) {
            if hasWords {
                wordFlowView(
                    words: line.words,
                    now: now,
                    vocalEnergy: vocalEnergy,
                    font: font,
                    mode: .enhancedWordCascade,
                    trackChibiFrames: hasActiveChibi
                )
            } else {
                sweepMaskLineText(text: line.text, font: font, progress: lineProgress)
            }

            // Smooth continuous word-cursor progress underline rail
            GeometryReader { rGeo in
                let span = rGeo.size.width
                let headX = max(CGFloat(6), span * CGFloat(cursorProgress))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(stageInk.opacity(0.14))
                        .frame(height: 2.8)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accent.opacity(0.32), accent, Color.white.opacity(0.95)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: headX, height: 2.8)
                        .shadow(color: accent.opacity(0.55), radius: 4)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 6.5, height: 6.5)
                        .shadow(color: accent, radius: 5)
                        .offset(x: max(CGFloat(0), headX - 3.25))
                        .opacity(cursorProgress > 0.005 && cursorProgress < 0.995 ? 1.0 : 0.0)
                }
            }
            .frame(maxWidth: 204, minHeight: 6.5, maxHeight: 6.5)
        }
    }

    @ViewBuilder
    private func editorialCinemaWaveBody(hasWords: Bool, now: Double, lineProgress: Double, vocalEnergy: Double, font: Font) -> some View {
        let wallElapsed = max(0, CFAbsoluteTimeGetCurrent() - cinemaAppearWallTime)
        let mediaElapsed = now >= line.time ? (now - line.time) : 0
        let entryT = min(1.0, max(wallElapsed, mediaElapsed) / 0.42)
        let entryEase = 1.0 - pow(1.0 - entryT, 3.0)
        let springCurve = min(1.06, max(0.0, 1.0 - exp(-6.2 * entryT) * cos(8.8 * entryT)))
        let breathMicro = reduceMotion ? 0.0 : (0.005 * vocalEnergy * entryEase)
        let cinemaScale: CGFloat = reduceMotion ? 1.0 : CGFloat(0.96 + 0.08 * springCurve + breathMicro)
        let allowOpticalBlur = !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let unblurRadius: CGFloat = allowOpticalBlur ? CGFloat(1.8 * (1.0 - entryEase)) : 0
        let auraStrength = 0.12 + 0.22 * vocalEnergy
        let rimStrength = 0.22 + 0.38 * vocalEnergy

        VStack(alignment: flowHorizontalAlignment, spacing: 10) {
            if hasWords {
                wordFlowView(
                    words: line.words,
                    now: now,
                    vocalEnergy: vocalEnergy,
                    font: font,
                    mode: .appleGlowFlow,
                    trackChibiFrames: hasActiveChibi
                )
            } else {
                // Crisp whole-line cinema typography (never faking syllable timestamps!)
                Text(line.text)
                    .font(font.weight(.bold))
                    .foregroundStyle(stageInk)
                    .shadow(color: accent.opacity(0.18 + 0.34 * vocalEnergy), radius: CGFloat(6.0 + 8.0 * vocalEnergy), y: 0)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Live vocal-energy-modulated intra-line ambient glow bar
            GeometryReader { bGeo in
                let width = bGeo.size.width
                let barW = max(CGFloat(12), width * CGFloat(min(max(lineProgress, 0.03), 1.0)))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(stageInk.opacity(0.14))
                        .frame(height: 3.2)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    accent.opacity(0.36 + 0.34 * vocalEnergy),
                                    accent,
                                    Color.white.opacity(0.70 + 0.30 * vocalEnergy)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: barW, height: 3.2)
                        .shadow(color: accent.opacity(0.45 + 0.45 * vocalEnergy), radius: CGFloat(4.0 + 7.5 * vocalEnergy))
                }
            }
            .frame(maxWidth: 212, minHeight: 4, maxHeight: 4)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            accent.opacity(auraStrength * 0.72),
                            stageInk.opacity(0.06 + 0.05 * vocalEnergy)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.18 + 0.22 * vocalEnergy),
                                    accent.opacity(rimStrength)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.95
                        )
                )
                .shadow(color: accent.opacity(0.14 + 0.26 * vocalEnergy), radius: CGFloat(10.0 + 10.0 * vocalEnergy), y: 2)
        )
        .blur(radius: unblurRadius)
        .scaleEffect(cinemaScale)
    }

    // MARK: - Classic Kinetic Renderers

    @ViewBuilder
    private func karaokeSweepBody(hasWords: Bool, now: Double, lineProgress: Double, vocalEnergy: Double, font: Font) -> some View {
        VStack(alignment: flowHorizontalAlignment, spacing: 8) {
            if hasWords {
                wordFlowView(words: line.words, now: now, vocalEnergy: vocalEnergy, font: font, mode: .karaokeSweep, trackChibiFrames: hasActiveChibi)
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
    private func waveRippleBody(hasWords: Bool, now: Double, lineProgress: Double, vocalEnergy: Double, font: Font) -> some View {
        if hasWords {
            wordFlowView(words: line.words, now: now, vocalEnergy: vocalEnergy, font: font, mode: .waveRipple, trackChibiFrames: hasActiveChibi)
        } else {
            let scale: CGFloat = reduceMotion ? 1.0 : CGFloat(1.0 + 0.018 * sin(lineProgress * .pi * 2.0))
            sweepMaskLineText(text: line.text, font: font, progress: lineProgress)
                .scaleEffect(scale)
                .shadow(color: accent.opacity(0.32 * lineProgress), radius: 8, y: 0)
        }
    }

    @ViewBuilder
    private func typewriterGlowBody(hasWords: Bool, now: Double, lineProgress: Double, vocalEnergy: Double, font: Font) -> some View {
        if hasWords {
            wordFlowView(words: line.words, now: now, vocalEnergy: vocalEnergy, font: font, mode: .typewriterWord, trackChibiFrames: hasActiveChibi)
        } else {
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
    }

    @ViewBuilder
    private func cometSweepBody(hasWords: Bool, now: Double, lineProgress: Double, vocalEnergy: Double, font: Font) -> some View {
        VStack(alignment: flowHorizontalAlignment, spacing: 8) {
            if hasWords {
                wordFlowView(words: line.words, now: now, vocalEnergy: vocalEnergy, font: font, mode: .cometSweep, trackChibiFrames: hasActiveChibi)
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
    private func liquidPulseBody(hasWords: Bool, now: Double, lineProgress: Double, vocalEnergy: Double, font: Font) -> some View {
        let beatGlow: Double = reduceMotion ? 0.28 : (0.18 + 0.22 * abs(sin(lineProgress * .pi * 4.0)))
        VStack(spacing: 7) {
            if hasWords {
                wordFlowView(words: line.words, now: now, vocalEnergy: vocalEnergy, font: font, mode: .liquidPulse, trackChibiFrames: hasActiveChibi)
            } else {
                sweepMaskLineText(text: line.text, font: font, progress: lineProgress)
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
    private func kineticFlipBody(hasWords: Bool, now: Double, vocalEnergy: Double, font: Font) -> some View {
        Group {
            if hasWords {
                wordFlowView(words: line.words, now: now, vocalEnergy: vocalEnergy, font: font, mode: .kineticFlip, trackChibiFrames: hasActiveChibi)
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
    private func defaultLineBody(hasWords: Bool, now: Double, vocalEnergy: Double, font: Font) -> some View {
        if hasWords {
            wordFlowView(words: line.words, now: now, vocalEnergy: vocalEnergy, font: font, mode: .appleGlowFlow, trackChibiFrames: hasActiveChibi)
        } else {
            Text(line.text)
                .font(font.weight(.bold))
                .foregroundStyle(stageInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Returns true when a word ends with clause/sentence punctuation so `.appleVocalStage` compresses
    /// trailing breath-pause tails and completes the lexical sweep crisply on the sung syllable.
    private static func hasTrailingClausePunctuation(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let wrappers: Set<Character> = ["\"", "'", "”", "’", ")", "]", "»"]
        var idx = trimmed.index(before: trimmed.endIndex)
        while wrappers.contains(trimmed[idx]) {
            if idx == trimmed.startIndex { return false }
            idx = trimmed.index(before: idx)
        }
        let punctuation: Set<Character> = [",", ".", "!", "?", "…", ";", ":", "—", "–", "。", "，", "！", "？", "；", "："]
        return punctuation.contains(trimmed[idx])
    }

    private func effectiveSweepDuration(for word: LyricWord, mode: WordKineticMode) -> Double {
        let rawEnd = max(word.time + 0.06, word.endTime ?? (word.time + 0.30))
        let dur = rawEnd - word.time
        if mode == .appleVocalStage && Self.hasTrailingClausePunctuation(word.text) {
            return dur < 0.25 ? dur : max(0.22, min(dur * 0.86, dur - 0.14))
        }
        return dur
    }

    /// Computes continuous floating-point index of the actively sung word (e.g. `2.45` means 45% through word #2)
    /// so wave ripples, comet trails, and neighbor lifts cascade smoothly across TTML/KRC/QRC/YRC/ELRC syllables!
    private func continuousActiveWordCursor(words: [LyricWord], now: Double) -> Double {
        guard !words.isEmpty else { return -10 }
        if now < words[0].time {
            let lead = words[0].time - now
            return lead < 0.25 ? -(lead / 0.25) : -10
        }
        for idx in words.indices {
            let w = words[idx]
            let end = max(w.time + 0.06, w.endTime ?? (w.time + 0.30))
            if now >= w.time && now <= end {
                let p = min(max((now - w.time) / (end - w.time), 0), 1)
                return Double(idx) + p
            }
            if idx + 1 < words.count && now > end && now < words[idx + 1].time {
                let gap = max(0.01, words[idx + 1].time - end)
                let gFrac = min(max((now - end) / gap, 0), 1)
                return Double(idx) + 0.92 + 0.08 * gFrac
            }
        }
        return Double(words.count) + 0.5
    }

    private static func didWordLayoutShift(from old: [Int: CGRect], to updated: [Int: CGRect]) -> Bool {
        guard old.count == updated.count else { return true }
        for (idx, newRect) in updated {
            guard let oldRect = old[idx] else { return true }
            if abs(oldRect.midX - newRect.midX) > 2.5
                || abs(oldRect.minY - newRect.minY) > 14.0
                || abs(oldRect.width - newRect.width) > 2.5 {
                return true
            }
        }
        return false
    }

    nonisolated static func measuredWordSpaceWidth(forFontSize size: Double) -> CGFloat {
        let pt = max(11.0, CGFloat(size))
        let measured = (" " as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: pt, weight: .bold)]).width
        return max(ceil(pt * 0.27), ceil(measured))
    }

    @ViewBuilder
    private func wordFlowView(
        words: [LyricWord],
        now: Double,
        vocalEnergy: Double,
        font: Font,
        mode: WordKineticMode,
        trackChibiFrames: Bool,
        explicitFontSize: Double? = nil
    ) -> some View {
        let activeCursor = continuousActiveWordCursor(words: words, now: now)
        let spaceWidth = Self.measuredWordSpaceWidth(forFontSize: explicitFontSize ?? fontSize)

        LyricWordFlowLayout(alignment: flowHorizontalAlignment, lineSpacing: 5) {
            ForEach(Array(words.enumerated()), id: \.offset) { idx, word in
                let rawEnd = max(word.time + 0.06, word.endTime ?? (word.time + 0.30))
                let wordDuration = rawEnd - word.time
                let sweepDur = effectiveSweepDuration(for: word, mode: mode)
                let rawProgress = (now - word.time) / sweepDur
                let progress = min(max(rawProgress, 0), 1)
                let elapsedInWord = max(0, now - word.time)
                let hasSpaceAfter = (idx + 1 < words.count && word.trailingSpace)
                let joinsNext = (idx + 1 < words.count && !word.trailingSpace)

                kineticWordToken(
                    token: word.text,
                    idx: idx,
                    progress: progress,
                    wordDuration: wordDuration,
                    elapsedInWord: elapsedInWord,
                    activeCursor: activeCursor,
                    vocalEnergy: vocalEnergy,
                    font: font,
                    mode: mode,
                    trackChibiFrames: trackChibiFrames
                )
                .multilineTextAlignment(.leading)
                .layoutValue(key: LyricWordJoinsNextKey.self, value: joinsNext)
                .layoutValue(key: LyricWordSpaceAfterKey.self, value: hasSpaceAfter ? spaceWidth : 0)
            }
        }
        .coordinateSpace(name: "activeLyricFlow")
        .onPreferenceChange(LyricWordFrameKey.self) { frames in
            if trackChibiFrames && Self.didWordLayoutShift(from: wordFrames, to: frames) {
                wordFrames = frames
            }
        }
    }

    @ViewBuilder
    private func attachWordFrameReader<Content: View>(
        _ content: Content,
        idx: Int,
        enabled: Bool
    ) -> some View {
        content.background {
            if enabled {
                GeometryReader { wg in
                    Color.clear.preference(
                        key: LyricWordFrameKey.self,
                        value: [idx: wg.frame(in: .named("activeLyricFlow"))]
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func kineticWordToken(
        token: String,
        idx: Int,
        progress: Double,
        wordDuration: Double,
        elapsedInWord: Double,
        activeCursor: Double,
        vocalEnergy: Double,
        font: Font,
        mode: WordKineticMode,
        trackChibiFrames: Bool
    ) -> some View {
        let isActive = progress > 0.001 && progress < 0.999
        let isSung = progress >= 0.999
        let bell = isActive ? sin(progress * .pi) : 0.0
        let distFromHead = activeCursor - Double(idx)

        let allowMultiPassGlow = ThermalGovernor.shared.allowsMultiPassGlowShadows
        switch mode {
        case .appleVocalStage:
            // TTML Signature: 0.28 -> 1.0 feathered alpha mask + active edge specular bloom (visible even on .pureWhite)
            // + -2.5pt peak active float settling smoothly to -0.7pt + 1.035x scale
            let lift: CGFloat = reduceMotion ? 0 : (isActive ? CGFloat(-0.7 * progress - 2.15 * bell) : (isSung ? -0.7 : 0))
            let scale: CGFloat = reduceMotion ? 1.0 : (isActive ? CGFloat(1.0 + 0.035 * bell) : 1.0)
            let bloomAlpha = (isActive && allowMultiPassGlow) ? (0.54 * bell) : 0.0
            attachWordFrameReader(
                appleVocalWordSweep(token: token, font: font, progress: progress, bell: bell, allowSpecularCrest: allowMultiPassGlow),
                idx: idx,
                enabled: trackChibiFrames
            )
            .scaleEffect(scale)
            .offset(y: lift)
            .meineOptionalShadow(color: bloomAlpha > 0.03 ? Color.white.opacity(bloomAlpha * 0.78) : nil, radius: 9, y: 0)
            .meineOptionalShadow(color: bloomAlpha > 0.03 ? accent.opacity(bloomAlpha * 0.72) : nil, radius: 14, y: 0)

        case .karaokeNeonBounce:
            // KRC / QRC / YRC Signature: dual-tone accent -> white syllable wipe, -4.6pt / 1.085x spring pop,
            // >0.65s held-vowel sustain shimmer + ±1.2pt 5.5Hz vibrato + pulsing halo, +0..22% vocal-energy halo modulation
            let isHeldSustain = wordDuration > 0.65 && (elapsedInWord > 0.001 && elapsedInWord < wordDuration)
            let sustainProgress = isHeldSustain ? min(max(elapsedInWord / wordDuration, 0), 1) : progress
            let sustainEnv = isHeldSustain ? sin(sustainProgress * .pi) : 0.0
            let vibratoOffset: CGFloat = (!reduceMotion && isHeldSustain)
                ? CGFloat(1.2 * sin(elapsedInWord * .pi * 2.0 * 5.5) * sustainEnv)
                : 0
            let baseLift: CGFloat = reduceMotion ? 0 : (isActive ? CGFloat(-4.6 * bell) : (isSung ? -0.65 : 0))
            let scale: CGFloat = reduceMotion ? 1.0 : (isActive ? CGFloat(1.0 + 0.085 * bell) : (isHeldSustain ? CGFloat(1.0 + 0.045 * sustainEnv) : 1.0))
            let haloEnergyMul = 1.0 + 0.22 * vocalEnergy
            let sustainPulse = isHeldSustain ? (0.72 + 0.28 * sin(elapsedInWord * .pi * 2.0 * 4.2)) : 0.0
            let haloAlpha: Double = isHeldSustain
                ? min(1.0, (0.64 + 0.28 * sustainPulse) * haloEnergyMul)
                : (isActive ? min(1.0, 0.80 * bell * haloEnergyMul) : 0.0)
            let haloRadius: CGFloat = CGFloat((isHeldSustain ? (12.0 + 6.5 * sustainPulse) : 11.5) * haloEnergyMul)

            attachWordFrameReader(
                karaokeNeonWordSweep(
                    token: token,
                    font: font,
                    progress: progress,
                    isHeldSustain: isHeldSustain,
                    elapsedInWord: elapsedInWord,
                    sustainEnv: sustainEnv
                ),
                idx: idx,
                enabled: trackChibiFrames
            )
            .scaleEffect(scale)
            .offset(y: baseLift + vibratoOffset)
            .meineOptionalShadow(color: haloAlpha > 0.04 ? accent.opacity(haloAlpha) : nil, radius: haloRadius, y: 0)

        case .enhancedWordCascade:
            // ELRC Signature: crisp word-by-word spotlight cascade (+4pt -> 0pt, 0.28 -> 1.0, 1.05 -> 1.0)
            // + 2-word comet luminance trail
            let cascadeEase = 1.0 - pow(1.0 - progress, 2.4)
            let lift: CGFloat = reduceMotion ? 0 : CGFloat(4.0 * (1.0 - cascadeEase))
            let scale: CGFloat = reduceMotion ? 1.0 : (progress <= 0.001 ? 1.0 : CGFloat(1.0 + 0.05 * (1.0 - cascadeEase)))
            let inCometTrail = distFromHead >= 0 && distFromHead <= 2.2
            let trailStrength = inCometTrail ? max(0.0, 1.0 - distFromHead / 2.2) : 0.0
            attachWordFrameReader(
                featheredWordSweep(
                    token: token,
                    font: font,
                    progress: progress,
                    baseColor: stageInk.opacity(0.28),
                    litLeading: stageInk,
                    litTrailing: trailStrength > 0.25 ? accent : stageInk,
                    activeEdgeTint: .white
                ),
                idx: idx,
                enabled: trackChibiFrames
            )
            .scaleEffect(scale)
            .offset(y: lift)
            .meineOptionalShadow(
                color: trailStrength > 0.06 ? accent.opacity(0.78 * trailStrength) : nil,
                radius: CGFloat(4.0 + 9.0 * trailStrength),
                y: 0
            )

        case .appleGlowFlow:
            // Smooth left-to-right liquid-light fill + buoyant elastic float + anticipation ripple + dual-layer glow bloom
            let approachEnv = max(0.0, 1.0 - abs(distFromHead - 0.35) / 1.45)
            let lift: CGFloat = reduceMotion ? 0 : (isActive ? CGFloat(-4.2 * bell - 1.1 * progress) : (isSung ? -1.1 : CGFloat(-1.4 * approachEnv * approachEnv)))
            let scale: CGFloat = reduceMotion ? 1.0 : (isActive ? CGFloat(1.0 + 0.068 * bell) : CGFloat(1.0 + 0.018 * approachEnv))
            let glowAlpha = isActive ? (0.68 * bell) : (isSung ? 0.14 : 0.0)
            attachWordFrameReader(
                featheredWordSweep(
                    token: token,
                    font: font,
                    progress: progress,
                    baseColor: stageInk.opacity(0.30),
                    litLeading: stageInk,
                    litTrailing: stageInk,
                    activeEdgeTint: accent
                ),
                idx: idx,
                enabled: trackChibiFrames
            )
            .scaleEffect(scale)
            .offset(y: lift)
            .meineOptionalShadow(color: glowAlpha > 0.04 ? accent.opacity(glowAlpha) : nil, radius: isActive ? 13 : 5, y: 0)

        case .karaokeSweep:
            // Vivid accent karaoke fill wipe left-to-right with crisp leading highlight, spring pop & glowing halo
            let lift: CGFloat = reduceMotion ? 0 : (isActive ? CGFloat(-4.0 * bell) : (isSung ? -0.6 : 0))
            let scale: CGFloat = reduceMotion ? 1.0 : (isActive ? CGFloat(1.0 + 0.085 * bell) : 1.0)
            attachWordFrameReader(
                featheredWordSweep(
                    token: token,
                    font: font,
                    progress: progress,
                    baseColor: stageInk.opacity(0.26),
                    litLeading: accent,
                    litTrailing: stageInk,
                    activeEdgeTint: .white
                ),
                idx: idx,
                enabled: trackChibiFrames
            )
            .scaleEffect(scale)
            .offset(y: lift)
            .meineOptionalShadow(color: isActive ? accent.opacity(0.78 * bell) : nil, radius: 11, y: 0)

        case .waveRipple:
            // Traveling sinusoidal wave propagating cleanly across adjacent syllables/words
            let waveDist = abs(activeCursor - (Double(idx) + 0.5))
            let waveEnvelope = max(0.0, cos(min(waveDist / 2.4, 1.0) * .pi * 0.5))
            let waveAmp = waveEnvelope * waveEnvelope
            let lift: CGFloat = reduceMotion ? 0 : CGFloat(-9.5 * waveAmp)
            let scale: CGFloat = reduceMotion ? 1.0 : CGFloat(1.0 + 0.11 * waveAmp)
            attachWordFrameReader(
                featheredWordSweep(
                    token: token,
                    font: font,
                    progress: progress,
                    baseColor: stageInk.opacity(0.28),
                    litLeading: stageInk,
                    litTrailing: accent,
                    activeEdgeTint: accent
                ),
                idx: idx,
                enabled: trackChibiFrames
            )
            .scaleEffect(scale)
            .offset(y: lift)
            .meineOptionalShadow(color: waveAmp > 0.20 ? accent.opacity(0.68 * waveAmp) : nil, radius: 10, y: 2)

        case .typewriterWord:
            // True word-timed character-by-character typewriter with constant .bold glyph metrics (zero layout width jitter!)
            let chars = Array(token)
            let litCount = isSung ? chars.count : (progress <= 0.001 ? 0 : min(chars.count, max(1, Int(ceil(Double(chars.count) * progress)))))
            let typedPart = String(chars.prefix(litCount))
            let untypedPart = String(chars.dropFirst(litCount))
            let baseText = (Text(typedPart).foregroundColor(isActive ? accent : stageInk)
                + Text(untypedPart).foregroundColor(stageInk.opacity(0.20)))
                .font(font.weight(.bold))
                .overlay(alignment: .trailing) {
                    if isActive && !reduceMotion {
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(accent)
                            .frame(width: 2.2, height: CGFloat(fontSize) * 0.92)
                            .opacity(0.55 + 0.45 * sin(progress * .pi * 6.0))
                    }
                }
            attachWordFrameReader(baseText, idx: idx, enabled: trackChibiFrames)
                .meineOptionalShadow(color: isActive ? accent.opacity(0.55) : nil, radius: 6, y: 0)

        case .cometSweep:
            // Glowing comet head + decaying luminance trail across last 2 sung words
            let inCometTrail = distFromHead >= 0 && distFromHead <= 2.6
            let trailStrength = inCometTrail ? max(0, 1.0 - distFromHead / 2.6) : 0.0
            let lift: CGFloat = reduceMotion ? 0 : CGFloat(-3.2 * trailStrength)
            attachWordFrameReader(
                featheredWordSweep(
                    token: token,
                    font: font,
                    progress: progress,
                    baseColor: stageInk.opacity(0.26),
                    litLeading: stageInk,
                    litTrailing: accent,
                    activeEdgeTint: .white
                ),
                idx: idx,
                enabled: trackChibiFrames
            )
            .offset(y: lift)
            .meineOptionalShadow(color: trailStrength > 0.08 ? accent.opacity(0.82 * trailStrength) : nil, radius: CGFloat(4 + 9 * trailStrength), y: 0)

        case .liquidPulse:
            // Elastic beat-synced bloom & radiant pulse on word onset
            let easeOut = 1.0 - pow(1.0 - progress, 2.6)
            let pulseBump = isActive ? sin(easeOut * .pi) : 0.0
            let scale: CGFloat = reduceMotion ? 1.0 : CGFloat(1.0 + 0.11 * pulseBump)
            let lift: CGFloat = reduceMotion ? 0 : CGFloat(-3.0 * pulseBump)
            attachWordFrameReader(
                featheredWordSweep(
                    token: token,
                    font: font,
                    progress: progress,
                    baseColor: stageInk.opacity(0.30),
                    litLeading: accent,
                    litTrailing: stageInk,
                    activeEdgeTint: .white
                ),
                idx: idx,
                enabled: trackChibiFrames
            )
            .scaleEffect(scale)
            .offset(y: lift)
            .meineOptionalShadow(color: pulseBump > 0.08 ? accent.opacity(0.75 * pulseBump) : nil, radius: 10, y: 0)

        case .kineticFlip:
            // Per-word 3D X-axis flip-in as each word reaches its timestamp
            let flipFrac = min(max(progress * 2.2, 0), 1)
            let flipEase = 1.0 - pow(1.0 - flipFrac, 3.0)
            let angle: Double = reduceMotion ? 0 : (progress <= 0.001 ? 26.0 : (26.0 * (1.0 - flipEase)))
            let lift: CGFloat = reduceMotion ? 0 : (progress <= 0.001 ? 3.5 : CGFloat(3.5 * (1.0 - flipEase) - 1.5 * bell))
            attachWordFrameReader(
                featheredWordSweep(
                    token: token,
                    font: font,
                    progress: progress,
                    baseColor: stageInk.opacity(0.28),
                    litLeading: stageInk,
                    litTrailing: accent,
                    activeEdgeTint: accent
                ),
                idx: idx,
                enabled: trackChibiFrames
            )
            .rotation3DEffect(.degrees(angle), axis: (1, 0, 0), perspective: 0.55)
            .offset(y: lift)
            .meineOptionalShadow(color: isActive ? accent.opacity(0.42 * bell) : nil, radius: 6, y: 0)
        }
    }

    /// Apple Vocal Stage word sweep: `0.28 -> 1.0` feathered alpha mask + dedicated active-edge specular bloom crest
    /// that remains clearly luminous even when `accent` and `stageInk` are both `.pureWhite`!
    @ViewBuilder
    private func appleVocalWordSweep(
        token: String,
        font: Font,
        progress: Double,
        bell: Double,
        allowSpecularCrest: Bool = true
    ) -> some View {
        let baseColor = stageInk.opacity(0.28)
        if progress <= 0.001 {
            Text(token)
                .font(font.weight(.bold))
                .foregroundStyle(baseColor)
        } else if progress >= 0.999 {
            Text(token)
                .font(font.weight(.bold))
                .foregroundStyle(stageInk)
        } else {
            let p = CGFloat(min(max(progress, 0.01), 0.99))
            let feather: CGFloat = 0.18
            let solidEnd = max(0, p - feather * 0.5)
            let fadeEnd = min(1, p + feather * 0.5)
            let crestStart = max(0, p - 0.16)
            let crestPeak = p
            let crestEnd = min(1, p + 0.09)

            Text(token)
                .font(font.weight(.bold))
                .foregroundStyle(baseColor)
                .overlay(alignment: .leading) {
                    Text(token)
                        .font(font.weight(.bold))
                        .foregroundStyle(stageInk)
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .white, location: 0),
                                    .init(color: .white, location: solidEnd),
                                    .init(color: .clear, location: max(solidEnd + 0.001, fadeEnd)),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }
                .overlay(alignment: .leading) {
                    if allowSpecularCrest {
                        Text(token)
                            .font(font.weight(.bold))
                            .foregroundStyle(Color.white)
                            .shadow(color: Color.white.opacity(0.95 * bell), radius: 5.0, y: 0)
                            .shadow(color: accent.opacity(0.82 * bell), radius: 10.0, y: 0)
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0),
                                        .init(color: .clear, location: crestStart),
                                        .init(color: .white, location: max(crestStart + 0.001, crestPeak)),
                                        .init(color: .clear, location: max(crestPeak + 0.001, crestEnd)),
                                        .init(color: .clear, location: 1.0)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                    }
                }
        }
    }

    /// Dual-tone `accent -> white` syllable wipe for `.karaokeNeonBounce`, plus a traveling specular sustain shimmer
    /// whenever a held vowel lasts longer than `0.65s`.
    @ViewBuilder
    private func karaokeNeonWordSweep(
        token: String,
        font: Font,
        progress: Double,
        isHeldSustain: Bool,
        elapsedInWord: Double,
        sustainEnv: Double
    ) -> some View {
        let baseColor = stageInk.opacity(0.26)
        if progress <= 0.001 {
            Text(token)
                .font(font.weight(.bold))
                .foregroundStyle(baseColor)
        } else if progress >= 0.999 && !isHeldSustain {
            Text(token)
                .font(font.weight(.bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [accent, Color.white.opacity(0.92)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        } else {
            let p = CGFloat(min(max(progress, 0.01), 0.995))
            let feather: CGFloat = 0.15
            let solidEnd = max(0, p - feather * 0.5)
            let fadeEnd = min(1, p + feather * 0.5)

            Text(token)
                .font(font.weight(.bold))
                .foregroundStyle(baseColor)
                .overlay(alignment: .leading) {
                    Text(token)
                        .font(font.weight(.bold))
                        .foregroundStyle(
                            LinearGradient(
                                stops: [
                                    .init(color: accent, location: 0),
                                    .init(color: accent, location: max(0.04, solidEnd * 0.82)),
                                    .init(color: .white, location: max(0.08, fadeEnd))
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .white, location: 0),
                                    .init(color: .white, location: solidEnd),
                                    .init(color: .clear, location: max(solidEnd + 0.001, fadeEnd)),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }
                .overlay(alignment: .leading) {
                    if isHeldSustain {
                        let shimmerPhase = CGFloat((elapsedInWord * 1.9).truncatingRemainder(dividingBy: 1.0))
                        let center = min(max(0.05, shimmerPhase * max(0.25, p)), 0.95)
                        let sStart = max(0, center - 0.16)
                        let sEnd = min(1, center + 0.16)
                        Text(token)
                            .font(font.weight(.bold))
                            .foregroundStyle(Color.white)
                            .shadow(color: Color.white.opacity(0.90 * sustainEnv), radius: 5.5, y: 0)
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0),
                                        .init(color: .clear, location: sStart),
                                        .init(color: .white.opacity(0.92 * sustainEnv), location: max(sStart + 0.001, center)),
                                        .init(color: .clear, location: max(center + 0.001, sEnd)),
                                        .init(color: .clear, location: 1.0)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                    }
                }
        }
    }

    /// Renders a single word/syllable with a feathered left-to-right gradient fill mask (`0...1`)
    /// so every TTML/KRC/QRC/YRC/ELRC syllable fills with liquid precision and zero layout jitter!
    @ViewBuilder
    private func featheredWordSweep(
        token: String,
        font: Font,
        progress: Double,
        baseColor: Color,
        litLeading: Color,
        litTrailing: Color,
        activeEdgeTint: Color
    ) -> some View {
        if progress <= 0.001 {
            Text(token)
                .font(font.weight(.bold))
                .foregroundStyle(baseColor)
        } else if progress >= 0.999 {
            Text(token)
                .font(font.weight(.bold))
                .foregroundStyle(litLeading)
        } else {
            let p = CGFloat(min(max(progress, 0.01), 0.99))
            let feather: CGFloat = 0.16
            let solidEnd = max(0, p - feather * 0.5)
            let fadeEnd = min(1, p + feather * 0.5)
            Text(token)
                .font(font.weight(.bold))
                .foregroundStyle(baseColor)
                .overlay(alignment: .leading) {
                    Text(token)
                        .font(font.weight(.bold))
                        .foregroundStyle(
                            LinearGradient(
                                stops: [
                                    .init(color: litLeading, location: 0),
                                    .init(color: litTrailing, location: max(0.05, solidEnd)),
                                    .init(color: activeEdgeTint, location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .white, location: 0),
                                    .init(color: .white, location: solidEnd),
                                    .init(color: .clear, location: max(solidEnd + 0.001, fadeEnd)),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }
        }
    }

    /// Graceful intra-line luminous vocal sheen for line-only `.appleVocalStage` TTML & whisper vocals.
    private func appleVocalLineSheenText(text: String, font: Font, progress: Double) -> some View {
        let clamped = CGFloat(min(max(progress, 0.02), 1.0))
        let feather: CGFloat = 0.14
        let solidEnd = max(0, clamped - feather * 0.5)
        let fadeEnd = min(1, clamped + feather * 0.5)
        let crestStart = max(0, clamped - 0.12)
        let crestEnd = min(1, clamped + 0.08)
        let sheenBell = sin(Double(clamped) * .pi)

        return Text(text)
            .font(font.weight(.bold))
            .foregroundStyle(stageInk.opacity(0.28))
            .overlay(alignment: .leading) {
                Text(text)
                    .font(font.weight(.bold))
                    .foregroundStyle(stageInk)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0),
                                .init(color: .white, location: solidEnd),
                                .init(color: .clear, location: max(solidEnd + 0.001, fadeEnd)),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
            .overlay(alignment: .leading) {
                Text(text)
                    .font(font.weight(.bold))
                    .foregroundStyle(Color.white)
                    .shadow(color: Color.white.opacity(0.85 * sheenBell), radius: 6, y: 0)
                    .shadow(color: accent.opacity(0.70 * sheenBell), radius: 12, y: 0)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .clear, location: crestStart),
                                .init(color: .white, location: max(crestStart + 0.001, clamped)),
                                .init(color: .clear, location: max(clamped + 0.001, crestEnd)),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
            .fixedSize(horizontal: false, vertical: true)
    }

    private func sweepMaskLineText(text: String, font: Font, progress: Double) -> some View {
        let clamped = CGFloat(min(max(progress, 0.02), 1.0))
        let feather: CGFloat = 0.08
        let solidEnd = max(0, clamped - feather * 0.5)
        let fadeEnd = min(1, clamped + feather * 0.5)
        return Text(text)
            .font(font.weight(.bold))
            .foregroundStyle(stageInk.opacity(0.32))
            .overlay(alignment: .leading) {
                Text(text)
                    .font(font.weight(.bold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [stageInk, accent.opacity(0.95)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0),
                                .init(color: .white, location: solidEnd),
                                .init(color: .clear, location: max(solidEnd + 0.001, fadeEnd)),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func stripOuterWhisperParens(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while (s.hasPrefix("(") && s.hasSuffix(")")) || (s.hasPrefix("（") && s.hasSuffix("）")) {
            let inner = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            if inner.isEmpty { break }
            s = inner
        }
        return s
    }

    @ViewBuilder
    private func backgroundVocalView(bg: LyricLine, now: Double, vocalEnergy: Double, baseFontSize: Double) -> some View {
        let bgEnd = max(bg.time + 0.3, bg.endTime ?? (bg.time + 2.5))
        let bgProgress = min(max((now - bg.time) / max(0.25, bgEnd - bg.time), 0), 1)
        let bgActive = (now >= bg.time && now <= bgEnd)
        let cleanBgText = Self.stripOuterWhisperParens(bg.text)
        let bgFont = CustomFontManager.resolvedFont(
            choice: fontName,
            size: baseFontSize,
            fallbackDesign: .default
        ).italic()

        if displayStyle == .appleVocalStage {
            // Animated frosted `x-bg` whisper pill (never double-wrapping parentheses)
            let pillScale: CGFloat = reduceMotion ? 1.0 : (bgActive ? 1.018 : 0.985)
            Group {
                if !bg.words.isEmpty {
                    wordFlowView(
                        words: bg.words,
                        now: now,
                        vocalEnergy: vocalEnergy,
                        font: bgFont,
                        mode: .appleVocalStage,
                        trackChibiFrames: false
                    )
                } else {
                    appleVocalLineSheenText(text: cleanBgText, font: bgFont, progress: bgProgress)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .opacity(bgActive ? 0.80 : 0.45)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(stageInk.opacity(bgActive ? 0.08 : 0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(bgActive ? 0.34 : 0.14),
                                        accent.opacity(bgActive ? 0.36 : 0.12)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.8
                            )
                    )
            )
            .scaleEffect(pillScale)
            .opacity(bgActive ? 0.96 : 0.68)
            .meineOptionalShadow(color: bgActive ? Color.white.opacity(0.20) : nil, radius: 7, y: 0)
            .animation(reduceMotion ? .linear(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.80), value: bgActive)
        } else if !bg.words.isEmpty {
            HStack(spacing: 2) {
                Text("(")
                    .font(bgFont.weight(.medium))
                    .foregroundStyle(secondaryInk.opacity(bgActive ? 0.72 : 0.45))
                wordFlowView(words: bg.words, now: now, vocalEnergy: vocalEnergy, font: bgFont, mode: .appleGlowFlow, trackChibiFrames: false, explicitFontSize: baseFontSize)
                Text(")")
                    .font(bgFont.weight(.medium))
                    .foregroundStyle(secondaryInk.opacity(bgActive ? 0.72 : 0.45))
            }
            .opacity(bgActive ? 0.94 : 0.68)
        } else {
            sweepMaskLineText(text: "(\(cleanBgText))", font: bgFont, progress: bgProgress)
                .opacity(bgActive ? 0.92 : 0.65)
        }
    }
}
