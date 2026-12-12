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
        // Group consecutive syllables with `LyricWordJoinsNextKey == true` into atomic clusters
        // so TTML `part="true"`, KRC, and QRC multi-syllable words never split mid-word across lines!
        var clusters: [[RowItem]] = []
        var currentCluster: [RowItem] = []
        for idx in subviews.indices {
            let sz = subviews[idx].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            currentCluster.append(RowItem(index: idx, size: sz))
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
            let clusterW = cluster.reduce(CGFloat(0)) { $0 + $1.size.width }
            if !current.items.isEmpty && current.width + clusterW > maxWidth + 0.5 {
                rows.append(current)
                current = Row()
            }
            for item in cluster {
                if !current.items.isEmpty && current.width + item.size.width > maxWidth + 0.5 && clusterW > maxWidth {
                    rows.append(current)
                    current = Row()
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
    var customChibiID: String? = nil
    var isPlaying: Bool
    var accent: Color
    var stageInk: Color
    var secondaryInk: Color
    var fontName: String
    var fontSize: Double
    var centered: Bool
    var isSecondaryDuetAgent: Bool
    var userAlignment: LyricTextAlignment? = nil
    var liveTimeProvider: @MainActor (Date) -> Double

    @State private var wordFrames: [Int: CGRect] = [:]
    @State private var flowWidth: CGFloat = 240
    @State private var didAppearFlip: Bool = false

    private var hasActiveCustomChibi: Bool {
        guard let cid = customChibiID, !cid.isEmpty else { return false }
        return !CustomChibiManager.shared.frames(for: cid).isEmpty
    }

    private var hasActiveChibi: Bool {
        hasActiveCustomChibi || chibi != .none
    }

    private var flowHorizontalAlignment: HorizontalAlignment {
        if isSecondaryDuetAgent { return .trailing }
        if let userAlignment { return userAlignment.swiftUIAlignment }
        return centered ? .center : .leading
    }

    private var textAlignment: TextAlignment {
        if isSecondaryDuetAgent { return .trailing }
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
        let needsContinuousAnimation = hasActiveChibi
            || (syncMode == .wordSynced && !line.words.isEmpty)
            || !line.backgroundLines.isEmpty
            || displayStyle == .karaokeSweep
            || displayStyle == .waveRipple
            || displayStyle == .typewriterGlow
            || displayStyle == .cometSweep
            || displayStyle == .liquidPulse
            || displayStyle == .kineticFlip
        let activeTick = isPlaying && !reduceMotion && scenePhase == .active && needsContinuousAnimation
        let endBoundary = max(line.time + 0.45, line.endTime ?? nextLineTime ?? (line.time + 3.5))
        let customScale = CGFloat(CustomChibiManager.shared.profile(for: customChibiID)?.scale ?? 1.0)
        let headShift: CGFloat = hasActiveChibi ? (hasActiveCustomChibi ? max(42, 46 * customScale) : 44) : 0

        return TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !activeTick)) { ctx in
            let now = liveTimeProvider(ctx.date)
            let lineDur = max(0.35, endBoundary - line.time)
            let lineProgress = min(max((now - line.time) / lineDur, 0), 1)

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

                // TTML Nested Background Vocals (`ttm:role="x-bg"`) with word-by-word kinetic sweep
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

                // Rhythmic breathing instrumental interlude dots when > 3.5s musical break follows this line
                if let nextStart = nextLineTime,
                   nextStart - endBoundary > 3.5,
                   now > endBoundary + 0.25,
                   now < nextStart - 0.25 {
                    let gapFrac = min(max((now - endBoundary) / max(0.5, nextStart - endBoundary), 0), 1)
                    HStack(spacing: 8) {
                        ForEach(0..<3, id: \.self) { dotIdx in
                            let phase = max(0.0, sin((gapFrac * .pi * 6.0) - Double(dotIdx) * 0.85))
                            let dotScale: CGFloat = reduceMotion ? 1.0 : CGFloat(0.76 + 0.36 * phase)
                            Circle()
                                .fill(accent.opacity(0.35 + 0.65 * phase))
                                .frame(width: 7, height: 7)
                                .scaleEffect(dotScale)
                                .shadow(color: accent.opacity(0.45 * phase), radius: 5)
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
    private func chibiOverlay(now: Double, lineProgress: Double, headShift: CGFloat) -> some View {
        let activePosition = resolveChibiTarget(now: now, lineProgress: lineProgress)
        LyricChibiSpriteView(
            mascot: chibi,
            customChibiID: customChibiID,
            phase: lineProgress * 3.0,
            hopHeight: activePosition.hop,
            reduceMotion: reduceMotion
        )
        .position(x: activePosition.x, y: max(headShift * 0.5, activePosition.y))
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
                        return (min(max(18, cx), max(18, flowWidth - 18)), max(18, frame.minY + 18), hop, idx)
                    }
                }
                if now >= w.time {
                    activeIdx = idx
                }
            }
            if let fallbackFrame = wordFrames[activeIdx] {
                return (min(max(18, fallbackFrame.midX), max(18, flowWidth - 18)), max(18, fallbackFrame.minY + 18), 0.15, activeIdx)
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

    private enum WordKineticMode {
        case appleGlowFlow
        case karaokeSweep
        case waveRipple
        case typewriterWord
        case cometSweep
        case liquidPulse
        case kineticFlip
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
            typewriterGlowBody(hasWords: hasWords, now: now, lineProgress: lineProgress, font: font)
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
                wordFlowView(words: line.words, now: now, font: font, mode: .karaokeSweep, trackChibiFrames: hasActiveChibi)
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
            wordFlowView(words: line.words, now: now, font: font, mode: .waveRipple, trackChibiFrames: hasActiveChibi)
        } else {
            let scale: CGFloat = reduceMotion ? 1.0 : CGFloat(1.0 + 0.018 * sin(lineProgress * .pi * 2.0))
            sweepMaskLineText(text: line.text, font: font, progress: lineProgress)
                .scaleEffect(scale)
                .shadow(color: accent.opacity(0.32 * lineProgress), radius: 8, y: 0)
        }
    }

    @ViewBuilder
    private func typewriterGlowBody(hasWords: Bool, now: Double, lineProgress: Double, font: Font) -> some View {
        if hasWords {
            wordFlowView(words: line.words, now: now, font: font, mode: .typewriterWord, trackChibiFrames: hasActiveChibi)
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
    private func cometSweepBody(hasWords: Bool, now: Double, lineProgress: Double, font: Font) -> some View {
        VStack(alignment: flowHorizontalAlignment, spacing: 8) {
            if hasWords {
                wordFlowView(words: line.words, now: now, font: font, mode: .cometSweep, trackChibiFrames: hasActiveChibi)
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
                wordFlowView(words: line.words, now: now, font: font, mode: .liquidPulse, trackChibiFrames: hasActiveChibi)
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
    private func kineticFlipBody(hasWords: Bool, now: Double, font: Font) -> some View {
        Group {
            if hasWords {
                wordFlowView(words: line.words, now: now, font: font, mode: .kineticFlip, trackChibiFrames: hasActiveChibi)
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
            wordFlowView(words: line.words, now: now, font: font, mode: .appleGlowFlow, trackChibiFrames: hasActiveChibi)
        } else {
            Text(line.text)
                .font(font.weight(.bold))
                .foregroundStyle(stageInk)
                .fixedSize(horizontal: false, vertical: true)
        }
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

    @ViewBuilder
    private func wordFlowView(
        words: [LyricWord],
        now: Double,
        font: Font,
        mode: WordKineticMode,
        trackChibiFrames: Bool
    ) -> some View {
        let activeCursor = continuousActiveWordCursor(words: words, now: now)

        LyricWordFlowLayout(alignment: flowHorizontalAlignment, lineSpacing: 5) {
            ForEach(Array(words.enumerated()), id: \.offset) { idx, word in
                let end = max(word.time + 0.06, word.endTime ?? (word.time + 0.30))
                let rawProgress = (now - word.time) / (end - word.time)
                let progress = min(max(rawProgress, 0), 1)
                let hasSpaceAfter = (idx + 1 < words.count && word.trailingSpace)
                let joinsNext = (idx + 1 < words.count && !word.trailingSpace)
                let token = word.text + (hasSpaceAfter ? " " : "")

                kineticWordToken(
                    token: token,
                    idx: idx,
                    progress: progress,
                    activeCursor: activeCursor,
                    font: font,
                    mode: mode
                )
                .layoutValue(key: LyricWordJoinsNextKey.self, value: joinsNext)
                .background {
                    if trackChibiFrames {
                        GeometryReader { wg in
                            Color.clear.preference(
                                key: LyricWordFrameKey.self,
                                value: [idx: wg.frame(in: .named("activeLyricFlow"))]
                            )
                        }
                    }
                }
            }
        }
        .coordinateSpace(name: "activeLyricFlow")
        .onPreferenceChange(LyricWordFrameKey.self) { frames in
            if trackChibiFrames && frames != wordFrames {
                wordFrames = frames
            }
        }
    }

    @ViewBuilder
    private func kineticWordToken(
        token: String,
        idx: Int,
        progress: Double,
        activeCursor: Double,
        font: Font,
        mode: WordKineticMode
    ) -> some View {
        let isActive = progress > 0.001 && progress < 0.999
        let isSung = progress >= 0.999
        let bell = isActive ? sin(progress * .pi) : 0.0
        let distFromHead = activeCursor - Double(idx)

        switch mode {
        case .appleGlowFlow:
            // Apple Music-caliber smooth left-to-right liquid-light fill + buoyant elastic float + anticipation ripple + dual-layer glow bloom
            let approachEnv = max(0.0, 1.0 - abs(distFromHead - 0.35) / 1.45)
            let lift: CGFloat = reduceMotion ? 0 : (isActive ? CGFloat(-4.2 * bell - 1.1 * progress) : (isSung ? -1.1 : CGFloat(-1.4 * approachEnv * approachEnv)))
            let scale: CGFloat = reduceMotion ? 1.0 : (isActive ? CGFloat(1.0 + 0.068 * bell) : CGFloat(1.0 + 0.018 * approachEnv))
            let glowAlpha = isActive ? (0.68 * bell) : (isSung ? 0.14 : 0.0)
            featheredWordSweep(
                token: token,
                font: font,
                progress: progress,
                baseColor: stageInk.opacity(0.30),
                litLeading: stageInk,
                litTrailing: stageInk,
                activeEdgeTint: accent
            )
            .scaleEffect(scale)
            .offset(y: lift)
            .meineOptionalShadow(color: glowAlpha > 0.04 ? accent.opacity(glowAlpha) : nil, radius: isActive ? 13 : 5, y: 0)

        case .karaokeSweep:
            // Vivid accent karaoke fill wipe left-to-right with crisp leading highlight, spring pop & glowing halo
            let lift: CGFloat = reduceMotion ? 0 : (isActive ? CGFloat(-4.0 * bell) : (isSung ? -0.6 : 0))
            let scale: CGFloat = reduceMotion ? 1.0 : (isActive ? CGFloat(1.0 + 0.085 * bell) : 1.0)
            featheredWordSweep(
                token: token,
                font: font,
                progress: progress,
                baseColor: stageInk.opacity(0.26),
                litLeading: accent,
                litTrailing: stageInk,
                activeEdgeTint: .white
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
            featheredWordSweep(
                token: token,
                font: font,
                progress: progress,
                baseColor: stageInk.opacity(0.28),
                litLeading: stageInk,
                litTrailing: accent,
                activeEdgeTint: accent
            )
            .scaleEffect(scale)
            .offset(y: lift)
            .meineOptionalShadow(color: waveAmp > 0.20 ? accent.opacity(0.68 * waveAmp) : nil, radius: 10, y: 2)

        case .typewriterWord:
            // True word-timed character-by-character typewriter synced to exact TTML/KRC/QRC/YRC/ELRC timestamps!
            let chars = Array(token)
            let litCount = isSung ? chars.count : (progress <= 0.001 ? 0 : min(chars.count, max(1, Int(ceil(Double(chars.count) * progress)))))
            let typedPart = String(chars.prefix(litCount))
            let untypedPart = String(chars.dropFirst(litCount))
            HStack(spacing: 0) {
                (Text(typedPart).foregroundColor(isActive ? accent : stageInk)
                 + Text(untypedPart).foregroundColor(stageInk.opacity(0.20)))
                    .font(font.weight(.bold))
                if isActive && !reduceMotion {
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(accent)
                        .frame(width: 2.2, height: CGFloat(fontSize) * 0.92)
                        .opacity(0.55 + 0.45 * sin(progress * .pi * 6.0))
                }
            }
            .meineOptionalShadow(color: isActive ? accent.opacity(0.55) : nil, radius: 6, y: 0)

        case .cometSweep:
            // Glowing comet head + decaying luminance trail across last 2 sung words
            let inCometTrail = distFromHead >= 0 && distFromHead <= 2.6
            let trailStrength = inCometTrail ? max(0, 1.0 - distFromHead / 2.6) : 0.0
            let lift: CGFloat = reduceMotion ? 0 : CGFloat(-3.2 * trailStrength)
            featheredWordSweep(
                token: token,
                font: font,
                progress: progress,
                baseColor: stageInk.opacity(0.26),
                litLeading: stageInk,
                litTrailing: accent,
                activeEdgeTint: .white
            )
            .offset(y: lift)
            .meineOptionalShadow(color: trailStrength > 0.08 ? accent.opacity(0.82 * trailStrength) : nil, radius: CGFloat(4 + 9 * trailStrength), y: 0)

        case .liquidPulse:
            // Elastic beat-synced bloom & radiant pulse on word onset
            let easeOut = 1.0 - pow(1.0 - progress, 2.6)
            let pulseBump = isActive ? sin(easeOut * .pi) : 0.0
            let scale: CGFloat = reduceMotion ? 1.0 : CGFloat(1.0 + 0.11 * pulseBump)
            let lift: CGFloat = reduceMotion ? 0 : CGFloat(-3.0 * pulseBump)
            featheredWordSweep(
                token: token,
                font: font,
                progress: progress,
                baseColor: stageInk.opacity(0.30),
                litLeading: accent,
                litTrailing: stageInk,
                activeEdgeTint: .white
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
            featheredWordSweep(
                token: token,
                font: font,
                progress: progress,
                baseColor: stageInk.opacity(0.28),
                litLeading: stageInk,
                litTrailing: accent,
                activeEdgeTint: accent
            )
            .rotation3DEffect(.degrees(angle), axis: (1, 0, 0), perspective: 0.55)
            .offset(y: lift)
            .meineOptionalShadow(color: isActive ? accent.opacity(0.42 * bell) : nil, radius: 6, y: 0)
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

    @ViewBuilder
    private func backgroundVocalView(bg: LyricLine, now: Double, baseFontSize: Double) -> some View {
        let bgEnd = max(bg.time + 0.3, bg.endTime ?? (bg.time + 2.5))
        let bgProgress = min(max((now - bg.time) / max(0.25, bgEnd - bg.time), 0), 1)
        let bgActive = (now >= bg.time && now <= bgEnd)
        let bgFont = CustomFontManager.resolvedFont(
            choice: fontName,
            size: baseFontSize,
            fallbackDesign: .default
        ).italic()
        if !bg.words.isEmpty {
            HStack(spacing: 2) {
                Text("(")
                    .font(bgFont.weight(.medium))
                    .foregroundStyle(secondaryInk.opacity(bgActive ? 0.72 : 0.45))
                wordFlowView(words: bg.words, now: now, font: bgFont, mode: .appleGlowFlow, trackChibiFrames: false)
                Text(")")
                    .font(bgFont.weight(.medium))
                    .foregroundStyle(secondaryInk.opacity(bgActive ? 0.72 : 0.45))
            }
            .opacity(bgActive ? 0.94 : 0.68)
        } else {
            sweepMaskLineText(text: "(\(bg.text))", font: bgFont, progress: bgProgress)
                .opacity(bgActive ? 0.92 : 0.65)
        }
    }
}
